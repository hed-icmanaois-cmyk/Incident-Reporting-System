# Incident Reporting System

A static web app (HTML, CSS, JavaScript modules) that talks directly to Supabase
(PostgreSQL, Auth, private Storage). No build step and no server of its own.

Workflow: Reporter → Incident → Location → Investigation → Action → Resolution → Reports.

## Set-up

1. Create a Supabase project. Put the Project URL and the anon/publishable key in `js/config.js`
   (`SUPABASE_URL`, `SUPABASE_ANON_KEY`). Never put the `service_role` key in this project.
2. In Supabase → SQL Editor run, in this order, checking each result before the next:
   `schema.sql`, `seed.sql`, `hardening.sql`, `read-policies.sql`, `storage.sql`, `reports.sql`,
   then `create-user-function.sql` (adds the Create User form's server function).
3. Serve the folder over HTTP (for example `python3 -m http.server 8080`) and open
   `http://localhost:8080`. Opening `index.html` by double-click does not work (ES modules).
4. Unit tests: `node --test tests/unit.test.mjs` (Node 18+, expect 44 of 44).

## Demo accounts

`seed.sql` creates nine **demo-only** accounts (`admin`, `officer1`, `reporter1`, `investigator1`,
`investigator2`, `actionofficer1`, `supervisor1`, `management1`, `viewer1`) that share one public
password. The login page has no demo panel: type the username and password by hand. These accounts
work until you remove them, so they must never exist on a site that real users can reach.

## Before real use (Lab 57)

1. Finish testing with the demo accounts and download a JSON backup (Backup & Recovery).
2. Run `supabase/cleanup-test-records.sql` (edit the switches at the top first).
3. Delete the test files in Supabase → Storage → `irs-files` (the browser cannot delete files).
4. Edit `admin_password` in `supabase/remove-demo-accounts.sql` (12+ characters, not containing
   "password") and run it. Then confirm `admin / Password` and `officer1 / Password` are refused.
5. Create real staff from User Management → Create User Account (needs `create-user-function.sql`),
   or with `supabase/create-user.sql`, and give the administrator a real email with
   `supabase/set-real-email.sql`.
6. Never run `seed.sql` again on that project.

## Folders

| Path | Contents |
|---|---|
| `index.html`, `css/`, `js/` | The application |
| `js/pages/` | One module per screen |
| `supabase/` | SQL: schema, seed, hardening, read policies, storage, reports, user and cleanup scripts |
| `tests/` | Unit tests |
| `docs/` | PDFs: ERD and data dictionary, technical documentation, user manual, role matrix, test cases, bug tracking, deployment notes |
