#!/usr/bin/env bash
# Shows the cross-region stale-read window: the secondary keeps serving its cached copy
# of a flag after the primary changes it, until the Redis TTL (CACHE_TTL, 30 s) expires.
#   chaos/stale-cache-check.sh <primary-url> <secondary-url>
set -euo pipefail
P=$1; S=$2; KEY=stale-demo
post() { curl -s -o /dev/null -X POST "$P/flags/$KEY" -H 'Content-Type: application/json' \
         -H "Idempotency-Key: stale-$(date +%s%N)" -d "$1"; }
field() { grep -oE "\"$1\":(\"[A-Z_]+\"|[a-z0-9]+)" | cut -d: -f2 | tr -d '"'; }

post '{"enabled":false,"rolloutPercent":100}'
sleep 3   # let it replicate
curl -s -o /dev/null "$S/flags/$KEY/evaluate?user=bob"   # warm the secondary's cache
r=$(curl -s "$S/flags/$KEY/evaluate?user=bob")
echo "== Secondary cache warmed: value=$(echo "$r" | field value) version=$(echo "$r" | field version) source=$(echo "$r" | field source)"

post '{"enabled":true,"rolloutPercent":100}'
t0=$(date +%s%3N)
echo "== Flag turned ON in primary at t=0. Reading it in the secondary every second:"
while true; do
  r=$(curl -s "$S/flags/$KEY/evaluate?user=bob")
  t=$(( ($(date +%s%3N) - t0) / 1000 ))
  printf "t=%2ds  value=%-5s version=%s source=%s\n" "$t" "$(echo "$r" | field value)" "$(echo "$r" | field version)" "$(echo "$r" | field source)"
  [ "$(echo "$r" | field value)" = true ] && break
  [ $t -gt 90 ] && { echo "still stale after 90 s"; break; }
  sleep 1
done
echo "== Stale window: ~${t}s (bounded by the secondary's Redis TTL)"
