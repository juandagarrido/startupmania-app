# Startup Mania 3 — Portal

Participant portal for Startup Mania 3. See `CLAUDE.md` for scope, decisions and build order.

```sh
cp .env.example .env   # fill in Supabase keys
npm install
npm run dev            # http://localhost:3000
```

Database: `supabase/migrations`. Apply with the Supabase CLI (`supabase db push`) or the dashboard
SQL editor, then regenerate types:

```sh
supabase gen types typescript --project-id <ref> > src/integrations/supabase/types.ts
```
