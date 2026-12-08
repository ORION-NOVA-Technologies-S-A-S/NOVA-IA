-- =====================================================================
-- NOVA en servidor propio · Capa de compatibilidad con Supabase
-- Crea los roles (anon, authenticated, authenticator), el esquema auth,
-- auth.users y auth.uid(), para que supabase/01_nova_fase1.sql funcione
-- sin cambios en PostgreSQL normal + PostgREST.
-- Variables psql: :authenticator_pass  :jwt_secret
-- =====================================================================
\set ON_ERROR_STOP on

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator login noinherit; end if;
  -- service_role: solo lo usa el servicio "funciones" del servidor (nunca la página). Salta las reglas RLS, como en Supabase.
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin noinherit bypassrls; end if;
end $$;
alter role authenticator with password :'authenticator_pass';
grant anon, authenticated, service_role to authenticator;

grant usage on schema public to anon, authenticated, service_role;
grant usage on schema extensions to anon, authenticated, service_role;


-- ---------------------------------------------------------------------
-- Esquema auth (igual en nombres a Supabase)
-- ---------------------------------------------------------------------
create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;

create table if not exists auth.users (
  id                  uuid primary key default gen_random_uuid(),
  email               text not null unique,
  encrypted_password  text not null,                 -- bcrypt ($2a$/$2b$), igual que Supabase
  raw_user_meta_data  jsonb not null default '{}'::jsonb,
  created_at          timestamptz not null default now(),
  last_sign_in_at     timestamptz
);
revoke all on auth.users from public, anon, authenticated;

create table if not exists auth.refresh_tokens (
  token       text primary key,
  user_id     uuid not null references auth.users(id) on delete cascade,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  revoked     boolean not null default false
);
create index if not exists refresh_tokens_user_idx on auth.refresh_tokens (user_id);
revoke all on auth.refresh_tokens from public, anon, authenticated;

-- Registro de qué scripts de cada plataforma ya se aplicaron (lo usa db/aplicar.sh)
create table if not exists auth.migraciones (
  nombre    text primary key,
  aplicada  timestamptz not null default now()
);
revoke all on auth.migraciones from public, anon, authenticated;

-- Secreto con el que se firman los tokens (el mismo que usa PostgREST). Nadie lo lee desde la API.
create table if not exists auth.config (
  id          boolean primary key default true check (id),
  jwt_secret  text not null check (length(jwt_secret) >= 32),
  access_ttl  int  not null default 3600,           -- 1 hora
  refresh_ttl int  not null default 2592000         -- 30 días
);
revoke all on auth.config from public, anon, authenticated;
insert into auth.config (jwt_secret) values (:'jwt_secret')
  on conflict (id) do update set jwt_secret = excluded.jwt_secret;

-- Quién hace la consulta: PostgREST deja el JWT verificado en request.jwt.claims
create or replace function auth.jwt() returns jsonb
language sql stable as
$$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;

create or replace function auth.uid() returns uuid
language sql stable as
$$ select nullif(auth.jwt()->>'sub', '')::uuid $$;

create or replace function auth.role() returns text
language sql stable as
$$ select coalesce(auth.jwt()->>'role', 'anon') $$;

grant execute on function auth.jwt(), auth.uid(), auth.role() to anon, authenticated, service_role;
