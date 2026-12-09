#!/usr/bin/env bash
set -euo pipefail

# 1. System packages needed by backend tests (Chinese ticket font, PBX recording tools,
#    the programs that read what a text carries) and hub script linting.
APT_PACKAGES=(fonts-wqy-zenhei sox lame ffmpeg poppler-utils shellcheck)
if command -v apt-get >/dev/null 2>&1; then
  missing=()
  for pkg in "${APT_PACKAGES[@]}"; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1; then
      missing+=("$pkg")
    fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    SUDO=""
    if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
      SUDO="sudo"
    fi
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
  fi
fi

# 2. Python backend virtualenv (Python 3.12), from the lock as CI installs it (.github/workflows/ci.yml): every
#    package at the version the hub's image is built from, by its hash, and then the backend itself.
(
  cd backend
  if command -v uv >/dev/null 2>&1; then
    uv venv --allow-existing --python 3.12 .venv
    uv pip install --python .venv/bin/python --require-hashes -r requirements-dev.lock
    uv pip install --python .venv/bin/python --no-deps --no-build-isolation -e .
  else
    [ -d .venv ] || python3 -m venv .venv
    .venv/bin/pip install -q --require-hashes -r requirements-dev.lock
    .venv/bin/pip install -q --no-deps --no-build-isolation -e .
  fi
)

# 3. Flutter on Linux x86_64: the same line (3.50) as .github/workflows/ci.yml and apple-build.yml install, and as
#    apps/pos_app/pubspec.yaml asks for (`flutter: ">=3.50.0"`). apps/pos_app/test/flutter_version_test.dart keeps
#    the three together: to move to another Flutter, change all three.
FLUTTER_VERSION="3.50.1"
if [ "$(uname -s)" = "Linux" ] && [ "$(uname -m)" = "x86_64" ]; then
  FLUTTER_DIR="$HOME/.local/flutter-${FLUTTER_VERSION}"
  if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
    mkdir -p "$HOME/.local"
    TMP_DIR="$(mktemp -d "$HOME/.local/flutter-tmp.XXXXXX")"
    trap 'rm -rf "$TMP_DIR"' EXIT
    curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
      | tar -xJ -C "$TMP_DIR"
    rm -rf "$FLUTTER_DIR"
    mv "$TMP_DIR/flutter" "$FLUTTER_DIR"
    rm -rf "$TMP_DIR"
    trap - EXIT
  fi

  # Strip non-interactive early-return guard from ~/.bashrc and prepend this Flutter to PATH. The line of an
  # earlier Flutter (a machine set up before the version moved) goes, so that only one is ever on the PATH.
  touch "$HOME/.bashrc"
  sed -i '/case \$- in/,/esac/d' "$HOME/.bashrc" 2>/dev/null || true
  # shellcheck disable=SC2016
  sed -i '\|^export PATH="\$HOME/\.local/flutter-[0-9.]*/bin:\$PATH"$|d' "$HOME/.bashrc" 2>/dev/null || true
  PATH_EXPORT="export PATH=\"\$HOME/.local/flutter-${FLUTTER_VERSION}/bin:\$PATH\""
  grep -qxF "$PATH_EXPORT" "$HOME/.bashrc" || echo "$PATH_EXPORT" >> "$HOME/.bashrc"
  export PATH="$FLUTTER_DIR/bin:$PATH"
fi

if command -v flutter >/dev/null 2>&1; then
  flutter config --no-analytics >/dev/null
  (
    cd apps/pos_app
    flutter pub get
  )
fi
