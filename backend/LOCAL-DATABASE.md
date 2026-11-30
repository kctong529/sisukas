# Local PostgreSQL

The maintained local setup and troubleshooting guide is in the [Sisukas documentation suite](https://docs.sisukas.eu/dev-guide/running-locally/). See [backend/README.md](README.md) for the quickstart.

```sh
docker compose --profile local up -d postgres-dev
cd backend
npm run db:migrate:local
npm run dev
# In another terminal, from backend/:
npm run db:smoke:local
```

The local PostgreSQL 17 service runs on `127.0.0.1:55432`; it is separate from Supabase. The local migration command validates the Compose database identity and refuses unknown targets. Do not destroy Compose volumes casually or commit `.env` files.
