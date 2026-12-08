#!/bin/bash
# Aplica a la base "nova" los scripts de todas las plataformas, en orden.
#  - "siempre": scripts que se pueden repetir sin daño; se ejecutan cada vez (traen correcciones).
#  - "una vez": scripts que solo se pueden ejecutar una vez; quedan anotados en auth.migraciones.
# Se usa dentro del contenedor db:  /nova/db/aplicar.sh   (lo llaman init.sh y actualizar.sh)
set -euo pipefail
PSQL=(psql -v ON_ERROR_STOP=1 -q --username "${POSTGRES_USER:-postgres}" --dbname "${POSTGRES_DB:-nova}")

siempre() {
  echo "   · $1"
  "${PSQL[@]}" -f "$2"
}
una_vez() {
  local nombre="$1" archivo="$2"
  if [ ! -f "$archivo" ]; then echo "   · $nombre (no encontrado, se omite)"; return; fi
  if [ "$("${PSQL[@]}" -tAc "select 1 from auth.migraciones where nombre = '$nombre'")" = "1" ]; then return; fi
  echo "   · $nombre (nuevo)"
  "${PSQL[@]}" -1 -f "$archivo"
  "${PSQL[@]}" -c "insert into auth.migraciones (nombre) values ('$nombre')"
}

echo ">> Plataforma: ingreso y compatibilidad"
siempre "ingreso de usuarios" /nova/db/01_ingreso.sql

echo ">> Plataforma: NOVA Restaurantes y Hoteles"
siempre "nova/01_nova_fase1.sql" /nova/esquema/01_nova_fase1.sql

echo ">> Plataforma: página principal (orionnovatechnologies.com)"
una_vez "principal/01_orion_web_leads"        /nova/principal/01_orion_web_leads.sql
una_vez "principal/02_recuperacion_clave"     /nova/principal/02_recuperacion_clave.sql
una_vez "principal/03_recuperacion_por_correo" /nova/principal/03_recuperacion_por_correo.sql
una_vez "principal/04_cotizaciones"           /nova/principal/04_cotizaciones.sql

siempre "permisos del servicio" /nova/db/02_permisos_servicio.sql
"${PSQL[@]}" -c "notify pgrst, 'reload schema'"
