# Startup Mania 3 — Portal

Participant portal for Startup Mania 3. See `CLAUDE.md` for scope, decisions and build order.

```sh
cp .env.example .env   # fill in Supabase keys
npm install
npm run dev            # http://localhost:3000
```

Database: `supabase/migrations`. Test locally first, then apply to the project (Supabase connector,
`supabase db push`, or the dashboard SQL editor):

```sh
service postgresql start
supabase/tests/run.sh   # stub + migrations + SQL tests on a scratch local DB
npx supabase gen types typescript --db-url postgresql://postgres:postgres@localhost:5432/portal_test --schema portal \
  > src/integrations/supabase/types.ts   # the hosted generator only emits `public`
```
