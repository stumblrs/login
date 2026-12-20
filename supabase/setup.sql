-- Run this ONCE in the Supabase SQL editor, AFTER `npm run db:push`.
-- Safe to re-run. Prisma creates the tables; this file adds what Prisma cannot
-- manage: the auth trigger, grants, constraints and Row Level Security.
--
-- GOAL: only users who signed in with a wallet (Web3 provider) can touch any data.
-- No anonymous role access, no anonymous (guest) users, no email/phone users.

-- ---------------------------------------------------------------------------
-- 0) Wallet-user check, used by every policy.
--    Anonymous sign-ins get role `authenticated` too, but with the claim
--    is_anonymous = true, so we must check the JWT, not just the role.
--    If you ever find real wallet users locked out, look at
--    `select raw_app_meta_data from auth.users;` and fix the provider name here.
-- ---------------------------------------------------------------------------
create or replace function public.is_wallet_user()
returns boolean
language sql
stable
as $$
  select
    coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
    and coalesce(auth.jwt() -> 'app_metadata' -> 'providers', '[]'::jsonb)
        @> '["web3"]'::jsonb;
$$;

revoke execute on function public.is_wallet_user() from public, anon;
grant  execute on function public.is_wallet_user() to authenticated;

-- ---------------------------------------------------------------------------
-- 1) Profile trigger: create / enrich a profile when an auth user is created.
--    Web3 users carry their wallet in raw_user_meta_data -> custom_claims.
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  claims jsonb := coalesce(new.raw_user_meta_data -> 'custom_claims', '{}'::jsonb);
begin
  insert into public.profiles (id, wallet_address, chain)
  values (new.id, claims ->> 'address', claims ->> 'chain')
  on conflict (id) do update
    set wallet_address = coalesce(public.profiles.wallet_address, excluded.wallet_address),
        chain          = coalesce(public.profiles.chain, excluded.chain);
  return new;
end;
$$;

-- A SECURITY DEFINER function in `public` is callable over the API (RPC).
-- Nobody should call this directly; the trigger does not need EXECUTE rights.
revoke execute on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert or update of raw_user_meta_data on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- 2) Handle rules (Prisma cannot express these). Lowercase only, 3-15 chars.
-- ---------------------------------------------------------------------------
alter table public.profiles drop constraint if exists profiles_username_format;
alter table public.profiles
  add constraint profiles_username_format
  check (username is null or username ~ '^[a-z0-9_]{3,15}$');

-- ---------------------------------------------------------------------------
-- 3) Lock out the `anon` role completely (now and for future tables).
-- ---------------------------------------------------------------------------
revoke all on all tables    in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables    from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke execute on functions from anon;

-- ---------------------------------------------------------------------------
-- 4) Row Level Security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.notes    enable row level security;

-- Table privileges for signed-in users. Wallet address / chain are
-- server-managed: clients can only edit username and avatar_url.
grant usage on schema public to authenticated;

revoke all on public.profiles from authenticated;
grant select on public.profiles to authenticated;
grant update (username, avatar_url) on public.profiles to authenticated;

revoke all on public.notes from authenticated;
grant select, insert, update, delete on public.notes to authenticated;

-- Restrictive policies are AND-ed with every permissive policy below, so even
-- if a permissive policy is added later by mistake, anonymous users and
-- non-wallet users still get nothing. Add one per new table.
drop policy if exists "wallet users only" on public.profiles;
create policy "wallet users only" on public.profiles
  as restrictive for all to authenticated
  using (public.is_wallet_user())
  with check (public.is_wallet_user());

drop policy if exists "wallet users only" on public.notes;
create policy "wallet users only" on public.notes
  as restrictive for all to authenticated
  using (public.is_wallet_user())
  with check (public.is_wallet_user());

-- Profiles: every signed-in wallet user can read profiles (social app),
-- but only edit their own.
drop policy if exists "profiles: read own" on public.profiles;
drop policy if exists "profiles: read all" on public.profiles;
create policy "profiles: read all"
  on public.profiles for select to authenticated
  using (true);

drop policy if exists "profiles: update own" on public.profiles;
create policy "profiles: update own"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- Notes: private to the owner.
drop policy if exists "notes: owner full access" on public.notes;
create policy "notes: owner full access"
  on public.notes for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));
