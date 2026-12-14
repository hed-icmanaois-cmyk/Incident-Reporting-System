-- =====================================================================
-- Incident Reporting System: seed data
-- Run AFTER schema.sql, in Supabase -> SQL Editor. Safe to re-run.
--
-- Creates:
--   * the 7 roles of Lab 35 (canonical names used by js/config.js)
--   * departments, incident categories/types, locations, sample reporters
--   * the Lab 51 end-to-end scenario data:
--         reporter  Juan Dela Cruz            (EMP-0001)
--         location  IT Laboratory 2
--         category  Safety   (types: Electrical Hazard, Fire Hazard, ...)
--         severity  High     (chosen on the form; it is not master data)
--   * 9 DEMO login accounts, one per role, all with the password set below.
--
-- DEMO ONLY. Before any real deployment, run supabase/cleanup-test-records.sql and
-- then supabase/remove-demo-accounts.sql (see docs/Deployment Notes.pdf, section 4).
-- The login page no longer has a demo panel: type the username and password by hand.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Roles (Lab 35)
-- ---------------------------------------------------------------------
-- Databases created before Lab 35 may still use the old names. Rename in place so users keep their roles.
-- (js/config.js also accepts the old names, so skipping this block is harmless.)
update public.roles set name = 'Administrator'    where name = 'Admin'            and not exists (select 1 from public.roles where name = 'Administrator');
update public.roles set name = 'Incident Officer' where name = 'Reporter Officer' and not exists (select 1 from public.roles where name = 'Incident Officer');
update public.roles set name = 'Management'       where name = 'Viewer'           and not exists (select 1 from public.roles where name = 'Management');

insert into public.roles (name, description) values
  ('Administrator',    'Full access: users, master data, backup and recovery, every workflow step'),
  ('Incident Officer', 'Registers reporters, locations, categories and types; logs and edits incidents'),
  ('Reporter',         'Reports incidents and edits incident details'),
  ('Investigator',     'Investigates assigned incidents: findings, evidence, root cause analysis, actions'),
  ('Action Officer',   'Updates the corrective actions assigned to them'),
  ('Supervisor',       'Reviews and approves: assigns investigations, verifies actions, resolves and closes incidents'),
  ('Management',       'Read-only: dashboards, reports, incidents and audit trail')
on conflict (name) do nothing;

-- ---------------------------------------------------------------------
-- 2. Departments
-- ---------------------------------------------------------------------
insert into public.departments (name) values
  ('IT Department'),
  ('Safety and Security Office'),
  ('Facilities and Maintenance'),
  ('Administration'),
  ('Academic Affairs'),
  ('Library')
on conflict (name) do nothing;

-- ---------------------------------------------------------------------
-- 3. Categories and incident types
-- ---------------------------------------------------------------------
insert into public.incident_categories (name, description) values
  ('Safety',                  'Hazards and events that can injure people or damage property'),
  ('Security',                'Theft, intrusion and other security breaches'),
  ('Facilities and Equipment','Equipment failures and building services'),
  ('Health',                  'Medical and health-related events'),
  ('Environmental',           'Spills, waste and air or water quality'),
  ('Accident',                'Unplanned events causing injury or damage'),
  ('Property Damage',         'Damage to buildings, equipment or belongings'),
  ('Workplace',               'Conduct and working-condition concerns'),
  ('IT/Technical',            'System, network and data problems'),
  ('Others',                  'Anything that does not fit another category')
on conflict (name) do nothing;

insert into public.incident_types (name, category_id)
select t.name, c.id
from (values
  ('Safety',                   'Electrical Hazard'),
  ('Safety',                   'Fire Hazard'),
  ('Safety',                   'Slip, Trip or Fall'),
  ('Safety',                   'Chemical Exposure'),
  ('Safety',                   'Personal Injury'),
  ('Security',                 'Theft'),
  ('Security',                 'Unauthorized Access'),
  ('Security',                 'Vandalism'),
  ('Facilities and Equipment', 'Equipment Failure'),
  ('Facilities and Equipment', 'Power Outage'),
  ('Facilities and Equipment', 'Water Leak'),
  ('Health',                   'Illness on Premises'),
  ('Health',                   'Medical Emergency'),
  ('Environmental',            'Waste Spill'),
  ('Environmental',            'Poor Air Quality'),
  ('Accident',                 'Vehicle Accident'),
  ('Property Damage',          'Damaged Equipment'),
  ('Workplace',                'Workplace Conflict'),
  ('IT/Technical',             'Data Incident'),
  ('Others',                   'Other')
) as t(category, name)
join public.incident_categories c on c.name = t.category
on conflict (category_id, name) do nothing;

