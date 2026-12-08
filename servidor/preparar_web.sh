#!/bin/bash
# Copia la página de NOVA (../index.html) a web/ y la apunta a ESTE servidor en vez de Supabase.
# El index.html del repositorio no se toca (GitHub Pages sigue igual hasta que cambies el dominio).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p web
sed -E 's|<script>window\.NOVA_CONFIG=\{[^<]*\};</script>|<script>window.NOVA_CONFIG={"url": location.origin, "key": "nova-servidor-propio"};</script>|' \
  ../index.html > web/index.html
if grep -q 'supabase\.co' web/index.html; then
  echo "ERROR: la página todavía apunta a Supabase; revisa la línea NOVA_CONFIG de index.html"; exit 1
fi
echo ">> Página lista en web/index.html (apunta a este servidor)"
