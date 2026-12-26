#!/usr/bin/env bash
# Démarre l'application de test sur une base neuve.
cd "$(dirname "$0")/../.."; [ -f /tmp/h.pid ] && kill "$(cat /tmp/h.pid)" 2>/dev/null; tests/db_reset.sh siouri_app 2>/dev/null
TEST_DB=siouri_app SIOURI_TEST_MODE=1 nohup bun tests/harness/server.ts > /tmp/h.log 2>&1 & echo $! > /tmp/h.pid; sleep 4
