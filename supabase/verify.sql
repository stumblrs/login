-- Run in the SQL editor to audit the lock-down. Expected results in comments.

-- 1) The anon role must have NO table privileges in public  -> 0 rows
select grantee, table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public' and grantee = 'anon';

-- 2) RLS must be on for every table                          -> rowsecurity = true
select tablename, rowsecurity from pg_tables where schemaname = 'public';

-- 3) Every table needs the restrictive "wallet users only" policy
select tablename, policyname, permissive, cmd
from pg_policies where schemaname = 'public' order by tablename, policyname;

-- 4) No guest / email / phone users should ever exist        -> 0 rows
select id, email, phone, is_anonymous, raw_app_meta_data
from auth.users
where is_anonymous
   or email is not null
   or phone is not null
   or not (coalesce(raw_app_meta_data -> 'providers', '[]'::jsonb) @> '["web3"]'::jsonb);
