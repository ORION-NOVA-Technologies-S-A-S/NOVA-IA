# Rutas compartidas por todos los sitios de Orion Nova (mismas rutas que usaba Supabase).
#   /rest/v1/*       → PostgREST (esquema public)
#   /auth/v1/*       → funciones de ingreso (esquema auth_api)
#   /functions/v1/*  → servicio "funciones" (cotizar, recuperar-clave)

location /rest/v1/ {
  limit_req zone=api burst=40 nodelay;
  proxy_set_header Content-Profile "";
  proxy_set_header Accept-Profile "";
  proxy_set_header Host $host;
  proxy_pass http://postgrest/;
}

location = /auth/v1/signup {
  limit_req zone=ingreso burst=5 nodelay;
  proxy_set_header Content-Profile auth_api;
  proxy_set_header Content-Type application/json;
  proxy_pass http://postgrest/rpc/signup;
}
location = /auth/v1/token {
  limit_req zone=ingreso burst=10 nodelay;
  proxy_set_header Content-Profile auth_api;
  proxy_set_header Content-Type application/json;
  set $rpc "";
  if ($arg_grant_type = "password")      { set $rpc token_password; }
  if ($arg_grant_type = "refresh_token") { set $rpc token_refresh; }
  if ($rpc = "") { return 400 '{"message":"grant_type no soportado"}'; }
  rewrite ^ /rpc/$rpc? break;
  proxy_pass http://postgrest;
}
location = /auth/v1/logout {
  proxy_set_header Content-Profile auth_api;
  proxy_set_header Content-Type application/json;
  proxy_method POST;
  proxy_set_body '{}';
  proxy_pass http://postgrest/rpc/logout;
}
# PUT /auth/v1/user {password} → cambiar la propia contraseña (con sesión)
location = /auth/v1/user {
  limit_req zone=ingreso burst=5 nodelay;
  if ($request_method != PUT) { return 405; }
  proxy_set_header Content-Profile auth_api;
  proxy_set_header Content-Type application/json;
  proxy_method POST;
  proxy_pass http://postgrest/rpc/update_user;
}
location /auth/ { return 404; }

location /functions/v1/ {
  limit_req zone=ingreso burst=10 nodelay;
  proxy_set_header X-Real-IP $remote_addr;
  proxy_pass http://funciones:8000;
}
