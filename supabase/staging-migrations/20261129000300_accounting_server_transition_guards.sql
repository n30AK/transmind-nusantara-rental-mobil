-- Harden internal accounting state transitions.
-- These functions are intentionally server-only and are not callable by browser roles.

create or replace function public.post_journal_entry(p_entry_id uuid)
returns table(success boolean, message text, total_debit numeric, total_credit numeric)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
  v_date date;
  v_status text;
  v_debit numeric := 0;
  v_credit numeric := 0;
  v_lines integer := 0;
begin
  select je.organization_id, je.entry_date, je.status
    into v_org, v_date, v_status
    from public.journal_entries je
   where je.id = p_entry_id
   for update;

  if not found then raise exception 'Journal entry tidak ditemukan'; end if;
  if v_org is null then raise exception 'Journal entry wajib memiliki organization_id'; end if;
  if v_status <> 'DRAFT' then raise exception 'Hanya journal DRAFT yang dapat diposting'; end if;

  if not exists (
    select 1 from public.accounting_periods ap
    where ap.organization_id = v_org
      and v_date between ap.period_start and ap.period_end
      and ap.status in ('OPEN','REOPENED')
  ) then
    raise exception 'Periode akuntansi belum dibuka untuk tanggal journal';
  end if;

  if exists (
    select 1
    from public.journal_lines jl
    join public.ledger_accounts la on la.id = jl.account_id
    where jl.journal_entry_id = p_entry_id
      and la.organization_id is not null
      and la.organization_id <> v_org
  ) then
    raise exception 'Journal memuat akun dari organisasi lain';
  end if;

  select count(*), coalesce(sum(jl.debit),0), coalesce(sum(jl.credit),0)
    into v_lines, v_debit, v_credit
    from public.journal_lines jl
   where jl.journal_entry_id = p_entry_id;

  if v_lines < 2 or v_debit <= 0 or v_debit <> v_credit then
    raise exception 'Journal tidak balance atau belum memiliki minimal dua baris: debit=% credit=%', v_debit, v_credit;
  end if;

  update public.journal_entries
     set status = 'POSTED'
   where id = p_entry_id
     and organization_id = v_org
     and status = 'DRAFT';

  if not found then raise exception 'Journal berubah selama proses posting'; end if;
  return query select true, 'Journal berhasil diposting', v_debit, v_credit;
end;
$$;

create or replace function public.transition_payment(p_payment_id uuid, p_new_status text)
returns table(success boolean, payment_id uuid, old_status text, new_status text, message text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old text;
  v_org uuid;
  v_booking_org uuid;
begin
  select p.status, p.organization_id, b.organization_id
    into v_old, v_org, v_booking_org
    from public.payments p
    join public.bookings b on b.id = p.booking_id
   where p.id = p_payment_id
   for update of p;

  if not found then raise exception 'Payment atau booking tidak ditemukan'; end if;
  if v_org is null or v_booking_org is distinct from v_org then
    raise exception 'Payment dan booking tidak berada pada organisasi yang sama';
  end if;
  if p_new_status not in ('PENDING','AUTHORIZED','PAID','FAILED','REFUNDED','CANCELLED') then
    raise exception 'Status payment tidak valid';
  end if;
  if v_old = 'PENDING' and p_new_status not in ('AUTHORIZED','PAID','FAILED','CANCELLED') then
    raise exception 'Transisi PENDING tidak valid';
  end if;
  if v_old = 'AUTHORIZED' and p_new_status not in ('PAID','FAILED','CANCELLED') then
    raise exception 'Transisi AUTHORIZED tidak valid';
  end if;
  if v_old = 'PAID' and p_new_status not in ('REFUNDED') then
    raise exception 'Payment PAID hanya dapat direfund';
  end if;
  if v_old in ('FAILED','REFUNDED','CANCELLED') and p_new_status <> v_old then
    raise exception 'Status final payment tidak dapat diubah';
  end if;

  update public.payments
     set status = p_new_status,
         paid_at = case when p_new_status = 'PAID' then coalesce(paid_at, now()) else paid_at end,
         updated_at = now()
   where id = p_payment_id
     and organization_id = v_org
     and status = v_old;

  if not found then raise exception 'Payment berubah selama proses transisi'; end if;
  return query select true, p_payment_id, v_old, p_new_status, 'Status payment berhasil diubah';
end;
$$;

revoke all on function public.post_journal_entry(uuid) from public, anon, authenticated;
revoke all on function public.transition_payment(uuid, text) from public, anon, authenticated;
grant execute on function public.post_journal_entry(uuid) to service_role;
grant execute on function public.transition_payment(uuid, text) to service_role;
