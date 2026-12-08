#!/bin/bash
# NOVA · trae los últimos cambios de GitHub y los publica en el servidor sin borrar datos.
set -euo pipefail
cd "$(dirname "$0")"
git -C .. pull --ff-only
./preparar_web.sh
docker compose pull -q
docker compose up -d
docker compose exec -T db psql -U postgres -d nova -v ON_ERROR_STOP=1 -q -f /nova/db/01_ingreso.sql
docker compose exec -T db psql -U postgres -d nova -v ON_ERROR_STOP=1 -q -f /nova/esquema/01_nova_fase1.sql
docker compose exec -T db psql -U postgres -d nova -qc "notify pgrst, 'reload schema'"
./verificar.sh
