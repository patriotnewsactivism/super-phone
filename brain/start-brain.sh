#!/usr/bin/env bash
# Start the super-phone brain in the background on this box.
# Needs OPENROUTER_API_KEY in the environment.
cd "$(dirname "$0")"
H="${BRAIN_HOST:-100.93.58.31}"; P="${BRAIN_PORT:-7788}"
if curl -fsS -m 3 "http://$H:$P/health" >/dev/null 2>&1; then echo "brain already running"; exit 0; fi
if [ -z "${OPENROUTER_API_KEY:-}" ]; then echo "OPENROUTER_API_KEY is not set"; exit 1; fi
nohup setsid python3 brain.py >> brain.out 2>&1 < /dev/null &
sleep 1
curl -fsS -m 3 "http://$H:$P/health" && echo
