"""The job that builds the Android app (.github/workflows/ci.yml, `android`): who gets the release key in
hand, where the key is while the job runs, and what the built APK is checked for. The steps' own scripts are
run here, with stand-ins for Android's tools; that the job as a whole builds is what CI itself shows."""

from __future__ import annotations

import base64
import json
import os
import re
import subprocess
import textwrap

import pytest
import yaml

from .rig import REPO, mode

STEPS = yaml.safe_load((REPO / ".github" / "workflows" / "ci.yml").read_text())["jobs"]["android"]["steps"]
KEYSTORE = bytes(range(256)) * 9  # as a keystore is: not text


def step(name: str) -> dict:
    (found,) = [s for s in STEPS if s.get("name", "").startswith(name)]
    return found


KEY, BUILD, CHECK = step("The release key, when"), step("Build Android"), step("The APK as built")


def run(script: str, cwd, **env: str) -> subprocess.CompletedProcess:
    """A step's script as GitHub runs one: bash, stopping at the first thing that fails."""
    return subprocess.run(
        ["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", script],
        cwd=cwd,
        env={"PATH": os.environ["PATH"], **env},
        capture_output=True,
        text=True,
        check=False,
    )


# --- who gets the key ---------------------------------------------------------------------------------------


def test_a_pull_request_is_never_handed_the_release_key():
    """What a pull request brings is run by this job: its Gradle scripts, its packages. Before, the keystore
    was written to the runner and its passwords stood in the build's environment for a pull request as for
    main. A pull request's APK is signed with the debug key."""
    not_a_pr = "github.event_name != 'pull_request'"
    assert KEY["if"] == not_a_pr
    assert KEY["env"] == {"KEYSTORE_BASE64": "${{ secrets.POS_ANDROID_KEYSTORE_BASE64 }}"}
    handed = {name: value for name, value in BUILD["env"].items() if "secrets." in value}
    assert set(handed) == {"POS_ANDROID_KEYSTORE_PASSWORD", "POS_ANDROID_KEY_ALIAS", "POS_ANDROID_KEY_PASSWORD"}
    for name, value in handed.items():
        assert value == f"${{{{ {not_a_pr} && secrets.{name} || '' }}}}", name
    for other in STEPS:
        if other is not KEY and other is not BUILD:
            assert "secrets." not in json.dumps(other), other.get("name")


def test_the_keystore_is_the_builds_alone_and_gone_once_the_apk_is_built():
    """Before, its path was put into the environment of every later step of the job, and the file stayed on
    the runner to the job's end: with steps after the build that are other people's code (the upload)."""
    assert KEY["id"] == "key" and "GITHUB_ENV" not in KEY["run"]
    assert BUILD["env"]["POS_ANDROID_KEYSTORE"] == "${{ steps.key.outputs.keystore }}"
    gone = STEPS[STEPS.index(BUILD) + 1]
    assert gone["if"] == "always()"  # also after a build that failed
    for later in STEPS[STEPS.index(BUILD) + 1 :]:
        assert "POS_ANDROID_KEYSTORE" not in json.dumps(later.get("env", {})), later.get("name")


def test_the_step_that_removes_the_keystore_removes_it(tmp_path):
    gone = STEPS[STEPS.index(BUILD) + 1]
    (tmp_path / "pos-release.jks").write_bytes(KEYSTORE)
    (tmp_path / "other").write_text("stays")
    for _ in range(2):  # and has nothing to say where there was none
        done = run(gone["run"], tmp_path, RUNNER_TEMP=str(tmp_path))
        assert done.returncode == 0, done.stderr
        assert sorted(path.name for path in tmp_path.iterdir()) == ["other"]


# --- the key as it comes out of the secret -------------------------------------------------------------------

