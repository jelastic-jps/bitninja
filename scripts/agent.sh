#!/bin/bash
#
#       agent.sh <command> [options]
#
#       Jelastic BitNinja agent control script
#
### BEGIN INFO
# Short-Description: Jelastic BitNinja agent control script.
# Description: Commands:
#   wait                       - wait until the agent and its modules are up
#   restart                    - restart the agent until its modules are up
#   renew --license-key=<key>  - wait for the agent started on boot, provision
#                                the license key and restart the agent.
#                                Restarting the agent while it is still spawning
#                                its modules after boot may leave them dead (JE-67543).
### END INFO

COMMAND="$1"; shift;
WAF3_DIR="/etc/bitninja/WAF3"
WAIT_TIMEOUT=300
WAIT_INTERVAL=10
RESTART_ATTEMPTS=2

for ARG in "$@"; do
  case $ARG in
    --license-key=*) LICENSE_KEY="${ARG#*=}" ;;
    *) echo "Unknown option: $ARG" >&2; exit 1 ;;
  esac
done

# Prints the modules that are expected but not running (empty when all are up).
function missingModules() {
  local status mods m missing="";
  status=$(timeout 60 bitninjacli --status-all 2>/dev/null | tr -d '\n');
  mods="IpFilter";
  [[ -e $WAF3_DIR ]] && mods="$mods WAF3";
  for m in $mods; do
    echo "$status" | grep -Eq "\"$m\"[[:space:]]*:[[:space:]]*[^n[:space:]]" || missing="$missing $m";
  done
  echo $missing;
}

# Waits up to WAIT_TIMEOUT seconds for the agent and its modules.
function waitForModules() {
  local deadline=$(( $(date +%s) + WAIT_TIMEOUT ));
  while :; do
    systemctl is-active --quiet bitninja && [[ -z $(missingModules) ]] && return 0;
    [[ $(date +%s) -ge $deadline ]] && return 1;
    sleep $WAIT_INTERVAL;
  done
}

function waitAgent() {
  waitForModules && return 0;
  echo "WARN: BitNinja agent is not fully up, missing: $(missingModules)";
  return 1;
}

# Restarts the agent up to RESTART_ATTEMPTS times until its modules are up.
function restartAgent() {
  local attempt;
  for (( attempt = 1; attempt <= RESTART_ATTEMPTS; attempt++ )); do
    systemctl restart bitninja;
    waitForModules && return 0;
    echo "WARN: BitNinja modules are missing after restart $attempt: $(missingModules)";
  done
  echo "BitNinja modules did not start after the agent restart: $(missingModules)" >&2;
  return 1;
}

function renewLicense() {
  [[ -z $LICENSE_KEY ]] && { echo "License key is not set" >&2; return 1; }
  waitAgent;
  bitninja-config --provision-key="$LICENSE_KEY" || return 1;
  restartAgent;
}

case $COMMAND in
  wait) waitAgent ;;
  restart) restartAgent ;;
  renew) renewLicense ;;
  *) echo "Usage: $0 {wait|restart|renew --license-key=<key>}" >&2; exit 1 ;;
esac
