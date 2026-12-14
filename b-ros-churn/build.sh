#!/usr/bin/env bash
# Usage: ./build.sh stock|source-unpatched|patched
# Builds a colcon workspace into $WORK/<variant>/ws using the ros:lyrical based images.
set -euo pipefail
cd "$(dirname "$0")"; HERE=$PWD
exec 9>.build.lock; flock -n 9 || { echo "another build.sh is running"; exit 1; }
. ./env.sh
V=${1:?variant}
mkdir -p "$WORK/$V/ws/src"
export DOCKER_BUILDKIT=1

docker build --builder default -q --target base  -t zenoh-churn-base:lyrical  .
docker build --builder default -q --target stock -t zenoh-churn-stock:lyrical .

# colcon dirs are root-owned (container); clear them from inside one
CLEAN="/ws/build /ws/install /ws/log"; [ -n "${KEEP:-}" ] && CLEAN=
docker run --rm --label "$LABEL" -v "$WORK/$V/ws:/ws" zenoh-churn-base:lyrical rm -rf $CLEAN /ws/src/churn_repro
cp -r churn_pkg "$WORK/$V/ws/src/churn_repro"
IMG=zenoh-churn-stock:lyrical
PKGS="churn_repro"
MOUNTS=()
if [ "$V" != stock ]; then
  IMG=zenoh-churn-base:lyrical
  PKGS="rmw_zenoh_cpp churn_repro"
  # shallow fetches of the pinned SHAs; each dir is only reused when it holds the SHA
  fetch() { # dir url depth sha
    local d=$1
    [ -d "$d/.git" ] || { rm -rf "$d"; git init -q "$d"; git -C "$d" remote add origin "$2"; }
    git -C "$d" fetch -q --depth "$3" origin "$4"
  }
  if ! git -C "$WORK/rmw_zenoh" cat-file -e "$RMW_ZENOH_SHA^{commit}" 2>/dev/null; then
    fetch "$WORK/rmw_zenoh" https://github.com/ros2/rmw_zenoh 1 "$RMW_ZENOH_SHA"
  fi
  rm -rf "$WORK/$V/ws/src/rmw_zenoh"; mkdir -p "$WORK/$V/ws/src/rmw_zenoh"
  git -C "$WORK/rmw_zenoh" archive "$RMW_ZENOH_SHA" | tar -x -C "$WORK/$V/ws/src/rmw_zenoh"
  # zenoh at the commit zenoh-c pins; patched adds the PR commits
  if ! git -C "$WORK/zenoh" cat-file -e "$ZENOH_PR_SHA^{commit}" 2>/dev/null; then
    fetch "$WORK/zenoh" https://github.com/eclipse-zenoh/zenoh 1 "$ZENOH_SHA"
    fetch "$WORK/zenoh" https://github.com/eclipse-zenoh/zenoh 60 "$ZENOH_PR_SHA"
  fi
  rm -rf "$WORK/zenoh-$V"; mkdir "$WORK/zenoh-$V"; git -C "$WORK/zenoh-$V" init -q
  git -C "$WORK/zenoh-$V" fetch -q "$WORK/zenoh" "$ZENOH_SHA" "$ZENOH_PR_SHA"
  git -C "$WORK/zenoh-$V" checkout -q "$ZENOH_SHA"
  if [ "$V" = patched ]; then
    git -C "$WORK/zenoh-$V" -c user.name=x -c user.email=x@example.invalid cherry-pick $PR_COMMITS >/dev/null
  fi
  git -C "$WORK/zenoh-$V" branch -f main HEAD
  git -C "$WORK/zenoh-$V" rev-parse HEAD > "$WORK/$V/zenoh-head.txt"
  # cargo picks up .cargo/config.toml from any parent of the build dir (/ws/build/...)
  mkdir -p "$WORK/$V/ws/.cargo"
  {
    echo '[patch."https://github.com/eclipse-zenoh/zenoh.git"]'
    for c in zenoh zenoh-buffers zenoh-codec zenoh-collections zenoh-config zenoh-core zenoh-crypto zenoh-ext zenoh-keyexpr zenoh-link zenoh-link-commons zenoh-link-quic zenoh-link-quic_datagram zenoh-link-serial zenoh-link-tcp zenoh-link-tls zenoh-link-udp zenoh-link-unixpipe zenoh-link-unixsock_stream zenoh-link-vsock zenoh-link-ws zenoh-macros zenoh-plugin-trait zenoh-protocol zenoh-result zenoh-runtime zenoh-shm zenoh-stats zenoh-sync zenoh-task zenoh-transport zenoh-util; do
      d=$(cd "$WORK/zenoh-$V" && dirname "$(find . -name Cargo.toml -not -path './target/*' -exec grep -lx "name = \"$c\"" {} + | head -1)")
      echo "$c = { path = \"/zenoh/$d\" }"
    done
  } > "$WORK/$V/ws/.cargo/config.toml"
  MOUNTS=(-v "$WORK/zenoh-$V:/zenoh:ro")
  ./mk-mirror.sh
  [ -d "$WORK/mirror/zenoh-c" ] && MOUNTS+=(-v "$WORK/mirror:/mirror:ro")
