-- Tenant isolation acceptance checks. Development/staging only.
-- The transaction is rolled back so no fixture organization or lead persists.
begin;

do $$
declare
  v_org_a uuid;
  v_org_b uuid;
  v_admin uuid;
  v_lead_a uuid;
  v_lead_b uuid;
begin
  select id into v_org_a from public.organizations where active order by created_at limit 1;
  select id into v_admin from public.profiles where organization_id=v_org_a and active order by created_at limit 1;
  if v_org_a is null or v_admin is null then raise exception 'RLS acceptance prerequisites missing'; end if;

  insert into public.organizations(name,organization_type,active)
  values('QA Isolated Tenant '||substr(gen_random_uuid()::text,1,8),'company',true)
  returning id into v_org_b;

  insert into public.customer_care_leads(organization_id,name,phone,consent_status,status,source)
  values(v_org_a,'QA Tenant A','6281111111111','granted','open','acceptance_test')
  returning id into v_lead_a;
  insert into public.customer_care_leads(organization_id,name,phone,consent_status,status,source)
  values(v_org_b,'QA Tenant B','6282222222222','granted','open','acceptance_test')
  returning id into v_lead_b;

  insert into public.ar_invoices(organization_id,invoice_number,invoice_date,subtotal,tax_amount,total_amount,paid_amount,status,notes)
  values(v_org_b,'QA-AR-ISOLATION-'||replace(gen_random_uuid()::text,'-',''),current_date,100000,0,100000,0,'ISSUED','TEST ONLY - rollback');
  insert into public.ap_bills(organization_id,bill_number,bill_date,subtotal,tax_amount,total_amount,paid_amount,status,notes)
  values(v_org_b,'QA-AP-ISOLATION-'||replace(gen_random_uuid()::text,'-',''),current_date,50000,0,50000,0,'RECEIVED','TEST ONLY - rollback');

  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',v_admin::text,'role','authenticated')::text,true);
end;
$$;

set local role authenticated;

select
  public.current_organization_id() as resolved_organization,
  public.has_permission('admin.manage') as admin_permission,
  (select count(*) from public.customer_care_leads where name='QA Tenant A') as own_tenant_rows,
  (select count(*) from public.customer_care_leads where name='QA Tenant B') as other_tenant_rows,
  (select count(*) from public.accounts_receivable_summary where outstanding_amount=100000) as cross_tenant_ar_rows,
  (select count(*) from public.accounts_payable_summary where outstanding_amount=50000) as cross_tenant_ap_rows;

with blocked_update as (
  update public.customer_care_leads
     set status='paused'
   where name='QA Tenant B'
  returning id
)
select count(*) as cross_tenant_updates from blocked_update;

reset role;

select
  has_table_privilege('anon','public.customer_care_leads','select') as anon_can_read_customer_care,
  has_function_privilege('anon','public.process_customer_care_followups()','execute') as anon_can_run_scheduler;

rollback;
