-- =====================================================================
-- Give ONE account a real email so "Forgot password?" (Lab 34) can work.
-- Run in Supabase -> SQL Editor. Edit the two values below first.
--
-- Why this is needed: demo accounts sign in as <username>@irs.local, which
-- cannot receive mail. Supabase sends the reset link to the email stored in
-- Supabase Auth, so that email must be a real inbox.
--
-- After running this, that person signs in with EITHER their username or
-- their new email address (the login form accepts both), and the reset
-- link goes to the new address.
--
-- Also required once, in Supabase dashboard -> Authentication -> URL Configuration:
--   Site URL            = your deployed address (e.g. https://your-site.netlify.app)
--   Redirect URLs       = the same address (add http://localhost:PORT while testing locally)
-- and Authentication -> Providers -> Email must be enabled.
-- =====================================================================
do $$
declare
  target_username constant text := 'admin';                -- <-- account to change
  new_email       constant text := 'CHANGE_ME@example.com'; -- <-- a real inbox you can open
  uid uuid;
begin
  if new_email = 'CHANGE_ME@example.com' or new_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]+$' then
    raise exception 'Edit new_email first: it must be a real, valid address.';
  end if;
  if exists (select 1 from auth.users where lower(email) = lower(new_email)) then
    raise exception '% is already used by another account.', new_email;
  end if;

  select auth_id into uid from public.users where username = target_username;
  if uid is null then raise exception 'No user named %.', target_username; end if;

  update auth.users set email = lower(new_email), email_confirmed_at = coalesce(email_confirmed_at, now()), updated_at = now() where id = uid;
  update auth.identities set identity_data = identity_data || jsonb_build_object('email', lower(new_email)), updated_at = now() where user_id = uid and provider = 'email';
  update public.users set email = lower(new_email) where auth_id = uid;
end $$;
