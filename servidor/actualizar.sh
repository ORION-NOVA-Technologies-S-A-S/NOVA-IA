#!/bin/bash
# Orion Nova · trae los últimos cambios de GitHub (NOVA-IA y página principal) y los publica
# en el servidor SIN borrar datos. Sirve también para pasar de la versión "solo NOVA" a la de varios sitios.
set -euo pipefail
cd "$(dirname "$0")"
[ -f .env ] || { echo "No hay .env: la primera vez usa ./instalar.sh"; exit 1; }

# Variables nuevas de .env.example que aún no estén en .env (sin tocar las que ya tienes)
while IFS= read -r linea; do
  clave="${linea%%=*}"
  [[ "$linea" =~ ^[A-Z_]+= ]] || continue
  grep -q "^$clave=" .env || { echo "$linea" >> .env; echo ">> .env: agregué $clave"; }
done < .env.example
set -a; . ./.env; set +a
PRINCIPAL_DIR="${PRINCIPAL_DIR:-../../orion-master-plan}"

git -C .. pull --ff-only
if [ -d "$PRINCIPAL_DIR/.git" ]; then git -C "$PRINCIPAL_DIR" pull --ff-only; fi

./preparar_web.sh
docker compose pull -q
docker compose up -d --remove-orphans
echo ">> Esperando a la base…"
until docker compose exec -T db pg_isready -U postgres -d nova >/dev/null 2>&1; do sleep 2; done

echo ">> Aplicando cambios de la base (no borra datos)"
docker compose exec -T db bash -c \
  'psql -v ON_ERROR_STOP=1 -q -U postgres -d nova -v authenticator_pass="$AUTHENTICATOR_PASSWORD" -v jwt_secret="$JWT_SECRET" -f /nova/db/00_compat_supabase.sql && bash /nova/db/aplicar.sh'
docker compose restart postgrest web >/dev/null
sleep 3
./verificar.sh
