-- Close cross-tenant booking RPC paths and restrict global Growth automation.
-- Development/staging first; production rollout requires a separate reviewed migration window.

create or replace function public.nexus_assign_booking_unit(p_booking_id uuid, p_vehicle_unit_id uuid)
returns table(success boolean, booking_id uuid, booking_code text, vehicle_unit_id uuid, unit_code text, source_type text, old_status text, new_status text, message text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  b record;
  u record;
  oldst text;
  newst text;
  v_org uuid := public.current_organization_id();
begin
  if auth.uid() is null or not coalesce(public.has_permission('fleet.manage'),false) or v_org is null then
    return query select false,p_booking_id,null::text,p_vehicle_unit_id,null::text,null::text,null::text,null::text,'Permission denied'::text;
    return;
  end if;

  select src.id,src.booking_code,src.organization_id,src.vehicle_type_id,src.status,
         src.start_at,src.end_at,src.buffer_minutes,src.vehicle_unit_id
    into b
    from public.bookings src
   where src.id=p_booking_id and src.organization_id=v_org
   for update;
  if not found then
    return query select false,p_booking_id,null::text,p_vehicle_unit_id,null::text,null::text,null::text,null::text,'Booking not found in current organization'::text;
    return;
  end if;
  if b.status in ('COMPLETED','CANCELLED','RUNNING') then
    return query select false,b.id,b.booking_code,p_vehicle_unit_id,null::text,null::text,b.status,b.status,'Booking tidak dapat di-assignment pada status ini'::text;
    return;
  end if;

  select unit.id,unit.unit_code,unit.vehicle_type_id,unit.organization_id,unit.partner_id,unit.source_type,unit.status
    into u
    from public.vehicle_units unit
   where unit.id=p_vehicle_unit_id and unit.organization_id=v_org
   for update;
  if not found then
    return query select false,b.id,b.booking_code,p_vehicle_unit_id,null::text,null::text,b.status,b.status,'Vehicle unit not found in current organization'::text;
    return;
  end if;
  if u.vehicle_type_id <> b.vehicle_type_id then
    return query select false,b.id,b.booking_code,u.id,u.unit_code,u.source_type,b.status,b.status,'Vehicle type tidak cocok dengan booking'::text;
    return;
  end if;
  if u.status <> 'AVAILABLE' then
    return query select false,b.id,b.booking_code,u.id,u.unit_code,u.source_type,b.status,b.status,'Vehicle unit tidak AVAILABLE'::text;
    return;
  end if;
  if exists(
    select 1 from public.bookings x
    where x.organization_id=v_org
      and x.id<>b.id
      and x.vehicle_unit_id=u.id
      and x.status in ('CONFIRMED','WAITING_ASSIGNMENT','ASSIGNED','RUNNING')
      and x.start_at is not null and x.end_at is not null
      and b.start_at is not null and b.end_at is not null
      and x.start_at < b.end_at + make_interval(mins=>b.buffer_minutes)
      and x.end_at > b.start_at - make_interval(mins=>b.buffer_minutes)
  ) then
    return query select false,b.id,b.booking_code,u.id,u.unit_code,u.source_type,b.status,b.status,'Vehicle unit bentrok dengan booking lain'::text;
    return;
  end if;

  oldst:=b.status;
  newst:=case when b.status='WAITING_ASSIGNMENT' then 'ASSIGNED' else b.status end;
  update public.bookings
     set vehicle_unit_id=u.id,source_type=u.source_type,status=newst,updated_at=now()
   where id=b.id and organization_id=v_org;
  if not found then raise exception 'Booking assignment lost tenant scope'; end if;

  insert into public.audit_log(organization_id,actor_user_id,action,entity_type,entity_id,old_data,new_data,created_at)
  values(v_org,auth.uid(),'BOOKING_UNIT_ASSIGN','booking',b.id,to_jsonb(b),
    jsonb_build_object('vehicle_unit_id',u.id,'unit_code',u.unit_code,'source_type',u.source_type,'status',newst),now());
  if public.has_permission('workflow.manage') then perform public.nexus_sync_booking_workflow(b.id); end if;
  return query select true,b.id,b.booking_code,u.id,u.unit_code,u.source_type,oldst,newst,'Vehicle berhasil di-assignment'::text;
end;
$$;

create or replace function public.nexus_transition_booking(p_booking_id uuid, p_new_status text)
returns table(success boolean, booking_id uuid, old_status text, new_status text, message text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  b record;
  oldst text;
  v_org uuid := public.current_organization_id();
begin
  if auth.uid() is null or not coalesce(public.has_permission('booking.manage'),false) or v_org is null then
    return query select false,p_booking_id,null::text,null::text,'Permission denied'::text;
    return;
  end if;
  if p_new_status is null or p_new_status not in ('CONFIRMED','WAITING_ASSIGNMENT','ASSIGNED','RUNNING','COMPLETED','CANCELLED') then
    return query select false,p_booking_id,null::text,null::text,'Invalid status'::text;
    return;
  end if;

  select * into b
    from public.bookings
   where id=p_booking_id and organization_id=v_org
   for update;
  if not found then
    return query select false,p_booking_id,null::text,null::text,'Booking not found in current organization'::text;
    return;
  end if;
  oldst:=b.status;
  if oldst in ('COMPLETED','CANCELLED') then
    return query select false,b.id,oldst,oldst,'Booking sudah terminal'::text;
    return;
  end if;
  if p_new_status in ('ASSIGNED','RUNNING') and b.vehicle_unit_id is null then
    return query select false,b.id,oldst,oldst,'Vehicle unit wajib tersedia'::text;
    return;
  end if;

  update public.bookings set status=p_new_status,updated_at=now()
   where id=b.id and organization_id=v_org;
  if not found then raise exception 'Booking transition lost tenant scope'; end if;
  insert into public.audit_log(organization_id,actor_user_id,action,entity_type,entity_id,old_data,new_data,created_at)
  values(v_org,auth.uid(),'BOOKING_STATUS_CHANGE','booking',b.id,to_jsonb(b),jsonb_build_object('status',p_new_status),now());
  if public.has_permission('workflow.manage') then perform public.nexus_sync_booking_workflow(b.id); end if;
  return query select true,b.id,oldst,p_new_status,'Booking status berhasil diperbarui'::text;
end;
$$;

create or replace function public.nexus_autoroute_growth_sales(p_action_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid := public.current_organization_id();
  v_action public.growth_action_queue%rowtype;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_permission('admin.manage'),false) then
    raise exception 'Permission admin.manage required';
  end if;
  select * into v_action from public.growth_action_queue
   where id=p_action_id and organization_id=v_org;
  if not found then return jsonb_build_object('ok',false,'reason','action_not_found'); end if;
  return public.nexus_autoroute_growth_sales_for_org(p_action_id);
end;
$$;

create or replace function public.nexus_generate_growth_actions()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid := public.current_organization_id();
  p record;
  n integer := 0;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_permission('admin.manage'),false) then
    raise exception 'Permission admin.manage required';
  end if;
  for p in
    select * from public.growth_prospects
    where organization_id=v_org and prospect_score>=75
  loop
    insert into public.growth_action_queue(organization_id,action_type,priority,title,description,source_type,source_id,recommended_for,status)
    select v_org,'PROSPECT_FOLLOWUP',
      case when p.prospect_score>=90 then 'URGENT' else 'HIGH' end,
      'Follow up prospect: '||coalesce(p.name,'Unknown'),
      coalesce(p.recommended_action,'Validasi kebutuhan dan siapkan penawaran.'),
      'GROWTH_PROSPECT',p.id,now(),'OPEN'
    where not exists(
      select 1 from public.growth_action_queue a
      where a.organization_id=v_org and a.source_type='GROWTH_PROSPECT'
        and a.source_id=p.id and a.status in ('OPEN','IN_PROGRESS')
    );
    if found then n:=n+1; end if;
  end loop;
  return jsonb_build_object('created_actions',n);
end;
$$;

create or replace function public.nexus_promote_growth_actions()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid := public.current_organization_id();
  v_count integer := 0;
  r record;
  v_priority text;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_permission('admin.manage'),false) then
    raise exception 'Permission admin.manage required';
  end if;
  for r in
    select gp.id,gp.name,gp.prospect_score,gp.recommended_service,gp.recommended_action,gp.signal_summary,gp.location
    from public.growth_prospects gp
    where gp.organization_id=v_org
      and gp.status in ('NEW','QUALIFIED')
      and gp.prospect_score>=75
      and not exists (
        select 1 from public.growth_action_queue aq
        where aq.organization_id=v_org and aq.source_type='PROSPECT'
          and aq.source_id=gp.id and aq.status in ('OPEN','IN_PROGRESS')
      )
    order by gp.prospect_score desc,gp.created_at asc
    limit 50
  loop
    v_priority:=case when r.prospect_score>=90 then 'URGENT' else 'HIGH' end;
    insert into public.growth_action_queue
      (organization_id,action_type,priority,title,description,source_type,source_id,recommended_for,status)
    values
      (v_org,'SALES_OUTREACH',v_priority,'Follow up prospect: '||coalesce(r.name,'Unknown prospect'),
       'Score '||r.prospect_score||'/100. '||coalesce(r.recommended_action,'Sales follow-up')||'. '||
       coalesce(r.signal_summary,'')||case when r.location is not null then ' Location: '||r.location else '' end,
       'PROSPECT',r.id,now(),'OPEN')
    on conflict do nothing;
    insert into public.workflow_tasks
      (organization_id,task_type,entity_type,entity_id,priority,status,title,description,due_at)
    select v_org,'SALES_FOLLOW_UP','GROWTH_PROSPECT',r.id,v_priority,'OPEN',
      'Follow up: '||coalesce(r.name,'Unknown prospect'),
      'Growth prospect score '||r.prospect_score||'/100. Service: '||coalesce(r.recommended_service,'Rental Mobil')||'. '||coalesce(r.signal_summary,''),
      case when r.prospect_score>=90 then now() else now()+interval '24 hours' end
    where not exists(
      select 1 from public.workflow_tasks wt
      where wt.organization_id=v_org and wt.entity_type='GROWTH_PROSPECT'
        and wt.entity_id=r.id and wt.status in ('OPEN','IN_PROGRESS')
    );
    v_count:=v_count+1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.nexus_growth_discovery_snapshot()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_org uuid := public.current_organization_id();
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_permission('bi.view'),false) then
    raise exception 'Permission bi.view required';
  end if;
  return jsonb_build_object(
    'queries',(select count(*) from public.growth_discovery_queries where organization_id=v_org and status<>'PAUSED'),
    'prospects',(select count(*) from public.growth_prospects where organization_id=v_org),
    'priority_prospects',(select count(*) from public.growth_prospects where organization_id=v_org and prospect_score>=75),
    'open_actions',(select count(*) from public.growth_action_queue where organization_id=v_org and status='OPEN'),
    'opportunities',(select count(*) from public.growth_opportunities where organization_id=v_org and status<>'DISMISSED')
  );
