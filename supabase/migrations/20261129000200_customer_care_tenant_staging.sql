-- Tenant-scoped Customer Care foundation for isolated development/staging.
-- No production backfill or data copy is performed by this migration.

create unique index if not exists customers_id_organization_id_uq
  on public.customers (id, organization_id);

create table if not exists public.customer_care_leads (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  customer_id uuid null,
  session_id text,
  name text not null check (length(btrim(name)) between 1 and 120),
  phone text not null check (length(regexp_replace(phone, '[^0-9]', '', 'g')) between 9 and 16),
  consent_status text not null default 'granted'
    check (consent_status in ('granted','revoked','unknown')),
  source text not null default 'website_ai',
  stage text not null default 'new',
  intent text,
  quote_value numeric(14,2) check (quote_value is null or quote_value >= 0),
  status text not null default 'open'
    check (status in ('open','booked','lost','paused','do_not_contact')),
  human_required boolean not null default false,
  human_reason text,
  last_activity_at timestamptz not null default now(),
  next_followup_at timestamptz,
  followup_stage text not null default '30m',
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (customer_id, organization_id)
    references public.customers (id, organization_id) on delete set null
);
create index if not exists customer_care_leads_org_status_idx
  on public.customer_care_leads (organization_id, status, created_at desc);
create index if not exists customer_care_leads_org_phone_idx
  on public.customer_care_leads (organization_id, phone);
create index if not exists customer_care_leads_due_idx
  on public.customer_care_leads (organization_id, next_followup_at)
  where status = 'open';

create table if not exists public.customer_care_followup_queue (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  lead_id uuid not null,
  stage text not null,
  scheduled_at timestamptz not null,
  channel text not null default 'whatsapp'
    check (channel in ('whatsapp','email','internal')),
  message_body text not null check (length(message_body) <= 4000),
  status text not null default 'queued'
    check (status in ('queued','admin_ready','sent','delivered','read','failed','cancelled')),
  requires_human boolean not null default false,
  attempted_at timestamptz,
  outcome text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (organization_id, lead_id, stage),
  foreign key (organization_id, lead_id)
    references public.customer_care_leads (organization_id, id) on delete cascade
);
create index if not exists customer_care_followup_org_due_idx
  on public.customer_care_followup_queue (organization_id, status, scheduled_at);

create table if not exists public.customer_care_learning (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  lead_id uuid,
  session_id text,
  signal_type text not null,
  signal_value jsonb not null default '{}'::jsonb,
  outcome text,
  created_at timestamptz not null default now(),
  foreign key (organization_id, lead_id)
    references public.customer_care_leads (organization_id, id) on delete set null
);
create index if not exists customer_care_learning_org_type_idx
  on public.customer_care_learning (organization_id, signal_type, created_at desc);

create table if not exists public.customer_care_memory (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  customer_id uuid,
  phone text,
  name text,
  memory_type text not null
    check (memory_type in ('birthday','important_date','preference','family_context','travel_preference','relationship_note')),
  memory_value text not null check (length(btrim(memory_value)) between 1 and 1000),
  event_date date,
  source text not null default 'ai_customer_care',
  consent_status text not null default 'granted'
    check (consent_status in ('granted','revoked','unknown')),
  active boolean not null default true,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (customer_id, organization_id)
    references public.customers (id, organization_id) on delete set null
);
create index if not exists customer_care_memory_org_customer_idx
  on public.customer_care_memory (organization_id, customer_id);
create index if not exists customer_care_memory_org_phone_idx
  on public.customer_care_memory (organization_id, phone);

create or replace function public.customer_care_touch_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists customer_care_leads_touch on public.customer_care_leads;
create trigger customer_care_leads_touch
before update on public.customer_care_leads
for each row execute function public.customer_care_touch_updated_at();

drop trigger if exists customer_care_memory_touch on public.customer_care_memory;
create trigger customer_care_memory_touch
before update on public.customer_care_memory
for each row execute function public.customer_care_touch_updated_at();

alter table public.customer_care_leads enable row level security;
alter table public.customer_care_followup_queue enable row level security;
alter table public.customer_care_learning enable row level security;
alter table public.customer_care_memory enable row level security;

drop policy if exists customer_care_leads_tenant_admin on public.customer_care_leads;
create policy customer_care_leads_tenant_admin
on public.customer_care_leads for all to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
)
with check (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
);

drop policy if exists customer_care_followups_tenant_admin on public.customer_care_followup_queue;
create policy customer_care_followups_tenant_admin
on public.customer_care_followup_queue for all to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
)
with check (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
);

drop policy if exists customer_care_learning_tenant_admin on public.customer_care_learning;
create policy customer_care_learning_tenant_admin
on public.customer_care_learning for all to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
)
with check (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
);

drop policy if exists customer_care_memory_tenant_admin on public.customer_care_memory;
create policy customer_care_memory_tenant_admin
on public.customer_care_memory for all to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
)
with check (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('admin.manage')), false)
);

revoke all on public.customer_care_leads,
  public.customer_care_followup_queue,
  public.customer_care_learning,
  public.customer_care_memory
from anon;

grant select, insert, update, delete on public.customer_care_leads,
  public.customer_care_followup_queue,
  public.customer_care_learning,
  public.customer_care_memory
to authenticated, service_role;

create or replace function public.process_customer_care_followups()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer := 0;
begin
  with due as (
    select q.id
    from public.customer_care_followup_queue q
    join public.customer_care_leads l
      on l.id = q.lead_id and l.organization_id = q.organization_id
    where q.status = 'queued'
      and q.scheduled_at <= now()
      and l.status = 'open'
      and l.consent_status = 'granted'
    order by q.scheduled_at
    for update of q skip locked
    limit 100
  )
  update public.customer_care_followup_queue q
     set status = 'admin_ready',
         attempted_at = now(),
         outcome = 'ready_for_admin_review_no_automatic_delivery'
    from due
   where q.id = due.id;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.process_customer_care_followups() from public, anon, authenticated;
grant execute on function public.process_customer_care_followups() to service_role;
