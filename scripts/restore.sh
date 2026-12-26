#!/usr/bin/env bash
# Restores a backup's DATA into a database where the migrations have just been applied. Never run against production.
# Usage: TARGET_URL=postgres://… scripts/restore.sh file.dump
set -euo pipefail
: "${TARGET_URL:?TARGET_URL is required}"; F=${1:?dump file}
N=$(psql "$TARGET_URL" -Atc "select count(*) from public.orders"); [ "$N" = 0 ] || { echo "Target already contains $N orders. Refusing to overwrite."; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pg_restore --data-only --no-owner --schema=public --schema=app --file="$T/data.sql" "$F"
pg_restore --data-only --no-owner --schema=auth --table=users --table=identities --file="$T/auth.sql" "$F"
pg_restore --data-only --no-owner --schema=storage --table=objects --file="$T/storage.sql" "$F"
{ echo "set session_replication_role = replica;"; psql "$TARGET_URL" -Atc "select format('truncate %s cascade;', string_agg(format('%I.%I', schemaname, tablename), ',')) from pg_tables where schemaname in ('public','app')"; cat "$T/auth.sql" "$T/data.sql" "$T/storage.sql"; } > "$T/all.sql"
psql "$TARGET_URL" -v ON_ERROR_STOP=1 --single-transaction -q -f "$T/all.sql" >/dev/null
echo "Restored: $(psql "$TARGET_URL" -Atc "select count(*) || ' orders, ' || (select count(*) from public.invoices) || ' invoices, ' || (select count(*) from public.stock_movements) || ' stock movements' from public.orders")"
