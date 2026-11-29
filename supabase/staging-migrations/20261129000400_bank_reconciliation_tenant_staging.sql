-- Tenant-scoped bank reconciliation foundation for development/staging.
-- No production tables or data are modified by this migration.

create unique index if not exists ledger_accounts_id_organization_id_uq
  on public.ledger_accounts (id, organization_id);
create unique index if not exists payments_id_organization_id_uq
  on public.payments (id, organization_id);
create unique index if not exists settlements_id_organization_id_uq
  on public.settlements (id, organization_id);

create table if not exists public.bank_reconciliation_batches (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  ledger_account_id uuid not null,
  statement_reference text not null,
  statement_date date not null,
  opening_balance numeric(16,2) not null,
  closing_balance numeric(16,2) not null,
  currency_code text not null default 'IDR' check (currency_code = 'IDR'),
  status text not null default 'DRAFT' check (status in ('DRAFT','RECONCILED','CANCELLED')),
  notes text,
  created_by uuid references auth.users(id) on delete set null,
  reconciled_by uuid references auth.users(id) on delete set null,
  reconciled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, statement_reference),
  foreign key (ledger_account_id, organization_id)
    references public.ledger_accounts (id, organization_id) on delete restrict,
  check (closing_balance >= 0 and opening_balance >= 0)
);
create index if not exists bank_reconciliation_batches_org_date_idx
  on public.bank_reconciliation_batches (organization_id, statement_date desc);

create table if not exists public.bank_statement_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  batch_id uuid not null,
  line_number integer not null check (line_number > 0),
  transaction_date date not null,
  description text not null check (length(btrim(description)) between 1 and 500),
  reference text,
  amount numeric(16,2) not null check (amount <> 0),
  match_status text not null default 'UNMATCHED'
    check (match_status in ('UNMATCHED','MATCHED','IGNORED')),
  matched_payment_id uuid,
  matched_settlement_id uuid,
  matched_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (batch_id, line_number),
  foreign key (organization_id, batch_id)
    references public.bank_reconciliation_batches (organization_id, id) on delete cascade,
  foreign key (matched_payment_id, organization_id)
    references public.payments (id, organization_id) on delete restrict,
  foreign key (matched_settlement_id, organization_id)
    references public.settlements (id, organization_id) on delete restrict,
  check (
    (match_status = 'MATCHED' and num_nonnulls(matched_payment_id, matched_settlement_id) = 1)
    or (match_status in ('UNMATCHED','IGNORED') and matched_payment_id is null and matched_settlement_id is null)
  )
);
create unique index if not exists bank_statement_lines_payment_once_uq
  on public.bank_statement_lines (matched_payment_id) where matched_payment_id is not null;
create unique index if not exists bank_statement_lines_settlement_once_uq
  on public.bank_statement_lines (matched_settlement_id) where matched_settlement_id is not null;
create index if not exists bank_statement_lines_org_batch_idx
  on public.bank_statement_lines (organization_id, batch_id, line_number);

create or replace function public.bank_reconciliation_touch_updated_at()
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

drop trigger if exists bank_reconciliation_batches_touch on public.bank_reconciliation_batches;
create trigger bank_reconciliation_batches_touch
before update on public.bank_reconciliation_batches
for each row execute function public.bank_reconciliation_touch_updated_at();

alter table public.bank_reconciliation_batches enable row level security;
alter table public.bank_statement_lines enable row level security;

drop policy if exists bank_reconciliation_batches_select on public.bank_reconciliation_batches;
create policy bank_reconciliation_batches_select
on public.bank_reconciliation_batches for select to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('finance.view')), false)
);

drop policy if exists bank_reconciliation_batches_manage on public.bank_reconciliation_batches;
drop policy if exists bank_reconciliation_batches_insert on public.bank_reconciliation_batches;
drop policy if exists bank_reconciliation_batches_update on public.bank_reconciliation_batches;
drop policy if exists bank_reconciliation_batches_delete on public.bank_reconciliation_batches;
create policy bank_reconciliation_batches_insert
on public.bank_reconciliation_batches for insert to authenticated
with check (
  organization_id = (select public.current_organization_id())
  and status = 'DRAFT'
  and coalesce((select public.has_permission('finance.manage')), false)
);
create policy bank_reconciliation_batches_update
on public.bank_reconciliation_batches for update to authenticated
using (
  organization_id = (select public.current_organization_id())
  and status = 'DRAFT'
  and coalesce((select public.has_permission('finance.manage')), false)
)
with check (
  organization_id = (select public.current_organization_id())
  and status = 'DRAFT'
  and coalesce((select public.has_permission('finance.manage')), false)
);
create policy bank_reconciliation_batches_delete
on public.bank_reconciliation_batches for delete to authenticated
using (
  organization_id = (select public.current_organization_id())
  and status = 'DRAFT'
  and coalesce((select public.has_permission('finance.manage')), false)
);

drop policy if exists bank_statement_lines_select on public.bank_statement_lines;
create policy bank_statement_lines_select
on public.bank_statement_lines for select to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('finance.view')), false)
);

