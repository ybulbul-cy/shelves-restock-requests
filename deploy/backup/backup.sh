#!/usr/bin/env bash
# Encrypted logical backup of the SHELVES database (NFR-14).
#
# Required environment:
#   PGHOST PGPORT PGDATABASE PGUSER   connection (use the migrator role or a dedicated backup role)
#   PGPASSFILE                        libpq password file (mode 0600); never put the password in argv
#   BACKUP_DIR                        target directory, created with mode 0700
#   AGE_RECIPIENTS_FILE               age public key(s); the private key stays OFF this host
# Optional:
#   RETENTION_DAYS (default 14)       older encrypted dumps are deleted after a successful run
#   PG_BIN                            directory holding pg_dump (default: from PATH)
#
# Output: shelves-<db>-<UTC timestamp>.dump.age plus a .sha256 of the encrypted file.
set -Eeuo pipefail
umask 077

: "${PGDATABASE:?}" "${BACKUP_DIR:?}" "${AGE_RECIPIENTS_FILE:?}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
PG_DUMP="${PG_BIN:+$PG_BIN/}pg_dump"
command -v age >/dev/null || { echo "age is not installed" >&2; exit 2; }
[[ -r "$AGE_RECIPIENTS_FILE" ]] || { echo "recipients file missing" >&2; exit 2; }

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
final="$BACKUP_DIR/shelves-${PGDATABASE}-${stamp}.dump.age"
tmp="$(mktemp "$BACKUP_DIR/.partial.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

# Custom format (-Fc) is compressed and lets pg_restore work table by table.
"$PG_DUMP" --format=custom --compress=6 --no-owner --no-privileges --serializable-deferrable \
  | age --encrypt --recipients-file "$AGE_RECIPIENTS_FILE" --output "$tmp"

mv "$tmp" "$final"
trap - EXIT
(cd "$BACKUP_DIR" && sha256sum "$(basename "$final")" > "$(basename "$final").sha256")

find "$BACKUP_DIR" -maxdepth 1 -type f \( -name 'shelves-*.dump.age' -o -name 'shelves-*.dump.age.sha256' \) \
  -mtime +"$RETENTION_DAYS" -delete

echo "$final"
