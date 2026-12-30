#!/usr/bin/env bash
# Starts the lab after a reboot. Usage: scripts/start.sh n8n|tracecat|both
set -uo pipefail
MODE=${1:-n8n}
case $MODE in n8n|tracecat|both) ;; *) echo "Usage: $0 n8n|tracecat|both"; exit 2 ;; esac
cd "$(dirname "$0")/.."
IP=192.168.175.10
dc() { (cd "$1" && shift && docker compose "$@" 2>&1 | grep -iE 'error|failed'); true; }

until docker info >/dev/null 2>&1; do sleep 2; done
# n8n and Tracecat together are slow on 10 GB, so stop the one that was not chosen first
[ "$MODE" = n8n ] && dc vendor/tracecat stop
[ "$MODE" = tracecat ] && dc n8n stop
echo "Starting Wazuh, IRIS and the lab machines..."
dc vendor/wazuh-docker/single-node start
dc vendor/iris-web start
docker start victim attacker >/dev/null
[ "$MODE" != tracecat ] && { echo "Starting n8n..."; dc n8n start; }
[ "$MODE" != n8n ] && { echo "Starting Tracecat..."; dc vendor/tracecat start; }

FAIL=0
wait_url() { # name, URL: ready when it answers with a 2xx or 3xx code
  local end=$((SECONDS + 600)) code
  while [ $SECONDS -lt $end ]; do
    code=$(curl -sk -m 5 -o /dev/null -w '%{http_code}' "$2")
    case $code in 2*|3*) printf 'READY  %-10s %s\n' "$1" "${3:-$2}"; return ;; esac
    sleep 3
  done
  printf 'FAILED %-10s no answer after 10 minutes\n' "$1"; FAIL=1
}
wait_url Wazuh "https://$IP/app/login"  "https://$IP"
wait_url IRIS "https://$IP:8443/login" "https://$IP:8443"
[ "$MODE" != tracecat ] && wait_url n8n "http://$IP:5678/signin" "http://$IP:5678"
[ "$MODE" != n8n ] && { wait_url Tracecat "http://$IP:8080"; wait_url "TC API" "http://$IP:8080/api/health" "(Tracecat API)"; }

for _ in $(seq 60); do
  docker exec single-node-wazuh.manager-1 /var/ossec/bin/agent_control -l 2>/dev/null | grep -q 'victim.*Active' && AGENT=1 && break
  sleep 3
done
[ "${AGENT:-0}" = 1 ] && echo "READY  victim     Wazuh agent is active" || { echo "FAILED victim     Wazuh agent is not active"; FAIL=1; }
free -h | awk '/Mem/{print "Memory: " $3 " used, " $7 " available"}'
exit $FAIL
