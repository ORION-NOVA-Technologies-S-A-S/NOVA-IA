#!/bin/bash
# Se ejecuta UNA sola vez, cuando el contenedor de PostgreSQL arranca con la base vacía.
# Carga: compatibilidad → ingreso → esquema de NOVA (el mismo de Supabase) → datos migrados (si existen).
set -euo pipefail

: "${AUTHENTICATOR_PASSWORD:?Falta AUTHENTICATOR_PASSWORD en .env}"
: "${JWT_SECRET:?Falta JWT_SECRET en .env}"

PSQL=(psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB")

echo ">> NOVA: capa de compatibilidad"
"${PSQL[@]}" -v authenticator_pass="$AUTHENTICATOR_PASSWORD" -v jwt_secret="$JWT_SECRET" \
  -f /nova/db/00_compat_supabase.sql
echo ">> NOVA: ingreso de usuarios"
"${PSQL[@]}" -f /nova/db/01_ingreso.sql
echo ">> NOVA: tablas, reglas y seguridad (supabase/01_nova_fase1.sql)"
"${PSQL[@]}" -f /nova/esquema/01_nova_fase1.sql

if [ -f /nova/datos/migracion.sql ]; then
  echo ">> NOVA: cargando datos migrados desde Supabase"
  "${PSQL[@]}" -f /nova/datos/migracion.sql
else
  echo ">> NOVA: no hay datos/migracion.sql; la base queda vacía (crea tu usuario y hazte admin)"
fi
echo ">> NOVA: base lista"
