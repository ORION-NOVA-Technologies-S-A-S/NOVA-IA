# Servidor propio de Orion Nova (adiós Supabase)

Esta carpeta monta en tu servidor (la VM Ubuntu ahora, la torre Pavlio después) las plataformas que hoy comparten el mismo proyecto de Supabase, **con las mismas cuentas de usuario**:

| Plataforma | En tu red | Dominio | Estado |
|---|---|---|---|
| NOVA Restaurantes y Hoteles | `http://IP:8080` | nova.orionnovatechnologies.com | ✅ lista |
| Página principal | `http://IP:8081` | orionnovatechnologies.com | ✅ lista |
| EmpleoTech 360 IA, app de inversión | — | — | pendientes (mismo proyecto de Supabase, van después) |

| Pieza | Qué hace |
|---|---|
| PostgreSQL 17 | Una sola base (`nova`) para todo lo que comparte cuentas. Solo se ve desde la misma máquina. |
| PostgREST | La API (lo mismo que usaba Supabase por dentro). |
| Ingreso propio (`db/01_ingreso.sql`) | Reemplaza Supabase Auth: registro, ingreso, renovación, salida y cambio de contraseña. Las contraseñas siguen en bcrypt, así **los usuarios migrados entran con la misma clave**. |
| Funciones (`funciones/server.js`) | Reemplaza las Edge Functions `cotizar` y `recuperar-clave` (correo con Brevo). Sin librerías externas. |
| Nginx | Sirve las dos páginas y traduce las rutas `/rest/v1`, `/auth/v1` y `/functions/v1`. Limita intentos de ingreso. |
| Cloudflare Tunnel (opcional) | Publica los dominios sin abrir puertos del router. |

Las páginas de los repositorios **no cambian**: `preparar_web.sh` hace copias que apuntan al servidor. GitHub Pages sigue funcionando con Supabase hasta que cambies cada dominio (paso 5), así no hay corte.

De la página principal solo se publican los archivos del sitio (index, privacidad, imágenes). Los documentos internos del repositorio (legales, diapositivas) **no** quedan en el servidor.

---

## Paso 1 · Docker en la VM Ubuntu (una sola vez)
```bash
sudo apt update && sudo apt install -y docker.io docker-compose-v2 git curl openssl
sudo usermod -aG docker $USER     # luego cierra sesión y vuelve a entrar
docker run --rm hello-world       # debe decir "Hello from Docker!"
```
En VirtualBox pon la red de la VM en **Adaptador puente** para que tenga IP en tu red (p. ej. 192.168.1.50).

## Paso 2 · Traer el código
```bash
cd ~ && git clone https://github.com/ORION-NOVA-Technologies-S-A-S/NOVA-IA.git
cd NOVA-IA/servidor
```
(`instalar.sh` clona solo la página principal en `~/orion-master-plan`.)

## Paso 3 · Datos y claves de Supabase
1. Copia el archivo **`migracion.sql`** que te envié a `~/NOVA-IA/servidor/datos/migracion.sql` (cuentas con contraseña cifrada, administradores, cartas y ajustes). **No lo subas a GitHub.**
2. Después de instalar (paso 4) abre `.env` (`nano .env`) y llena los secretos que tenías en **Supabase → Edge Functions → Secrets**:
   - `BREVO_API_KEY` (empieza por `xkeysib-`), `CORREO_REMITENTE`, y si lo usabas `CORREO_AVISOS`.
   - Luego `docker compose up -d` para que los tome.
   Sin esto todo funciona, menos recuperar contraseña y los correos de aviso de cotizaciones.

## Paso 4 · Instalar y arrancar
```bash
./instalar.sh
```
Genera las claves en `.env`, carga la base y al final debe mostrar `Resultado: 13 bien, 0 con falla` y las dos direcciones. Abre `http://IP:8081` (página principal) y `http://IP:8080` (NOVA) e ingresa con tu usuario de siempre: es la misma cuenta en las dos.

**¿Ya habías instalado la versión que solo tenía NOVA?** No reinstales: usa `./actualizar.sh`. Agrega la página principal sin borrar datos.

