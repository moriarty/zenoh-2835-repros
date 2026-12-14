#!/usr/bin/env bash
# Usage: ./run.sh stock|source-unpatched|patched [warmup_s=180] [duration_s=1800] [period_s=2] [tag]
# Runs router + listener + churn in containers on a private network and samples
# RssAnon + VmSwap of the router, the churn process and the listener into results/<variant>[-tag].csv.
# duration_s is the sampled time after warm-up.
set -euo pipefail
cd "$(dirname "$0")"; HERE=$PWD
. ./env.sh
V=${1:?variant: stock|source-unpatched|patched}
WARM=${2:-180}; DUR=${3:-1800}; PERIOD=${4:-2}; TAG=${5:-}
NAME=$V${TAG:+-$TAG}
INTERVAL=${INTERVAL:-15}
[ -f "$WORK/$V/ws/install/setup.bash" ] || ./build.sh "$V"
IMG=zenoh-churn-base:lyrical; [ "$V" = stock ] && IMG=zenoh-churn-stock:lyrical
mkdir -p results
NET=zenoh-churn-net-$NAME; P=zenoh-churn-$NAME
cleanup() {
  docker rm -f "$P-router" "$P-listener" "$P-churn" >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT; cleanup
docker network create --label "$LABEL" "$NET" >/dev/null

COMMON=($CAPS -v "$WORK/$V/ws:/ws:ro"
  -e ROS_DOMAIN_ID=77 -e ROS_AUTOMATIC_DISCOVERY_RANGE=${DISCOVERY:-LOCALHOST}
  -e RMW_IMPLEMENTATION=rmw_zenoh_cpp -e CHURN_PERIOD_S="$PERIOD")
# Like a single host: the nodes share the router container's network namespace and use the
# stock rmw_zenoh configs (peers connect to the router on localhost:7447).
NODE_NET=(--network "container:$P-router")
PRE='source /opt/ros/lyrical/setup.bash; source /ws/install/setup.bash;'
docker run -d --name "$P-router" --network "$NET" "${COMMON[@]}" "$IMG" bash -c \
  "$PRE exec \$(ros2 pkg prefix rmw_zenoh_cpp)/lib/rmw_zenoh_cpp/rmw_zenohd" >/dev/null
sleep 5
# exec the binaries directly (not ros2 run) so the container PID is the process itself
docker run -d --name "$P-listener" "${COMMON[@]}" "${NODE_NET[@]}" "$IMG" bash -c \
  "$PRE exec \$(ros2 pkg prefix churn_repro)/lib/churn_repro/listener" >/dev/null
sleep 5
docker run -d --name "$P-churn" "${COMMON[@]}" "${NODE_NET[@]}" "$IMG" bash -c \
  "$PRE exec \$(ros2 pkg prefix churn_repro)/lib/churn_repro/churn" >/dev/null

./sampler.sh "$P-router" "$P-churn" "$P-listener" "$((WARM+DUR))" "$INTERVAL" "results/$NAME.csv"
docker logs "$P-churn" 2>&1 | tail -n 1 | tee "results/$NAME.cycles"
docker logs "$P-router" 2>&1 | tail -n 5 > "results/$NAME.router.log" || true
docker logs "$P-router" 2>&1 | grep -c 'ERROR' > "results/$NAME.router-error-count" || true
docker logs "$P-listener" 2>&1 | grep received | tail -n 1 > "results/$NAME.listener.log" || true
for c in router churn listener; do docker inspect -f '{{.State.Running}} exit={{.State.ExitCode}}' "$P-$c"; done
