#!/usr/bin/env bash
# Serve a folder of HTML prototypes on the home LAN so the owner can open them on a real phone
# and tablet (same Wi-Fi). Prints the URL to type; never commit the LAN IP anywhere.
#   usage: serve_lan.sh [dir=.] [port=8765]
# Stop with Ctrl-C (or kill the background job when the owner is done).
set -euo pipefail
DIR=${1:-.}
PORT=${2:-8765}
IP=""
if command -v ipconfig >/dev/null 2>&1; then           # macOS
  for ifc in en0 en1 en2; do IP=$(ipconfig getifaddr "$ifc" 2>/dev/null || true); [ -n "$IP" ] && break; done
fi
if [ -z "$IP" ] && command -v hostname >/dev/null 2>&1; then  # Linux
  IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
fi
echo "Serving $(cd "$DIR" && pwd)"
echo "  on this machine: http://localhost:$PORT/"
[ -n "$IP" ] && echo "  on phone/tablet: http://$IP:$PORT/   (same Wi-Fi; plain http => no deviceorientation on Android Chrome)"
exec python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$DIR"
