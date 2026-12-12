#!/bin/sh
# Runs once, as the PostgreSQL bootstrap superuser, when the data volume is empty.
# Creates the schema owner (migrations) and the least-privilege runtime role (API).
set -eu
: "${SHELVES_MIGRATOR_USER:?}" "${SHELVES_MIGRATOR_PASSWORD:?}" "${SHELVES_RUNTIME_USER:?}" "${SHELVES_RUNTIME_PASSWORD:?}"
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v migrator="$SHELVES_MIGRATOR_USER" -v migrator_pw="$SHELVES_MIGRATOR_PASSWORD" \
  -v runtime="$SHELVES_RUNTIME_USER" -v runtime_pw="$SHELVES_RUNTIME_PASSWORD" -v db="$POSTGRES_DB" <<'SQL'
CREATE ROLE :"migrator" LOGIN PASSWORD :'migrator_pw' NOSUPERUSER NOCREATEDB NOCREATEROLE;
CREATE ROLE :"runtime" LOGIN PASSWORD :'runtime_pw' NOSUPERUSER NOCREATEDB NOCREATEROLE;
ALTER DATABASE :"db" OWNER TO :"migrator";
REVOKE ALL ON DATABASE :"db" FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE :"db" TO :"runtime";
ALTER SCHEMA public OWNER TO :"migrator";
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO :"runtime";
ALTER DEFAULT PRIVILEGES FOR ROLE :"migrator" IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO :"runtime";
ALTER DEFAULT PRIVILEGES FOR ROLE :"migrator" IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO :"runtime";
ALTER DEFAULT PRIVILEGES FOR ROLE :"migrator" IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO :"runtime";
SQL
