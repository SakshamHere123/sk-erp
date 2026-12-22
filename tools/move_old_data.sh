#!/usr/bin/env bash
# Copy the OLD project's data into the NEW project's "legacy" schema (Part C move).
# Only READS from the old project. Needs psql (PostgreSQL client).
#
#   export OLD_DB="postgresql://postgres.<old-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres"
#   export NEW_DB="postgresql://postgres.<new-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres"
#   bash tools/move_old_data.sh
#
# Then in the NEW project's SQL editor:  select private.sk_move_old_data('skent');
# The connection strings are in each project: Connect → Session pooler. Keep them private; never put them in the website.
set -euo pipefail
: "${OLD_DB:?set OLD_DB to the old project's connection string}"
: "${NEW_DB:?set NEW_DB to the new project's connection string}"
if [ "$OLD_DB" = "$NEW_DB" ]; then echo "OLD_DB and NEW_DB are the same — stop."; exit 1; fi
DIR=$(mktemp -d); trap 'rm -rf "$DIR"' EXIT
copy () {   # $1 = old select, $2 = legacy table and columns
  echo "  $2"
  psql "$OLD_DB" -v ON_ERROR_STOP=1 -q -c "\\copy ($1) to '$DIR/t.csv' csv"
  psql "$NEW_DB" -v ON_ERROR_STOP=1 -q -c "\\copy $2 from '$DIR/t.csv' csv"
}
echo "Clearing legacy tables in the NEW project…"
psql "$NEW_DB" -v ON_ERROR_STOP=1 -q -c "truncate legacy.loom_state, legacy.wh_kv, legacy.comsyn_state, legacy.comsyn_records, legacy.comsyn_audit, legacy.sk_fy, legacy.sk_users, legacy.loom_conn"
echo "Copying…"
copy "select k, v, ver, updated_at from public.loom_state"                  "legacy.loom_state (k, v, ver, updated_at)"
copy "select k, v, ver, deleted, updated_at from public.wh_kv"              "legacy.wh_kv (k, v, ver, deleted, updated_at)"
copy "select k, v, updated_at from public.comsyn_state"                     "legacy.comsyn_state (k, v, updated_at)"
copy "select id, data, deleted, updated_at from public.comsyn_records"      "legacy.comsyn_records (id, data, deleted, updated_at)"
copy "select id, at, username, action, panel, ref, detail from public.comsyn_audit" "legacy.comsyn_audit (id, at, username, action, panel, ref, detail)"
copy "select s, e from public.sk_fy"                                        "legacy.sk_fy (s, e)"
copy "select id, name, role, mods, coalesce(blocked,false), created_at from public.sk_users" "legacy.sk_users (id, name, role, mods, blocked, created_at)"
copy "select k, payload, updated_at from public.loom_conn"                  "legacy.loom_conn (k, payload, updated_at)"
echo "Counts in the NEW project's legacy schema:"
psql "$NEW_DB" -q -c "select 'loom_state' t, count(*) from legacy.loom_state union all select 'wh_kv', count(*) from legacy.wh_kv union all select 'comsyn_state', count(*) from legacy.comsyn_state union all select 'comsyn_records', count(*) from legacy.comsyn_records union all select 'comsyn_audit', count(*) from legacy.comsyn_audit union all select 'sk_fy', count(*) from legacy.sk_fy union all select 'sk_users', count(*) from legacy.sk_users"
echo "Done. Now run in the NEW project's SQL editor:  select private.sk_move_old_data('skent');"
