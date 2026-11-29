# Development-only Edge Functions

Functions in this directory are deployed only to the development sandbox. They are not part of `supabase/functions` and must not be included in a production `functions deploy --all` operation.

The current `transmind-ai-crm` implementation expects the development `organization_id` schema and is not compatible with the current production Customer Care schema. Do not deploy it to production until a production-shaped staging branch exists and a migration adapter is implemented.
