# The one backend image: the same image runs on every hub and in the cloud.
# Build from this directory:  docker build -t pos-backend .
#
# What it is built from is named by version and by checksum, so that the image a hub builds today is the one
# that was tested, and the one another hub builds next month: the images below by their digests, the Python
# packages by requirements.lock, the face models by their SHA-256. docs/hub-operations.md, "Moving the pins",
# says how each is moved to a newer one. (One thing is not: Debian's own packages, the ones the base image came
# with and the ones added below, are that Debian release's own on the day their layer is built, its security
# fixes among them. DEBIAN_NO_OLDER_THAN below says how old that layer may be.)

# Cloudflare's tunnel program, which a hub's `tunnel` service runs (pos/online/tunnel.py; docs/online-orders.md,
# "The way in"). Taken from Cloudflare's own image. Cloudflare keeps a version working for a year, so this pin
# is moved at least that often. POS_TUNNEL_IMAGE in /opt/pos/.env names another (a version to stay on, or a
# newer one before the pin here has moved), which `hubctl update` builds with.
ARG CLOUDFLARED_IMAGE=cloudflare/cloudflared:2026.12.2@sha256:1984c699f48667554b8249e4f4953bf3d217ec20a9f6974a3770fb79712087e4
FROM ${CLOUDFLARED_IMAGE} AS cloudflared

# The packages the backend runs on, each at the one version and with the checksums requirements.lock names
# (backend/lock.sh writes it): pip installs nothing it has to choose itself, refuses a file that does not match,
# and refuses to go on when a package needs one the file does not name.
FROM python:3.12.16-slim-trixie@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016 AS build
WORKDIR /src
COPY requirements.lock ./
RUN pip install --no-cache-dir --require-hashes --prefix=/install -r requirements.lock

