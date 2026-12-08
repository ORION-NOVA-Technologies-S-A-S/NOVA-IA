#!/bin/bash
# Orion Nova · prueba rápida de que todo responde.
# Uso: ./verificar.sh                      (NOVA en :8080 y página principal en :8081 de esta máquina)
#      ./verificar.sh URL_NOVA URL_PRINCIPAL   (p. ej. los dominios públicos)
set -uo pipefail
cd "$(dirname "$0")"
[ -f .env ] && set -a && . ./.env && set +a
NOVA="${1:-http://127.0.0.1:${NOVA_PUERTO:-8080}}"
PRIN="${2:-http://127.0.0.1:${PRINCIPAL_PUERTO:-8081}}"
ok=0; mal=0
chk() { if [ "$2" = "$3" ]; then echo "  OK    $1"; ok=$((ok+1)); else echo "  FALLA $1 (esperaba $3, llegó $2)"; mal=$((mal+1)); fi; }
code() { curl -s --retry 3 --retry-connrefused --retry-delay 1 -o /dev/null -w '%{http_code}' "$@"; }

# Espera hasta 20 s a que Nginx responda (justo después de arrancar puede tardar un poco)
for i in $(seq 1 20); do curl -s -o /dev/null "$NOVA/" && break; sleep 1; done

echo "NOVA Restaurantes y Hoteles · $NOVA"
chk "página"                     "$(code "$NOVA/")" 200
chk "cartas públicas"            "$(code "$NOVA/rest/v1/docs?coll=eq.menus&select=path&limit=1")" 200
chk "pedidos ocultos sin sesión" "$(curl -s "$NOVA/rest/v1/docs?coll=eq.orders&select=path")" "[]"
chk "administradores ocultos"    "$(code "$NOVA/rest/v1/admins")" 401
chk "ingreso responde"           "$(code -X POST "$NOVA/auth/v1/token?grant_type=password" -H 'Content-Type: application/json' -d '{"email":"nadie@usuarios.novaia.app","password":"xxxxxxxx"}')" 400

echo "Página principal · $PRIN"
chk "página"                     "$(code "$PRIN/")" 200
chk "privacidad"                 "$(code "$PRIN/privacidad.html")" 200
chk "imagen del sitio"           "$(code "$PRIN/assets/imagenes/image.png")" 200
chk "documentos internos ocultos" "$(code "$PRIN/docs/04_Legal/RUT.md")" 404
chk "cotizaciones ocultas"       "$(code "$PRIN/rest/v1/cotizaciones")" 401
chk "cotizar valida datos"       "$(code -X POST "$PRIN/functions/v1/cotizar" -H 'Content-Type: application/json' -d '{"nombre":"x"}')" 400
chk "recuperar clave responde"   "$(code -X POST "$PRIN/functions/v1/recuperar-clave" -H 'Content-Type: application/json' -d '{"accion":"nada","usuario":"nadie"}')" "$([ -n "${BREVO_API_KEY:-}" ] && echo 400 || echo 503)"
chk "cambiar clave pide sesión"  "$(code -X PUT "$PRIN/auth/v1/user" -H 'Content-Type: application/json' -d '{"password":"xxxxxxxxxx"}')" 401
echo "Resultado: $ok bien, $mal con falla"
[ -z "${BREVO_API_KEY:-}" ] && echo "Aviso: falta BREVO_API_KEY en .env → recuperar contraseña y avisos de cotización por correo están apagados."
[ "$mal" -eq 0 ]
