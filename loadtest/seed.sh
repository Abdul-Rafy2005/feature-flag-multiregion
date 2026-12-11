#!/usr/bin/env bash
# Creates the 50 flags the load test reads: varied rollouts, a few disabled, small allow lists.
#   loadtest/seed.sh http://<primary-alb>
set -eu
for i in $(seq 0 49); do
  enabled=$([ $((i % 10)) -eq 9 ] && echo false || echo true)
  curl -s -o /dev/null -w "%{http_code} " -X POST "$1/flags/lt-$i" -H 'Content-Type: application/json' \
    -H "Idempotency-Key: seed-lt-$i-$(date +%s)" \
    -d "{\"enabled\":$enabled,\"rolloutPercent\":$(( (i * 7) % 101 )),\"allowList\":[\"user-$i\",\"user-$((i+1))\"]}"
done; echo
