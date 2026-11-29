-- Bank reconciliation acceptance test. Development/staging only.
-- All fixture records are rolled back.
begin;
do $$
declare
  v_org uuid;
  v_admin uuid;
  v_vehicle_type uuid;
  v_partner uuid;
  v_bank_account uuid;
  v_booking uuid;
  v_payment uuid;
  v_settlement uuid;
  v_batch uuid;
  v_line_payment uuid;
  v_line_settlement uuid;
begin
  select id into v_org from public.organizations where active order by created_at limit 1;
  select id into v_admin from public.profiles where organization_id=v_org and active order by created_at limit 1;
  select id into v_vehicle_type from public.vehicle_types where active order by sort_order limit 1;
  select id into v_partner from public.partners where organization_id=v_org limit 1;
  if v_partner is null then
    insert into public.partners(organization_id,partner_code,name)
    values(v_org,'QA-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),'QA Reconciliation Partner')
    returning id into v_partner;
  end if;
  select id into v_bank_account from public.ledger_accounts
   where organization_id=v_org and account_type='ASSET' and active order by code limit 1;

  insert into public.bookings(organization_id,customer_name,customer_phone,vehicle_type_id,service,start_date,end_date,area,status)
  values(v_org,'QA Bank Reconciliation','6280000000002',v_vehicle_type,'lepas kunci',current_date,current_date+1,'QA Staging','PENDING')
  returning id into v_booking;
  insert into public.payments(organization_id,booking_id,amount,method,status)
  values(v_org,v_booking,500000,'BANK_TRANSFER','PAID')
  returning id into v_payment;
  insert into public.settlements(organization_id,partner_id,settlement_type,amount,currency_code,status,reference_code,notes)
  values(v_org,v_partner,'PARTNER',150000,'IDR','PAID','QA-REC-'||replace(gen_random_uuid()::text,'-',''),'TEST ONLY - rollback')
  returning id into v_settlement;

  insert into public.bank_reconciliation_batches(organization_id,ledger_account_id,statement_reference,statement_date,opening_balance,closing_balance,created_by)
  values(v_org,v_bank_account,'QA-STMT-'||replace(gen_random_uuid()::text,'-',''),current_date,1000000,1350000,v_admin)
  returning id into v_batch;
  insert into public.bank_statement_lines(organization_id,batch_id,line_number,transaction_date,description,reference,amount)
  values(v_org,v_batch,1,current_date,'QA customer payment','QA-PAY',500000)
  returning id into v_line_payment;
  insert into public.bank_statement_lines(organization_id,batch_id,line_number,transaction_date,description,reference,amount)
  values(v_org,v_batch,2,current_date,'QA partner settlement','QA-SET',-150000)
  returning id into v_line_settlement;

  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',v_admin::text,'role','authenticated')::text,true);
  perform set_config('test.recon_batch',v_batch::text,true);
  perform set_config('test.recon_payment_line',v_line_payment::text,true);
  perform set_config('test.recon_settlement_line',v_line_settlement::text,true);
  perform set_config('test.recon_payment',v_payment::text,true);
  perform set_config('test.recon_settlement',v_settlement::text,true);
end;
$$;

set local role authenticated;
select * from public.match_bank_statement_line(
  current_setting('test.recon_payment_line')::uuid,
  current_setting('test.recon_payment')::uuid,
  null
);
select * from public.match_bank_statement_line(
  current_setting('test.recon_settlement_line')::uuid,
  null,
  current_setting('test.recon_settlement')::uuid
);
select * from public.finalize_bank_reconciliation_batch(current_setting('test.recon_batch')::uuid);
select
  b.status as batch_status,
  b.opening_balance,
  sum(l.amount) as statement_movement,
  b.closing_balance,
  count(*) filter (where l.match_status='MATCHED') as matched_lines,
  count(*) filter (where l.match_status='UNMATCHED') as unmatched_lines
from public.bank_reconciliation_batches b
join public.bank_statement_lines l on l.batch_id=b.id and l.organization_id=b.organization_id
where b.id=current_setting('test.recon_batch')::uuid
group by b.id;

reset role;
select
  b.status as batch_status,
  b.opening_balance,
  coalesce(sum(l.amount),0) as statement_movement,
  b.closing_balance,
  count(*) filter (where l.match_status='MATCHED') as matched_lines,
  count(*) filter (where l.match_status='UNMATCHED') as unmatched_lines,
  has_table_privilege('anon','public.bank_reconciliation_batches','select') as anon_can_read_batches,
  has_table_privilege('anon','public.bank_statement_lines','select') as anon_can_read_lines,
  has_function_privilege('anon','public.match_bank_statement_line(uuid,uuid,uuid)','execute') as anon_can_match,
  has_function_privilege('anon','public.finalize_bank_reconciliation_batch(uuid)','execute') as anon_can_finalize
from public.bank_reconciliation_batches b
left join public.bank_statement_lines l on l.batch_id=b.id and l.organization_id=b.organization_id
where b.id=current_setting('test.recon_batch')::uuid
group by b.id;
rollback;
