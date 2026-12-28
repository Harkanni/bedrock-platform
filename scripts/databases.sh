#!/usr/bin/env bash
# Starts, pauses or waits for every project-bedrock-* RDS database.
# Pausing keeps the data, and stops the hourly charge but not storage costs.
#
# Usage: scripts/databases.sh start|stop|wait
set -euo pipefail

action="${1:-}"
case "$action" in
  start | stop | wait) ;;
  *) echo "Usage: $0 start|stop|wait" >&2; exit 2 ;;
esac

status() {
  aws rds describe-db-instances --db-instance-identifier "$1" \
    --query 'DBInstances[0].DBInstanceStatus' --output text
}

# Databases can only be started when "stopped" and paused when "available".
wait_for() {
  local db="$1" wanted="$2" now
  for _ in $(seq 1 "${MAX_CHECKS:-120}"); do
    now=$(status "$db")
    [ "$now" = "$wanted" ] && return 0
    echo "$db is $now, waiting for $wanted"
    sleep "${CHECK_SECONDS:-15}"
  done
  echo "::error::$db did not become $wanted in time" >&2
  return 1
}

databases=$(aws rds describe-db-instances --output text \
  --query "DBInstances[?starts_with(DBInstanceIdentifier, 'project-bedrock-')].DBInstanceIdentifier")

if [ -z "$databases" ]; then
  echo "No databases found"
  exit 0
fi

for db in $databases; do
  now=$(status "$db")
  case "$action:$now" in
    stop:stopped | stop:stopping | start:available | start:starting)
      echo "$db is already $now"
      ;;
    stop:*)
      wait_for "$db" available
      aws rds stop-db-instance --db-instance-identifier "$db" >/dev/null
      echo "Pausing $db"
      ;;
    start:stopped | start:stopping)
      wait_for "$db" stopped
      aws rds start-db-instance --db-instance-identifier "$db" >/dev/null
      echo "Starting $db"
      ;;
    start:*)
      echo "$db is $now, nothing to start"
      ;;
    wait:*)
      wait_for "$db" available
      echo "$db is available"
      ;;
  esac
done
