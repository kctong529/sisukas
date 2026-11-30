import { describe, expect, it } from 'vitest';
import { databasePoolConfig } from '../../src/config/databaseConnection';

const localUrl = 'postgresql://u:p@127.0.0.1:55432/sisukas_local?sslmode=disable';
const remoteUrl = 'postgresql://u:p@db.example.com:5432/postgres?sslmode=require';

describe('runtime PostgreSQL TLS configuration', () => {
  it('disables TLS only for explicit loopback connections', () => {
    const config = databasePoolConfig({ DATABASE_URL: localUrl });
    expect(config.ssl).toBe(false);
    expect(config.connectionString).not.toContain('sslmode=');
  });
  it('verifies remote certificates by default despite sslmode=require in URL', () => {
    const config = databasePoolConfig({ DATABASE_URL: remoteUrl });
    expect(config.ssl).toEqual({ rejectUnauthorized: true });
    expect(config.connectionString).not.toContain('sslmode=');
  });
  it('verifies remote connections without DATABASE_URL', () => {
    expect(databasePoolConfig({ DB_HOST: 'db.example.com' }).ssl).toEqual({ rejectUnauthorized: true });
  });
  it('rejects remote plaintext and unsupported SSL modes', () => {
    expect(() => databasePoolConfig({ DATABASE_URL: remoteUrl.replace('require', 'disable') })).toThrow(/TLS/);
    expect(() => databasePoolConfig({ DATABASE_URL: remoteUrl.replace('require', 'prefer') })).toThrow(/Unsupported/);
  });
  it('rejects TLS on local Compose to avoid hidden connection ambiguity', () => {
    expect(() => databasePoolConfig({ DATABASE_URL: localUrl.replace('disable', 'require') })).toThrow(/Loopback/);
  });
  it('rejects URL TLS options that could override the trusted TLS configuration', () => {
    expect(() => databasePoolConfig({ DATABASE_URL: `${remoteUrl}&sslrootcert=/tmp/ca.pem` })).toThrow(/SISUKAS_DB_TLS_CA_FILE/);
  });
  it('rejects malformed compatibility settings', () => {
    expect(() => databasePoolConfig({ DATABASE_URL: remoteUrl, SISUKAS_DB_TLS_INSECURE: 'yes' })).toThrow(/0 or 1/);
    expect(() => databasePoolConfig({ DATABASE_URL: localUrl, SISUKAS_DB_TLS_INSECURE: '1' })).toThrow(/loopback/);
  });
});
