-- =====================================================================
-- Incident Reporting System: create a real user (replaces the demo accounts)
-- Run in Supabase -> SQL Editor. Edit the values at the top, run, then change them and run again for the next person.
-- (The app has no "create user" screen; User Management edits and deactivates existing users.)
--
-- Sign-in name: the username (stored as <username>@irs.local), or, if real_email is filled in,
-- that email address. A real email is needed for "Forgot password?" to work.
-- Give the person the temporary password privately and ask them to change it in My Account.
-- =====================================================================
do $$
declare
  new_username  constant text := 'CHANGE_ME';            -- 3-30 letters, digits, . _ -
  full_name     constant text := 'CHANGE ME';
  role_name     constant text := 'Reporter';             -- Administrator | Incident Officer | Reporter | Investigator | Action Officer | Supervisor | Management
  dept_name     constant text := 'IT Department';       -- must match an existing department
  temp_password constant text := 'CHANGE_ME';            -- at least 12 characters
  real_email    constant text := null;                   -- e.g. 'name@school.edu.ph' or leave null

  mail text;
  uid  uuid := gen_random_uuid();
begin
  if new_username = 'CHANGE_ME' or new_username !~ '^[A-Za-z0-9._-]{3,30}$' then
    raise exception 'Set a valid username first.';
  end if;
  if temp_password = 'CHANGE_ME' or temp_password = 'Password' or char_length(temp_password) < 12 then
    raise exception 'Set temp_password to at least 12 characters (not "Password").';
  end if;
  if not exists (select 1 from public.roles where name = role_name) then
    raise exception 'Unknown role %.', role_name;
  end if;
  if not exists (select 1 from public.departments where name = dept_name) then
    raise exception 'Unknown department %.', dept_name;
  end if;
  if exists (select 1 from public.users where username = new_username) then
    raise exception 'Username % already exists.', new_username;
  end if;

  mail := lower(coalesce(real_email, new_username || '@irs.local'));
  if exists (select 1 from auth.users where lower(email) = mail) then
    raise exception '% is already used by another account.', mail;
  end if;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token, reauthentication_token
  ) values (
    '00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', mail,
    extensions.crypt(temp_password, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}', '{}', now(), now(),
    '', '', '', '', '', '', '', ''
  );
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), uid, uid::text,
          jsonb_build_object('sub', uid::text, 'email', mail, 'email_verified', true, 'phone_verified', false),
          'email', now(), now(), now());

  insert into public.users (auth_id, username, full_name, email, role_id, department_id, active)
  select uid, new_username, full_name, real_email, ro.id, d.id, true
  from public.roles ro, public.departments d
  where ro.name = role_name and d.name = dept_name;

  raise notice 'Created % (%). Sign in with %.', new_username, role_name, coalesce(real_email, new_username);
end $$;
