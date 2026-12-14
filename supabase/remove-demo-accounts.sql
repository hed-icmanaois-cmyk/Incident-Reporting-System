-- =====================================================================
-- Incident Reporting System: remove the demo accounts (Lab 57)
-- Run in Supabase -> SQL Editor, AFTER testing and AFTER cleanup-test-records.sql.
-- Take a JSON backup first.
--
-- What it does
--   * admin           keeps the account, gets the strong password you set below
--   * the other 8     deleted. If history still points at one (investigations, actions,
--                     audit rows ...) it cannot be deleted: it is deactivated instead and
--                     given a random password nobody knows.
--   * every demo session is signed out.
--   * finally it checks that no remaining demo account accepts the old password
--     and stops with an error if one does.
--
-- Before running: change admin_password. It must be at least 12 characters and
-- must not contain the word "password". Do not commit the edited file.
-- Never run seed.sql again on a production project: it recreates these accounts.
-- =====================================================================
do $$
declare
  admin_password constant text := 'CHANGE_ME';      -- <-- your own strong password
  old_demo_pw    constant text := 'Password';       -- the public demo password, only used for the final check

  demo_users text[] := array['admin','officer1','reporter1','investigator1','investigator2',
                             'actionofficer1','supervisor1','management1','viewer1'];
  u        text;
  uid      uuid;
  deleted  int := 0;
  locked   int := 0;
  leftover int;
begin
  -- 1. Refuse a weak or unedited admin password -------------------------
  if admin_password = 'CHANGE_ME' then
    raise exception 'Edit admin_password first.';
  end if;
  if char_length(admin_password) < 12 then
    raise exception 'admin_password must be at least 12 characters.';
  end if;
  if lower(admin_password) like '%password%' then
    raise exception 'admin_password must not contain the word "password".';
  end if;

  -- 2. Administrator: strong password, stays active ---------------------
  select auth_id into uid from public.users where username = 'admin';
  if uid is null then
    raise exception 'No "admin" user found. Create a real administrator with create-user.sql first, then re-run.';
  end if;
  update auth.users
     set encrypted_password = extensions.crypt(admin_password, extensions.gen_salt('bf')),
         updated_at = now()
   where id = uid;
  update public.users set active = true where auth_id = uid;

  -- 3. The other demo accounts ------------------------------------------
  foreach u in array demo_users loop
    continue when u = 'admin';
    select auth_id into uid from public.users where username = u;
    continue when uid is null;

    begin
      delete from auth.users where id = uid;     -- cascades to auth.identities and public.users
      deleted := deleted + 1;
    exception when foreign_key_violation then
      update auth.users
         set encrypted_password = extensions.crypt(encode(extensions.gen_random_bytes(24), 'hex'),
                                                   extensions.gen_salt('bf')),
             updated_at = now()
       where id = uid;
      update public.users set active = false where auth_id = uid;
      locked := locked + 1;
    end;
  end loop;

  -- 4. Sign out every demo session that is still alive -------------------
  begin
    delete from auth.sessions
     where user_id in (select auth_id from public.users where username = any(demo_users));
  exception when others then
    raise notice 'Could not clear auth.sessions (%). Sessions expire on their own.', sqlerrm;
  end;

  -- 5. Final check: no demo account may still accept the old password ----
  select count(*) into leftover
    from auth.users a
    join public.users p on p.auth_id = a.id
   where p.username = any(demo_users)
     and a.encrypted_password = extensions.crypt(old_demo_pw, a.encrypted_password);
  if leftover > 0 then
    raise exception 'Stopped: % demo account(s) still accept the old password.', leftover;
  end if;

  insert into public.audit_logs (user_id, entity, entity_id, action, details)
  values (null, 'system', 0, 'demo_accounts_removed',
          'deleted=' || deleted || ', deactivated=' || locked);

  raise notice 'Done. Deleted: %. Deactivated (history exists): %. Admin password replaced.', deleted, locked;
end $$;

-- ---------------------------------------------------------------------
-- Check (read-only). Expect only "admin" (active) and, at most, some
-- deactivated demo users that history still refers to.
-- ---------------------------------------------------------------------
select u.username, r.name as role_name, u.active
  from public.users u join public.roles r on r.id = u.role_id
 order by u.id;

-- Then, in the browser, confirm that all of these are refused:
--   admin / Password      officer1 / Password      supervisor1 / Password
-- and that admin signs in with the new password. (Test SEC-03 and PD-03.)
-- Finally give the administrator a real email: edit and run set-real-email.sql.