AS_PASTED = {
    "one line": lambda text: text,
    "with a last newline": lambda text: text + "\n",
    "in lines of 76, as `base64` prints it": lambda text: "\n".join(textwrap.wrap(text, 76)) + "\n",
    "in lines that end as Windows ends them": lambda text: "\r\n".join(textwrap.wrap(text, 64)) + "\r\n",
    "with spaces before and after": lambda text: f"  {text}  \n",
}


@pytest.mark.parametrize("pasted", AS_PASTED, ids=lambda name: name)
def test_the_keystore_is_read_however_the_secret_was_pasted(tmp_path, pasted):
    """`base64 -d` stops at a carriage return or a space: a keystore pasted from Windows, or with a space
    after it, gave "invalid input" and a build that stopped."""
    secret = AS_PASTED[pasted](base64.b64encode(KEYSTORE).decode())
    out = tmp_path / "output"
    done = run(KEY["run"], tmp_path, KEYSTORE_BASE64=secret, RUNNER_TEMP=str(tmp_path), GITHUB_OUTPUT=str(out))
    assert done.returncode == 0, done.stderr
    keystore = tmp_path / "pos-release.jks"
    assert keystore.read_bytes() == KEYSTORE and mode(keystore) == "0o600"
    assert out.read_text() == f"keystore={keystore}\n"
    assert secret.strip() not in done.stdout + done.stderr


def test_a_repository_with_no_key_writes_none(tmp_path):
    out = tmp_path / "output"
    done = run(KEY["run"], tmp_path, KEYSTORE_BASE64="", RUNNER_TEMP=str(tmp_path), GITHUB_OUTPUT=str(out))
    assert done.returncode == 0 and "debug key" in done.stdout
    assert not (tmp_path / "pos-release.jks").exists()
    assert not out.exists() or out.read_text() == ""


# --- the APK as built ------------------------------------------------------------------------------------------

MANIFEST = """\
N: android=http://schemas.android.com/apk/res/android (line=1)
  E: manifest (line=1)
    A: package="org.chinasky.pos_app" (Raw: "org.chinasky.pos_app")
    E: application (line=24)
      A: http://schemas.android.com/apk/res/android:label(0x01010001)="POS" (Raw: "POS")
      A: http://schemas.android.com/apk/res/android:allowBackup(0x01010280)=false
      A: http://schemas.android.com/apk/res/android:dataExtractionRules(0x0101063e)=@0x7f100000
      A: http://schemas.android.com/apk/res/android:networkSecurityConfig(0x01010527)=@0x7f100002
      E: service (line=57)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="org.chinasky.pos_app.PhoneService"
        A: http://schemas.android.com/apk/res/android:exported(0x01010010)=false
        A: http://schemas.android.com/apk/res/android:stopWithTask(0x0101036a)=true
        A: http://schemas.android.com/apk/res/android:foregroundServiceType(0x01010599)=0x40000000
        E: property (line=62)
          A: http://schemas.android.com/apk/res/android:name(0x01010003)="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
"""
RULES = "      A: http://schemas.android.com/apk/res/android:dataExtractionRules(0x0101063e)=@0x7f100000\n"


def the_check(tmp_path, manifest: str, *, signer: str = "CN=China Sky POS", **env: str) -> subprocess.CompletedProcess:
    """The step's script over an APK whose manifest and signer Android's tools (stand-ins) say are these."""
    tools = tmp_path / "sdk" / "build-tools" / "36.0.0"
    tools.mkdir(parents=True, exist_ok=True)
    (tmp_path / "manifest.txt").write_text(manifest)
    (tools / "aapt2").write_text(f'#!/bin/sh\ncat "{tmp_path}/manifest.txt"\n')
    (tools / "apksigner").write_text(f'#!/bin/sh\necho "Signer #1 certificate DN: {signer}"\n')
    for tool in tools.iterdir():
        tool.chmod(0o755)
    app = tmp_path / "app"
    (app / "build/app/outputs/flutter-apk").mkdir(parents=True, exist_ok=True)
    (app / "build/app/outputs/flutter-apk/app-release.apk").write_bytes(b"PK")
    (app / "build/app/outputs/mapping/release").mkdir(parents=True, exist_ok=True)
    (app / "build/app/outputs/mapping/release/mapping.txt").write_text("a.b -> c:\n")
    return run(CHECK["run"], app, ANDROID_HOME=str(tmp_path / "sdk"), **env)


