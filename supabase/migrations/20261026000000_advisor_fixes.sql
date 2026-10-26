-- Supabase advisor fixes after the first apply.
-- 0011 function_search_path_mutable: pin search_path (bodies are fully qualified).
alter function portal.expo_is_open() set search_path = '';
alter function portal.can_browse_directory() set search_path = '';
alter function portal.touch_updated_at() set search_path = '';

-- 0001 unindexed_foreign_keys: index the FKs that queries and cascades actually walk.
-- (audit_log / granted_by / approved_by / author_id stay unindexed until a query needs them.)
create index on portal.memberships (org_id);
create index on portal.providers (org_id);
create index on portal.person_categories (category);
create index on portal.provider_categories (category);
create index on portal.matches (category);
