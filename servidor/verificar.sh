#!/bin/bash
# NOVA · prueba rápida de que todo responde. Uso: ./verificar.sh [url]   (por defecto http://localhost:8080)
set -uo pipefail
cd "$(dirname "$0")"
[ -f .env ] && set -a && . ./.env && set +a
URL="${1:-http://localhost:${NOVA_PUERTO:-8080}}"
ok=0; mal=0
chk() { if [ "$2" = "$3" ]; then echo "  OK   $1"; ok=$((ok+1)); else echo "  FALLA $1 (esperaba $3, llegó $2)"; mal=$((mal+1)); fi; }

echo "Verificando NOVA en $URL"
chk "página"                 "$(curl -s -o /dev/null -w '%{http_code}' "$URL/")" 200
chk "datos públicos (cartas)" "$(curl -s -o /dev/null -w '%{http_code}' "$URL/rest/v1/docs?coll=eq.menus&select=path&limit=1")" 200
chk "pedidos ocultos sin sesión" "$(curl -s "$URL/rest/v1/docs?coll=eq.orders&select=path")" "[]"
chk "cuentas ocultas"        "$(curl -s -o /dev/null -w '%{http_code}' "$URL/rest/v1/admins")" 401
chk "ingreso responde"       "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$URL/auth/v1/token?grant_type=password" \
                                 -H 'Content-Type: application/json' -d '{"email":"nadie@usuarios.novaia.app","password":"xxxxxxxx"}')" 400
echo "Resultado: $ok bien, $mal con falla"
[ "$mal" -eq 0 ]
