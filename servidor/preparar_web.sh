#!/bin/bash
# Copia las páginas de Orion Nova a web/ y las apunta a ESTE servidor en vez de Supabase.
#   web/nova/       ← NOVA Restaurantes y Hoteles   (../index.html)
#   web/principal/  ← Página principal              (repositorio orion-master-plan, junto a NOVA-IA)
# Los repositorios no se tocan: GitHub Pages sigue igual hasta que cambies el dominio.
set -euo pipefail
cd "$(dirname "$0")"
[ -f .env ] && set -a && . ./.env && set +a
PRINCIPAL_DIR="${PRINCIPAL_DIR:-../../orion-master-plan}"

# ---------- NOVA ----------
rm -rf web/nova.tmp && mkdir -p web/nova.tmp
sed -E 's|<script>window\.NOVA_CONFIG=\{[^<]*\};</script>|<script>window.NOVA_CONFIG={"url": location.origin, "key": "orion-servidor-propio"};</script>|' \
  ../index.html > web/nova.tmp/index.html
if grep -q 'supabase\.co' web/nova.tmp/index.html; then
  echo "ERROR: NOVA todavía apunta a Supabase; revisa la línea NOVA_CONFIG de index.html"; exit 1
fi
rm -rf web/nova && mv web/nova.tmp web/nova
rm -f web/index.html   # versión anterior (antes de tener varios sitios)
echo ">> NOVA lista en web/nova (apunta a este servidor)"

# ---------- Página principal ----------
if [ ! -f "$PRINCIPAL_DIR/index.html" ]; then
  echo ">> AVISO: no encontré la página principal en $PRINCIPAL_DIR"
  echo "   Clónala junto a NOVA-IA:  git clone https://github.com/ORION-NOVA-Technologies-S-A-S/orion-master-plan.git ~/orion-master-plan"
  mkdir -p web/principal
  exit 0
fi
rm -rf web/principal.tmp && mkdir -p web/principal.tmp/docs
# Solo los archivos públicos del sitio (no se publican documentos internos, legales ni diapositivas)
for f in privacidad.html robots.txt sitemap.xml; do
  [ -f "$PRINCIPAL_DIR/$f" ] && cp "$PRINCIPAL_DIR/$f" web/principal.tmp/
done
for d in assets/imagenes assets/portafolio assets/personajes; do
  [ -d "$PRINCIPAL_DIR/$d" ] && mkdir -p "web/principal.tmp/$d" && cp -r "$PRINCIPAL_DIR/$d/." "web/principal.tmp/$d/"
done
[ -f "$PRINCIPAL_DIR/docs/politica-privacidad.html" ] && cp "$PRINCIPAL_DIR/docs/politica-privacidad.html" web/principal.tmp/docs/
sed -E 's|const CFG = \{ url:"https://[a-z0-9]+\.supabase\.co", key:"[^"]*" \};|const CFG = { url:location.origin, key:"orion-servidor-propio" };|' \
  "$PRINCIPAL_DIR/index.html" > web/principal.tmp/index.html
if grep -q 'supabase\.co' web/principal.tmp/index.html; then
  echo "ERROR: la página principal todavía apunta a Supabase; revisa la línea 'const CFG' de su index.html"; exit 1
fi
rm -rf web/principal && mv web/principal.tmp web/principal
echo ">> Página principal lista en web/principal (apunta a este servidor)"
