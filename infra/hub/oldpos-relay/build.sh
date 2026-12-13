#!/usr/bin/env bash
# Builds RELAY.EXE for DOS with Open Watcom 2 (https://github.com/open-watcom/open-watcom-v2).
# WATCOM names where it is unpacked; the Linux tools are in $WATCOM/binl64.
set -euo pipefail
: "${WATCOM:?set WATCOM to where Open Watcom is unpacked}"
export WATCOM INCLUDE="$WATCOM/h" PATH="$WATCOM/binl64:$PATH"
cd "$(dirname "$0")"
out="${1:-.}"
# 8086 code (-0), small model, so that it runs on any PC that runs DOS 5.
wcl -bt=dos -ms -0 -os -zq -wx -fe="$out/RELAY.EXE" -fo="$out/relay.obj" relay.c
rm -f "$out/relay.obj"
ls -l "$out/RELAY.EXE"
