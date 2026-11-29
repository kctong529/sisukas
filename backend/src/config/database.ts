import { Pool } from 'pg';
import 'dotenv/config';
import { assertDatabaseTarget } from './databaseTarget';
import { databasePoolConfig } from './databaseConnection';

assertDatabaseTarget();

const pool = new Pool(databasePoolConfig());
export default pool;