drop policy if exists bank_statement_lines_manage on public.bank_statement_lines;
create policy bank_statement_lines_manage
on public.bank_statement_lines for all to authenticated
using (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('finance.manage')), false)
  and exists (
    select 1 from public.bank_reconciliation_batches b
    where b.id = bank_statement_lines.batch_id
      and b.organization_id = bank_statement_lines.organization_id
      and b.status = 'DRAFT'
  )
)
with check (
  organization_id = (select public.current_organization_id())
  and coalesce((select public.has_permission('finance.manage')), false)
  and exists (
    select 1 from public.bank_reconciliation_batches b
    where b.id = bank_statement_lines.batch_id
      and b.organization_id = bank_statement_lines.organization_id
      and b.status = 'DRAFT'
  )
);

revoke all on public.bank_reconciliation_batches, public.bank_statement_lines from anon;
grant select, insert, update, delete on public.bank_reconciliation_batches, public.bank_statement_lines to authenticated, service_role;

create or replace function public.match_bank_statement_line(
  p_line_id uuid,
  p_payment_id uuid default null,
  p_settlement_id uuid default null
)
returns table(success boolean, line_id uuid, match_status text)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_org uuid;
  v_amount numeric;
  v_status text;
  v_batch_status text;
  v_target_org uuid;
  v_target_amount numeric;
  v_target_status text;
begin
  if auth.uid() is null or not coalesce(public.has_permission('finance.manage'), false) then
    raise exception 'Permission finance.manage required';
  end if;
  v_org := public.current_organization_id();
  if v_org is null or num_nonnulls(p_payment_id, p_settlement_id) <> 1 then
    raise exception 'Exactly one payment or settlement must be selected';
  end if;

  select l.amount, l.match_status, b.status
    into v_amount, v_status, v_batch_status
    from public.bank_statement_lines l
    join public.bank_reconciliation_batches b
      on b.id = l.batch_id and b.organization_id = l.organization_id
   where l.id = p_line_id and l.organization_id = v_org
   for update of l, b;
  if not found then raise exception 'Statement line not found in current organization'; end if;
  if v_batch_status <> 'DRAFT' or v_status <> 'UNMATCHED' then
    raise exception 'Only unmatched lines in a DRAFT batch can be matched';
  end if;

  if p_payment_id is not null then
    select p.organization_id, p.amount, p.status
      into v_target_org, v_target_amount, v_target_status
      from public.payments p where p.id = p_payment_id;
    if not found or v_target_org is distinct from v_org or v_target_status <> 'PAID' or v_amount <= 0 or v_target_amount <> v_amount then
      raise exception 'Payment must be PAID, belong to this organization, and equal the positive statement amount';
    end if;
    update public.bank_statement_lines
       set match_status = 'MATCHED', matched_payment_id = p_payment_id, matched_at = now()
     where id = p_line_id and organization_id = v_org;
  else
    select s.organization_id, s.amount, s.status
      into v_target_org, v_target_amount, v_target_status
      from public.settlements s where s.id = p_settlement_id;
    if not found or v_target_org is distinct from v_org or v_target_status <> 'PAID' or v_amount >= 0 or v_target_amount <> abs(v_amount) then
      raise exception 'Settlement must be PAID, belong to this organization, and equal the negative statement amount';
    end if;
    update public.bank_statement_lines
       set match_status = 'MATCHED', matched_settlement_id = p_settlement_id, matched_at = now()
     where id = p_line_id and organization_id = v_org;
  end if;
  return query select true, p_line_id, 'MATCHED'::text;
end;
$$;

create or replace function public.finalize_bank_reconciliation_batch(p_batch_id uuid)
returns table(success boolean, batch_id uuid, calculated_closing_balance numeric)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
  v_opening numeric;
  v_closing numeric;
  v_status text;
  v_calculated numeric;
begin
  if auth.uid() is null or not coalesce(public.has_permission('finance.manage'), false) then
    raise exception 'Permission finance.manage required';
  end if;
  v_org := public.current_organization_id();
  select b.organization_id, b.opening_balance, b.closing_balance, b.status
    into v_org, v_opening, v_closing, v_status
    from public.bank_reconciliation_batches b
   where b.id = p_batch_id
     and b.organization_id = public.current_organization_id()
   for update;
  if not found then raise exception 'Reconciliation batch not found in current organization'; end if;
  if v_status <> 'DRAFT' then raise exception 'Only DRAFT reconciliation batches can be finalized'; end if;
  if exists (
    select 1 from public.bank_statement_lines l
    where l.batch_id = p_batch_id and l.organization_id = v_org and l.match_status = 'UNMATCHED'
  ) then raise exception 'All statement lines must be matched or explicitly ignored'; end if;

  select round(v_opening + coalesce(sum(l.amount),0),2)
    into v_calculated
    from public.bank_statement_lines l
   where l.batch_id = p_batch_id and l.organization_id = v_org;
  if v_calculated <> round(v_closing,2) then
    raise exception 'Closing balance mismatch: expected %, statement says %', v_calculated, v_closing;
  end if;

  update public.bank_reconciliation_batches
     set status = 'RECONCILED', reconciled_at = now(), reconciled_by = auth.uid()
   where id = p_batch_id and organization_id = v_org and status = 'DRAFT';
  return query select true, p_batch_id, v_calculated;
end;
$$;

revoke all on function public.match_bank_statement_line(uuid,uuid,uuid) from public, anon;
revoke all on function public.finalize_bank_reconciliation_batch(uuid) from public, anon;
grant execute on function public.match_bank_statement_line(uuid,uuid,uuid) to authenticated;
grant execute on function public.finalize_bank_reconciliation_batch(uuid) to authenticated;
