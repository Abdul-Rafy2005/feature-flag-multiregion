#!/usr/bin/env bash
# Forced region failure:
#   1. write N flags to the primary (acknowledged writes)
#   2. stop every app task in the primary region (ECS desired count 0 + stop running tasks)
#   3. every second: ask Route 53's own name server where flags.<zone> points, call that
#      load balancer, and log the DNS answer, HTTP status and serving region
#   4. once the secondary answers, re-read all N flags there: any missing = lost write
#
#   chaos/failover-test.sh <fqdn> <route53-nameserver> <primary-cluster> <primary-region> [writes]
# Needs AWS CLI with profile $AWS_PROFILE (default: flags).
set -uo pipefail
FQDN=$1; NS=$2; CLUSTER=$3; REGION=$4; N=${5:-20}
AWS=${AWS_CLI:-aws}; PROFILE=${AWS_PROFILE:-flags}
now_ms() { date +%s%3N; }
since() { awk -v a="$1" -v b="$(now_ms)" 'BEGIN{printf "%5.1f", (b-a)/1000}'; }
dns_target() { nslookup -type=CNAME "$FQDN" "$NS" 2>/dev/null | tr -d '\r' | awk -F'= ' '/canonical name/{print $2}'; }
region_of() { echo "$1" | grep -oE 'us-(east|west)-[0-9]' || echo "none"; }

echo "# Forced failover of $REGION  ($(date -u '+%Y-%m-%d %H:%M:%S UTC'))"
target=$(dns_target)
echo "== Before: $FQDN -> $target"

echo "== Writing $N flags to the primary"
declare -A want
for i in $(seq 1 "$N"); do
  r=$(curl -s -X POST "http://$target/flags/fo-$i" -H 'Content-Type: application/json' \
      -H "Idempotency-Key: fo-$(date +%s%N)-$i" -d "{\"enabled\":true,\"rolloutPercent\":$i}")
  want[$i]=$(echo "$r" | grep -oE '"version":[0-9]+' | cut -d: -f2)
done
echo "   acknowledged: ${#want[@]} writes (last at $(date -u '+%H:%M:%S.%3N'))"

echo "== Killing $REGION: ECS service desired count 0, stopping running tasks"
t0=$(now_ms)
$AWS ecs update-service --cluster "$CLUSTER" --service "$CLUSTER" --desired-count 0 \
     --profile "$PROFILE" --region "$REGION" >/dev/null
for task in $($AWS ecs list-tasks --cluster "$CLUSTER" --profile "$PROFILE" --region "$REGION" \
              --query 'taskArns[]' --output text); do
  $AWS ecs stop-task --cluster "$CLUSTER" --task "$task" --reason chaos-test \
       --profile "$PROFILE" --region "$REGION" >/dev/null
done
echo "   t=$(since "$t0")s  kill commands returned (tasks now draining)"

first_err=""; dns_flip=""; first_ok=""; ok_streak=0; last=""
while true; do
  target=$(dns_target)
  rm -f /tmp/fo-body
  code=$(curl -s -o /tmp/fo-body -w '%{http_code}' --max-time 2 "http://$target/flags/fo-1/evaluate?user=bob")
  served=$(grep -oE '"region":"[a-z0-9-]+"' /tmp/fo-body 2>/dev/null | cut -d'"' -f4)
  t=$(since "$t0")
  line="dns=$(region_of "$target")  http=$code  served_by=${served:--}"
  [ "$line" != "$last" ] && echo "   t=${t}s  $line"
  last=$line
  [ "$code" != 200 ] && [ -z "$first_err" ] && first_err=$t
  [ "$(region_of "$target")" != "$REGION" ] && [ -z "$dns_flip" ] && dns_flip=$t
  if [ "$code" = 200 ] && [ "${served:-}" != "$REGION" ]; then
    [ -z "$first_ok" ] && first_ok=$t
    ok_streak=$((ok_streak+1)); [ $ok_streak -ge 5 ] && break
  else ok_streak=0; fi
  [ "${t%.*}" -gt 300 ] && { echo "   no failover after 300 s"; break; }
  sleep 1
done

echo "== Checking the $N acknowledged writes in the secondary"
lost=0
for i in $(seq 1 "$N"); do
  v=$(curl -s "http://$target/flags/fo-$i" | grep -oE '"version":[0-9]+' | cut -d: -f2)
  [ "$v" != "${want[$i]}" ] && { lost=$((lost+1)); echo "   fo-$i: wanted v${want[$i]}, got v${v:-none}"; }
done

echo "== A write during the outage goes to the secondary, which refuses it (not lost: rejected)"
curl -s -o /dev/null -w "   POST -> HTTP %{http_code}\n" -X POST "http://$target/flags/fo-1" \
     -H 'Content-Type: application/json' -H "Idempotency-Key: fo-outage-$(date +%s)" -d '{"enabled":false,"rolloutPercent":0}'

echo "== Result"
echo "   first failed request:          t=${first_err:-none}s"
echo "   DNS answer switched to backup: t=${dns_flip:-never}s"
echo "   first success from backup:     t=${first_ok:-never}s   <- RTO for reads"
echo "   lost acknowledged writes:      $lost of $N"
echo "   (clients that cached the old answer wait up to the record TTL longer)"
