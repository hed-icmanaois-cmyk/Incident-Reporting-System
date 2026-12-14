-- =====================================================================
-- Incident Reporting System: remove test records (Lab 57, "Remove test records")
-- Run in Supabase -> SQL Editor, BEFORE remove-demo-accounts.sql.
-- Take a JSON backup first (Backup & Recovery -> Download Full JSON Backup).
-- Run it on a copy first and read the result carefully.
--
-- Edit the three switches below, then run the whole file once.
--
--   scope                 'all'        every incident and everything that hangs off it
--                         'load_only'  only the LOAD- rows made by load-test-data.sql
--                                      (adjust the match in section 1 if your load data differs)
--   wipe_audit_trail      true  = also clear audit_logs (a clean start for production);
--                                 this also lets remove-demo-accounts.sql DELETE the demo users
--                                 instead of only deactivating them.
--                         false = keep the trail. Keep it if the test history matters.
--   remove_sample_master  true  = also delete the sample reporters (EMP-0001, EMP-0002,
--                                 STU-0001) and sample locations from seed.sql.
--                                 Leave false until AFTER the Lab 63 demonstration.
--
-- Files in Storage are NOT removed by this script. See the checklist at the end.
-- =====================================================================
do $$
declare
  scope                 constant text    := 'all';     -- 'all' | 'load_only'
  wipe_audit_trail      constant boolean := true;
  remove_sample_master  constant boolean := false;

  ids bigint[];
  n   bigint;
begin
  if scope not in ('all', 'load_only') then
    raise exception 'scope must be all or load_only.';
  end if;

  -- 1. Which incidents are test records ------------------------------
  if scope = 'all' then
    select coalesce(array_agg(id), '{}') into ids from public.incidents;
  else
    select coalesce(array_agg(id), '{}') into ids from public.incidents
    where incident_no like 'LOAD-%' or description like 'LOAD-%';
  end if;
  raise notice 'Incidents to remove: %', coalesce(array_length(ids, 1), 0);

  -- 2. Children first (order matters: several foreign keys have no cascade)
  delete from public.notifications
   where incident_id = any(ids)
      or action_id in (select id from public.actions where incident_id = any(ids));

  delete from public.action_monitoring
   where action_id in (select id from public.actions where incident_id = any(ids));
  delete from public.actions               where incident_id = any(ids);

  delete from public.investigation_evidence
   where investigation_id in (select id from public.investigations where incident_id = any(ids));
  delete from public.investigation_findings
   where investigation_id in (select id from public.investigations where incident_id = any(ids));
  delete from public.investigations        where incident_id = any(ids);

  delete from public.resolutions           where incident_id = any(ids);
  delete from public.incident_attachments  where incident_id = any(ids);
  delete from public.incidents             where id = any(ids);
  get diagnostics n = row_count;
  raise notice 'Incidents deleted: %', n;

  -- 3. Audit trail (service role bypasses the append-only trigger) ---------
  if wipe_audit_trail then
    if scope = 'all' then
      delete from public.audit_logs;
    else
      delete from public.audit_logs where incident_id = any(ids);
    end if;
    get diagnostics n = row_count;
    raise notice 'Audit rows deleted: %', n;
  end if;

  -- 4. Sample master data (optional) -------------------------------------
  if remove_sample_master then
    delete from public.reporters where reporter_no in ('EMP-0001', 'EMP-0002', 'STU-0001');
    delete from public.locations where name in
      ('IT Laboratory 2', 'IT Laboratory 1', 'Library Main Hall', 'Cafeteria',
       'Main Building – Floor 1 – Registrar');
  end if;

  -- 5. Record that a cleanup happened -------------------------------------
  insert into public.audit_logs (user_id, entity, entity_id, action, details)
  values (null, 'system', 0, 'cleanup',
          'Test records removed (scope=' || scope || ', audit wiped=' || wipe_audit_trail || ')');
end $$;

-- ---------------------------------------------------------------------
-- Check (read-only). Every count should be 0 after scope = 'all'.
-- ---------------------------------------------------------------------
select 'incidents' as tbl, count(*) from public.incidents
union all select 'incident_attachments',     count(*) from public.incident_attachments
union all select 'investigations',           count(*) from public.investigations
union all select 'investigation_findings',   count(*) from public.investigation_findings
union all select 'investigation_evidence',   count(*) from public.investigation_evidence
union all select 'actions',                  count(*) from public.actions
union all select 'action_monitoring',        count(*) from public.action_monitoring
union all select 'resolutions',              count(*) from public.resolutions
union all select 'notifications',            count(*) from public.notifications
union all select 'audit_logs (1 = the cleanup entry)', count(*) from public.audit_logs;

-- Files still in the private bucket (should be 0 after scope = 'all'):
select count(*) as files_still_in_bucket from storage.objects where bucket_id = 'irs-files';

-- ---------------------------------------------------------------------
-- STORAGE CHECKLIST (cannot be done in SQL; Supabase blocks direct deletes on storage.objects)
--   1. Supabase dashboard -> Storage -> irs-files.
--   2. Open the folders incident/, evidence/ and resolution/, select everything, Delete.
--   3. Re-run the last select above: files_still_in_bucket must be 0.
--   4. Confirm the bucket is still Private.
-- ---------------------------------------------------------------------
