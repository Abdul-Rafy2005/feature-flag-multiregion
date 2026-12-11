#!/usr/bin/env bash
# Restores the primary (ECS desired count 1) and logs, every second, where Route 53 points
# and who answers, until the primary serves 5 requests in a row.
#   chaos/failback-test.sh <fqdn> <route53-nameserver> <primary-cluster> <primary-region>
set -uo pipefail
FQDN=$1; NS=$2; CLUSTER=$3; REGION=$4
AWS=${AWS_CLI:-aws}; PROFILE=${AWS_PROFILE:-flags}
now_ms() { date +%s%3N; }
since() { awk -v a="$1" -v b="$(now_ms)" 'BEGIN{printf "%5.1f", (b-a)/1000}'; }
dns_target() { nslookup -type=CNAME "$FQDN" "$NS" 2>/dev/null | tr -d '\r' | awk -F'= ' '/canonical name/{print $2}'; }
region_of() { echo "$1" | grep -oE 'us-(east|west)-[0-9]' || echo "none"; }

echo "# Failback to $REGION  ($(date -u '+%Y-%m-%d %H:%M:%S UTC'))"
echo "== Before: $FQDN -> $(dns_target)"
t0=$(now_ms)
$AWS ecs update-service --cluster "$CLUSTER" --service "$CLUSTER" --desired-count 1 \
     --profile "$PROFILE" --region "$REGION" >/dev/null
echo "   t=$(since "$t0")s  primary desired count set to 1"
last=""; streak=0; first_back=""; errors=0
while true; do
  target=$(dns_target)
  rm -f /tmp/fb-body
  code=$(curl -s -o /tmp/fb-body -w '%{http_code}' --max-time 2 "http://$target/flags/fo-1/evaluate?user=bob")
  served=$(grep -oE '"region":"[a-z0-9-]+"' /tmp/fb-body 2>/dev/null | cut -d'"' -f4)
  t=$(since "$t0")
  line="dns=$(region_of "$target")  http=$code  served_by=${served:--}"
  [ "$line" != "$last" ] && echo "   t=${t}s  $line"; last=$line
  [ "$code" != 200 ] && errors=$((errors+1))
  if [ "${served:-}" = "$REGION" ]; then
    [ -z "$first_back" ] && first_back=$t; streak=$((streak+1)); [ $streak -ge 5 ] && break
  else streak=0; fi
  [ "${t%.*}" -gt 400 ] && { echo "   primary not back after 400 s"; break; }
  sleep 1
done
echo "== Result"
echo "   primary serving again via DNS: t=${first_back:-never}s after restart"
echo "   failed requests during failback: $errors (secondary kept serving meanwhile)"
