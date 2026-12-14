-- =====================================================================
-- Incident Reporting System: server-side permission hardening
-- Run in Supabase -> SQL Editor.
--
-- Why: the browser guards (can(), GUARD_FORMS, lock()) only hide buttons.
-- Anyone with the public anon key can call the REST API directly, so the
-- rules must also live in the database.
--
-- This script is ADDITIVE: it adds triggers and revokes a few privileges.
-- It does not drop or rewrite your existing RLS policies, so it should not
-- break a working setup. Section 0 shows what policies you already have.
--
-- Run schema.sql and seed.sql first, then this file,
-- then log in as each demo account and click through once before the demo.
-- Role names below mirror PERM in js/config.js; keep the two in sync.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. LOOK FIRST (read-only). Check every table has RLS on and that no
--    policy says USING (true) / WITH CHECK (true) for anon or authenticated
--    on users, roles, audit_logs, incidents.
-- ---------------------------------------------------------------------
-- select tablename, rowsecurity from pg_tables where schemaname = 'public' order by 1;
-- select tablename, policyname, cmd, roles, qual, with_check from pg_policies where schemaname = 'public' order by 1, 2;

-- ---------------------------------------------------------------------
-- 1. Helpers
-- ---------------------------------------------------------------------
create or replace function public.irs_is_service() returns boolean
language sql stable as $$
  select coalesce(auth.role(), '') = 'service_role'
      or current_user in ('postgres', 'supabase_admin');
$$;

create or replace function public.irs_role() returns text
language sql stable security definer set search_path = public as $$
  select r.name from public.users u join public.roles r on r.id = u.role_id
  where u.auth_id = auth.uid() and u.active
$$;

create or replace function public.irs_user_id() returns bigint
language sql stable security definer set search_path = public as $$
  select u.id from public.users u where u.auth_id = auth.uid() and u.active
$$;

-- ---------------------------------------------------------------------
-- 2. users: only an administrator may change accounts; nobody may change
--    auth_id / username; an admin cannot change their own role or active flag.
-- ---------------------------------------------------------------------
create or replace function public.irs_guard_users() returns trigger
language plpgsql as $$
begin
  if public.irs_is_service() then return coalesce(new, old); end if;

  if coalesce(public.irs_role(), '') not in ('Admin', 'Administrator') then
    raise exception 'Only an administrator can change user accounts.' using errcode = '42501';
  end if;

  if tg_op = 'DELETE' then
    raise exception 'Users cannot be deleted. Deactivate them instead.' using errcode = '42501';
  end if;

  if tg_op = 'UPDATE' then
    if new.auth_id is distinct from old.auth_id or new.username is distinct from old.username then
      raise exception 'auth_id and username cannot be changed.' using errcode = '42501';
    end if;
    if old.id = public.irs_user_id()
       and (new.role_id is distinct from old.role_id or new.active is distinct from old.active) then
      raise exception 'You cannot change your own role or active status.' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists irs_guard_users on public.users;
create trigger irs_guard_users before insert or update or delete on public.users
  for each row execute function public.irs_guard_users();

-- ---------------------------------------------------------------------
-- 3. audit_logs: insert-only, and the server decides who and when.
-- ---------------------------------------------------------------------
revoke update, delete, truncate on public.audit_logs from anon, authenticated;

create or replace function public.irs_guard_audit() returns trigger
language plpgsql as $$
begin
  if public.irs_is_service() then return coalesce(new, old); end if;

  if tg_op in ('UPDATE', 'DELETE') then
    raise exception 'The audit trail is append-only.' using errcode = '42501';
  end if;

  new.user_id    := public.irs_user_id();   -- cannot log as someone else
  new.created_at := now();                  -- cannot backdate
  return new;
end $$;

drop trigger if exists irs_guard_audit on public.audit_logs;
create trigger irs_guard_audit before insert or update or delete on public.audit_logs
  for each row execute function public.irs_guard_audit();

-- ---------------------------------------------------------------------
-- 4. incidents: detail edits need a "report" role; status changes follow
--    the same rules as TRANS in js/config.js; closed incidents are admin-only.
-- ---------------------------------------------------------------------
create or replace function public.irs_guard_incident() returns trigger
language plpgsql as $$
declare
  r text := public.irs_role();
  report_roles text[] := array['Admin','Administrator','Reporter','Reporter Officer','Incident Officer','Supervisor'];
  inv_roles    text[] := array['Admin','Administrator','Investigator','Supervisor'];
  close_roles  text[] := array['Admin','Administrator','Supervisor'];