## Paso 5 · Publicar en internet con tus dominios
1. Cloudflare → **Zero Trust → Networks → Tunnels → Create a tunnel** → tipo *Cloudflared* → nombre `orion-servidor`.
2. Copia el **token** (lo largo después de `--token`) en `.env`, en `CLOUDFLARE_TUNNEL_TOKEN=`.
3. En el túnel → **Public Hostname → Add**, uno por sitio:

   | Subdominio | Dominio | Servicio |
   |---|---|---|
   | `nova` | orionnovatechnologies.com | `HTTP` → `web:80` |
   | *(vacío)* | orionnovatechnologies.com | `HTTP` → `web:81` |
   | `www` | orionnovatechnologies.com | `HTTP` → `web:81` |

   Si Cloudflare dice que ya existe un registro DNS con ese nombre, bórralo antes en **DNS** (son los que apuntan a GitHub Pages).
4. Arranca el túnel y verifica:
   ```bash
   docker compose --profile publico up -d
   ./verificar.sh https://nova.orionnovatechnologies.com https://orionnovatechnologies.com
   ```
5. Cuando funcione, en GitHub → cada repositorio (NOVA-IA y orion-master-plan) → **Settings → Pages**, quita el dominio personalizado.

Consejo: cambia un sitio a la vez. Primero la página principal, revisa que ingresas y que llega una cotización de prueba, y después NOVA.

## Día a día
| Acción | Comando |
|---|---|
| Ver si todo está bien | `./verificar.sh` |
| Publicar cambios nuevos de GitHub (de las dos páginas) | `./actualizar.sh` |
| Copia de seguridad | `./respaldo.sh` (guárdala también fuera de la VM) |
| Copia automática diaria | `crontab -e` → `0 3 * * * $HOME/NOVA-IA/servidor/respaldo.sh >> $HOME/NOVA-IA/servidor/respaldos/log.txt 2>&1` |
| Hacer admin a alguien | `docker compose exec db psql -U postgres -d nova -c "insert into admins select id from auth.users where email='USUARIO@usuarios.novaia.app' on conflict do nothing"` |
| Ver errores | `docker compose logs -f --tail 100` (o solo un servicio: `docker compose logs -f funciones`) |
| Apagar / encender | `docker compose down` / `docker compose up -d` (los datos se conservan) |
| Restaurar un respaldo | `gunzip -c respaldos/ARCHIVO.sql.gz \| docker compose exec -T db psql -U postgres -d nova` (reemplaza lo que haya) |

## Agregar la siguiente plataforma
1. Sus scripts SQL se agregan en `db/aplicar.sh` como `una_vez` (se ejecutan una sola vez y quedan anotados en `auth.migraciones`) o `siempre` (si se pueden repetir).
2. Su página se copia en `preparar_web.sh` y se le da un puerto en `nginx/nova.conf` y `docker-compose.yml`.
3. Si tiene Edge Functions, se agregan como rutas en `funciones/server.js`.
4. `./actualizar.sh`.

## Seguridad
- Firewall: `sudo ufw allow OpenSSH && sudo ufw allow from 192.168.0.0/16 to any port 8080:8081 proto tcp && sudo ufw enable`. Con el túnel no hace falta abrir nada hacia internet.
- PostgreSQL escucha solo en `127.0.0.1:5433` (para DBeaver usa un túnel SSH).
- `.env`, `datos/` y `respaldos/` nunca van a GitHub (ya están en `.gitignore`).
- Las reglas de privacidad son las mismas de Supabase: cada restaurante solo ve sus pedidos, el cliente solo los suyos, solo administración ve cotizaciones y contactos, y sin sesión solo se ven cartas y ajustes públicos.
- El código de recuperación nunca se guarda en claro y, al cambiar la contraseña por recuperación, se cierran todas las sesiones abiertas de esa cuenta.

## Cuando pases a la torre Pavlio
En la VM: `./respaldo.sh` y copia `.env` + el respaldo. En la torre: pasos 1 y 2, pon el `.env`, `./instalar.sh`, restaura el respaldo y luego `./actualizar.sh` (con `docker compose --profile publico up -d` si usas el túnel).
