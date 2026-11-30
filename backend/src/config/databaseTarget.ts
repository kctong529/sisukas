/** Fail closed on accidental remote database connections during local development. */
export function assertDatabaseTarget(env: NodeJS.ProcessEnv = process.env): void {
  const runtime =
    env.ENVIRONMENT ??
    env.SISUKAS_ENV ??
    env.NODE_ENV ??
    'development';

  if (runtime === 'test' || runtime === 'production') {
    return;
  }

  if (runtime !== 'development') {
    throw new Error(`Unknown runtime environment: ${runtime}`);
  }

  const explicitTarget = env.SISUKAS_DB_TARGET ?? 'local';
  if (!['local', 'remote'].includes(explicitTarget)) {
    throw new Error('Invalid SISUKAS_DB_TARGET: expected local or remote');
  }
  const url = env.DATABASE_URL;
  let hostname = env.DB_HOST ?? 'localhost';
  let sslmode: string | null = null;
  if (url) {
    let parsed: URL;
    try { parsed = new URL(url); } catch { throw new Error('Invalid DATABASE_URL'); }
    if (!['postgres:', 'postgresql:'].includes(parsed.protocol)) {
      throw new Error('DATABASE_URL must use PostgreSQL');
    }
    hostname = parsed.hostname.replace(/^\[|\]$/g, '');
    sslmode = parsed.searchParams.get('sslmode');
  }
  const loopback = ['localhost', '127.0.0.1', '::1'].includes(hostname);
  if (explicitTarget === 'local' && !loopback) {
    throw new Error(
      `REFUSED: development database host is not loopback (${hostname}). ` +
      'Update DATABASE_URL to local PostgreSQL or explicitly set SISUKAS_DB_TARGET=remote for intentional remote development.'
    );
  }
  if (explicitTarget === 'remote' && sslmode === 'disable') {
    throw new Error('REFUSED: remote development must not disable PostgreSQL TLS');
  }
}
