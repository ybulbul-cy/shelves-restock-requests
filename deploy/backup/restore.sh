#!/usr/bin/env bash
# Restore an encrypted SHELVES backup into an EMPTY database (never over the live one).
#
#   restore.sh <file.dump.age>
# Required environment:
#   PGHOST PGPORT PGUSER PGPASSFILE   role that owns the target database (the migrator role)
#   TARGET_DB                         empty database created beforehand with the same owner/grants
#   AGE_IDENTITY_FILE                 age private key, brought in only for the restore
#   RUNTIME_ROLE                      API role to receive DML grants after the restore
set -Eeuo pipefail
umask 077
file="${1:?usage: restore.sh <file.dump.age>}"
: "${TARGET_DB:?}" "${AGE_IDENTITY_FILE:?}" "${RUNTIME_ROLE:?}"
PG_RESTORE="${PG_BIN:+$PG_BIN/}pg_restore"
PSQL="${PG_BIN:+$PG_BIN/}psql"

if [[ -f "$file.sha256" ]]; then
  (cd "$(dirname "$file")" && sha256sum --check --quiet "$(basename "$file").sha256")
fi

tables="$("$PSQL" -d "$TARGET_DB" -Atc "SELECT count(*) FROM pg_tables WHERE schemaname='public'")"
[[ "$tables" == "0" ]] || { echo "target database is not empty; refusing to restore" >&2; exit 3; }

age --decrypt --identity "$AGE_IDENTITY_FILE" "$file" \
  | "$PG_RESTORE" --dbname="$TARGET_DB" --no-owner --no-privileges --exit-on-error --single-transaction

[[ "$RUNTIME_ROLE" =~ ^[a-z_][a-z0-9_]{0,62}$ ]] || { echo "bad role name" >&2; exit 2; }
"$PSQL" -d "$TARGET_DB" -v ON_ERROR_STOP=1 -q <<SQL
GRANT USAGE ON SCHEMA public TO $RUNTIME_ROLE;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO $RUNTIME_ROLE;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO $RUNTIME_ROLE;
ANALYZE;
SQL
echo "restored into $TARGET_DB"
