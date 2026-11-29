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

## Separate blocker — AI Edge Function service-role boundary

The current `supabase/functions/transmind-ai/index.ts` creates a Supabase
client with `SUPABASE_SERVICE_ROLE_KEY`. Its application-level request checks
validate the HTTP method, exact Origin, and required body fields, but the
handler does not call `auth.getUser()` or otherwise verify a user identity.
The website caller in `ai-companion-customer-care.js` sends only
`Content-Type: application/json` and a JSON body; it does not send an
Authorization bearer token or an API key.

Origin validation is a browser CORS control, not authentication. The actual
deployed Edge Function gateway setting (`verify_jwt`) and live endpoint
behavior have not been verified in this repository audit. Therefore this
finding is a high-priority deployment/configuration blocker, not a claim that
the live endpoint has been proven anonymously exploitable.

Before enabling lead capture or customer-care writes:
1. Inspect the deployed function's `verify_jwt` setting without changing it.
2. Confirm gateway behavior for requests with no API key, anon key, invalid
   bearer token, and valid user access token.
3. Split public read-only assistant behavior from privileged CRM/customer-care
   writes. Do not rely on Origin as authorization.
4. For privileged writes, validate the user with `auth.getUser(token)` and
   check a server-side permission/tenant membership before using service role.
5. Add rate limits, payload limits, consent checks, audit logging, and tests.
6. Do not place the service-role key in browser code or return it to clients.

The RLS migration in this PR does not protect requests made with the
service-role key because service role bypasses RLS. This is why the Edge
Function boundary must be addressed independently.
