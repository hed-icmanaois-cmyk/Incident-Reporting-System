# Updates

## Lab 57 / 62 cleanup

- `js/pages/auth.js`: removed the demo panel, the `DEMO_ACCOUNTS` list and `fillDemo`. The shared
  demo password no longer appears in the source.
- `js/config.js`: removed `DEFAULT_PW` and the `PRODUCTION` flag (it only controlled the demo panel).
- `supabase/cleanup-test-records.sql`: new. Removes test incidents and everything that depends on
  them, optionally the audit trail and the sample master data.
- `supabase/remove-demo-accounts.sql`: new. Sets a strong administrator password, deletes the other
  demo accounts (or deactivates those that history refers to) and verifies the old password is dead.
  It refuses an unedited, short or "password"-containing administrator password (BUG-013).
- `supabase/seed.sql`, `supabase/schema.sql`: header comments no longer cite
  `production-cutover.sql`, `docs/deployment-notes.md` or `docs/01-erd-and-data-dictionary.md`.
- `README.md`: added (BUG-012, BUG-014). It states that the demo accounts keep working until removed.

## Create User Account (Lab 34 and 36: the administrator manages users)

- `supabase/create-user-function.sql`: new. `irs_create_user(...)` creates the Supabase login and the
  profile, checks that the caller is an active administrator, re-validates every value and writes a
  `user_create` audit row (never the password). Run it after `hardening.sql`.
- `js/pages/users.js`: new "Create User Account" form (username, full name, email, role, department,
  temporary password with confirmation). Only administrators see it (`router.js`, form guard `ucreate`).
- `js/validation.js`: `V.newUser`. Temporary password: 12+ characters, no "password", not the username.
- `js/pages/reports.js`: the Audit Trail shows `user_create` as "User created".
- `tests/unit.test.mjs`: 4 new tests (44 of 44 pass).
- Setup order is now seven files: schema, seed, hardening, read-policies, storage, reports, create-user-function.

New manual cases to add to the Test Cases sheet once the function is installed:

| ID | Steps | Expected |
|---|---|---|
| IT-31 | Admin creates a user with each role; sign in as each | Login works; sidebar shows the right role |
| IT-32 | Create a user with a username that exists, or a weak password | Refused with a plain message |
| IT-33 | As officer1/reporter1, call `rpc/irs_create_user` through the REST API | Refused (42501) |
| IT-34 | With only the anon key, call `rpc/irs_create_user` | Refused |
| IT-35 | Audit Trail after creating a user | "User created" row, no password in it |

## Still to do by hand

- Delete the test files in the `irs-files` bucket (Supabase dashboard).
- Run the two SQL scripts on the live project and tick the retest boxes (BUG-009, BUG-013).
- Regenerate the PDFs that still mention `PRODUCTION: true`, the demo panel and `DEFAULT_PW`:
  Deployment Notes (sections 3 and 4), Bug Tracking (BUG-009, BUG-012), Test Cases (test accounts note).
