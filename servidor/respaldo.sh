#!/bin/bash
# NOVA · copia de seguridad diaria de la base. Guarda 14 días en servidor/respaldos/.
# Programarla (03:00 hora Colombia):  crontab -e   y agrega:
#   0 3 * * * /ruta/a/NOVA-IA/servidor/respaldo.sh >> /ruta/a/NOVA-IA/servidor/respaldos/log.txt 2>&1
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p respaldos
f="respaldos/nova_$(date +%Y-%m-%d_%H%M).sql.gz"
docker compose exec -T db pg_dump -U postgres -d nova --no-owner --clean --if-exists | gzip > "$f"
docker compose exec -T db psql -U postgres -d nova -qtAc "select auth_api.limpiar_tokens()" >/dev/null
find respaldos -name 'nova_*.sql.gz' -mtime +14 -delete
echo "$(date '+%F %T') respaldo listo: $f ($(du -h "$f" | cut -f1))"
