-- Remove SECURITY DEFINER view bypasses and close cross-tenant read paths.
-- Applied to development/staging only; review production data/permissions before rollout.

-- Make all existing reporting/console views obey the caller's base-table grants and RLS.
alter view public.available_vehicle_inventory set (security_invoker = true);
alter view public.nexus_booking_pipeline set (security_invoker = true);
alter view public.nexus_business_daily set (security_invoker = true);
alter view public.nexus_business_report set (security_invoker = true);
alter view public.nexus_console_audit set (security_invoker = true);
alter view public.nexus_console_booking_360 set (security_invoker = true);
alter view public.nexus_console_bookings set (security_invoker = true);
alter view public.nexus_console_customer_360 set (security_invoker = true);
alter view public.nexus_console_customers set (security_invoker = true);
alter view public.nexus_console_daily_business set (security_invoker = true);
alter view public.nexus_console_fleet set (security_invoker = true);
alter view public.nexus_console_forecast set (security_invoker = true);
alter view public.nexus_console_partners set (security_invoker = true);
alter view public.nexus_console_workflow set (security_invoker = true);
alter view public.nexus_console_workflow_queue set (security_invoker = true);
alter view public.nexus_dashboard_summary set (security_invoker = true);
alter view public.nexus_fleet_assignment_candidates set (security_invoker = true);
alter view public.nexus_fleet_bi set (security_invoker = true);
alter view public.nexus_fleet_status set (security_invoker = true);
alter view public.nexus_forecast set (security_invoker = true);
alter view public.nexus_growth_attribution_summary set (security_invoker = true);
alter view public.nexus_growth_intelligence set (security_invoker = true);
alter view public.nexus_growth_platform_overview set (security_invoker = true);
alter view public.nexus_module_access set (security_invoker = true);
alter view public.nexus_recent_activity set (security_invoker = true);
alter view public.nexus_sales_funnel set (security_invoker = true);

-- No view in this group is intended as an anonymous API.
revoke all on public.available_vehicle_inventory,
  public.nexus_booking_pipeline,
  public.nexus_business_daily,
  public.nexus_business_report,
  public.nexus_console_audit,
  public.nexus_console_booking_360,
  public.nexus_console_bookings,
  public.nexus_console_customer_360,
  public.nexus_console_customers,
  public.nexus_console_daily_business,
  public.nexus_console_fleet,
  public.nexus_console_forecast,
  public.nexus_console_partners,
  public.nexus_console_workflow,
  public.nexus_console_workflow_queue,
  public.nexus_dashboard_summary,
  public.nexus_fleet_assignment_candidates,
  public.nexus_fleet_bi,
  public.nexus_fleet_status,
  public.nexus_forecast,
  public.nexus_growth_attribution_summary,
  public.nexus_growth_intelligence,
  public.nexus_growth_platform_overview,
  public.nexus_module_access,
  public.nexus_recent_activity,
  public.nexus_sales_funnel
from anon;

grant select on public.available_vehicle_inventory,
  public.nexus_booking_pipeline,
  public.nexus_business_daily,
  public.nexus_business_report,
  public.nexus_console_audit,
  public.nexus_console_booking_360,
  public.nexus_console_bookings,
  public.nexus_console_customer_360,
  public.nexus_console_customers,
  public.nexus_console_daily_business,
  public.nexus_console_fleet,
  public.nexus_console_forecast,
  public.nexus_console_partners,
  public.nexus_console_workflow,
  public.nexus_console_workflow_queue,
  public.nexus_dashboard_summary,
  public.nexus_fleet_assignment_candidates,
  public.nexus_fleet_bi,
  public.nexus_fleet_status,
  public.nexus_forecast,
  public.nexus_growth_attribution_summary,
  public.nexus_growth_intelligence,
  public.nexus_growth_platform_overview,
  public.nexus_module_access,
  public.nexus_recent_activity,
  public.nexus_sales_funnel
to authenticated;

