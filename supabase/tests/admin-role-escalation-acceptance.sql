-- Tenant ADMIN must not be able to promote itself to SUPER_ADMIN.
-- Development/staging only; transaction rolls back.
begin;
select set_config(
  'request.jwt.claim.sub',
  (select p.id::text from public.profiles p join public.roles r on r.id=p.role_id where p.active and r.code='ADMIN' order by p.created_at limit 1),
  true
);
select set_config(
  'request.jwt.claims',
  json_build_object('sub',current_setting('request.jwt.claim.sub'),'role','authenticated')::text,
  true
);
set local role authenticated;
do $$
begin
  begin
    perform public.nexus_admin_update_user_access(auth.uid(),'SUPER_ADMIN',true);
    raise exception 'TEST FAILED: tenant ADMIN unexpectedly granted SUPER_ADMIN';
  exception when others then
    if position('Tenant administrator cannot grant SUPER_ADMIN' in sqlerrm)=0 then
      raise;
    end if;
  end;
end;
$$;
select
  r.code as actor_role_after_attempt,
  has_function_privilege('anon','public.nexus_admin_update_user_access(uuid,text,boolean)','execute') as anon_can_change_roles
from public.profiles p join public.roles r on r.id=p.role_id
where p.id=auth.uid();
rollback;
