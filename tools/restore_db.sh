#!/usr/bin/env bash
# Put a backup made by tools/backup_db.sh into a Supabase project.
# The target must be a NEW project where backend/v2/01_core_auth.sql … 05_audit.sql have been run
# and nothing else has been added yet (no company, no users). It refuses otherwise.
#   bash tools/restore_db.sh sk-backup-YYYYMMDD-HHMM.tgz.gpg
#   with SUPABASE_DB_URL (the TARGET project) and BACKUP_PASSPHRASE set.
set -euo pipefail
F="${1:?give the backup file}"; : "${SUPABASE_DB_URL:?set SUPABASE_DB_URL to the TARGET project}"; : "${BACKUP_PASSPHRASE:?set BACKUP_PASSPHRASE}"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
gpg --batch --pinentry-mode loopback --passphrase-fd 0 -d -o "$W/b.tgz" "$F" <<<"$BACKUP_PASSPHRASE"
tar -C "$W" -xzf "$W/b.tgz"; D=$(ls -d "$W"/sk-backup-*); cat "$D/about.txt"
N=$(psql "$SUPABASE_DB_URL" -At -c "select (select count(*) from public.companies)+(select count(*) from auth.users)")
if [ "$N" != "0" ]; then echo "STOP: the target already has companies or users. Restore only into a fresh project."; exit 1; fi
# triggers stay off while loading (the backup already contains the filled tables and the activity log)
psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 --single-transaction -q \
     -c "SET session_replication_role = replica" -f "$D/data_auth.sql" -f "$D/data_app.sql"
echo "Restored. Counts in the backup:"; cat "$D/counts.txt"
echo "Counts now:"
psql "$SUPABASE_DB_URL" -At <<'SQL'
select 'companies '||count(*) from public.companies union all select 'profiles '||count(*) from public.profiles
union all select 'loom_state '||count(*) from public.loom_state union all select 'wh_kv '||count(*) from public.wh_kv
union all select 'comsyn_records '||count(*) from public.comsyn_records union all select 'rolls '||count(*) from public.rolls
union all select 'orders '||count(*) from public.orders union all select 'audit_log '||count(*) from public.audit_log
union all select 'auth_users '||count(*) from auth.users;
SQL
