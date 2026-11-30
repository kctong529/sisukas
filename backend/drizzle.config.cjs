// #197: canonical Drizzle Kit history. Configuration never loads .env for generation.
const { defineConfig } = require('drizzle-kit');
module.exports = defineConfig({
  schema: './src/db/schema.ts',
  out: './drizzle/migrations',
  dialect: 'postgresql',
  // Only the guarded local-disposable db:migrate command supplies this URL.
  ...(process.env.SISUKAS_DISPOSABLE_DB === '1' ? {
    dbCredentials: { url: process.env.DATABASE_URL },
  } : {}),
});
