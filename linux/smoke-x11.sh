#!/usr/bin/env bash
set -euo pipefail
export LIBGL_ALWAYS_SOFTWARE=1 XDG_SESSION_TYPE=x11
echo "Testing $1 under XDG_SESSION_TYPE=$XDG_SESSION_TYPE"
xvfb-run -a -s '-screen 0 1440x900x24' dbus-run-session -- bash -ec '
  openbox &
  "$1" > /tmp/player.log 2>&1 &
  pid=$!
  sleep 15
  cat /tmp/player.log
  kill -0 "$pid"
  xdotool search --onlyvisible --pid "$pid" getwindowname
  import -window root "$2"
  kill "$pid"
' smoke "$@"
