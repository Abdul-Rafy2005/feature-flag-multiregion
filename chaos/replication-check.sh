#!/usr/bin/env bash
# Writes to the primary, then polls the secondary (uncached GET) until the new version
# appears. Prints observed lag per write. This is an upper bound: it includes the
# poll interval and the internet round trip to the secondary.
#   chaos/replication-check.sh <primary-url> <secondary-url> [writes]
set -euo pipefail
P=$1; S=$2; N=${3:-10}
KEY=repl-check
now_ms() { date +%s%3N; }

echo "== Replication check: $N writes to $(echo $P | cut -d/ -f3 | cut -d. -f2), read back from $(echo $S | cut -d/ -f3 | cut -d. -f2)"
lags=()
for i in $(seq 1 "$N"); do
  body=$(curl -s -X POST "$P/flags/$KEY" -H 'Content-Type: application/json' \
         -H "Idempotency-Key: repl-$(date +%s%N)-$i" -d "{\"enabled\":true,\"rolloutPercent\":$((i % 100))}")
  t0=$(now_ms)
  v=$(echo "$body" | grep -oE '"version":[0-9]+' | cut -d: -f2)
  polls=0
  until curl -s --max-time 3 "$S/flags/$KEY" | grep -q "\"version\":$v[,}]"; do
    polls=$((polls+1)); [ $polls -gt 200 ] && { echo "write $i: version $v NOT SEEN after 200 polls"; break; }
  done
  lag=$(( $(now_ms) - t0 ))
  lags+=("$lag")
  printf "write %2d  version %3s  seen in secondary after %5d ms  (%d extra polls)\n" "$i" "$v" "$lag" "$polls"
done
sorted=$(printf '%s\n' "${lags[@]}" | sort -n)
echo "== observed lag: min $(echo "$sorted" | head -1) ms, median $(echo "$sorted" | sed -n "$(( (N+1)/2 ))p") ms, max $(echo "$sorted" | tail -1) ms"
