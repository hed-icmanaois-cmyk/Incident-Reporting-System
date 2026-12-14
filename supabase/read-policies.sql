-- =====================================================================
-- Incident Reporting System: per-role READ access (Lab 17, Lab 55)
-- Run AFTER schema.sql, seed.sql and hardening.sql (it reuses irs_role()
-- and irs_user_id() from hardening.sql). Safe to re-run.
--
-- Before: every signed-in user could read every table (using (true)).
-- After:  the four sensitive tables are restricted by role. All other tables
--         keep "any signed-in user can read" because every role needs them
--         to fill in forms and see workflow status.
--
--   audit_logs               Administrator, Supervisor, Management, plus a user's own rows
--   notifications            the recipient, plus Administrator
--   investigation_findings   Administrator, Supervisor, Management,
--                            the assigned Investigator, an Action Officer with an action on it
--   investigation_evidence   Administrator, Supervisor, the assigned Investigator (or uploader)
--
-- Use the test block at the bottom.
-- =====================================================================

-- 1. Helpers ------------------------------------------------------------
-- Canonical role name (maps the legacy names Admin / Reporter Officer / Viewer).
create or replace function public.irs_role_c() returns text
language sql stable security definer set search_path = public as $$
  select case public.irs_role()
           when 'Admin'            then 'Administrator'
           when 'Reporter Officer' then 'Incident Officer'
           when 'Viewer'           then 'Management'
           else public.irs_role()
         end
$$;

create or replace function public.irs_inv_assigned(p_inv bigint) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.investigations v
                 where v.id = p_inv and v.investigator_id = public.irs_user_id())
$$;

create or replace function public.irs_action_on_inv(p_inv bigint) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.actions a
                 where a.investigation_id = p_inv and a.assigned_to = public.irs_user_id())
$$;

-- 2. audit_logs ---------------------------------------------------------
-- A user must always be able to read the row they just inserted (insert ... returning).
drop policy if exists irs_select on public.audit_logs;
create policy irs_select on public.audit_logs for select to authenticated
using (
  (select public.irs_role_c()) in ('Administrator', 'Supervisor', 'Management')
  or user_id = (select public.irs_user_id())
);

-- 3. notifications ------------------------------------------------------
drop policy if exists irs_select on public.notifications;
create policy irs_select on public.notifications for select to authenticated
using (
  user_id = (select public.irs_user_id())
  or (select public.irs_role_c()) = 'Administrator'
);

-- Only the recipient (or an administrator, for restore) may update a notification.
drop policy if exists irs_update on public.notifications;
create policy irs_update on public.notifications for update to authenticated
using (
  user_id = (select public.irs_user_id())
  or (select public.irs_role_c()) = 'Administrator'
)
with check (
  user_id = (select public.irs_user_id())
  or (select public.irs_role_c()) = 'Administrator'
);

-- 4. investigation_findings --------------------------------------------
drop policy if exists irs_select on public.investigation_findings;
create policy irs_select on public.investigation_findings for select to authenticated
using (
  (select public.irs_role_c()) in ('Administrator', 'Supervisor', 'Management')
  or ((select public.irs_role_c()) = 'Investigator'    and public.irs_inv_assigned(investigation_id))
  or ((select public.irs_role_c()) = 'Action Officer'  and public.irs_action_on_inv(investigation_id))
);

-- 5. investigation_evidence --------------------------------------------
drop policy if exists irs_select on public.investigation_evidence;
create policy irs_select on public.investigation_evidence for select to authenticated
using (
  (select public.irs_role_c()) in ('Administrator', 'Supervisor')
  or ((select public.irs_role_c()) = 'Investigator'
      and (public.irs_inv_assigned(investigation_id) or uploaded_by = (select public.irs_user_id())))
);

-- 6. Check -------------------------------------------------------------
-- select tablename, policyname, cmd from pg_policies
--  where schemaname = 'public' and tablename in
--  ('audit_logs','notifications','investigation_findings','investigation_evidence') order by 1, 2;

-- 7. Test as a user (run each block on its own; "rollback" undoes it) ----
-- begin;
--   set local role authenticated;
--   select set_config('request.jwt.claims',
--     json_build_object('sub', (select auth_id from public.users where username = 'reporter1'),
--                       'role', 'authenticated')::text, true);
--   select count(*) from public.audit_logs;              -- expect 0 (reporter sees only own rows)
--   select count(*) from public.investigation_evidence;  -- expect 0
--   select count(*) from public.incidents;               -- expect all incidents
-- rollback;
-- Repeat with 'supervisor1' (expect every audit row) and 'management1' (audit yes, evidence 0).
