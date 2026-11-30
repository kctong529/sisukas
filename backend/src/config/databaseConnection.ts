import { readFileSync } from 'node:fs';
import type { PoolConfig } from 'pg';

/** Construct the runtime pool configuration without opening a connection. */
export function databasePoolConfig(env: NodeJS.ProcessEnv = process.env): PoolConfig {
  const url = env.DATABASE_URL;
  const parsed = url ? new URL(url) : null;
  const hostname = parsed
    ? parsed.hostname.replace(/^\[|\]$/g, '')
    : (env.DB_HOST || 'localhost');
  const local = ['127.0.0.1', 'localhost', '::1'].includes(hostname);
  const sslmode = parsed?.searchParams.get('sslmode')?.toLowerCase();

  if (sslmode && !['disable', 'require', 'verify-ca', 'verify-full'].includes(sslmode)) {
    throw new Error(`Unsupported DATABASE_URL sslmode: ${sslmode}`);
  }
  if (parsed && ['sslcert', 'sslkey', 'sslrootcert'].some((key) => parsed.searchParams.has(key))) {
    throw new Error('Use SISUKAS_DB_TLS_CA_FILE for database CA configuration, not SSL file options in DATABASE_URL');
  }
  if (!local && sslmode === 'disable') {
    throw new Error('Remote PostgreSQL connections must use TLS');
  }
  if (local && sslmode && sslmode !== 'disable') {
    throw new Error('Loopback PostgreSQL requires sslmode=disable or no sslmode');
  }

  // pg-connection-string can override PoolConfig.ssl when sslmode appears in
  // connectionString. Remove only that option and enforce the TLS policy here.
  const safeUrl = parsed ? new URL(parsed.toString()) : null;
  safeUrl?.searchParams.delete('sslmode');

  const insecure = env.SISUKAS_DB_TLS_INSECURE === '1';
  if (env.SISUKAS_DB_TLS_INSECURE && !['0', '1'].includes(env.SISUKAS_DB_TLS_INSECURE)) {
    throw new Error('SISUKAS_DB_TLS_INSECURE must be 0 or 1');
  }
  if (insecure && local) {
    throw new Error('SISUKAS_DB_TLS_INSECURE is not supported for loopback PostgreSQL');
  }
  const caFile = env.SISUKAS_DB_TLS_CA_FILE;
  if (caFile && local) {
    throw new Error('SISUKAS_DB_TLS_CA_FILE is only for remote PostgreSQL');
  }
  if (caFile && insecure) {
    throw new Error('Choose a trusted CA file OR the explicit insecure compatibility override');
  }
  if (insecure) {
    // Temporary, explicit compatibility switch only: never enable by default.
    process.emitWarning('PostgreSQL certificate verification is DISABLED (SISUKAS_DB_TLS_INSECURE=1)');
  }

  const ssl = local ? false : {
    rejectUnauthorized: !insecure,
    ...(caFile ? { ca: readFileSync(caFile, 'utf8') } : {}),
  };

  return url
    ? { connectionString: safeUrl!.toString(), ssl }
    : {
        host: hostname,
        port: Number(env.DB_PORT || '5432'),
        database: env.DB_NAME || 'sisukas',
        user: env.DB_USER || 'sisukas_user',
        password: env.DB_PASSWORD || 'dev_password',
        ssl,
      };
}