def test_an_apk_as_the_app_is_set_up_passes(tmp_path):
    done = the_check(tmp_path, MANIFEST)
    assert done.returncode == 0, done.stdout + done.stderr


def test_an_apk_that_lost_its_rules_for_what_leaves_the_device_fails(tmp_path):
    """`android:dataExtractionRules` is what keeps the app's data out of a cloud backup and a device-to-device
    transfer from Android 12 on (where `allowBackup="false"` alone no longer does). The check printed the line
    and did not ask for it: a manifest merged over ours that dropped it went through."""
    assert RULES in MANIFEST
    done = the_check(tmp_path, MANIFEST.replace(RULES, ""))
    assert done.returncode != 0 and "::error::" in done.stdout and "leave" in done.stdout


ENDS = "        A: http://schemas.android.com/apk/res/android:stopWithTask(0x0101036a)=true\n"
ANOTHER = """\
      E: service (line=80)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="com.example.plugin.Upload"
        A: http://schemas.android.com/apk/res/android:stopWithTask(0x0101036a)=true
"""


def test_an_apk_whose_phone_service_outlives_the_app_fails(tmp_path):
    """The service shows "POS phone is on", and the phone is the app's own side, which ends with its screen
    (the audit of 2026-12-10, fourth pass). A manifest merged over ours that dropped `stopWithTask`, or said
    false, leaves the notification up after the app is swiped away. Another package's service says nothing
    of ours, whichever of the two the manifest names first."""
    assert ENDS in MANIFEST
    for lost in ("", ENDS.replace("=true", "=false"), ENDS.replace("=true", "=(type 0x12)0x0")):
        for manifest in (MANIFEST.replace(ENDS, lost), MANIFEST.replace(ENDS, lost) + ANOTHER):
            done = the_check(tmp_path, manifest)
            assert done.returncode != 0 and "::error::" in done.stdout and "stopWithTask" in done.stdout, lost
        first = MANIFEST.replace("      E: service (line=57)\n", ANOTHER + "      E: service (line=57)\n")
        assert ANOTHER in first and the_check(tmp_path, first.replace(ENDS, lost)).returncode != 0, lost
    for kept in (MANIFEST + ANOTHER, MANIFEST.replace(ENDS, ENDS.replace("=true", "=(type 0x12)0xffffffff"))):
        done = the_check(tmp_path, kept)
        assert done.returncode == 0, done.stdout + done.stderr


def test_what_the_check_asked_for_before_it_asks_for_still(tmp_path):
    backup = MANIFEST.replace("allowBackup(0x01010280)=false", "allowBackup(0x01010280)=true")
    assert the_check(tmp_path, backup).returncode != 0
    assert the_check(tmp_path, re.sub(r".*networkSecurityConfig.*\n", "", MANIFEST)).returncode != 0
    plain = MANIFEST + "      A: http://schemas.android.com/apk/res/android:usesCleartextTraffic(0x010104ec)=true\n"
    assert the_check(tmp_path, plain).returncode != 0


def test_a_debug_signature_on_a_build_that_was_handed_the_release_key_fails(tmp_path):
    debug = "C=US, O=Android, CN=Android Debug"
    assert the_check(tmp_path, MANIFEST, signer=debug).returncode == 0  # a pull request's, or no key at all
    assert CHECK["env"] == {"RELEASE_KEY": "${{ steps.key.outputs.keystore }}"}
    done = the_check(tmp_path, MANIFEST, signer=debug, RELEASE_KEY="/tmp/pos-release.jks")
    assert done.returncode != 0 and "debug key" in done.stdout
