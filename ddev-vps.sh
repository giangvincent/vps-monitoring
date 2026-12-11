#!/usr/bin/env bash
# Shell into the DDEV test-VPS container (the one with systemd).
#   ./ddev-vps.sh          -> shell
#   ./ddev-vps.sh <cmd>    -> run a command inside it
set -e
TTY=""
[ -t 0 ] && TTY="-it"
[ $# -eq 0 ] && set -- bash
exec docker exec $TTY ddev-vps-setup-test-vps "$@"
