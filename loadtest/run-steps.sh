#!/usr/bin/env bash
# Runs k6 at increasing constant rates and prints one line per step. Stops early once
# the service is clearly saturated (>5% errors or p95 > 1 s).
# WARMUP="<rate> <duration>" runs a first step that is reported but never stops the test:
# fresh JVMs (JIT) and lazily opened Redis connections are slow for the first seconds.
#   BASE_URL=http://<alb> WARMUP="300 30s" RATES="1000 2000" DURATION=60s ./run-steps.sh
set -u
DIR=$(cd "$(dirname "$0")" && pwd)

step() {  # step <label> <rate> <duration>; prints one line, returns 1 if saturated
  local f=/tmp/k6-summary-$1.json; rm -f "$f"
  k6 run -q --no-color -e BASE_URL="$BASE_URL" -e RATE="$2" -e DURATION="$3" \
     -e SUMMARY_FILE="$f" "$DIR/k6.js" >/dev/null 2>&1
  [ -s "$f" ] || { echo "$1: k6 produced no summary"; return 0; }
  jq -r --arg r "$1" '.metrics as $m |
    [ $r,
      ($m.http_reqs.values.rate | floor | tostring),
      ($m.http_req_duration.values["p(50)"] | .*10|round/10 | tostring),
      ($m.http_req_duration.values["p(95)"] | .*10|round/10 | tostring),
      ($m.http_req_duration.values["p(99)"] | .*10|round/10 | tostring),
      (($m.http_req_failed.values.rate * 100) | .*100|round/100 | tostring) + "%",
      (($m.dropped_iterations.values.count // 0) | tostring)
    ] | @tsv' "$f" | awk -F'\t' '{printf "%-12s %-10s %-9s %-9s %-9s %-8s %s\n",$1,$2,$3,$4,$5,$6,$7}'
  [ "$(jq -r '.metrics as $m | (($m.http_req_failed.values.rate > 0.05) or ($m.http_req_duration.values["p(95)"] > 1000))' "$f")" != true ]
}

printf "%-12s %-10s %-9s %-9s %-9s %-8s %s\n" target achieved p50_ms p95_ms p99_ms errors dropped
if [ -n "${WARMUP:-}" ]; then
  set -- $WARMUP; step "warmup:$1" "$1" "$2" || true; sleep 5
fi
for r in $RATES; do
  step "$r" "$r" "${DURATION:-60s}" || { echo "saturated at target $r/s, stopping"; break; }
  sleep 10
done
