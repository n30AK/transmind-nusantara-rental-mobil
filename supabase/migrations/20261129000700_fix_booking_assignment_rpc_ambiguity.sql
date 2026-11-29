-- Correctly qualify return-column names in the tenant-scoped booking assignment RPC.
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
    where x.organization_id=v_org and x.id<>b.id and x.vehicle_unit_id=u.id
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
  update public.bookings set vehicle_unit_id=u.id,source_type=u.source_type,status=newst,updated_at=now()
   where id=b.id and organization_id=v_org;
  if not found then raise exception 'Booking assignment lost tenant scope'; end if;
  insert into public.audit_log(organization_id,actor_user_id,action,entity_type,entity_id,old_data,new_data,created_at)
  values(v_org,auth.uid(),'BOOKING_UNIT_ASSIGN','booking',b.id,to_jsonb(b),
    jsonb_build_object('vehicle_unit_id',u.id,'unit_code',u.unit_code,'source_type',u.source_type,'status',newst),now());
  if public.has_permission('workflow.manage') then perform public.nexus_sync_booking_workflow(b.id); end if;
  return query select true,b.id,b.booking_code,u.id,u.unit_code,u.source_type,oldst,newst,'Vehicle berhasil di-assignment'::text;
end;
$$;