end;
$$;

create or replace function public.nexus_growth_signal_to_prospect(p_signal_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s record;
  v_prospect_id uuid;
  v_score integer;
  v_org uuid := public.current_organization_id();
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_permission('admin.manage'),false) then
    raise exception 'Permission admin.manage required';
  end if;
  select * into s from public.growth_signal_events
   where id=p_signal_id and organization_id=v_org;
  if not found then raise exception 'Signal not found in current organization'; end if;
  v_score:=public.nexus_growth_score_prospect(
    coalesce((s.payload->>'need_score')::int,0),
    coalesce((s.payload->>'location_score')::int,0),
    coalesce((s.payload->>'company_score')::int,0),
    coalesce((s.payload->>'volume_score')::int,0),
    coalesce((s.payload->>'timing_score')::int,0),
    coalesce((s.payload->>'service_score')::int,0),
    coalesce((s.payload->>'relationship_score')::int,0)
  );
  insert into public.growth_prospects(
    organization_id,prospect_type,name,website_url,public_profile_url,industry,location,
    source_platform,source_url,signal_type,signal_summary,signal_detected_at,prospect_score,
    status,recommended_service,recommended_action,confidence,last_analyzed_at
  )
  values(
    v_org,coalesce(s.payload->>'prospect_type','BUSINESS'),coalesce(s.payload->>'name',s.title,'Unnamed prospect'),
    s.payload->>'website_url',s.payload->>'public_profile_url',s.payload->>'industry',s.payload->>'location',
    s.source_platform,s.source_url,s.signal_type,s.summary,s.detected_at,v_score,'NEW',
    coalesce(s.payload->>'recommended_service','Rental Mobil'),
    case when v_score>=90 then 'Prioritize immediate sales outreach'
         when v_score>=75 then 'Create sales follow-up task'
         when v_score>=55 then 'Nurture and monitor' else 'Observe' end,
    coalesce(s.confidence,50),now()
  )
  returning id into v_prospect_id;
  return v_prospect_id;
