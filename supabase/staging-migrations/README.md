# Development-only database migrations

These SQL files were applied and tested only against the isolated development sandbox project `unbysxbtzuncifugiqql`.

**Do not run these files against production.** They assume the newer development schema (`organizations`, `profiles`, `ledger_accounts`, `ar_invoices`, `ap_bills`, and related objects). The production project currently has a different schema model (`nexus_org_units`, `nexus_business_units`, `ledger_entries`, `transactions`, `refunds`, `user_profiles`, and other production-specific tables).

The files are intentionally outside `supabase/migrations/` so Supabase CLI migration pushes do not apply them automatically.

A true production-shaped staging environment has not yet been created. The Supabase production project currently has no development branches. Creating a branch may incur hourly compute charges and requires explicit cost approval.
