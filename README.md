# GROUPE SIOURI

Online store, customer portal and multi-branch ERP. Next.js 15, TypeScript, Tailwind 4, Supabase (PostgreSQL, Auth, Storage).

| Read this | For |
| --- | --- |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How it is built, database, roles, roadmap |
| [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) | Going live, environment variables, card payment, e-mail |
| [docs/OPERATIONS.md](docs/OPERATIONS.md) | Costs, backups, recovery, ownership |
| [docs/TEST-REPORT.md](docs/TEST-REPORT.md) | What was tested, what was not |
| [docs/MANUEL-ADMINISTRATEUR.md](docs/MANUEL-ADMINISTRATEUR.md) | Setup and daily management (French) |
| [docs/MANUEL-UTILISATEUR.md](docs/MANUEL-UTILISATEUR.md) | Staff and customers (French) |

## First run

```bash
npm install
npm run format        # splits the long source lines into normal formatting; do this once, before the first commit
cp .env.example .env.local   # then fill in the Supabase values
npm run typecheck && npm run build
npm run dev
```

The database must exist first: see DEPLOYMENT.md, step 1.

## Layout

- `supabase/migrations/` schema, access rules, business functions, reports, starting data
- `app/(site)` public store, `app/account` customer portal, `app/admin` ERP, `app/api` server routes
- `lib/` data access, sessions, PDF, CMI, translations. `components/` shared interface
- `tests/` database, unit and browser tests
