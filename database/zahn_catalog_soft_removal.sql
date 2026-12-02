-- Keep removed definitions for restore and default-item tombstones.
alter table public.zahn_catalog add column if not exists deleted boolean not null default false;
-- Existing owner-scoped SELECT/INSERT/UPDATE RLS policies continue to apply.
