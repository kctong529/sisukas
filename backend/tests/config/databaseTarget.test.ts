import { describe, expect, it } from 'vitest';
import { assertDatabaseTarget } from '../../src/config/databaseTarget';

const env = (extra: Record<string, string> = {}) => ({
  NODE_ENV: 'development',
  DB_HOST: '127.0.0.1',
  ...extra,
});

describe('development database target policy', () => {
  it('accepts a local Compose connection', () => {
    expect(() => assertDatabaseTarget(env({ DATABASE_URL: 'postgresql://u:p@127.0.0.1:55432/sisukas_local?sslmode=disable' }))).not.toThrow();
  });
  it('rejects stale remote DATABASE_URL despite local DB_HOST', () => {
    expect(() => assertDatabaseTarget(env({ DATABASE_URL: 'postgresql://u:p@aws-0-eu-west-1.pooler.supabase.com:5432/postgres?sslmode=require' }))).toThrow(/REFUSED/);
  });
  it('rejects remote DB_HOST without a URL', () => {
    expect(() => assertDatabaseTarget(env({ DB_HOST: 'db.example.com' }))).toThrow(/REFUSED/);
  });
  it('requires explicit opt-in for remote development', () => {
    expect(() => assertDatabaseTarget(env({ DATABASE_URL: 'postgresql://u:p@db.example.com/postgres?sslmode=require', SISUKAS_DB_TARGET: 'remote' }))).not.toThrow();
  });
  it('rejects SSL-disabled remote development', () => {
    expect(() => assertDatabaseTarget(env({ DATABASE_URL: 'postgresql://u:p@db.example.com/postgres?sslmode=disable', SISUKAS_DB_TARGET: 'remote' }))).toThrow(/TLS/);
  });
  it('does not alter deployment connections', () => {
    expect(() => assertDatabaseTarget(env({ ENVIRONMENT: 'production', DATABASE_URL: 'postgresql://u:p@db.example.com/postgres?sslmode=require' }))).not.toThrow();
  });
  it('rejects unknown development target', () => {
    expect(() => assertDatabaseTarget(env({ SISUKAS_DB_TARGET: 'anything' }))).toThrow(/Invalid/);
  });
});
