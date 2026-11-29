import { Pool } from 'pg';
import 'dotenv/config';
import { assertDatabaseTarget } from './databaseTarget';

assertDatabaseTarget();

// The standalone local PG17 Compose service uses 127.0.0.1 rather than localhost.
const databaseHost = process.env.DATABASE_URL
  ? new URL(process.env.DATABASE_URL).hostname
  : undefined;
const isLoopback = databaseHost != null &&
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(databaseHost);

const pool = process.env.DATABASE_URL
  ? new Pool({
      connectionString: process.env.DATABASE_URL,
      ssl: isLoopback ? false : { rejectUnauthorized: false },
    })
  : new Pool({
      host: process.env.DB_HOST || 'localhost',
      port: parseInt(process.env.DB_PORT || '5432'),
      database: process.env.DB_NAME || 'sisukas',
      user: process.env.DB_USER || 'sisukas_user',
      password: process.env.DB_PASSWORD || 'dev_password',
    });

export default pool;