begin
  if public.irs_is_service() then return new; end if;
  if r is null then
    raise exception 'Not authorized.' using errcode = '42501';
  end if;

  if old.status = 'Closed' and r not in ('Admin', 'Administrator') then
    raise exception 'This incident is closed. Only an administrator can edit it.' using errcode = '42501';
  end if;

  if (new.description, new.severity, new.location_id, new.immediate_response)
     is distinct from (old.description, old.severity, old.location_id, old.immediate_response)
     and r <> all (report_roles) then
    raise exception 'Your role (%) cannot edit incident details.', r using errcode = '42501';
  end if;

  if new.status is distinct from old.status then
    if (old.status = 'Open' and new.status = 'Under Investigation')
       or (old.status = 'Under Investigation' and new.status = 'Resolved') then
      if r <> all (inv_roles) then
        raise exception 'Your role (%) cannot move an incident from % to %.', r, old.status, new.status using errcode = '42501';
      end if;
    elsif old.status = 'Resolved' and new.status = 'Closed' then
      if r <> all (close_roles) then
        raise exception 'Your role (%) cannot close incidents.', r using errcode = '42501';
      end if;
    else
      raise exception 'Invalid status change: % -> %.', old.status, new.status using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists irs_guard_incident on public.incidents;
create trigger irs_guard_incident before update on public.incidents
  for each row execute function public.irs_guard_incident();

-- ---------------------------------------------------------------------
-- 5. actions (Lab 36): an Action Officer may only move THEIR OWN action along
--    Pending -> In Progress -> Completed. Verification (Completed -> Verified)
--    needs a verify role. Mirrors NEXT_ACTION_STATUS / PERM.action / PERM.verify
--    in js/config.js and allowed() in js/pages/actions.js.
-- ---------------------------------------------------------------------
create or replace function public.irs_guard_action() returns trigger
language plpgsql as $$
declare
  r text := public.irs_role();
  me bigint := public.irs_user_id();
  action_roles text[] := array['Admin','Administrator','Investigator','Action Officer','Supervisor'];
  verify_roles text[] := array['Admin','Administrator','Investigator','Supervisor'];
  lead_roles   text[] := array['Admin','Administrator','Investigator','Supervisor'];
begin
  if public.irs_is_service() then return new; end if;
  if r is null then
    raise exception 'Not authorized.' using errcode = '42501';
  end if;

  if tg_op = 'INSERT' then
    if r <> all (lead_roles) then
      raise exception 'Your role (%) cannot assign actions.', r using errcode = '42501';
    end if;
    return new;
  end if;

  -- UPDATE
  if new.status is distinct from old.status then
    if not ((old.status = 'Pending'     and new.status = 'In Progress')
         or (old.status = 'In Progress' and new.status = 'Completed')
         or (old.status = 'Completed'   and new.status = 'Verified')) then
      raise exception 'Invalid action status change: % -> %.', old.status, new.status using errcode = '42501';
    end if;
    if new.status = 'Verified' then
      if r <> all (verify_roles) then
        raise exception 'Your role (%) cannot verify actions.', r using errcode = '42501';
      end if;
    elsif r <> all (action_roles) and old.assigned_to is distinct from me then
      raise exception 'Your role (%) cannot update this action.', r using errcode = '42501';
    elsif r = 'Action Officer' and old.assigned_to is distinct from me then
      raise exception 'You can only update actions assigned to you.' using errcode = '42501';
    end if;
  end if;

  -- who/what an action is about can only be changed by the people who assign actions
  if (new.assigned_to, new.incident_id, new.investigation_id, new.due_date, new.priority)
     is distinct from (old.assigned_to, old.incident_id, old.investigation_id, old.due_date, old.priority)
     and r <> all (lead_roles) then
    raise exception 'Your role (%) cannot change who or what an action is assigned for.', r using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists irs_guard_action on public.actions;
create trigger irs_guard_action before insert or update on public.actions
  for each row execute function public.irs_guard_action();
