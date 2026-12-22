#!/usr/bin/env bash
# Builds a fresh test database (Supabase stand-in + backend/v2/01–05) and runs the SQL test files.
#   bash tools/tests/run_sql_tests_local.sh                     # all tests
#   bash tools/tests/run_sql_tests_local.sh backend/v2/tests/t03_tables.sql
# Uses PGHOST / PGPORT / PGUSER / PGPASSWORD (default: local socket /tmp, port 5433, user postgres).
# Exit code 1 if any check fails.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$ROOT/backend/v2"
export PGHOST="${PGHOST:-/tmp}" PGPORT="${PGPORT:-5433}" PGUSER="${PGUSER:-postgres}"
P="psql -v ON_ERROR_STOP=1 -q"
$P -d postgres -c "drop database if exists skt" -c "create database skt" >/dev/null
for f in tests/00_supabase_standin.sql 01_core_auth.sql 02_apps.sql 03_tables.sql 04_move_old_data.sql 05_audit.sql 06_platform.sql; do
  $P -d skt -f "$f" >/dev/null || { echo "FAILED loading $f"; exit 1; }
done
if [ $# -eq 0 ]; then set -- tests/t01_core.sql tests/t02_apps.sql tests/t03_tables.sql tests/t04_audit.sql tests/t05_platform.sql; fi
fail=0
for t in "$@"; do
  t="${t#backend/v2/}"
  out=$($P -d skt -f "$t" 2>&1 | grep -E '^(PASS|FAIL)|checks,' || true)
  echo "== $t"; echo "$out" | grep -E '^FAIL|checks,' || true
  echo "$out" | grep -q ' 0 failed' || fail=1
  $P -d postgres -c "drop database if exists skt" -c "create database skt" >/dev/null
  for f in tests/00_supabase_standin.sql 01_core_auth.sql 02_apps.sql 03_tables.sql 04_move_old_data.sql 05_audit.sql 06_platform.sql; do $P -d skt -f "$f" >/dev/null; done
done
exit $fail
