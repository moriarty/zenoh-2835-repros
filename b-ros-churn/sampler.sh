#!/usr/bin/env bash
# Usage: sampler.sh <router-ctr> <churn-ctr> <listener-ctr> <total_s> <interval_s> <out.csv>
# Reads RssAnon and VmSwap from /proc/<host pid>/status of each container's main process.
set -u
R=$1; C=$2; L=$3; TOTAL=$4; IV=$5; OUT=$6
echo "t_s,proc,pid,rss_anon_kb,vm_swap_kb,total_kb" > "$OUT"
declare -A PID=([router]=$(docker inspect -f '{{.State.Pid}}' "$R") [churn]=$(docker inspect -f '{{.State.Pid}}' "$C") [listener]=$(docker inspect -f '{{.State.Pid}}' "$L"))
T0=$(date +%s)
while :; do
  t=$(( $(date +%s) - T0 ))
  for p in router churn listener; do
    pid=${PID[$p]}
    a=$(awk '/^RssAnon:/{print $2}' /proc/$pid/status 2>/dev/null); s=$(awk '/^VmSwap:/{print $2}' /proc/$pid/status 2>/dev/null)
    [ -n "$a" ] && echo "$t,$p,$pid,$a,${s:-0},$((a+${s:-0}))" >> "$OUT"
  done
  [ "$t" -ge "$TOTAL" ] && break
  sleep "$IV"
done
