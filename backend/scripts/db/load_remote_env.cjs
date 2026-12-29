'use strict';

const fs = require('node:fs');
const path = require('node:path');
const dotenv = require('dotenv');

function loadRemoteEnv(target) {
  if (!['test', 'prod'].includes(target)) {
    throw new Error(`Unknown migration target: ${target}`);
  }

  const filename = target === 'prod' ? 'production.env' : 'test.env';
  const file = path.resolve(__dirname, '../..', filename);

  const variables = dotenv.parse(fs.readFileSync(file));

  const prefix = target === 'prod' ? 'PROD' : 'TEST';
  const other = target === 'prod' ? 'TEST' : 'PROD';

  const required = [
    `${prefix}_DATABASE_URL`,
    `SISUKAS_EXPECTED_${prefix}_HOST`,
    `SISUKAS_EXPECTED_${prefix}_PROJECT_REF`,
    `SISUKAS_EXPECTED_${prefix}_SERVER`,
    'SISUKAS_DB_TLS_CA_FILE',
  ];

  if (required.some(key => !variables[key])) {
    throw new Error(`Incomplete ${target} migration configuration`);
  }

  if (Object.keys(variables).some(key =>
    key === `${other}_DATABASE_URL` ||
    key.startsWith(`SISUKAS_EXPECTED_${other}_`)
  )) {
    throw new Error('Mixed Test/Production configuration');
  }

  for (const key of required) {
    process.env[key] = variables[key];
  }
}

module.exports = { loadRemoteEnv };