-- The booking table previously allowed every authenticated organization member to read
-- all organization bookings. Require the explicit booking.view permission for staff.
drop policy if exists "authenticated can view own or organization bookings" on public.bookings;
create policy "authenticated can view own or permitted organization bookings"
on public.bookings for select to authenticated
using (
  customer_user_id = auth.uid()
  or (
    organization_id = (select public.current_organization_id())
    and coalesce((select public.has_permission('booking.view')), false)
  )
);

-- Public availability remains available to anonymous visitors, but authenticated staff
-- must use their tenant-scoped fleet permission rather than the public cross-tenant rule.
drop policy if exists "public can view available vehicle units" on public.vehicle_units;
create policy "anonymous can view available vehicle units"
on public.vehicle_units for select to anon
using (status = 'AVAILABLE');

-- The internal inventory view is tenant-scoped and requires the fleet permission.
create or replace view public.available_vehicle_inventory
with (security_invoker = true)
as
select
  vt.id as vehicle_type_id,
  vt.name as vehicle_type_name,
  vu.id as vehicle_unit_id,
  vu.unit_code,
  vu.source_type,
  vu.organization_id,
  vu.partner_id,
  vu.status
from public.vehicle_units vu
join public.vehicle_types vt on vt.id = vu.vehicle_type_id
where vt.active = true
  and vu.status = 'AVAILABLE'
  and vu.organization_id = public.current_organization_id()
  and public.has_permission('fleet.view');

-- Growth prospect data is tenant-owned; expose it only to authenticated BI readers.
drop policy if exists growth_prospects_tenant_bi_read on public.growth_prospects;
create policy growth_prospects_tenant_bi_read
on public.growth_prospects for select to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('bi.view')), false)
);
revoke all on public.growth_prospects from anon;
grant select on public.growth_prospects to authenticated;
grant all on public.growth_prospects to service_role;

create or replace view public.nexus_growth_intelligence
with (security_invoker = true)
as
select
  gp.id,
  gp.organization_id,
  gp.prospect_type,
  gp.name,
  gp.website_url,
  gp.public_profile_url,
  gp.industry,
  gp.location,
  gp.source_platform,
  gp.source_url,
  gp.signal_type,
  gp.signal_summary,
  gp.prospect_score,
  gp.status,
  gp.recommended_service,
  gp.recommended_action,
  gp.confidence,
  gp.last_analyzed_at,
  gp.created_at
from public.growth_prospects gp
where gp.organization_id = public.current_organization_id()
  and public.has_permission('bi.view');

create or replace view public.nexus_growth_attribution_summary
with (security_invoker = true)
as
select
  platform,
  source,
  medium,
  campaign,
  count(*) as touchpoints,
  min(occurred_at) as first_touch,
  max(occurred_at) as last_touch
from public.growth_touchpoints
where organization_id = public.current_organization_id()
  and public.has_permission('bi.view')
group by platform, source, medium, campaign;

create or replace view public.nexus_growth_platform_overview
with (security_invoker = true)
as
select
  platform,
  source_type,
  source_name,
  status,
  capability,
  official_api,
  notes
from public.growth_platform_sources
where organization_id = public.current_organization_id()
  and public.has_permission('bi.view');

-- Internal growth queues are service-role only; no authenticated/anonymous direct table access.
revoke all on public.growth_action_queue,
  public.growth_agent_runs,
  public.growth_policy_events,
  public.growth_seo_metrics,
  public.growth_signal_events
from anon, authenticated;
grant all on public.growth_action_queue,
  public.growth_agent_runs,
  public.growth_policy_events,
  public.growth_seo_metrics,
  public.growth_signal_events
to service_role;

-- Audit records are readable only by same-tenant users with explicit audit.view permission.
drop policy if exists audit_log_tenant_audit_view on public.audit_log;
create policy audit_log_tenant_audit_view
on public.audit_log for select to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('audit.view')), false)
);
revoke all on public.audit_log from anon;
grant select on public.audit_log to authenticated;
