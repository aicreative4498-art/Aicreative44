#!/usr/bin/env bash
# Full copy of the database (schemas app, public, auth, storage metadata), independent from Supabase.
# Usage: DATABASE_URL=postgres://… scripts/backup.sh /secure/folder
set -euo pipefail
: "${DATABASE_URL:?DATABASE_URL is required}"; DIR=${1:-./backups}; mkdir -p "$DIR"; F="$DIR/siouri-$(date -u +%Y%m%dT%H%M%SZ).dump"
pg_dump "$DATABASE_URL" --format=custom --no-owner --schema=public --schema=app --schema=auth --schema=storage --file="$F"
pg_restore --list "$F" > /dev/null && sha256sum "$F" | tee "$F.sha256"
