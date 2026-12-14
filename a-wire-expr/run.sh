#!/bin/bash
# SPDX-License-Identifier: EPL-2.0 OR Apache-2.0
# usage: ./run.sh [runs-per-cell, default 5]   token-lifetime matrix on main and the PR head,
#                                              writes results.md
#        ./run.sh live                         live-key cases on the PR head, appends to results.md
# Builds upstream zenoh in rust:1.97.1 containers at two pinned states and runs the repro.
# Optional environment:
#   DOCKER_ARGS   extra docker flags (e.g. resource limits)
#   ZENOH_REPO    path to a local zenoh clone that already has both pinned commits; used instead of
#                 cloning from GitHub (useful on slow links)
#   CARGO_VOL, TARGET_VOL_PREFIX   docker volume names for the cargo registry and the target dirs
#   HOLDS_US      token lifetimes in microseconds for the matrix (default "0 500 5000")
#   ITERS         loop iterations (default 3000)
#   LIVE_CASES    "<live tokens>:<runs>" list for `live` (default "65000:2 65533:3")
set -u
MODE=${1:-matrix}
RUNS=5
# a number as the first argument means: matrix mode with that many runs per cell
if [[ $MODE =~ ^[0-9]+$ ]]; then RUNS=$MODE; MODE=matrix; fi
HERE=$(cd "$(dirname "$0")" && pwd)
IMAGE=rust:1.97.1@sha256:b1b3c9c0d921d7fa0a6d1f9ec7e4eab87f8c8ec97644c3d791450f131dec813f
MAIN_SHA=ad7fd91dfb795b149d9a58c90f3be6a361c001e9
PR_HEAD_SHA=2f6f3425e6925ad59abbd01878b2e4c80f68ca6a
HOLDS_US=${HOLDS_US:-"0 500 5000"}
ITERS=${ITERS:-3000}
CARGO_VOL=${CARGO_VOL:-zenoh-repro-cargo}
TARGET_VOL_PREFIX=${TARGET_VOL_PREFIX:-zenoh-repro-target}
REPO_MOUNT=()
if [ -n "${ZENOH_REPO:-}" ]; then REPO_MOUNT=(-v "$(cd "$ZENOH_REPO" && pwd)":/zenoh-src:ro); fi
OUT=$HERE/results.md
if [ "$MODE" = live ]; then
  TREES=pr
  CASES=""
  LIVE_CASES=${LIVE_CASES:-65000:2 65533:3}
  for c in $LIVE_CASES; do CASES="$CASES 500:${c%%:*}:${c##*:}"; done
  if grep -q "^### Live-key" "$OUT" 2>/dev/null; then :; else {
    echo
    echo "### Live-key cases (PR head, hold 500 us, new key per iteration)"
    echo
    echo "| tree | live tokens | run | Unknown wire expr | Unknown token | samples expected/got | extra | missing | positional mismatches | first mismatch | duplicated samples |"
    echo "|---|---|---|---|---|---|---|---|---|---|---|"
  } >> "$OUT"; fi
else
  TREES="main pr"
  CASES=""
  for h in $HOLDS_US; do CASES="$CASES $h:0:$RUNS"; done
  {
    echo "| tree | hold_us | run | Unknown wire expr | Unknown token | samples expected/got | extra | missing | undeclared_key |"
    echo "|---|---|---|---|---|---|---|---|---|"
  } > "$OUT"
fi

for tree in $TREES; do
  docker run --rm ${DOCKER_ARGS:-} \
    -e CARGO_TARGET_DIR=/target -e TREE=$tree -e MODE=$MODE -e CASES="$CASES" -e ITERS=$ITERS \
    -e MAIN_SHA=$MAIN_SHA -e PR_HEAD_SHA=$PR_HEAD_SHA \
    -v $CARGO_VOL:/usr/local/cargo/registry -v $TARGET_VOL_PREFIX-$tree:/target "${REPO_MOUNT[@]}" \
    -v "$HERE":/repro:ro $IMAGE bash -c '
      set -e
      if [ -d /zenoh-src ]; then
        git config --global --add safe.directory "*"
        git clone -q /zenoh-src /ws && cd /ws
      else
        git clone -q https://github.com/eclipse-zenoh/zenoh /ws && cd /ws
      fi
      git checkout -q $MAIN_SHA
      if [ "$TREE" = pr ]; then
        if [ ! -d /zenoh-src ]; then git fetch -q origin $PR_HEAD_SHA; fi
        git cat-file -e $PR_HEAD_SHA
        git -c user.name=repro -c user.email=repro@example.invalid merge -q --no-edit $PR_HEAD_SHA >&2
      fi
      echo "tree=$TREE head=$(git rev-parse HEAD)" >&2
      cp /repro/wire_expr_repro.rs zenoh/src/tests/wire_expr_repro.rs
      echo "mod wire_expr_repro;" >> zenoh/src/tests/mod.rs
      CMD="cargo test --locked -p zenoh --lib --no-default-features --features unstable,transport_tcp,test wire_expr_repro -- --nocapture"
      cargo test --locked -p zenoh --lib --no-default-features --features unstable,transport_tcp,test --no-run >&2
      field() { echo "$2" | sed -n "s/.*[ ]$1=\([^ ]*\).*/\1/p"; }
      for case in $CASES; do
        IFS=: read hold live runs <<< "$case"
        for run in $(seq 1 $runs); do
          log=$(REPRO_HOLD_US=$hold REPRO_LIVE=$live REPRO_ITERS=$ITERS RUST_LOG=error $CMD 2>&1 || true)
          w=$(echo "$log" | grep -c "Unknown wire expr" || true)
          t=$(echo "$log" | grep -c "Unknown token" || true)
          r=$(echo "$log" | grep -a "^RESULT" | head -1)
          exp=$(field expected "$r"); got=$(field got "$r"); ex=$(field extra "$r"); mi=$(field missing "$r")
          if [ "$MODE" = live ]; then
            fm=$(echo "$log" | grep -a "^FIRST_MISMATCH" | head -1 | sed "s/^FIRST_MISMATCH //; s/|/\//g")
            du=$(echo "$log" | grep -a "^DUPLICATED" | head -1 | sed "s/^DUPLICATED //; s/|/\//g")
            echo "| $TREE | $live | $run | $w | $t | $exp/$got | $ex | $mi | $(field positional_mismatch "$r") | \`$fm\` | \`$du\` |"
          else
            echo "| $TREE | $hold | $run | $w | $t | $exp/$got | $ex | $mi | $(field undeclared_key "$r") |"
          fi
        done
      done' >> "$OUT" || echo "container for $tree failed" >&2
done
cat "$OUT"
