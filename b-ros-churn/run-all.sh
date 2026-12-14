#!/usr/bin/env bash
# Runs the three variants one after another (about 33 min each).
cd "$(dirname "$0")"
mkdir -p logs
for v in source-unpatched patched stock; do ./run.sh $v 180 1800 2 > logs/run-$v.log 2>&1; done
