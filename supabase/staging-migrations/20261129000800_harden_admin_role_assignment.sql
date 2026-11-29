-- Prevent tenant administrators from granting global super-admin access or removing the last owner.
create or replace function public.nexus_admin_update_user_access(
  p_user_id uuid,
  p_role_code text,
  p_active boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
  v_actor_role text;
  v_target_role text;
  v_new_role text := upper(trim(coalesce(p_role_code,'')));
  v_role_id uuid;
  v_active_owners integer := 0;
  v_old jsonb;
  v_new jsonb;
begin
  select p.organization_id,r.code
    into v_org,v_actor_role
    from public.profiles p
    join public.roles r on r.id=p.role_id
   where p.id=auth.uid() and p.active=true;

  if auth.uid() is null or v_org is null or v_actor_role not in ('ADMIN','OWNER','SUPER_ADMIN') then
    raise exception 'Admin privilege required';
  end if;

  if v_new_role = '' then raise exception 'Role wajib dipilih'; end if;
  select r.id into v_role_id from public.roles r where r.code=v_new_role;
  if v_role_id is null then raise exception 'Role tidak ditemukan'; end if;

  if v_actor_role <> 'SUPER_ADMIN' and v_new_role = 'SUPER_ADMIN' then
    raise exception 'Tenant administrator cannot grant SUPER_ADMIN';
  end if;
  if v_actor_role = 'ADMIN' and v_new_role = 'OWNER' then
    raise exception 'Only OWNER or SUPER_ADMIN can assign OWNER';
  end if;

  select r.code into v_target_role
    from public.profiles p
    join public.roles r on r.id=p.role_id
   where p.id=p_user_id and p.organization_id=v_org
   for update of p;
  if not found then raise exception 'User tidak ditemukan dalam organisasi'; end if;

  if p_user_id=auth.uid()
     and (coalesce(p_active,true)=false or v_new_role<>v_actor_role) then
    raise exception 'Pengguna tidak dapat menonaktifkan atau mengubah role sendiri';
  end if;

  if v_target_role='OWNER' and (v_new_role<>'OWNER' or coalesce(p_active,true)=false) then
    select count(*) into v_active_owners
      from public.profiles p
      join public.roles r on r.id=p.role_id
     where p.organization_id=v_org and p.active=true and r.code='OWNER';
    if v_active_owners <= 1 then
      raise exception 'Organisasi harus memiliki minimal satu OWNER aktif';
    end if;
  end if;

  select to_jsonb(p) into v_old
    from public.profiles p where p.id=p_user_id and p.organization_id=v_org;

  update public.profiles
     set role_id=v_role_id,
         active=coalesce(p_active,active),
         updated_at=now()
   where id=p_user_id and organization_id=v_org;

  select to_jsonb(p) into v_new
    from public.profiles p where p.id=p_user_id and p.organization_id=v_org;

  insert into public.audit_log(organization_id,actor_user_id,action,entity_type,entity_id,old_data,new_data,user_agent)
  values(v_org,auth.uid(),'UPDATE','USER_ACCESS',p_user_id,v_old,v_new,'NEXUS_ADMIN');

  return true;
end;
$$;

revoke all on function public.nexus_admin_update_user_access(uuid,text,boolean) from public, anon;
grant execute on function public.nexus_admin_update_user_access(uuid,text,boolean) to authenticated;
