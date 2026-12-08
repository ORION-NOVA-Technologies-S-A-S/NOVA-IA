#!/bin/bash
# Orion Nova · instalación del servidor (Ubuntu con Docker). Ejecutar desde la carpeta servidor/:
#   ./instalar.sh
set -euo pipefail
cd "$(dirname "$0")"

command -v docker >/dev/null || { echo "Falta Docker. Mira LEEME.md, paso 1."; exit 1; }

# 1) Claves: se generan solas la primera vez
if [ ! -f .env ]; then
  gen() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c "$1"; }
  sed -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(gen 32)|" \
      -e "s|^AUTHENTICATOR_PASSWORD=.*|AUTHENTICATOR_PASSWORD=$(gen 32)|" \
      -e "s|^JWT_SECRET=.*|JWT_SECRET=$(gen 48)|" .env.example > .env
  chmod 600 .env
  echo ">> Creé .env con claves nuevas (guárdalo en un lugar seguro)."
fi

set -a; . ./.env; set +a
PRINCIPAL_DIR="${PRINCIPAL_DIR:-../../orion-master-plan}"

# 2) Páginas (NOVA y página principal)
if [ ! -d "$PRINCIPAL_DIR" ]; then
  echo ">> Clonando la página principal en $PRINCIPAL_DIR"
  git clone https://github.com/ORION-NOVA-Technologies-S-A-S/orion-master-plan.git "$PRINCIPAL_DIR"
fi
./preparar_web.sh

# 3) Datos migrados
mkdir -p datos
if [ -f datos/migracion.sql ]; then echo ">> Se cargarán los datos de datos/migracion.sql";
else echo ">> AVISO: no está datos/migracion.sql → NOVA arranca sin usuarios ni cartas."; fi

# 4) Arrancar
docker compose up -d
echo ">> Esperando a que la base esté lista…"
for i in $(seq 1 60); do
  if docker compose exec -T db pg_isready -U postgres -d nova >/dev/null 2>&1 \
     && curl -fsS "http://localhost:${NOVA_PUERTO:-8080}/rest/v1/docs?coll=eq.settings&select=path&limit=1" >/dev/null 2>&1; then
    break; fi
  sleep 2
done

./verificar.sh
IP=$(hostname -I | awk '{print $1}')
echo
echo "NOVA Restaurantes y Hoteles:  http://$IP:${NOVA_PUERTO:-8080}"
echo "Página principal:             http://$IP:${PRINCIPAL_PUERTO:-8081}"
echo "Para publicarla en internet sigue LEEME.md, paso 5 (túnel de Cloudflare)."
