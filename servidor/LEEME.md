# NOVA en el servidor propio de Orion Nova

Esta carpeta pone **NOVA Restaurantes y Hoteles** en tu servidor (la VM Ubuntu ahora, la torre Pavlio después), **sin Supabase**:

| Pieza | Qué hace |
|---|---|
| PostgreSQL 17 | La base de datos de NOVA (`nova`). Solo se ve desde la misma máquina. |
| PostgREST | La API (lo mismo que usaba Supabase por dentro). |
| Ingreso propio (`db/01_ingreso.sql`) | Reemplaza Supabase Auth: registro, ingreso, renovación y salida. Las contraseñas siguen en bcrypt, así **los usuarios migrados entran con la misma clave**. |
| Nginx | Sirve la página y traduce las rutas `/rest/v1` y `/auth/v1`. Limita intentos de ingreso (10 por minuto por IP). |
| Cloudflare Tunnel (opcional) | Publica `nova.orionnovatechnologies.com` sin abrir puertos del router. |

La página (`index.html`) **no cambia**: `preparar_web.sh` hace una copia que apunta al servidor. GitHub Pages sigue funcionando con Supabase hasta que cambies el dominio (paso 5), así no hay corte.

---

## Paso 1 · Docker en la VM Ubuntu (una sola vez)
```bash
sudo apt update && sudo apt install -y docker.io docker-compose-v2 git curl openssl
sudo usermod -aG docker $USER     # luego cierra sesión y vuelve a entrar
docker run --rm hello-world       # debe decir "Hello from Docker!"
```
En VirtualBox pon la red de la VM en **Adaptador puente** para que tenga IP en tu red (p. ej. 192.168.1.50).

## Paso 2 · Traer NOVA
```bash
cd ~ && git clone https://github.com/ORION-NOVA-Technologies-S-A-S/NOVA-IA.git
cd NOVA-IA/servidor
```

## Paso 3 · Copiar los datos de Supabase
Copia el archivo **`migracion.sql`** que te envié a `~/NOVA-IA/servidor/datos/migracion.sql`.
Trae las cuentas (con sus contraseñas cifradas), administradores, cartas, ajustes y pedidos.
⚠️ Ese archivo tiene datos privados: **no lo subas a GitHub** (la carpeta `datos/` ya está ignorada).

## Paso 4 · Instalar y arrancar
```bash
./instalar.sh
```
Genera las claves en `.env`, carga la base y al final muestra `Resultado: 5 bien, 0 con falla` y la dirección, por ejemplo `http://192.168.1.50:8080`. Ábrela desde tu PC o celular (misma red) e ingresa con tu usuario de siempre.

## Paso 5 · Publicarla en internet con tu dominio
1. Cloudflare → **Zero Trust → Networks → Tunnels → Create a tunnel** → tipo *Cloudflared* → nombre `orion-servidor`.
2. Copia el **token** (lo largo después de `--token`) y pégalo en `.env` en `CLOUDFLARE_TUNNEL_TOKEN=`.
3. En el túnel → **Public Hostname → Add**: subdominio `nova`, dominio `orionnovatechnologies.com`, servicio `HTTP` → `web:80`.
   - Si Cloudflare dice que ya existe un registro DNS `nova`, bórralo antes en **DNS** (es el que apunta a GitHub Pages).
4. Arranca el túnel:
   ```bash
   docker compose --profile publico up -d
   ./verificar.sh https://nova.orionnovatechnologies.com
   ```
5. Cuando funcione, en GitHub → repo NOVA-IA → **Settings → Pages**, quita el dominio personalizado (para que no compitan).

Para probar antes sin tocar el dominio real usa otro subdominio en el paso 3 (p. ej. `nova-servidor`).

## Día a día
| Acción | Comando |
|---|---|
| Ver si todo está bien | `./verificar.sh` |
| Publicar cambios nuevos de GitHub | `./actualizar.sh` |
| Copia de seguridad | `./respaldo.sh` (guárdala también fuera de la VM) |
| Copia automática diaria | `crontab -e` → `0 3 * * * $HOME/NOVA-IA/servidor/respaldo.sh >> $HOME/NOVA-IA/servidor/respaldos/log.txt 2>&1` |
| Hacer admin a alguien | `docker compose exec db psql -U postgres -d nova -c "insert into admins select id from auth.users where email='USUARIO@usuarios.novaia.app' on conflict do nothing"` |
| Ver registros de errores | `docker compose logs -f --tail 100` |
| Apagar / encender | `docker compose down` / `docker compose up -d` (los datos se conservan) |
| Restaurar un respaldo | `gunzip -c respaldos/ARCHIVO.sql.gz \| docker compose exec -T db psql -U postgres -d nova` (sobre una base vacía) |

## Seguridad
- El firewall solo necesita SSH y, si no usas el túnel, el 8080 en la red local: `sudo ufw allow OpenSSH && sudo ufw allow from 192.168.0.0/16 to any port 8080 && sudo ufw enable`. Con el túnel no hace falta abrir nada hacia internet.
- PostgreSQL escucha solo en `127.0.0.1:5433` (para DBeaver usa un túnel SSH).
- `.env` y `datos/` nunca van a GitHub. Si `.env` se pierde, los respaldos siguen sirviendo pero tendrás que poner claves nuevas.
- Las reglas de privacidad son las mismas de Supabase (`../supabase/01_nova_fase1.sql`): cada restaurante solo ve sus pedidos, el cliente solo los suyos, y sin sesión solo se ven cartas y ajustes públicos.

## Cuando pases a la torre Pavlio
En la VM: `./respaldo.sh` y copia `.env` + el respaldo. En la torre: pasos 1 y 2, pon el `.env`, `docker compose up -d db`, restaura el respaldo y luego `docker compose up -d` (con `--profile publico` si usas el túnel).
