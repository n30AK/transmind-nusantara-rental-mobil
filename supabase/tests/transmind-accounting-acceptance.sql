-- Staging acceptance checks only. Run on TRANSMIND-DEVELOPMENT.
-- Every fixture is rolled back; no persistent test records remain.
begin;
do $$
declare
  v_org uuid;
  v_other_org uuid;
  v_admin uuid;
  v_vehicle_type uuid;
  v_partner uuid;
  v_booking uuid;
  v_other_booking uuid;
  v_payment uuid;
  v_bad_payment uuid;
  v_journal uuid;
  v_ar uuid;
  v_ap uuid;
  v_asset uuid;
  v_revenue uuid;
  v_other_account uuid;
  v_debit numeric;
  v_credit numeric;
  v_bad_post boolean := false;
  v_count integer;
begin
  select id into v_org from public.organizations where active order by created_at limit 1;
  if v_org is null then raise exception 'Acceptance: development organization missing'; end if;
  select id into v_admin from public.profiles where organization_id=v_org and active order by created_at limit 1;
  if v_admin is null then raise exception 'Acceptance: development admin profile missing'; end if;
  select id into v_vehicle_type from public.vehicle_types where active order by sort_order limit 1;
  if v_vehicle_type is null then raise exception 'Acceptance: vehicle type seed missing'; end if;
  select id into v_asset from public.ledger_accounts where organization_id=v_org and account_type='ASSET' and active order by code limit 1;
  select id into v_revenue from public.ledger_accounts where organization_id=v_org and account_type='REVENUE' and active order by code limit 1;
  if v_asset is null or v_revenue is null then raise exception 'Acceptance: active ASSET/REVENUE ledger accounts missing'; end if;

  insert into public.organizations(name,organization_type,active)
  values('QA Accounting Tenant '||substr(gen_random_uuid()::text,1,8),'company',true)
  returning id into v_other_org;
  insert into public.ledger_accounts(organization_id,code,name,account_type,active)
  values(v_other_org,'QA-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),'QA Foreign Revenue','REVENUE',true)
  returning id into v_other_account;

  insert into public.accounting_periods(organization_id,period_year,period_month,period_start,period_end,status,notes)
  values (v_org,extract(year from current_date)::int,extract(month from current_date)::int,date_trunc('month',current_date)::date,(date_trunc('month',current_date)+interval '1 month - 1 day')::date,'OPEN','TEST ONLY - rollback')
  on conflict (organization_id,period_year,period_month) do update set status='OPEN';

  -- Balanced journal must post only within an open period.
  insert into public.journal_entries(organization_id,entry_number,entry_date,description,status,created_by)
  values (v_org,'QA-'||replace(gen_random_uuid()::text,'-',''),current_date,'Acceptance test balanced journal','DRAFT',v_admin)
  returning id into v_journal;
  insert into public.journal_lines(journal_entry_id,account_id,description,debit,credit)
  values (v_journal,v_asset,'QA debit',125000,0),(v_journal,v_revenue,'QA credit',0,125000);
  select total_debit,total_credit into v_debit,v_credit from public.post_journal_entry(v_journal);
  if v_debit<>125000 or v_credit<>125000 or (select status from public.journal_entries where id=v_journal)<>'POSTED' then
    raise exception 'Acceptance: balanced journal posting failed';
  end if;

  -- Unbalanced journal must remain DRAFT.
  insert into public.journal_entries(organization_id,entry_number,entry_date,description,status,created_by)
  values (v_org,'QA-BAD-'||replace(gen_random_uuid()::text,'-',''),current_date,'Acceptance test unbalanced journal','DRAFT',v_admin)
  returning id into v_journal;
  insert into public.journal_lines(journal_entry_id,account_id,description,debit,credit)
  values (v_journal,v_asset,'QA debit',100000,0),(v_journal,v_revenue,'QA credit',0,99000);
  begin perform * from public.post_journal_entry(v_journal);
  exception when others then v_bad_post := true; end;
  if not v_bad_post or (select status from public.journal_entries where id=v_journal)<>'DRAFT' then
    raise exception 'Acceptance: unbalanced journal was not rejected';
  end if;

  -- A journal cannot post into a period that has not been opened.
  v_bad_post := false;
  insert into public.journal_entries(organization_id,entry_number,entry_date,description,status,created_by)
  values (v_org,'QA-CLOSED-'||replace(gen_random_uuid()::text,'-',''),current_date+interval '3 months','Acceptance test closed period','DRAFT',v_admin)
  returning id into v_journal;
  insert into public.journal_lines(journal_entry_id,account_id,description,debit,credit)
  values (v_journal,v_asset,'QA debit',10000,0),(v_journal,v_revenue,'QA credit',0,10000);
  begin perform * from public.post_journal_entry(v_journal);
  exception when others then v_bad_post := true; end;
  if not v_bad_post or (select status from public.journal_entries where id=v_journal)<>'DRAFT' then
    raise exception 'Acceptance: journal without open period was not rejected';
  end if;

  -- Cross-organization ledger account must not be posted into another tenant journal.
  v_bad_post := false;
  insert into public.journal_entries(organization_id,entry_number,entry_date,description,status,created_by)
  values (v_org,'QA-CROSS-'||replace(gen_random_uuid()::text,'-',''),current_date,'Acceptance test cross tenant account','DRAFT',v_admin)
  returning id into v_journal;
  insert into public.journal_lines(journal_entry_id,account_id,description,debit,credit)
  values (v_journal,v_asset,'QA debit',10000,0),(v_journal,v_other_account,'QA foreign credit',0,10000);
  begin perform * from public.post_journal_entry(v_journal);
  exception when others then v_bad_post := true; end;
  if not v_bad_post or (select status from public.journal_entries where id=v_journal)<>'DRAFT' then
    raise exception 'Acceptance: cross-organization journal account was not rejected';
  end if;

  -- AR and AP outstanding balances must calculate correctly.
  insert into public.ar_invoices(organization_id,invoice_number,invoice_date,due_date,subtotal,tax_amount,total_amount,paid_amount,status,notes)
  values (v_org,'QA-AR-'||replace(gen_random_uuid()::text,'-',''),current_date,current_date+7,1000000,0,1000000,250000,'PARTIAL','TEST ONLY - rollback')
  returning id into v_ar;
  insert into public.ap_bills(organization_id,bill_number,bill_date,due_date,subtotal,tax_amount,total_amount,paid_amount,status,notes)
  values (v_org,'QA-AP-'||replace(gen_random_uuid()::text,'-',''),current_date,current_date+7,600000,0,600000,100000,'PARTIAL','TEST ONLY - rollback')
  returning id into v_ap;
  if not exists(select 1 from public.accounts_receivable_summary where organization_id=v_org and outstanding_amount=750000) then
    raise exception 'Acceptance: AR outstanding calculation mismatch';
  end if;
  if not exists(select 1 from public.accounts_payable_summary where organization_id=v_org and outstanding_amount=500000) then
    raise exception 'Acceptance: AP outstanding calculation mismatch';
  end if;

  -- Payment PAID event must be enqueued once (idempotent).
  insert into public.partners(organization_id,partner_code,name)
  values(v_org,'QA-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),'Acceptance Test Partner')
  returning id into v_partner;
  insert into public.bookings(organization_id,customer_name,customer_phone,vehicle_type_id,service,start_date,end_date,area,status)
  values(v_org,'QA Customer','6280000000000',v_vehicle_type,'lepas kunci',current_date,current_date+1,'QA Staging','PENDING')
  returning id into v_booking;
  insert into public.payments(organization_id,booking_id,amount,method,status)
  values(v_org,v_booking,500000,'BANK_TRANSFER','PENDING')
  returning id into v_payment;
  perform * from public.transition_payment(v_payment,'PAID');
  perform public.nexus_enqueue_accounting_event('PAYMENT_PAID',v_payment,v_org);
  if (select status from public.payments where id=v_payment)<>'PAID' then
    raise exception 'Acceptance: payment transition failed';
  end if;
  select count(*) into v_count from public.accounting_posting_queue
   where organization_id=v_org and event_type='PAYMENT_PAID' and source_id=v_payment;
  if v_count<>1 then raise exception 'Acceptance: accounting payment event is not idempotent'; end if;

  -- A payment cannot be transitioned if it references a booking owned by another tenant.
  insert into public.bookings(organization_id,customer_name,customer_phone,vehicle_type_id,service,start_date,end_date,area,status)
  values(v_other_org,'QA Foreign Customer','6280000000001',v_vehicle_type,'lepas kunci',current_date,current_date+1,'QA Staging','PENDING')
  returning id into v_other_booking;
  insert into public.payments(organization_id,booking_id,amount,method,status)
  values(v_org,v_other_booking,250000,'BANK_TRANSFER','PENDING')
  returning id into v_bad_payment;
  v_bad_post := false;
  begin perform * from public.transition_payment(v_bad_payment,'PAID');
  exception when others then v_bad_post := true; end;
  if not v_bad_post or (select status from public.payments where id=v_bad_payment)<>'PENDING' then
    raise exception 'Acceptance: cross-organization payment transition was not rejected';
  end if;

  insert into public.settlements(organization_id,partner_id,settlement_type,amount,currency_code,status,reference_code,notes)
  values(v_org,v_partner,'PARTNER',150000,'IDR','PENDING','QA-SET-'||replace(gen_random_uuid()::text,'-',''),'TEST ONLY - rollback');
  if not exists(select 1 from public.settlements where organization_id=v_org and partner_id=v_partner and amount=150000 and status='PENDING') then
    raise exception 'Acceptance: settlement insert failed';
  end if;
end;
$$;
rollback;
