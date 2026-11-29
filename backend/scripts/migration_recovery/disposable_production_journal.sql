-- #197: FIXTURE ONLY. Fake recorded historical state in disposable PostgreSQL.
-- This file is NOT a recommended journal reconciliation procedure.
CREATE SCHEMA drizzle;
CREATE TABLE drizzle.__drizzle_migrations (
    id serial PRIMARY KEY,
    hash text NOT NULL,
    created_at bigint
);
INSERT INTO drizzle.__drizzle_migrations (hash, created_at)
VALUES ('b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad', 1769645984749);
