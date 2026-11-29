# TransMind security and staging status

## Current deployment

- The public Worker site and Nexus application are live on `https://transmind-nusantara-rental-mobil.panaungan22.workers.dev/` and `/nexus/`.
- GitHub Actions verifies HTTP 200 for the Worker root, Nexus page, and favicon.
- No custom domain is owned/configured yet. The brand domain referenced by existing SEO metadata returns 404; no DNS or route was changed.
- GitHub Pages remains disabled.

## Important environment distinction

The connected Supabase project `TRANSMIND-DEVELOPMENT` (`unbysxbtzuncifugiqql`) is a development sandbox, **not a schema-faithful copy of production**.

Its schema uses `organizations`, `profiles`, `ledger_accounts`, `ar_invoices`, and `ap_bills`. Production currently uses a different model including `nexus_org_units`, `nexus_business_units`, `ledger_entries`, `transactions`, `refunds`, and `user_profiles`.

Therefore:
- Acceptance tests below prove behavior only in the development sandbox.
- The sandbox migrations are stored under `supabase/staging-migrations/`, outside the Supabase CLI production migration path.
- The development-only CRM Edge Function is stored under `supabase/staging-functions/`, outside `supabase/functions/`.
- **Do not apply sandbox migrations or deploy the sandbox CRM function to production.**
- A true production-shaped staging branch has not been created. The production project currently has no branches; creating one may incur hourly compute charges and requires explicit cost approval.

## Development sandbox changes and test evidence

The following were applied only to `TRANSMIND-DEVELOPMENT`:

1. Tenant-scoped Customer Care tables for leads, follow-ups, learning, and memory. Authenticated table access requires current organization and `admin.manage`; anonymous access is revoked.
2. A public AI endpoint with no service-role key, no CRM table access, no customer lookup, and no CRM writes.
3. A separate authenticated CRM endpoint. Gateway JWT verification is enabled; the handler calls `auth.getUser(token)`, checks `admin.manage`, resolves `current_organization_id()`, and only then performs tenant-scoped writes.
4. Journal posting requires an open period, at least two lines, balanced non-zero debit/credit, and accounts belonging to the journal organization or shared accounts.
5. Payment transitions reject payment/booking organization mismatch. Server-only posting functions remain unavailable to `anon` and `authenticated`.
6. Bank reconciliation tables and RPCs match PAID payments/settlements, validate the closing balance, and lock reconciled batches through RLS.
7. All 26 reporting/console views flagged as SECURITY DEFINER in the development sandbox now use `security_invoker=true`. Growth prospects and audit logs are tenant/permission scoped. Global Growth automation RPCs are service-role only.
8. Booking assignment and booking status transition RPCs now filter both reads and writes by the caller's current organization. Tenant ADMIN cannot assign OWNER; self role changes/deactivation and removal of the last active OWNER are blocked.

Rollback-only acceptance tests executed in the development sandbox:
- Customer Care RLS: own-tenant rows visible; cross-tenant reads and updates return zero; anon access denied.
- Reporting views: cross-tenant booking, customer, fleet, partner, Growth, audit, and activity rows are hidden.
- Booking RPCs: cross-tenant transition and assignment return unsuccessful results; global Growth workers are not executable by authenticated users.
- Accounting: balanced journal accepted; unbalanced, closed-period, and cross-tenant account posting rejected; AR/AP balances correct; payment event idempotent; settlement fixture accepted.
- Bank reconciliation: opening Rp1.000.000 + net movement Rp350.000 = closing Rp1.350.000; both statement lines matched; batch reconciled; anon table/RPC access denied.
- Role assignment: tenant ADMIN cannot promote itself to OWNER.
- All fixtures are wrapped in `BEGIN ... ROLLBACK`; no persistent test data remains.

## Production audit — read-only findings

- Production Customer Care currently has 0 leads, 0 follow-up rows, 0 learning rows, and 0 memory rows. This means no existing Customer Care records need a data migration today.
- Production currently has one active `user_profiles` role (`director`); `nexus_org_units`, `nexus_business_units`, and `nexus_employees` have zero active rows. User-to-organization membership is not yet modeled in `user_profiles`.
- Production Customer Care policies for leads, follow-ups, and learning still use `USING (true)` / `WITH CHECK (true)` for `authenticated`. The memory table has RLS enabled but no policy. A read-only simulation confirmed the current director passes `has_permission('admin.manage')`; it did not modify rows.
- The already-merged admin-only migration `20261129000100_customer_care_admin_only_rls.sql` is present in the repository but is not applied to production. It would reduce broad authenticated access to admin-managed access, but it does not by itself provide tenant isolation.
- The production permission helper currently grants all permission codes to owner/admin/director roles and narrower lists to manager/operations/finance/sales. It is role-based, not organization-membership based.

## Production blockers — not yet changed

- Production Edge Function `transmind-ai` is still the legacy deployment with `verify_jwt=false` and service-role operations. The website config still points to it. The new split endpoints have not been deployed to production and the frontend has not been switched.
- Production Customer Care tables do not match the development schema and currently have no organization key. A production-shaped staging branch, user-to-org membership design, and explicit ownership/backfill plan are required before deploying tenant RLS or the CRM endpoint.
- Production booking, finance, and role RPCs need the same tenant-boundary audit against their actual production schema. Development RPC fixes must not be assumed to cover production.
- Public booking creation and booking-driver-card lookup remain intentionally public RPCs; tenant routing and abuse/rate-limit controls need a separate review.
- Bank reconciliation is a development backend foundation only. Bank statement import connector and user interface are not yet implemented.
- Refund lifecycle and the production transaction domain have not been acceptance-tested.

## Release gates

Do not switch production traffic or apply database changes until:
1. A production-shaped staging branch is provisioned and its cost is approved.
2. Production schema migrations are authored against the actual production tables, not copied from the development sandbox.
3. Public AI and authenticated CRM endpoints are adapted to the production Customer Care schema.
4. Production RPC/RLS tests pass for cross-tenant reads, writes, role changes, bookings, and finance.
5. A rollback plan and explicit production rollout approval are recorded.
