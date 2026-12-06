"""The hub's own secret: what is made from it, and what it keeps (docs/security.md, "Keys").

A hub has one secret: `POS_SECRET` where its file names one, and a file of its own otherwise. Three things are
made from it: the seal on the keys a manager typed, the seal on the staff's face templates, and the signature
on a sign-in. Each has a key of its own, so what opens or signs one is good for neither of the others. And
the database holds no face in the clear: a template is sealed before it is written, and opens only on a hub
that has the secret."""

from __future__ import annotations

import base64
import hashlib
import hmac
import os

import numpy as np
import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.faces import SEALED, PgFaceStore, Template, sealed_vector, vector_of
from pos.identity.tokens import Tokens
from pos.keys import Vault, signing_key, vault_from_env
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from .identity.test_faces import AMY, BEN

DSN = os.environ.get("POS_TEST_DATABASE_URL")
ENV = {"POS_SECRET": "the-location-s-own-secret", "POS_KEYS_FILE": "/nowhere/at/all"}
ELSEWHERE = {"POS_SECRET": "another location", "POS_KEYS_FILE": "/nowhere/at/all"}
NOWHERE = {"POS_KEYS_FILE": "/nowhere/at/all"}  # a laptop, the tests: no secret named and no place to keep one


# --- the staff's faces ----------------------------------------------------------------------------------------------


def test_a_face_template_is_sealed_and_opens_again_with_the_hub_s_secret_alone():
    vault = vault_from_env(ENV, purpose="faces")
    kept = sealed_vector(vault, AMY)
    floats = AMY.astype(np.float32).tobytes()
    assert kept.startswith(SEALED) and floats not in kept and floats[:16] not in kept
    back = vector_of(vault, kept)
    assert back is not None and back.dtype == np.float32 and np.array_equal(back, AMY)
    assert sealed_vector(vault, AMY) != kept, "sealed twice it is other bytes: two rows of one face do not look alike"
    # another location's hub opens nothing, and neither does this hub's seal for its other keys
    assert vector_of(vault_from_env(ELSEWHERE, purpose="faces"), kept) is None
    assert vector_of(vault_from_env(ENV), kept) is None
    assert vector_of(vault, kept[:-3]) is None, "a damaged one is not read as something else"
    # a template from before the seal is still read as it was written
    old = vector_of(vault, floats)
    assert old is not None and np.array_equal(old, AMY)


def kept_rows() -> dict[str, bytes]:
    import psycopg

    with psycopg.connect(DSN) as conn:
        return {name: bytes(kept) for name, kept in conn.execute("SELECT sample_id, vector FROM staff_face").fetchall()}


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_database_holds_no_face_in_the_clear_and_the_old_rows_are_sealed_at_the_next_start():
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS staff_face, schema_migrations")
    vault = vault_from_env(ENV, purpose="faces")
    amy, ben = AMY.astype(np.float32).tobytes(), BEN.astype(np.float32).tobytes()
    store = PgFaceStore(DSN, vault=vault)
    try:
        store.add(Template("a1", "s1", "fake", AMY, "t1", 1.0))
        with psycopg.connect(DSN) as conn:  # a row as the hub wrote them until now: the floats themselves
            conn.execute(
                "INSERT INTO staff_face (sample_id, staff_id, model, vector, device) "
                "VALUES ('b1', 's2', 'fake', %s, 't2')",
                (ben,),
            )
        rows = kept_rows()
        assert rows["a1"].startswith(SEALED) and amy not in rows["a1"] and rows["b1"] == ben
        # the hub restarts: both are read, and the old one is sealed where it lies
        again = PgFaceStore(DSN, vault=vault)
        got = {t.sample_id: t for t in again.all()}
        assert (
            set(got) == {"a1", "b1"} and np.array_equal(got["a1"].vector, AMY) and np.array_equal(got["b1"].vector, BEN)
        )
        assert (got["b1"].staff_id, got["b1"].model, got["b1"].device) == ("s2", "fake", "t2")
        rows = kept_rows()
        assert all(kept.startswith(SEALED) for kept in rows.values()) and ben not in rows["b1"]
        assert again.unreadable == 0
        again.close()
        # a hub with another secret reads none of them, says how many, and does not take them for faces
        stranger = PgFaceStore(DSN, vault=vault_from_env(ELSEWHERE, purpose="faces"))
        assert stranger.all() == [] and stranger.unreadable == 2
        stranger.close()
        assert kept_rows() == rows, "and it left them as they were"
        # with nowhere to keep a secret (a laptop) a seal would not open after the next start: written as before
        loose = PgFaceStore(DSN, vault=vault_from_env(NOWHERE, purpose="faces"))
        loose.add(Template("c1", "s3", "fake", AMY, "t1", 3.0))
        loose.close()
        assert kept_rows()["c1"] == amy
    finally:
        store.close()


# --- three keys from one secret -------------------------------------------------------------------------------------