# The face sign-in models (pos/identity/faces.py), from the InsightFace model zoo: the SCRFD-500MF detector out
# of buffalo_sc and the ArcFace ResNet-50 recognizer out of buffalo_l, pinned by checksum. Downloaded once per
# machine (the layer is cached) and baked into the image, so a hub needs no internet to sign staff in.
FROM python:3.12.16-slim-trixie@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016 AS models
RUN apt-get update && apt-get install -y --no-install-recommends curl unzip ca-certificates \
  && rm -rf /var/lib/apt/lists/*
WORKDIR /models
RUN curl -fsSL --retry 5 -o sc.zip https://github.com/deepinsight/insightface/releases/download/v0.7/buffalo_sc.zip \
  && echo "57d31b56b6ffa911c8a73cfc1707c73cab76efe7f13b675a05223bf42de47c72  sc.zip" | sha256sum -c - \
  && unzip -q sc.zip det_500m.onnx && rm sc.zip \
  && curl -fsSL --retry 5 -o l.zip https://github.com/deepinsight/insightface/releases/download/v0.7/buffalo_l.zip \
  && echo "80ffe37d8a5940d59a7384c201a2a38d4741f2f3c51eef46ebb28218a7b0ca2f  l.zip" | sha256sum -c - \
  && unzip -q l.zip w600k_r50.onnx && rm l.zip

FROM python:3.12.16-slim-trixie@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
# A font that covers Chinese, for kitchen tickets printed as images; zone data so TZ gives the restaurant's time;
# the ssh client for the hub's tunnel to the PBX (the `pbx` service in infra/hub/docker-compose.yml); the
# certificates Cloudflare's program knows Cloudflare by; ffmpeg and poppler's programs, which make what a
# customer texts into what a screen shows: a voice clip as an MP3, a video as an MP4, a PDF as its pages
# (pos/text_media.py; docs/text-inbox.md, "What a text can carry").
#
# Before them, Debian's own packages are brought up to what the release has today. The base image is one build
# of Debian, named by its digest, and Docker Hub makes a newer one only now and then: its OpenSSL and its C
# library stay as they were that day, whatever Debian has mended since. `upgrade` changes the version of a
# package that is there, and adds and removes none.
#
# A machine that has built this layer keeps it. The date is there to be moved: a later one makes every hub
# build the layer again at its next `hubctl update`, and take Debian's fixes of that day. The weekly scan of the
# image says when (docs/hub-operations.md, "Moving the pins").
ARG DEBIAN_NO_OLDER_THAN=2026-12-09
RUN export DEBIAN_FRONTEND=noninteractive \
  && echo "Debian's packages, no older than ${DEBIAN_NO_OLDER_THAN}" \
  && apt-get update && apt-get upgrade -y \
  && apt-get install -y --no-install-recommends fonts-wqy-zenhei tzdata openssh-client ca-certificates \
    ffmpeg poppler-utils \
  && rm -rf /var/lib/apt/lists/*
RUN useradd --system --uid 10001 --create-home --home-dir /app pos
# Where a hub keeps the secret that opens the keys a manager typed in the app (pos/keys.py; the `pos-keys`
# volume in infra/hub/docker-compose.yml). A new volume takes the folder as it is here: the API's own, and
# nobody else's. The note is there so that it is not an empty folder, which not every Docker copies.
RUN install -d -m 0700 -o pos -g pos /keys \
  && echo "The secret this hub seals its keys with is kept here (pos/keys.py). Not part of any backup." > /keys/README \
  && chown pos:pos /keys/README
# Where the API leaves the push door its word and the tunnel its token (pos/online/wayin.py; the `pos-door` and
# `pos-tunnel` volumes). New volumes take the folders as they are here: the hub's own user's, and nobody else's.
RUN install -d -m 0700 -o pos -g pos /door /tunnel \
  && echo "The API tells the push door here which key a push must carry (its SHA-256, not the key)." > /door/README \
  && echo "The API leaves the tunnel its token here, and the tunnel says how it stands. Not part of any backup." > /tunnel/README \
  && chown pos:pos /door/README /tunnel/README
# Where a hub keeps the call recordings somebody listened to (pos/phones/recordings.py; the `pos-recordings`
# volume). A new volume takes the folder as it is here: the hub's own user's, and nobody else's.
RUN install -d -m 0700 -o pos -g pos /recordings \
  && echo "Call recordings somebody listened to, kept a month. The PBX has them all. Not part of any backup." > /recordings/README \
  && chown pos:pos /recordings/README
# Where the cable from the old DOS POS's network keeps its mirror of the day's order file, and the API reads
# it (pos/oldpos; the `pos-oldpos` volume; docs/old-pos-orders.md). A new volume takes the folder as it is here.
RUN install -d -m 0700 -o pos -g pos /oldpos \
  && echo "The mirror of the old POS's order file, as the cable brings it. Not part of any backup: the old POS has it." > /oldpos/README \
  && chown pos:pos /oldpos/README
# From what changes least to what changes most, each a layer of its own: every layer after one that changed is made
# anew, and the version before keeps its own copy of it on the hub's disk. The face models are 170 MB and the
# packages hundreds more; the backend's own code, which every update brings, is a few. It is copied in
# as it is (pure Python, with its data files), so nothing is built here and no build tool is fetched.
COPY --from=cloudflared /usr/local/bin/cloudflared /usr/local/bin/cloudflared
COPY --from=models /models /app/models
COPY --from=build /install /usr/local
COPY src/pos /usr/local/lib/python3.12/site-packages/pos
ENV POS_FACE_MODELS=/app/models
WORKDIR /app
USER pos
EXPOSE 8000
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=2)"]
# One process, and no more: the orders are in PostgreSQL (DATABASE_URL), but the print jobs, the screens'
# change feed, the sign-in lockouts and the desk-phone watcher live in this one process, and a second worker
# would have its own of each. One is plenty for a hub. `pos.serve` builds the hub once (`create_app`), where it
# serves, and opens the database once: one pool of connections for all of it (pos.db, `POS_DB_POOL`), closed
# again as the hub stops. It serves that one hub twice: plain http on 8000, and https on 8443 with the hub's own
# certificate under the location's authority (pos.tls; docs/tls.md), where the hub has a secret to make it from.
# Asked to stop, the API ends the screens' streams itself (pos.api.feed); the three seconds are for whatever
# else is still held open then (a desk-phone watcher's long poll), so a restart never waits to be killed.
# After that the hub stops its own loops and the screens' feed (two seconds at the most, `lifespan` in
# pos.api.app), waits up to two more for a text that is on its way to Twilio, and lets go of the database:
# inside the ten seconds Docker gives a container to stop.
# No more than 800 callers are served at once on each port (docs/security.md, "How much the hub takes"): twenty
# screens hold a handful of connections each, the change feed alone takes 256 at the most (pos.api.feed), and
# one more than 800 is answered 503 at once and costs the hub nothing.
EXPOSE 8443
CMD ["python", "-m", "pos.serve", "--host", "0.0.0.0", "--port", "8000", "--tls-port", "8443"]
