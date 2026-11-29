# Customer-care RLS hardening — review notes

## Scope
Migration `20261129000100_customer_care_admin_only_rls.sql` removes the broad
`USING (true)` / `WITH CHECK (true)` policies on:
- `customer_care_memory`
- `customer_care_leads`
- `customer_care_followup_queue`
- `customer_care_learning`

Authenticated access is narrowed to users for whom
`public.has_permission('admin.manage')` returns true. Anonymous table grants
are revoked. The scheduler RPC is no longer executable by PUBLIC, anon, or
authenticated roles; server-side scheduling remains the intended path.

## Important limitation — tenant isolation is not complete
The inspected table definitions do not include a `tenant_id` column or a
verified tenant-membership predicate. An administrator with `admin.manage`
may therefore still have visibility beyond a single tenant, depending on how
that permission is assigned. This migration is a containment measure only.
Do not approve production rollout or pilot customer data on the strength of
this change alone.

## Required verification before merge / rollout
1. Apply this migration only to an isolated staging database.
2. Verify a signed-in user without `admin.manage` receives zero rows and
   cannot insert, update, or delete in all four tables.
3. Verify a signed-in administrator can perform the intended customer-care
   workflow.
4. Verify anon cannot access the four tables directly.
5. Verify pg_cron still executes `process_customer_care_followups()` under
   its database owner role and creates the expected CRM tasks.
6. Inspect actual role/permission assignment and tenant membership schema.
   Design a separate tenant-scoped migration before any multi-tenant pilot.
7. Verify the Edge Function's service-role usage separately. RLS does not
   constrain service-role requests.

No production database was modified by preparing this migration.