end;
$$;

-- Cross-organization workers are internal automation only.
revoke all on function public.nexus_autoroute_growth_sales_for_org(uuid) from public, anon, authenticated;
revoke all on function public.nexus_build_growth_sales_actions() from public, anon, authenticated;
revoke all on function public.nexus_growth_sales_autopilot_tick() from public, anon, authenticated;
revoke all on function public.nexus_run_growth_sales_autopilot() from public, anon, authenticated;
grant execute on function public.nexus_autoroute_growth_sales_for_org(uuid) to service_role;
grant execute on function public.nexus_build_growth_sales_actions() to service_role;
grant execute on function public.nexus_growth_sales_autopilot_tick() to service_role;
grant execute on function public.nexus_run_growth_sales_autopilot() to service_role;

-- Tenant-scoped manual actions are authenticated and permission-gated.
revoke all on function public.nexus_assign_booking_unit(uuid,uuid) from public, anon;
revoke all on function public.nexus_transition_booking(uuid,text) from public, anon;
revoke all on function public.nexus_autoroute_growth_sales(uuid) from public, anon;
revoke all on function public.nexus_generate_growth_actions() from public, anon;
revoke all on function public.nexus_promote_growth_actions() from public, anon;
revoke all on function public.nexus_growth_discovery_snapshot() from public, anon;
revoke all on function public.nexus_growth_signal_to_prospect(uuid) from public, anon;
grant execute on function public.nexus_assign_booking_unit(uuid,uuid) to authenticated;
grant execute on function public.nexus_transition_booking(uuid,text) to authenticated;
grant execute on function public.nexus_autoroute_growth_sales(uuid) to authenticated;
grant execute on function public.nexus_generate_growth_actions() to authenticated;
grant execute on function public.nexus_promote_growth_actions() to authenticated;
grant execute on function public.nexus_growth_discovery_snapshot() to authenticated;
grant execute on function public.nexus_growth_signal_to_prospect(uuid) to authenticated;
