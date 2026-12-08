-- =====================================================================
-- NOVA en servidor propio · Ingreso de usuarios (reemplaza Supabase Auth)
-- Responde con la misma forma que /auth/v1 de Supabase, así la página
-- no cambia: registro, ingreso con contraseña, renovación y salida.
-- Nginx dirige /auth/v1/* a estas funciones (esquema auth_api).
-- =====================================================================
\set ON_ERROR_STOP on

create schema if not exists auth_api;
grant usage on schema auth_api to anon, authenticated;

-- base64url sin relleno
create or replace function auth_api._b64url(b bytea) returns text
language sql immutable as
$$ select translate(encode(b, 'base64'), E'+/=\n', '-_') $$;

create or replace function auth_api._firmar(payload jsonb) returns text
language plpgsql stable security definer set search_path = auth, extensions, pg_temp as $$
declare s text; h text; p text;
begin
  select jwt_secret into s from auth.config;
  h := auth_api._b64url(convert_to('{"alg":"HS256","typ":"JWT"}', 'utf8'));
  p := auth_api._b64url(convert_to(payload::text, 'utf8'));
  return h || '.' || p || '.' ||
         auth_api._b64url(extensions.hmac(convert_to(h || '.' || p, 'utf8'), convert_to(s, 'utf8'), 'sha256'));
end $$;

-- Sesión con la forma de Supabase: access_token, refresh_token, expires_in, user
create or replace function auth_api._sesion(u auth.users) returns json
language plpgsql volatile security definer set search_path = auth, extensions, pg_temp as $$
declare c auth.config; ahora bigint := floor(extract(epoch from now()))::bigint; rt text;
begin
  select * into c from auth.config;
  rt := encode(extensions.gen_random_bytes(32), 'hex');
  insert into auth.refresh_tokens (token, user_id, expires_at)
    values (rt, u.id, now() + make_interval(secs => c.refresh_ttl));
  update auth.users set last_sign_in_at = now() where id = u.id;
  return json_build_object(
    'access_token', auth_api._firmar(jsonb_build_object(
        'sub', u.id, 'role', 'authenticated', 'aud', 'authenticated',
        'email', u.email, 'user_metadata', u.raw_user_meta_data,
        'iat', ahora, 'exp', ahora + c.access_ttl)),
    'token_type', 'bearer',
    'expires_in', c.access_ttl,
    'refresh_token', rt,
    'user', json_build_object('id', u.id, 'email', u.email, 'user_metadata', u.raw_user_meta_data,
                              'created_at', u.created_at));
end $$;

-- POST /auth/v1/signup  {email, password, data}
create or replace function auth_api.signup(email text, password text, data jsonb default '{}'::jsonb)
returns json
language plpgsql volatile security definer set search_path = auth, extensions, pg_temp as $$
declare u auth.users; e text := lower(trim(signup.email));
begin
  if e is null or e !~ '^[^@\s]+@[^@\s]+$' then
    raise sqlstate 'PT400' using message = 'Unable to validate email address: invalid format';
  end if;
  if coalesce(length(signup.password), 0) < 6 then
    raise sqlstate 'PT422' using message = 'Password should be at least 6 characters';
  end if;
  if length(signup.password) > 72 then
    raise sqlstate 'PT422' using message = 'Password is too long (max 72)';
  end if;
  if exists (select 1 from auth.users x where x.email = e) then
    raise sqlstate 'PT422' using message = 'User already registered';
  end if;
  insert into auth.users (email, encrypted_password, raw_user_meta_data)
    values (e, extensions.crypt(signup.password, extensions.gen_salt('bf', 10)), coalesce(signup.data, '{}'::jsonb))
    returning * into u;
  return auth_api._sesion(u);
end $$;

-- POST /auth/v1/token?grant_type=password  {email, password}
create or replace function auth_api.token_password(email text, password text)
returns json
language plpgsql volatile security definer set search_path = auth, extensions, pg_temp as $$
declare u auth.users;
begin
  select * into u from auth.users x where x.email = lower(trim(token_password.email));
  if not found or u.encrypted_password <> extensions.crypt(coalesce(token_password.password, ''), u.encrypted_password) then
    perform pg_sleep(0.3);   -- frena los intentos de adivinar
    raise sqlstate 'PT400' using message = 'Invalid login credentials';
  end if;
  return auth_api._sesion(u);
end $$;

-- POST /auth/v1/token?grant_type=refresh_token  {refresh_token}
-- Cada token de renovación sirve una sola vez (se rota).
create or replace function auth_api.token_refresh(refresh_token text)
returns json
language plpgsql volatile security definer set search_path = auth, extensions, pg_temp as $$
declare r auth.refresh_tokens; u auth.users;
begin
  update auth.refresh_tokens t set revoked = true
   where t.token = token_refresh.refresh_token and not t.revoked and t.expires_at > now()
   returning * into r;
  if not found then
    raise sqlstate 'PT400' using message = 'Invalid Refresh Token';
  end if;
  select * into u from auth.users where id = r.user_id;
  return auth_api._sesion(u);
end $$;

-- POST /auth/v1/logout  (con el token de acceso) → cierra todas las sesiones de ese usuario
create or replace function auth_api.logout()
returns json
language plpgsql volatile security definer set search_path = auth, extensions, pg_temp as $$
begin
  update auth.refresh_tokens set revoked = true where user_id = auth.uid() and not revoked;
  return '{}'::json;
end $$;

-- Limpieza de tokens viejos (la llama respaldo.sh cada noche)
create or replace function auth_api.limpiar_tokens() returns int
language sql volatile security definer set search_path = auth, pg_temp as $$
  with d as (delete from auth.refresh_tokens where revoked or expires_at < now() - interval '1 day' returning 1)
  select count(*)::int from d;
$$;

revoke all on all functions in schema auth_api from public;
grant execute on function auth_api.signup(text, text, jsonb),
                         auth_api.token_password(text, text),
                         auth_api.token_refresh(text) to anon, authenticated;
grant execute on function auth_api.logout() to authenticated;

-- PostgREST recarga su caché de funciones
notify pgrst, 'reload schema';
