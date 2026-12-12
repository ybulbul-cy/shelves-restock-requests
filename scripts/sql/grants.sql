-- Run as a superuser inside a fresh SHELVES database.
-- :migrator owns the schema and runs Alembic; :runtime is the API account (DML only, no DDL).
ALTER SCHEMA public OWNER TO :migrator;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO :runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE :migrator IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO :runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE :migrator IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO :runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE :migrator IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO :runtime;
