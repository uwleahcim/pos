"""The face models of the image, run for real on pictures made here (CI's hub job, infra/hub/ci/hub-check.sh).

That the API says "ready" only says the two files loaded. This runs them: the detector over a frame, and
the recognizer over a face cut from one, as a sign-in does. A model file that is cut short, a runtime that
does not go with the processor, or a library of another version shows here and not at the first sign-in."""

import sys

import numpy as np

from pos.identity.faces import ARCFACE_TEMPLATE, Face, FaceEngine

engine = FaceEngine.from_env()
if engine is None:
    sys.exit("the image has no face models")

rng = np.random.default_rng(7)
frame = rng.integers(0, 256, (480, 640, 3), dtype=np.uint8)
other_frame = rng.integers(0, 256, (480, 640, 3), dtype=np.uint8)

found = engine.faces(frame)  # the detector: whatever it makes of noise, it ran and answered in its own shape
assert isinstance(found, list), found
assert all(face.kps.shape == (5, 2) for face in found), found

# A face where the recognizer wants one: its five landmarks, moved into the middle of the frame.
face = Face(box=(264.0, 184.0, 376.0, 296.0), score=1.0, kps=(ARCFACE_TEMPLATE + (264.0, 184.0)).astype(np.float32))
first = engine.embed(frame, face)
again = engine.embed(frame, face)
other = engine.embed(other_frame, face)

assert first.shape == (512,), first.shape
assert np.isfinite(first).all()
assert abs(float(np.linalg.norm(first)) - 1.0) < 1e-3, float(np.linalg.norm(first))
assert np.allclose(first, again, atol=1e-5), "the same picture gave two templates"
assert float(first @ other) < 0.99, "two pictures gave one template"

print(f"face models ran: {engine.detector} found {len(found)} faces in noise, {engine.name} gave 512 floats of")
print("unit length, the same for the same picture and another for another")
