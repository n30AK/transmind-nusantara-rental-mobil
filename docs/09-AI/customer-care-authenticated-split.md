# TransMind Customer Care — secure rollout

## Boundary

- `transmind-ai-public` is the unauthenticated website chat endpoint. It classifies the request and returns safe guidance only. It has no Supabase service-role key, no Customer Care table access, no customer lookup, and no CRM write path.
- `transmind-ai-crm` is an authenticated staff endpoint. Gateway JWT verification is enabled; the handler also calls `auth.getUser(token)`, checks `admin.manage`, resolves `current_organization_id()`, and only then uses the service-role client for tenant-scoped writes.
- Public chat intentionally does not persist customer identity, memory, booking state, or lead data. A staff member must explicitly capture a lead through the authenticated CRM endpoint.
- Customer Care tables are tenant-scoped by `organization_id`; browser access is authenticated + `admin.manage` + current organization. Anonymous table access and scheduler execution are revoked.
- All 26 pre-existing reporting/console views that were flagged as SECURITY DEFINER have been converted to `security_invoker=true` in staging. Anonymous access to those views is revoked. The booking read policy now requires `booking.view` for staff, available fleet access is split between anonymous availability and authenticated tenant fleet, Growth prospects are tenant + BI permission scoped, and audit records require tenant + `audit.view`.
- Five internal Growth queue/telemetry tables remain RLS-enabled with no user policy by design; direct anon/authenticated privileges are revoked and service-role access is retained.
- Follow-up processing only marks consented due items as `admin_ready`. It does not send WhatsApp messages or perform external delivery.

## Staging status

The migrations `customer_care_tenant_staging` and `accounting_server_transition_guards` have been applied to the isolated Supabase development project `unbysxbtzuncifugiqql`. No production database or production Edge Function was changed.

The two new Edge Functions are deployed only to development:
- `transmind-ai-public`: `verify_jwt=false`, intentionally public and read/write-free.
- `transmind-ai-crm`: `verify_jwt=true`, staff-only.

## Accounting and reconciliation controls

- Journal posting requires a tenant organization, an open/reopened accounting period, at least two journal lines, balanced non-zero debit/credit totals, and ledger accounts belonging to the same organization (or a shared account).
- Payment status transitions require a payment and its booking to share the same organization. Existing valid status transitions remain enforced.
- Both transition functions remain executable only by `service_role`; `anon` and `authenticated` cannot call them directly.
- AR/AP summary views use `security_invoker=true`; the acceptance test verifies that RLS hides other organizations.
- Development now has a tenant-scoped bank reconciliation foundation: statement batches, statement lines, one-to-one matching against PAID payments/settlements, and a closing-balance check. Only finance managers in the current organization can match/finalize; finalized batches cannot be edited through browser RLS.
- The bank reconciliation acceptance test reconciles a synthetic +Rp500.000 customer payment and -Rp150.000 partner settlement against a Rp1.000.000 opening balance, yielding Rp1.350.000 closing balance. All fixtures roll back.
- Reporting-view RLS acceptance test confirms cross-tenant rows are hidden from booking, customer, fleet, partner, Growth, audit, and recent-activity views; dashboard/booking pipeline/fleet BI totals agree with the caller-visible base tables.

## Release gate

Do not switch the production website endpoint or deploy these functions to production until:
1. staging SQL acceptance tests pass;
2. Deno checks and repository CI pass;
3. browser integration is updated to use the public endpoint for chat and authenticated endpoint only for staff lead capture;
4. production migration/backfill plan for legacy Customer Care rows is reviewed, including organization ownership for historical rows;
5. production rollout and rollback are explicitly approved.

## Remaining security review

- Supabase's development advisor now reports zero SECURITY DEFINER views. It still reports three intentionally public SECURITY DEFINER RPCs for booking creation and booking-driver-card lookup; those public contracts need separate abuse/rate-limit review.
- Authenticated SECURITY DEFINER RPCs remain in the existing Nexus admin, fleet, and Growth workflows. They were not all rewritten in this change; each needs a permission/tenant review before a multi-tenant commercial pilot.

## Known limitations

- The current website config still targets the legacy production `transmind-ai` endpoint. It is intentionally unchanged so the live website is not pointed at a function that has not been deployed to production.
- The public chat response currently uses deterministic guidance and does not calculate exact price/availability. This is deliberate until a safe public read model and rate limiting are provided.
- Development database currently lacks the separate transaction/refund domain tables from later production work. Tests cover existing payments, journal, AR/AP, settlement, accounting posting queue, and the new staging reconciliation foundation. Refund lifecycle and a production bank-statement import connector remain unverified.
