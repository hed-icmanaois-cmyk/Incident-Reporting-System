-- =====================================================================
-- Incident Reporting System: create users from inside the app
-- Run in Supabase -> SQL Editor AFTER hardening.sql (it uses irs_role() and irs_user_id()).
-- Safe to re-run.
--
-- Adds public.irs_create_user(...) and public.irs_admin_set_password(...), called by the "Create User Account" form in
-- User Management. The browser cannot create Supabase logins by itself, and the
-- service_role key must never be put in the project, so the work is done here:
--   * only a signed-in, active Administrator may call it (checked inside the function);
--   * it validates every value again on the server;
--   * it creates the login (auth.users + auth.identities) and the profile (public.users);
--   * it writes a 'user_create' row to the audit trail (the password is never logged).
--
-- Sign-in name: the username (stored as <username>@irs.local) or, if an email is given,
-- that email address. A real email is needed for "Forgot password?" to work.
-- =====================================================================
create or replace function public.irs_create_user(
  p_username      text,
  p_full_name     text,
  p_role_id       bigint,
  p_department_id bigint,
  p_email         text,
  p_password      text
) returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_username text := btrim(coalesce(p_username, ''));
  v_name     text := btrim(coalesce(p_full_name, ''));
  v_email    text := nullif(lower(btrim(coalesce(p_email, ''))), '');
  v_login    text;
  v_uid      uuid := gen_random_uuid();
  v_new_id   bigint;
begin
  -- 1. Who is asking? ------------------------------------------------------
  if coalesce(public.irs_role(), '') not in ('Admin', 'Administrator') then
    raise exception 'Only an administrator can create user accounts.' using errcode = '42501';
  end if;

  -- 2. Validate (same rules as the form) -----------------------------------
  if v_username !~ '^[A-Za-z0-9._-]{3,30}$' then
    raise exception 'Username must be 3-30 characters: letters, numbers, . _ -';
  end if;
  if char_length(v_name) < 2 or char_length(v_name) > 100 then
    raise exception 'Full name must be 2-100 characters.';
  end if;
  if v_email is not null and (char_length(v_email) > 120 or v_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]+$') then
    raise exception 'Email is invalid.';
  end if;
  if p_password is null or char_length(p_password) < 12 then
    raise exception 'The temporary password must be at least 12 characters.';
  end if;
  if lower(p_password) like '%password%' or lower(p_password) = lower(v_username) then
    raise exception 'Choose a temporary password that does not contain the word "password" or the username.';
  end if;
  if not exists (select 1 from public.roles where id = p_role_id) then
    raise exception 'Unknown role.';
  end if;
  if p_department_id is not null and not exists (select 1 from public.departments where id = p_department_id) then
    raise exception 'Unknown department.';
  end if;
  if exists (select 1 from public.users where lower(username) = lower(v_username)) then
    raise exception 'The username % is already taken.', v_username;
  end if;

  v_login := coalesce(v_email, lower(v_username) || '@irs.local');
  if exists (select 1 from auth.users where lower(email) = v_login) then
    raise exception '% is already used by another account.', v_login;
  end if;

  -- 3. Login (Supabase Auth) ------------------------------------------------
  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token, reauthentication_token
  ) values (
    '00000000-0000-0000-0000-000000000000', v_uid, 'authenticated', 'authenticated', v_login,
    extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}', '{}', now(), now(),
    '', '', '', '', '', '', '', ''
  );
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), v_uid, v_uid::text,
          jsonb_build_object('sub', v_uid::text, 'email', v_login, 'email_verified', true, 'phone_verified', false),
          'email', now(), now(), now());

  -- 4. Profile ---------------------------------------------------------------
  insert into public.users (auth_id, username, full_name, email, role_id, department_id, active)
  values (v_uid, v_username, v_name, v_email, p_role_id, p_department_id, true)
  returning id into v_new_id;

  -- 5. Audit trail (no password) ---------------------------------------------
  insert into public.audit_logs (user_id, entity, entity_id, action, details, new_value)
  values (public.irs_user_id(), 'users', v_new_id, 'user_create',
          'Created ' || v_username,
          (select name from public.roles where id = p_role_id));

  return v_new_id;
end $$;

revoke all on function public.irs_create_user(text, text, bigint, bigint, text, text) from public, anon;
grant execute on function public.irs_create_user(text, text, bigint, bigint, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- Reset a password without email: public.irs_admin_set_password(...)
-- Used by "Reset PW" in User Management for accounts that have no real email.
--   * only a signed-in, active Administrator may call it;
--   * the new password follows the same rules as a new account;
--   * the audit trail records 'password_reset' (the password is never logged).
-- ---------------------------------------------------------------------
create or replace function public.irs_admin_set_password(
  p_user_id  bigint,
  p_password text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_auth_id  uuid;
  v_username text;
begin
  if coalesce(public.irs_role(), '') not in ('Admin', 'Administrator') then
    raise exception 'Only an administrator can reset passwords.' using errcode = '42501';
  end if;

  select auth_id, username into v_auth_id, v_username from public.users where id = p_user_id;
  if v_auth_id is null then
    raise exception 'Unknown user.';
  end if;

  if p_password is null or char_length(p_password) < 12 then
    raise exception 'The temporary password must be at least 12 characters.';
  end if;
  if lower(p_password) like '%password%' or lower(p_password) = lower(v_username) then
    raise exception 'Choose a temporary password that does not contain the word "password" or the username.';
  end if;

  update auth.users
     set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
         updated_at = now()
   where id = v_auth_id;

  insert into public.audit_logs (user_id, entity, entity_id, action, details)
  values (public.irs_user_id(), 'users', p_user_id, 'password_reset',
          'Administrator set a temporary password for ' || v_username);
end $$;

revoke all on function public.irs_admin_set_password(bigint, text) from public, anon;
grant execute on function public.irs_admin_set_password(bigint, text) to authenticated;

-- ---------------------------------------------------------------------
-- Check (read-only): the function exists and anon cannot run it.
-- select has_function_privilege('anon', 'public.irs_create_user(text,text,bigint,bigint,text,text)', 'execute');          -- expect false
-- select has_function_privilege('authenticated', 'public.irs_create_user(text,text,bigint,bigint,text,text)', 'execute');  -- expect true
-- select has_function_privilege('anon', 'public.irs_admin_set_password(bigint,text)', 'execute');                          -- expect false
-- ---------------------------------------------------------------------