def test_the_keys_made_from_one_secret_are_good_for_one_thing_each(tmp_path):
    for env in (ENV, {"POS_KEYS_FILE": str(tmp_path / "vault.key")}):
        keys, faces = vault_from_env(env), vault_from_env(env, purpose="faces")
        assert keys.kept and faces.kept
        typed, face = keys.seal({"key": "what a manager typed"}), faces.seal_bytes(b"a face")
        assert keys.open(typed) == {"key": "what a manager typed"} and faces.open_bytes(face) == b"a face"
        assert faces.open(typed) is None and keys.open_bytes(face) is None
        signing = signing_key(env)
        assert signing is not None and len(signing) == 32
        with_signing = Vault([base64.urlsafe_b64encode(signing)])
        assert with_signing.open(typed) is None and with_signing.open_bytes(face) is None
        assert vault_from_env(env, purpose="faces").open_bytes(face) == b"a face", "the same again after a restart"
        assert signing_key(env) == signing
    assert signing_key(NOWHERE) is None and vault_from_env(NOWHERE, purpose="faces").kept is False


def test_the_screens_key_is_a_fourth_key_from_the_same_secret_and_signs_no_sign_in(tmp_path):
    """Each screen's own key (docs/screens.md) is signed with a key of its own from the hub's secret: the
    same on every hub of the location, and neither the sign-ins' key nor the secret itself."""
    for env in (ENV, {"POS_KEYS_FILE": str(tmp_path / "vault.key")}):
        screens = signing_key(env, "screens")
        assert screens is not None and len(screens) == 32
        assert screens != signing_key(env) and screens != signing_key(env, "vault")
        assert signing_key(env, "screens") == screens, "the same again after a restart, and on the other hub"
    assert signing_key(ELSEWHERE, "screens") != signing_key(ENV, "screens")
    assert signing_key(NOWHERE, "screens") is None


# --- who is signed in -----------------------------------------------------------------------------------------------


def signed_as_before(secret: str, token: str) -> str:
    """The same token signed the way the hub signed until now: with the secret itself as the key."""
    body = token.partition(".")[0]
    signature = hmac.new(secret.encode(), body.encode(), hashlib.sha256).digest()
    return f"{body}.{base64.urlsafe_b64encode(signature).decode().rstrip('=')}"


def test_a_sign_in_is_signed_with_a_key_of_its_own_and_not_with_the_secret_itself():
    tokens = Tokens(environ=ENV)
    token, _ = tokens.issue("s1", "Amy", "server")
    assert tokens.kept is True
    assert Tokens(environ=ENV).verify(token) is not None, "the location's other hub, or this one after a restart"
    assert tokens.verify(signed_as_before(ENV["POS_SECRET"], token)) is None
    assert Tokens(environ=ELSEWHERE).verify(token) is None
    # a secret handed over by name (the tests do) is no key by itself either
    named = Tokens("test")
    mine, _ = named.issue("s1", "Amy", "server")
    assert Tokens("test").verify(mine) is not None and named.verify(signed_as_before("test", mine)) is None


def test_a_hub_with_no_secret_named_signs_with_its_own_file_and_a_restart_signs_nobody_out(tmp_path):
    env = {"POS_KEYS_FILE": str(tmp_path / "vault.key")}
    before = Tokens(environ=env)
    token, _ = before.issue("s1", "Amy", "server")
    after = Tokens(environ=env)  # the hub restarted
    assert after.verify(token) is not None and before.kept and after.kept
    # with nowhere to keep one, each run makes its own, as it always did
    one, two = Tokens(environ=NOWHERE), Tokens(environ=NOWHERE)
    assert two.verify(one.issue("s1", "Amy", "server")[0]) is None and one.kept is False


@pytest.mark.as_sent
def test_the_screens_stay_signed_in_when_the_hub_restarts(tmp_path, monkeypatch):
    monkeypatch.setenv("POS_KEYS_FILE", str(tmp_path / "vault.key"))
    monkeypatch.delenv("POS_SECRET", raising=False)
    before = TestClient(create_app(OpStore(), settings=SettingStore()))
    token = before.post("/signin", json={"device": "t1", "pin": "1111"}).json()["token"]
    amy = {"authorization": f"Bearer {token}"}
    assert before.get("/notes", params={"staff_id": "s1"}, headers=amy).status_code == 200
    after = TestClient(create_app(OpStore(), settings=SettingStore()))  # the hub restarted
    assert after.get("/notes", params={"staff_id": "s1"}, headers=amy).status_code == 200
    assert after.get("/notes", params={"staff_id": "s1"}).status_code == 401
    # a manager's session and an approval are the same kind of token, and hold as well
    office = before.post("/admin/session", json={"device": "office", "pin": "9999"}).json()["token"]
    assert after.get("/reports/adjustments", headers={"authorization": f"Bearer {office}"}).status_code == 200
