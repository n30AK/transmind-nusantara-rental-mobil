-- Reporting view / cross-tenant isolation acceptance test. Development only.
-- Synthetic tenant fixtures are rolled back.
begin;
do $$
declare
  v_org_a uuid;
  v_org_b uuid;
  v_admin uuid;
  v_vehicle_type uuid;
  v_partner uuid;
  v_customer uuid;
  v_unit uuid;
  v_booking uuid;
  v_prospect uuid;
begin
  select id into v_org_a from public.organizations where active order by created_at limit 1;
  select id into v_admin from public.profiles where organization_id=v_org_a and active order by created_at limit 1;
  select id into v_vehicle_type from public.vehicle_types where active order by sort_order limit 1;
  if v_org_a is null or v_admin is null or v_vehicle_type is null then
    raise exception 'Reporting RLS acceptance prerequisites missing';
  end if;

  insert into public.organizations(name,organization_type,active)
  values('QA Reporting Tenant '||substr(gen_random_uuid()::text,1,8),'company',true)
  returning id into v_org_b;

  insert into public.partners(organization_id,partner_code,name)
  values(v_org_b,'QA-RPT-P-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),'QA Reporting Partner')
  returning id into v_partner;

  insert into public.customers(organization_id,customer_code,full_name,phone,customer_type,status)
  values(v_org_b,'QA-RPT-C-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),'QA Reporting Customer','6289000000001','INDIVIDUAL','ACTIVE')
  returning id into v_customer;

  insert into public.vehicle_units(organization_id,vehicle_type_id,partner_id,source_type,unit_code,status)
  values(v_org_b,v_vehicle_type,v_partner,'PARTNER','QA-RPT-U-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),'AVAILABLE')
  returning id into v_unit;

  insert into public.bookings(organization_id,customer_name,customer_phone,vehicle_type_id,vehicle_unit_id,service,start_date,end_date,area,status)
  values(v_org_b,'QA Reporting Customer','6289000000001',v_vehicle_type,v_unit,'lepas kunci',current_date,current_date+1,'QA Reporting','PENDING')
  returning id into v_booking;

  insert into public.growth_prospects(organization_id,name,industry,location,source_platform,signal_type,signal_summary)
  values(v_org_b,'QA Reporting Prospect','QA','Staging','QA','QA_SIGNAL','synthetic test')
  returning id into v_prospect;

  insert into public.growth_touchpoints(organization_id,platform,touchpoint_type,source,medium,campaign)
  values(v_org_b,'QA_PLATFORM','QA_TOUCH','QA_ONLY','test','qa_reporting_isolation');

  insert into public.growth_platform_sources(organization_id,platform,source_type,source_name,status,capability)
  values(v_org_b,'QA_PLATFORM','QA_SOURCE','QA Reporting Platform','PLANNED','test');

  insert into public.audit_log(organization_id,actor_user_id,action,entity_type,entity_id,new_data)
  values(v_org_b,v_admin,'QA_REPORTING_ISOLATION','QA',v_booking,'{"synthetic":true}'::jsonb);

  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',v_admin::text,'role','authenticated')::text,true);
  perform set_config('test.reporting_booking_code',(select booking_code from public.bookings where id=v_booking),true);
  perform set_config('test.reporting_customer_code',(select customer_code from public.customers where id=v_customer),true);
  perform set_config('test.reporting_unit_code',(select unit_code from public.vehicle_units where id=v_unit),true);
  perform set_config('test.reporting_partner_code',(select partner_code from public.partners where id=v_partner),true);
  perform set_config('test.reporting_prospect_name','QA Reporting Prospect',true);
  perform set_config('test.reporting_booking_id',v_booking::text,true);
  perform set_config('test.reporting_unit_id',v_unit::text,true);
end;
$$;

set local role authenticated;
with cross_tenant_transition as (
  select * from public.nexus_transition_booking(current_setting('test.reporting_booking_id')::uuid,'CONFIRMED')
),
cross_tenant_assignment as (
  select * from public.nexus_assign_booking_unit(current_setting('test.reporting_booking_id')::uuid,current_setting('test.reporting_unit_id')::uuid)
)
select
  (select success from cross_tenant_transition) as cross_tenant_booking_transition_succeeded,
  (select success from cross_tenant_assignment) as cross_tenant_booking_assignment_succeeded,
  has_function_privilege('authenticated','public.nexus_autoroute_growth_sales_for_org(uuid)','execute') as auth_can_run_cross_org_autoroute,
  has_function_privilege('service_role','public.nexus_autoroute_growth_sales_for_org(uuid)','execute') as service_can_run_cross_org_autoroute,
  has_function_privilege('authenticated','public.nexus_build_growth_sales_actions()','execute') as auth_can_run_global_growth_builder,
  public.has_permission('booking.view') as can_view_bookings,
  public.has_permission('customer.view') as can_view_customers,
  public.has_permission('fleet.view') as can_view_fleet,
  public.has_permission('partner.view') as can_view_partners,
  public.has_permission('bi.view') as can_view_bi,
  public.has_permission('audit.view') as can_view_audit,
  (select count(*) from public.nexus_console_bookings where booking_code=current_setting('test.reporting_booking_code')) as cross_tenant_booking_rows,
  (select count(*) from public.nexus_console_booking_360 where booking_code=current_setting('test.reporting_booking_code')) as cross_tenant_booking_360_rows,
  (select count(*) from public.nexus_console_customers where customer_code=current_setting('test.reporting_customer_code')) as cross_tenant_customer_rows,
  (select count(*) from public.nexus_console_customer_360 where customer_code=current_setting('test.reporting_customer_code')) as cross_tenant_customer_360_rows,
  (select count(*) from public.nexus_console_fleet where unit_code=current_setting('test.reporting_unit_code')) as cross_tenant_fleet_rows,
  (select count(*) from public.available_vehicle_inventory where unit_code=current_setting('test.reporting_unit_code')) as cross_tenant_available_inventory_rows,
  (select count(*) from public.nexus_console_partners where partner_code=current_setting('test.reporting_partner_code')) as cross_tenant_partner_rows,
  (select count(*) from public.nexus_growth_intelligence where name=current_setting('test.reporting_prospect_name')) as cross_tenant_growth_prospect_rows,
  (select count(*) from public.nexus_growth_attribution_summary where campaign='qa_reporting_isolation') as cross_tenant_growth_touchpoint_rows,
  (select count(*) from public.nexus_growth_platform_overview where source_name='QA Reporting Platform') as cross_tenant_growth_platform_rows,
  (select count(*) from public.nexus_console_audit where action='QA_REPORTING_ISOLATION') as cross_tenant_audit_rows,
  (select count(*) from public.nexus_recent_activity where label=current_setting('test.reporting_booking_code')) as cross_tenant_recent_activity_rows,
  (select bookings_total from public.nexus_dashboard_summary limit 1) = (select count(*) from public.bookings) as dashboard_booking_count_matches_rls,
  (select coalesce(sum(total),0) from public.nexus_booking_pipeline) = (select count(*) from public.bookings) as booking_pipeline_count_matches_rls,
  (select fleet_total from public.nexus_fleet_bi limit 1) = (select count(*) from public.vehicle_units where organization_id=public.current_organization_id()) as fleet_bi_count_matches_tenant;

rollback;
