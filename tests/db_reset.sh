#!/usr/bin/env bash
# Recrée une base locale vierge et applique toutes les migrations.
set -euo pipefail
cd "$(dirname "$0")/.."; DB=${1:-siouri_test}; export PGHOST=${PGHOST:-/tmp/pg} PGUSER=${PGUSER:-postgres}
psql -qd postgres -c "drop database if exists $DB with (force)" -c "create database $DB"
for f in tests/supabase_shim.sql supabase/migrations/*.sql; do psql -qd "$DB" -v ON_ERROR_STOP=1 --single-transaction -f "$f" >/dev/null; done
echo "Base $DB prête"
