#!/bin/bash
# Se ejecuta UNA sola vez, cuando el contenedor de PostgreSQL arranca con la base vacía.
# Carga: compatibilidad → scripts de cada plataforma (aplicar.sh) → datos migrados (si existen).
set -euo pipefail

: "${AUTHENTICATOR_PASSWORD:?Falta AUTHENTICATOR_PASSWORD en .env}"
: "${JWT_SECRET:?Falta JWT_SECRET en .env}"

PSQL=(psql -v ON_ERROR_STOP=1 -q --username "$POSTGRES_USER" --dbname "$POSTGRES_DB")

echo ">> Orion Nova: capa de compatibilidad"
"${PSQL[@]}" -v authenticator_pass="$AUTHENTICATOR_PASSWORD" -v jwt_secret="$JWT_SECRET" \
  -f /nova/db/00_compat_supabase.sql
bash /nova/db/aplicar.sh

if [ -f /nova/datos/migracion.sql ]; then
  echo ">> Orion Nova: cargando datos migrados desde Supabase"
  "${PSQL[@]}" -f /nova/datos/migracion.sql
else
  echo ">> Orion Nova: no hay datos/migracion.sql; la base queda vacía (crea tu usuario y hazte admin)"
fi
echo ">> Orion Nova: base lista"
