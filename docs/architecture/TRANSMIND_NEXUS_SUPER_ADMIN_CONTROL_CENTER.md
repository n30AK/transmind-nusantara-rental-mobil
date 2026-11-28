# TRANSMIND NEXUS — Super Admin Control Center Architecture

Status: **ARCHITECTURE BASELINE — NOT IMPLEMENTED OR RELEASE-APPROVED**

Date: 2026-11-28 (Asia/Jakarta)

## 1. Product and operating model

TRANSMIND NEXUS serves two business models from one governed platform:

1. **Internal Corporate Management System** for TRANSMIND Nusantara and its controlled companies/business units.
2. **Enterprise SaaS** licensed to independent rental operators, vendors, partners and other companies.

The Super Admin Control Center is the platform governance plane. It is not the same thing as the tenant's corporate ERP dashboard and must not become a backdoor into tenant business data.

## 2. Three authorization planes

### A. Platform Super Admin

Responsible for:
- Tenant application intake, verification, activation, suspension and lifecycle status.
- License plans, trial policy, subscription state, renewal/grace/expiry and module entitlements.
- Platform-wide service health, release channels, incident status and aggregate usage.
- Platform security configuration, platform operator access and immutable administrative audit.
- Controlled support-access approvals and expiry.

Platform Super Admin does **not** automatically receive access to tenant payroll, bank data, personal documents, customer conversations, GPS history or detailed transactions.

### B. Tenant Corporate Owner / Group Admin

Responsible only for its own tenant:
- Legal entities and branches.
- Corporate users, roles, permissions and approval matrix.
- Consolidated reporting over entities the tenant is authorized to manage.
- Tenant configuration, enabled modules and business workflows.

### C. Department and operational roles

Examples: Finance, Accounting, HR, Sales, Procurement, Fleet, Partner Manager, Driver, Operator, Auditor and Viewer. Each role is scoped to the tenant, legal entity, branch, module and action it needs.

## 3. Proposed platform navigation

1. **Overview** — tenant counts by lifecycle state, trial conversions, subscription status, platform availability, incidents and aggregate usage.
2. **Tenant Registry** — applications, verification, tenant profile, legal entity/branch hierarchy, owner contact, status and onboarding checklist.
3. **Licenses & Plans** — plan catalog, limits, module bundles, feature entitlements, license issuance, renewal and revocation.
4. **Trials & Subscriptions** — trial start/end, extension approval, conversion, grace period, suspension, cancellation and renewal history.
5. **Module Marketplace** — module catalog, dependencies, compatibility, entitlement status, provisioning status and release channel.
6. **Platform Users** — platform operator accounts, MFA state, least-privilege roles, session revocation and operator audit.
7. **Security & Audit** — privileged changes, support grants, access anomalies, policy status and evidence export.
8. **System Health** — application/API status, database availability, Edge Function health, queue lag, backup age, restore evidence and deployment version.
9. **Support Access** — time-bound, tenant-scoped, purpose-bound access grants with approval and automatic expiry.
10. **Release & Operations** — staging/production release evidence, maintenance windows, rollback reference and incident log.

## 4. Core data model proposal

The existing `organizations`, `profiles`, `roles`, `permissions`, `role_permissions` and `nexus_module_access` objects are tenant/business foundations. They do not by themselves prove a complete global license or subscription lifecycle.

Implement platform governance in a dedicated non-exposed schema (proposed: `platform`) rather than adding global control privileges to ordinary tenant tables.

| Proposed object | Purpose | Key controls |
|---|---|---|
| `platform.operators` | Explicit platform operator membership | Server-controlled identity, active state, MFA requirement, role |
| `platform.plans` | Commercial plan catalog | Versioned plan, seat/usage limits, price metadata, availability |
| `platform.licenses` | License grant for a tenant | Tenant binding, validity window, status, plan version |
| `platform.subscriptions` | Subscription lifecycle | Provider/reference, renewal, grace, cancellation and payment status |
| `platform.entitlements` | Effective module/feature grants | Tenant, module, limits, source license, effective dates |
| `platform.module_catalog` | Module registry | Version, dependencies, compatibility, provisioning contract |
| `platform.trials` | Trial lifecycle | Start/end, scope, conversion, extension approval, expiry |
| `platform.support_grants` | Exceptional support authorization | Tenant, purpose, scopes, approver, expiry, revocation |
| `platform.audit_events` | Append-only platform audit | Actor, action, target, reason, timestamp, correlation ID |
| `platform.usage_snapshots` | Aggregate usage and quota monitoring | Tenant, metric, period, source and retention |

These are proposed names and boundaries, not existing database objects. Final columns, keys, policies, functions and migrations must be derived from the actual database schema and reviewed in isolated staging before implementation.

## 5. Tenant and corporate hierarchy

Keep these concepts separate:

- **Platform tenant:** customer/security boundary for SaaS.
- **Legal entity:** company or legal organization inside a tenant.
- **Branch/business unit:** operational unit belonging to a legal entity.
- **Department:** organizational function and approval scope.

The existing `organizations` table has organization identity/type fields, but a full parent-child legal-entity/branch hierarchy has not yet been proven. A migration must preserve current organization IDs and data; do not repurpose a tenant ID as a branch ID.

For TRANSMIND internal operations, the platform tenant can contain the parent company, rental entities, subsidiaries and business units while keeping financial books and permissions properly scoped.

## 6. License and subscription lifecycle

Recommended state model:

- Tenant: `APPLIED → UNDER_REVIEW → APPROVED → ACTIVE → SUSPENDED → CLOSED`.
- Trial: `PENDING → ACTIVE → CONVERTED | EXPIRED | REVOKED`.
- Subscription: `PENDING → ACTIVE → PAST_DUE → GRACE → SUSPENDED → CANCELLED | EXPIRED`.
- License: `DRAFT → ISSUED → ACTIVE → RENEWAL_DUE → EXPIRED | REVOKED`.

Rules:
- Server-side entitlement checks are authoritative; hiding a menu in the frontend is not security.
- Expiry and grace periods are evaluated server-side using a trusted clock.
- A license cannot grant a module that is unavailable or incompatible with the tenant's platform version.
- Renewal, extension, suspension and revocation create immutable audit events.
- A suspended tenant retains a documented read/export and retention policy; never silently delete business records on expiry.
- A tenant cannot assign itself a platform plan or platform role.
- Commercial billing integration can begin with auditable manual invoice/receipt workflow; payment gateway integration is a later separately scoped phase.

## 7. Exceptional support access

Default: no platform operator can read tenant operational records.

If support access is required:
1. Tenant owner/admin submits or approves a specific support request.
2. Request identifies purpose, resource scope and duration.
3. A second authorized platform operator approves high-risk grants.
4. Access is time-bound and automatically expires.
5. Every read/write is logged with actor, tenant, scope, reason and correlation ID.
6. Bulk export, payroll, bank details, personal identity documents and GPS history require stricter explicit scopes and may remain prohibited.
7. Tenant owner can view and revoke active support grants.

Support access must not be implemented as a hidden global bypass in `SECURITY DEFINER` functions.

## 8. Security architecture

- Platform control tables stay outside exposed schemas and are inaccessible through direct public Data API routes.
- Use server-side authenticated endpoints with explicit platform-operator checks for every action.
- Never authorize from user-editable `user_metadata`.
- Keep service-role/secret keys server-side only.
- Apply least-privilege database grants and tenant-scoped predicates at the trusted boundary.
- Prefer `SECURITY INVOKER`; where `SECURITY DEFINER` is unavoidable, pin `search_path`, validate caller identity and scope, restrict EXECUTE grants, and test negative cases.
- Platform operators and tenant users use separate permission namespaces.
- Require MFA for platform operators and tenant owners.
- Session revocation and role changes must invalidate or revalidate privileged access.
- AI agents may recommend, classify and prepare actions; license changes, billing, payroll, payments, journal posting and support grants require human approval.

## 9. Accounting-first integration

Accounting remains the first implementation priority under Corporate Management System.

Required sequence:
1. Harden current tenant accounting policies and posting paths in staging.
2. Enforce balanced double-entry journals and tenant/legal-entity ownership.
3. Make posted journals immutable; corrections use reversal journals.
4. Apply period-state checks consistently; recommended baseline is to block ordinary posting in `SOFT_CLOSED`, with narrowly scoped, approved exceptions only if later required.
5. Require maker-checker separation for journal posting, payment approval, payroll release, license changes and support grants. Other approval thresholds can be configurable by tenant and amount.
6. Tie invoices, settlements, rental bookings, partner commissions and subscription invoices to auditable accounting events.
7. Reconcile subledgers to general ledger and produce trial balance, P&L, balance sheet and cash-flow reports.

The `SOFT_CLOSED` and maker-checker rules above are recommended defaults for design; they are not yet implemented database policy.

## 10. Acceptance test matrix

Platform control:
- Non-platform tenant owner cannot list, view or mutate another tenant's license or subscription.
- Tenant user cannot create or promote a platform operator.
- Platform operator without the correct permission cannot issue/revoke licenses or grant support access.
- Expired/revoked licenses disable server-side module access even when a user calls the API directly.
- Trial expiry and grace-period transitions are deterministic and auditable.
- Module dependencies and plan limits are enforced server-side.
- Every privileged action produces an append-only audit event.

Tenant boundary:
- Tenant A cannot read or mutate Tenant B records across REST, RPC, Edge Functions, exports, storage and reports.
- Branch and legal-entity scope is enforced independently of tenant membership.
- Platform aggregate dashboards expose only approved aggregates, not underlying personal/transaction records.

Operations:
- Backup age and restore evidence are visible and monitored.
- A failed deployment can be rolled back to a known release.
- Support grants expire and can be revoked immediately.
- MFA and session revocation are tested for privileged users.

Accounting:
- Unauthorized INSERT/UPDATE/DELETE is denied by database policies.
- Unbalanced journals, closed-period postings, cross-tenant accounts and duplicate source events are rejected.
- Posted entries cannot be edited or deleted; reversal preserves history.
- Maker and checker cannot be the same actor for mandatory high-risk approvals.

## 11. Delivery sequence

1. Isolated staging and security baseline.
2. Accounting policy/posting remediation and automated negative tests.
3. Platform identity and tenant registry.
4. License, trial, subscription and entitlement engine.
5. Super Admin Control Center UI and authenticated APIs.
6. Module catalog/provisioning and tenant onboarding.
7. Corporate Management System expansion.
8. Rental/Fleet/GPS hybrid integration.
9. Load, security, backup/restore and user acceptance tests.
10. Owner-approved controlled pilot, then phased commercial rollout.

## 12. Current implementation status

As of this architecture baseline:
- The repository's NEXUS shell contains tenant administration and operational modules.
- A platform-wide Super Admin workspace and complete license/subscription lifecycle have not been verified in the inspected application source.
- Production and Development have unresolved security findings.
- Existing Development is not accepted as isolated pilot staging.
- No dedicated staging environment has been provisioned.
- This document is an architecture proposal only; it is not a deployed feature or a claim of production readiness.

**Release decision: BLOCKED pending isolated staging, implementation, tests and owner sign-off.**
