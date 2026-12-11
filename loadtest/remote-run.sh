#!/usr/bin/env bash
# Ships k6.js + run-steps.sh to the load-generator instance over SSM and runs a step test.
#   loadtest/remote-run.sh <instance-id> <base-url> "<rates>" [duration]
# Needs AWS CLI (AWS_CLI, default aws) and profile AWS_PROFILE (default flags).
set -euo pipefail
ID=$1; BASE=$2; RATES=$3; DUR=${4:-60s}
AWS=${AWS_CLI:-aws}; P=(--profile "${AWS_PROFILE:-flags}" --region us-east-1)
DIR=$(cd "$(dirname "$0")" && pwd)
K6=$(base64 -w0 "$DIR/k6.js"); STEPS=$(base64 -w0 "$DIR/run-steps.sh")

cmds=(
  "mkdir -p /opt/lt"
  "echo $K6 | base64 -d > /opt/lt/k6.js"
  "echo $STEPS | base64 -d > /opt/lt/run-steps.sh && chmod +x /opt/lt/run-steps.sh"
  "for i in \$(seq 60); do [ -f /var/tmp/loadgen-ready ] && break; sleep 5; done"
  "ulimit -n 250000; export HOME=/root BASE_URL=$BASE RATES='$RATES' DURATION=$DUR WARMUP='${WARMUP:-}'; /opt/lt/run-steps.sh"
)
json=$(printf '"%s",' "${cmds[@]}"); json="{\"commands\":[${json%,}],\"executionTimeout\":[\"3600\"]}"

cid=$("$AWS" ssm send-command --instance-ids "$ID" --document-name AWS-RunShellScript \
      --parameters "$json" --timeout-seconds 3600 "${P[@]}" --query Command.CommandId --output text)
echo "# k6 step test from inside us-east-1 against $BASE  ($(date -u '+%Y-%m-%d %H:%M UTC'), $DUR per step)"
while :; do
  sleep 15
  st=$("$AWS" ssm get-command-invocation --command-id "$cid" --instance-id "$ID" "${P[@]}" --query Status --output text 2>/dev/null || echo Pending)
  case $st in Pending|InProgress|Delayed) continue;; esac
  "$AWS" ssm get-command-invocation --command-id "$cid" --instance-id "$ID" "${P[@]}" \
      --query StandardOutputContent --output text
  [ "$st" = Success ] || { echo "SSM status: $st"; "$AWS" ssm get-command-invocation --command-id "$cid" --instance-id "$ID" "${P[@]}" --query StandardErrorContent --output text; }
  break
done
