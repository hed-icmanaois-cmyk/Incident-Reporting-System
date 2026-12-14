-- =====================================================================
-- Incident Reporting System: file storage in Supabase Storage (Lab 17, Lab 56)
-- Run AFTER read-policies.sql (uses irs_role_c(), irs_inv_assigned()). Safe to re-run.
--
-- Files move out of the database (base64 text) into a PRIVATE bucket "irs-files".
-- Tables keep only the path; the app creates a 60-second signed link on click.
-- Path layout:  incident/<incident_id>/<uuid>.<ext>
--               evidence/<investigation_id>/<uuid>.<ext>
--               resolution/<incident_id>/<uuid>.<ext>
--
-- Existing rows that still hold base64 in file_data / doc_data keep working.
-- =====================================================================

-- 1. Columns ----------------------------------------------------------
alter table public.incident_attachments  add column if not exists file_path text;
alter table public.investigation_evidence add column if not exists file_path text;
alter table public.resolutions            add column if not exists doc_path  text;

alter table public.incident_attachments   alter column file_data drop not null;
alter table public.investigation_evidence alter column file_data drop not null;

alter table public.incident_attachments  drop constraint if exists chk_attachment_file;
alter table public.incident_attachments  add  constraint chk_attachment_file
  check (file_data is not null or file_path is not null);
alter table public.investigation_evidence drop constraint if exists chk_evidence_file;
alter table public.investigation_evidence add  constraint chk_evidence_file
  check (file_data is not null or file_path is not null);

-- 2. Private bucket (2 MB, same types as FILE_TYPES in js/config.js) ----
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('irs-files', 'irs-files', false, 2097152, array[
  'image/jpeg', 'image/png', 'image/gif', 'image/webp', 'application/pdf',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'text/plain'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- 3. Access rules -----------------------------------------------------
create or replace function public.irs_path_id(p_name text) returns bigint
language sql immutable as $$
  select case when split_part(p_name, '/', 2) ~ '^[0-9]{1,18}$'
              then split_part(p_name, '/', 2)::bigint end
$$;

create or replace function public.irs_file_can_read(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select case split_part(p_name, '/', 1)
    when 'evidence' then
      public.irs_role_c() in ('Administrator', 'Supervisor')
      or (public.irs_role_c() = 'Investigator' and public.irs_inv_assigned(public.irs_path_id(p_name)))
    when 'incident'   then public.irs_role_c() is not null
    when 'resolution' then public.irs_role_c() is not null
    else false
  end
$$;

create or replace function public.irs_file_can_write(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select split_part(p_name, '/', 3) <> '' and case split_part(p_name, '/', 1)
    when 'incident'   then public.irs_role_c() in ('Administrator', 'Incident Officer', 'Reporter', 'Supervisor')
    when 'evidence'   then public.irs_role_c() in ('Administrator', 'Supervisor')
                           or (public.irs_role_c() = 'Investigator' and public.irs_inv_assigned(public.irs_path_id(p_name)))
    when 'resolution' then public.irs_role_c() in ('Administrator', 'Investigator', 'Supervisor')
    else false
  end
$$;

drop policy if exists irs_files_select on storage.objects;
create policy irs_files_select on storage.objects for select to authenticated
  using (bucket_id = 'irs-files' and public.irs_file_can_read(name));

drop policy if exists irs_files_insert on storage.objects;
create policy irs_files_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'irs-files' and public.irs_file_can_write(name));

-- No update or delete policy on purpose: uploaded files cannot be replaced or removed from the browser.
-- Remove orphans (an upload whose database row failed) from Supabase -> Storage when needed.
