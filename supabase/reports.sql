-- =====================================================================
-- Incident Reporting System: server-side dashboard numbers (Lab 45, Lab 56)
-- Run AFTER schema.sql. Safe to re-run.
--
-- irs_dashboard(p_today) does the counting inside Postgres and returns one small
-- JSON document, so Home and Dashboard no longer download whole tables.
-- It runs with the caller's rights (security invoker), so row-level security still applies.
-- p_today is passed by the browser so "overdue" uses the user's own calendar date.
-- =====================================================================
create index if not exists idx_actions_incident_status on public.actions (incident_id, status);
create index if not exists idx_inv_incident            on public.investigations (incident_id);

create or replace function public.irs_dashboard(p_today date default current_date)
returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'total',          (select count(*) from incidents),
    'by_status',      (select coalesce(jsonb_object_agg(status, c), '{}'::jsonb)
                         from (select status, count(*) c from incidents group by status) s),
    'pending_actions',(select count(*) from actions where status not in ('Completed', 'Verified')),
    'overdue_actions',(select count(*) from actions
                        where due_date < p_today and status not in ('Completed', 'Verified')),
    -- Home page counts only actions on incidents that are still open or under investigation
    'overdue_active', (select count(*) from actions a join incidents i on i.id = a.incident_id
                        where a.due_date < p_today and a.status not in ('Completed', 'Verified')
                          and i.status not in ('Resolved', 'Closed')),
    'investigations_total', (select count(*) from investigations),
    'actions_total',        (select count(*) from actions),
    'by_category',    (select coalesce(jsonb_agg(jsonb_build_array(n, c) order by c desc, n), '[]'::jsonb)
                         from (select coalesce(ic.name, '—') n, count(*) c
                                 from incidents i left join incident_categories ic on ic.id = i.category_id
                                group by 1) x),
    'by_type',        (select coalesce(jsonb_agg(jsonb_build_array(n, c) order by c desc, n), '[]'::jsonb)
                         from (select coalesce(t.name, '—') n, count(*) c
                                 from incidents i left join incident_types t on t.id = i.type_id
                                group by 1) x),
    'by_location',    (select coalesce(jsonb_agg(jsonb_build_array(n, c) order by c desc, n), '[]'::jsonb)
                         from (select coalesce(l.name, '—') n, count(*) c
                                 from incidents i left join locations l on l.id = i.location_id
                                group by 1) x),
    'by_severity',    (select coalesce(jsonb_agg(jsonb_build_array(severity, c) order by c desc, severity), '[]'::jsonb)
                         from (select severity, count(*) c from incidents group by severity) x),
    'by_investigation_status',
                      (select coalesce(jsonb_agg(jsonb_build_array(status, c) order by c desc, status), '[]'::jsonb)
                         from (select status, count(*) c from investigations group by status) x),
    'trend',          (select coalesce(jsonb_agg(jsonb_build_array(m, c) order by m), '[]'::jsonb)
                         from (select m, c from (select to_char(incident_date, 'YYYY-MM') m, count(*) c
                                                   from incidents group by 1 order by 1 desc limit 12) t) x),
    'latest',         (select coalesce(jsonb_agg(to_jsonb(r) order by r.id desc), '[]'::jsonb)
                         from (select i.id, i.incident_no, i.incident_date, i.severity, i.status,
                                      l.name as location
                                 from incidents i left join locations l on l.id = i.location_id
                                order by i.id desc limit 5) r)
  )
$$;

grant execute on function public.irs_dashboard(date) to authenticated;
revoke execute on function public.irs_dashboard(date) from anon;

-- Quick check (SQL Editor): select public.irs_dashboard();
-- Timing:                   explain analyze select public.irs_dashboard();