-- ---------------------------------------------------------------------
-- 4. Locations  (name is built the same way the app builds it)
-- ---------------------------------------------------------------------
insert into public.locations (name, building, floor, room, area, department_id, description, status)
select v.building, v.building, null, null, null, d.id, v.description, 'Active'
from (values
  ('IT Laboratory 2',   'IT Department', 'Computer laboratory with 40 workstations'),
  ('IT Laboratory 1',   'IT Department', 'Computer laboratory with 30 workstations'),
  ('Library Main Hall', 'Library',       'Reading area and circulation desk'),
  ('Cafeteria',         'Facilities and Maintenance', 'Student and staff dining area')
) as v(building, dept, description)
join public.departments d on d.name = v.dept
where not exists (select 1 from public.locations l where l.name = v.building);

insert into public.locations (name, building, floor, room, area, department_id, description, status)
select 'Main Building – Floor 1 – Registrar', 'Main Building', '1', 'Registrar', null, d.id, 'Registrar office', 'Active'
from public.departments d
where d.name = 'Administration'
  and not exists (select 1 from public.locations l where l.name = 'Main Building – Floor 1 – Registrar');

-- ---------------------------------------------------------------------
-- 5. Reporters (people who report; not the same thing as login accounts)
-- ---------------------------------------------------------------------
insert into public.reporters (reporter_no, full_name, department_id, position, contact, email, address, reporter_type, status)
select v.no, v.name, d.id, v.pos, v.contact, null, null, v.rtype, 'Active'
from (values
  ('EMP-0001', 'Juan Dela Cruz',   'IT Department',  'Laboratory Technician', '09171234567', 'Employee'),
  ('EMP-0002', 'Ana Villanueva',   'Library',        'Librarian',             '09181234567', 'Employee'),
  ('STU-0001', 'Mark Bautista',    'Academic Affairs','Student Assistant',    '09191234567', 'Student')
) as v(no, name, dept, pos, contact, rtype)
join public.departments d on d.name = v.dept
on conflict (reporter_no) do nothing;

-- ---------------------------------------------------------------------
-- 6. Demo login accounts (one per role)
--    Login email = <username>@irs.local (see js/config.js toEmail).
--    These are created directly in Supabase Auth, so no confirmation e-mail is needed.
--    If an INSERT below fails with "column ... does not exist", your Supabase version
--    has a slightly different auth.users layout: delete that column from the INSERT.
-- ---------------------------------------------------------------------
do $$
declare
  demo_pw constant text := 'Password';          -- demo only; removed by remove-demo-accounts.sql
  r record;
  uid uuid;
  mail text;
begin
  for r in
    select * from (values
      ('admin',          'System Administrator', 'Administrator',    'IT Department'),
      ('officer1',       'Maria Santos',         'Incident Officer', 'Safety and Security Office'),
      ('reporter1',      'Rafael Mendoza',       'Reporter',         'Academic Affairs'),
      ('investigator1',  'Carlos Ramos',         'Investigator',     'Safety and Security Office'),
      ('investigator2',  'Liza Navarro',         'Investigator',     'Facilities and Maintenance'),
      ('actionofficer1', 'Paolo Aquino',         'Action Officer',   'Facilities and Maintenance'),
      ('supervisor1',    'Elena Garcia',         'Supervisor',       'Safety and Security Office'),
      ('management1',    'Dr. Ricardo Lim',      'Management',       'Administration'),
      ('viewer1',        'Teresa Flores',        'Management',       'Administration')
    ) as v(username, full_name, role_name, dept_name)
  loop
    mail := r.username || '@irs.local';
    select id into uid from auth.users where email = mail;

    if uid is null then
      uid := gen_random_uuid();
      insert into auth.users (
        instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
        raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
        confirmation_token, recovery_token, email_change_token_new, email_change,
        email_change_token_current, phone_change, phone_change_token, reauthentication_token
      ) values (
        '00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', mail,
        extensions.crypt(demo_pw, extensions.gen_salt('bf')), now(),
        '{"provider":"email","providers":["email"]}', '{}', now(), now(),
        '', '', '', '', '', '', '', ''
      );
      insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
      values (gen_random_uuid(), uid, uid::text,
              jsonb_build_object('sub', uid::text, 'email', mail, 'email_verified', true, 'phone_verified', false),
              'email', now(), now(), now());
    end if;

    insert into public.users (auth_id, username, full_name, email, role_id, department_id, active)
    select uid, r.username, r.full_name, null, ro.id, d.id, true
    from public.roles ro, public.departments d
    where ro.name = r.role_name and d.name = r.dept_name
    on conflict (username) do nothing;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 7. Check (read-only). Expect 9 rows, every role_name filled in.
-- ---------------------------------------------------------------------
-- select u.username, r.name as role_name, d.name as department, u.active
-- from public.users u join public.roles r on r.id = u.role_id
-- left join public.departments d on d.id = u.department_id order by u.id;
