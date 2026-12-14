#!/usr/bin/env bash
# Depth-1 bare mirrors of the pinned zenoh-c / zenoh-pico commits that zenoh_cpp_vendor
# fetches (as a vcs repo and as zenoh-cpp submodules). Avoids full GitHub clones.
set -euo pipefail
cd "$(dirname "$0")"; . ./env.sh
M=$WORK/mirror; mkdir -p "$M"
mk() { # name sha...
  local n=$1; shift
  [ -d "$M/$n" ] && return 0
  git init -q --bare "$M/$n"; git -C "$M/$n" remote add origin "https://github.com/eclipse-zenoh/$n"
  for s in "$@"; do git -C "$M/$n" fetch -q --depth 1 origin "$s"; git -C "$M/$n" update-ref "refs/heads/pin-${s:0:8}" "$s"; done
  git -C "$M/$n" config uploadpack.allowAnySHA1InWant true
}
# zenoh-c: ZENOH_C_SHA (vendor pin) and the gitlink recorded by the pinned zenoh-cpp commit
mk zenoh-c "$ZENOH_C_SHA" 599e92f66b7b331b3c193445cdb83c72b4d0894c
mk zenoh-pico a73b56fb67547e3fe61fb5e3d2a3ce352982cfe7