fi

docker volume create --label "$LABEL" zenoh-churn-cargo >/dev/null
nice -n 10 ionice -c3 docker run --rm $CAPS -v zenoh-churn-cargo:/root/.cargo \
  -e MAKEFLAGS=-j8 -e CMAKE_BUILD_PARALLEL_LEVEL=8 -e CARGO_BUILD_JOBS=8 \
  -v "$WORK/$V/ws:/ws" "${MOUNTS[@]}" -w /ws "$IMG" bash -ec "
    apt-get update -qq
    rosdep update -q >/dev/null || true
    rosdep install --from-paths src -y --ignore-src -q >/dev/null
    if [ -d /mirror/zenoh-c ]; then
      git config --global --add safe.directory '*'
      git config --global protocol.file.allow always
      git config --global url.file:///mirror/zenoh-c.insteadOf https://github.com/eclipse-zenoh/zenoh-c.git
      git config --global url.file:///mirror/zenoh-pico.insteadOf https://github.com/eclipse-zenoh/zenoh-pico.git
    fi
    if [ -d /zenoh ]; then
      # zenoh-c runs a second cargo project with --offline; it needs zenoh in cargo's git cache.
      # Seed that cache from the local checkout (branch main) instead of cloning from the network.
      git config --global --add safe.directory '*'
      git config --global url./zenoh.insteadOf https://github.com/eclipse-zenoh/zenoh.git
      mkdir -p /tmp/seed/src && cd /tmp/seed && echo 'fn main(){}' > src/main.rs
      printf '[package]\nname=\"seed\"\nversion=\"0.0.0\"\nedition=\"2021\"\n[dependencies]\nzenoh={git=\"https://github.com/eclipse-zenoh/zenoh.git\",branch=\"main\",default-features=false}\n' > Cargo.toml
      CARGO_NET_GIT_FETCH_WITH_CLI=true cargo fetch
      git config --global --unset url./zenoh.insteadOf
      cd /ws
    fi
    source /opt/ros/lyrical/setup.bash
    colcon build --symlink-install --parallel-workers 4 --event-handlers console_direct+ \
      --cmake-args -DCMAKE_BUILD_TYPE=Release --packages-up-to $PKGS 2>&1 | tee /ws/build.log | tail -n 40
    source install/setup.bash
    { dpkg-query -W -f='\${Package} \${Version}\n' ros-lyrical-rmw-zenoh-cpp ros-lyrical-zenoh-cpp-vendor 2>/dev/null || true
      cargo --version || true; rustc --version || true; } > /ws/versions.txt
  "
echo "built $V"
