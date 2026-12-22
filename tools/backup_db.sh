#!/usr/bin/env bash
# Back up the company data and sign-in accounts of a Supabase project into ONE encrypted file.
# Used by .github/workflows/backup.yml every night; can also be run by hand.
#   SUPABASE_DB_URL     connection string (Project → Connect → Session pooler)   — keep private
#   BACKUP_PASSPHRASE   long password that encrypts the file                    — keep it safe: without it
#                                                                                 the backup cannot be opened
#   OUT_DIR             where to put the file (default: ./backups)
# Restore with tools/restore_db.sh into a project where backend/v2/01–05 SQL has been run.
set -euo pipefail
: "${SUPABASE_DB_URL:?set SUPABASE_DB_URL}"; : "${BACKUP_PASSPHRASE:?set BACKUP_PASSPHRASE}"
OUT_DIR="${OUT_DIR:-./backups}"; mkdir -p "$OUT_DIR"
STAMP=$(date -u +%Y%m%d-%H%M); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
D="$W/sk-backup-$STAMP"; mkdir -p "$D"
# 1. all company data (our two schemas), as plain SQL with COPY
pg_dump "$SUPABASE_DB_URL" --data-only --no-owner --no-privileges --schema=public --schema=private -f "$D/data_app.sql"
# 2. the sign-in accounts (so everyone keeps their password after a restore)
pg_dump "$SUPABASE_DB_URL" --data-only --no-owner --no-privileges --table=auth.users --table=auth.identities -f "$D/data_auth.sql"
# 3. counts, to check a restore against
psql "$SUPABASE_DB_URL" -At -v ON_ERROR_STOP=1 > "$D/counts.txt" <<'SQL'
select 'companies '||count(*) from public.companies union all select 'profiles '||count(*) from public.profiles
union all select 'loom_state '||count(*) from public.loom_state union all select 'wh_kv '||count(*) from public.wh_kv
union all select 'comsyn_records '||count(*) from public.comsyn_records union all select 'rolls '||count(*) from public.rolls
union all select 'orders '||count(*) from public.orders union all select 'audit_log '||count(*) from public.audit_log
union all select 'auth_users '||count(*) from auth.users;
SQL
grep -q "COPY public.companies" "$D/data_app.sql" || { echo "Backup looks empty — stopping"; exit 1; }
echo "taken $(date -u) from project $(echo "$SUPABASE_DB_URL" | sed -E 's#.*postgres\.([a-z0-9]+):.*#\1#;s#.*@db\.([a-z0-9]+)\.supabase.*#\1#')" > "$D/about.txt"
tar -C "$W" -czf "$W/b.tgz" "sk-backup-$STAMP"
gpg --batch --yes --pinentry-mode loopback --passphrase-fd 0 --symmetric --cipher-algo AES256 \
    -o "$OUT_DIR/sk-backup-$STAMP.tgz.gpg" "$W/b.tgz" <<<"$BACKUP_PASSPHRASE"
echo "Backup: $OUT_DIR/sk-backup-$STAMP.tgz.gpg ($(du -h "$OUT_DIR/sk-backup-$STAMP.tgz.gpg" | cut -f1))"; cat "$D/counts.txt"
