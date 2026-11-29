-- TransMind customer-care access hardening.
-- This migration narrows broad authenticated access to administrators.
-- IMPORTANT: these legacy tables do not carry tenant_id. This is a containment
-- step, NOT a substitute for tenant-scoped RLS and must not be described as
-- cross-tenant isolation. Tenant scoping remains a release blocker.
begin;

-- Remove the permissive policies introduced by the initial customer-care
-- migrations. Admin permission is checked in PostgreSQL on every request.
drop policy if exists customer_care_memory_authenticated_select on public.customer_care_memory;
drop policy if exists customer_care_memory_authenticated_write on public.customer_care_memory;
create policy customer_care_memory_admin_only
  on public.customer_care_memory
  for all to authenticated
  using (coalesce(public.has_permission('admin.manage'), false))
  with check (coalesce(public.has_permission('admin.manage'), false));

drop policy if exists customer_care_leads_authenticated on public.customer_care_leads;
create policy customer_care_leads_admin_only
  on public.customer_care_leads
  for all to authenticated
  using (coalesce(public.has_permission('admin.manage'), false))
  with check (coalesce(public.has_permission('admin.manage'), false));

drop policy if exists customer_care_followup_authenticated on public.customer_care_followup_queue;
create policy customer_care_followup_admin_only
  on public.customer_care_followup_queue
  for all to authenticated
  using (coalesce(public.has_permission('admin.manage'), false))
  with check (coalesce(public.has_permission('admin.manage'), false));

drop policy if exists customer_care_learning_authenticated on public.customer_care_learning;
create policy customer_care_learning_admin_only
  on public.customer_care_learning
  for all to authenticated
  using (coalesce(public.has_permission('admin.manage'), false))
  with check (coalesce(public.has_permission('admin.manage'), false));

-- Anonymous browser clients must not receive direct table privileges.
revoke all on table
  public.customer_care_memory,
  public.customer_care_leads,
  public.customer_care_followup_queue,
  public.customer_care_learning
from anon;

-- Keep authenticated table privileges subject to the administrator-only RLS
-- policies above. Service-role operations remain server-side only.
grant select, insert, update, delete on table
  public.customer_care_memory,
  public.customer_care_leads,
  public.customer_care_followup_queue,
  public.customer_care_learning
to authenticated;

-- The scheduler is invoked by pg_cron. Do not expose its state-changing
-- function as an RPC callable by arbitrary browser sessions.
revoke execute on function public.process_customer_care_followups() from public, anon, authenticated;
grant execute on function public.process_customer_care_followups() to service_role;

commit;
