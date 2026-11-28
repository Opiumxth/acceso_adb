# Despliegue en un servidor

Guía para instalar el sistema en una máquina virtual (VM) de **Oracle Cloud Always Free**, con procesador ARM y Ubuntu.

## Estado de esta guía

Léelo antes de empezar.

| Parte | Estado |
|---|---|
| `deploy/cargar_base.sh` contra Oracle XE local | **Probado** |
| Panel con `gunicorn` y variables de producción, en la computadora de desarrollo | **Probado** |
| `deploy/control-acceso.service` | Revisado con `systemd-analyze verify`. **No probado** en un servidor |
| `deploy/docker-compose.yml` | Revisado con `docker compose config`. **No ejecutado** |
| `deploy/Dockerfile` | **No construido** |
| Cuenta y VM de Oracle Cloud, red, Docker en ARM | **No probado** |
| Los scripts 00 a 10 en Oracle Database Free (`FREEPDB1`) | **No probado** |
| HTTPS con Caddy | **No probado** |

Prueba el despliegue **con días de anticipación**, nunca la víspera. Si algo falla, usa el plan B (final del documento).

## Antes de empezar

- Oracle XE 21c (la base local) solo existe para procesadores Intel o AMD. En una VM ARM se usa **Oracle Database Free**, cuyo servicio se llama `FREEPDB1`.
- Cupo gratuito ARM según la [documentación oficial](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm), consultada el 27 de noviembre de 2026: **2 OCPU y 12 GB de memoria** en total (forma `VM.Standard.A1.Flex`) y 200 GB de disco. Muchas guías antiguas dicen 4 OCPU y 24 GB: ya no es así.
- Oracle Database Free usa como máximo 2 CPU, 2 GB de memoria y 12 GB de datos. Cabe de sobra.
- Oracle puede **recuperar** una VM gratuita inactiva: si durante 7 días el uso de CPU (percentil 95), de red y de memoria queda por debajo del 20 %. Revisa que siga encendida antes de presentar.
- El registro pide una tarjeta para verificar tu identidad.
- La disponibilidad de máquinas ARM depende de la región. Puede aparecer "Out of capacity".

En los comandos, reemplaza `IP_PUBLICA` por la dirección de tu VM. Los que empiezan en tu computadora lo dicen; el resto se escriben dentro de la VM.

## 1. Crear la cuenta

1. Entra a `https://www.oracle.com/cloud/free/` y pulsa el botón para empezar gratis.
2. Completa país, nombre y correo. Verifica el correo.
3. Elige con cuidado la **región principal** (home region): los recursos gratuitos solo existen ahí y no se puede cambiar. Elige una cercana.
4. Verifica la tarjeta.
5. Activa la verificación en dos pasos cuando te la pida.

## 2. Crear la máquina virtual

Primero crea una llave SSH **en tu computadora** (es tu forma de entrar sin clave):

```
ssh-keygen -t ed25519 -f ~/.ssh/oracle_vm -C acceso-abd
```

- `ssh-keygen`: crea el par de llaves.
- `-t ed25519`: tipo de llave.
- `-f`: archivo donde guardarla. Se crean `oracle_vm` (privada, no la compartas) y `oracle_vm.pub` (pública).

En la consola web de Oracle: **Compute > Instances > Create instance**.

| Campo | Valor |
|---|---|
| Imagen | Canonical Ubuntu 24.04 (la versión ARM, "aarch64") |
| Shape | Ampere, `VM.Standard.A1.Flex`, 2 OCPU y 12 GB |
| Red | Crear una red nueva (VCN) con subred pública |
| IP pública | Asignar una dirección IPv4 pública |
| SSH | Pegar el contenido de `~/.ssh/oracle_vm.pub` |
| Disco de arranque | El tamaño por defecto basta (unos 50 GB) |

Comprueba que la pantalla marque la forma como "Always Free eligible". Al terminar, anota la IP pública.

Entra desde tu computadora:

```
ssh -i ~/.ssh/oracle_vm ubuntu@IP_PUBLICA
```

- `-i`: qué llave privada usar.
- `ubuntu`: usuario que trae la imagen.

Actualiza el sistema:

```
sudo apt-get update && sudo apt-get upgrade -y
```

- `sudo`: ejecutar como administrador.
- `update` descarga la lista de paquetes; `upgrade -y` los actualiza sin preguntar.

## 3. Reglas de red

Hay **dos** cortafuegos y ambos deben permitir el tráfico: la lista de seguridad de la red (en la web de Oracle) y `iptables` (dentro de la VM).

**Regla de oro: el puerto 1521 (Oracle) nunca se abre.** Tampoco el 8000 (gunicorn).

Hay dos formas de llegar al panel. Empieza por la A.

### Forma A: túnel SSH (no abre nada)

No necesitas cambiar ninguna regla: el puerto 22 (SSH) ya está abierto. Desde **tu computadora**:

```
ssh -i ~/.ssh/oracle_vm -L 8000:127.0.0.1:8000 ubuntu@IP_PUBLICA
```

- `-L 8000:127.0.0.1:8000`: lo que pidas en tu puerto 8000 viaja cifrado hasta el puerto 8000 de la VM.

Mientras esa ventana siga abierta, el panel está en `http://127.0.0.1:8000` de tu navegador. Es suficiente para presentar.

### Forma B: público con HTTPS (necesita un dominio)

1. En la web de Oracle: **Networking > Virtual cloud networks > tu VCN > subred pública > Security List**. Agrega dos reglas de entrada (Ingress):

   | Origen (Source CIDR) | Protocolo | Puerto destino |
   |---|---|---|
   | `0.0.0.0/0` | TCP | `80` |
   | `0.0.0.0/0` | TCP | `443` |

2. En la VM, mira las reglas actuales:

   ```
   sudo iptables -L INPUT -n --line-numbers
   ```

   - `-L INPUT`: lista las reglas de entrada. `-n`: sin traducir nombres. `--line-numbers`: muestra la posición.

   La imagen de Oracle trae una regla `REJECT` al final. Las reglas nuevas deben quedar **antes** de ella. Si `REJECT` está en la línea 6 (revisa tu número):

   ```
   sudo iptables -I INPUT 6 -p tcp --dport 80 -m state --state NEW -j ACCEPT
   sudo iptables -I INPUT 6 -p tcp --dport 443 -m state --state NEW -j ACCEPT
   sudo netfilter-persistent save
   ```

   - `-I INPUT 6`: inserta en la posición 6.
   - `--dport`: puerto de destino. `-j ACCEPT`: permitir.
   - `netfilter-persistent save`: guarda las reglas para que sobrevivan a un reinicio. Si el comando no existe: `sudo apt-get install -y iptables-persistent`.

No ejecutes `iptables -F` ni desactives el cortafuegos: puedes perder el acceso SSH.

## 4. Instalar Docker

Docker ejecuta Oracle dentro de un contenedor (una caja aislada con todo lo necesario).

```
sudo apt-get install -y ca-certificates curl git
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker ubuntu
```

- Líneas 1 a 4: instalan herramientas y la llave que verifica los paquetes de Docker.
- Línea 5: agrega el repositorio oficial de Docker.
- Líneas 6 y 7: instalan Docker.
- `usermod -aG docker ubuntu`: permite usar `docker` sin `sudo`.

**Sal y vuelve a entrar** (`exit` y `ssh ...`) para que valga el último cambio. Comprueba:

```
docker run --rm hello-world
```

Debe imprimir "Hello from Docker!".

## 5. Descargar el proyecto y configurar

```
cd /home/ubuntu
git clone https://github.com/Opiumxth/acceso_adb.git
cd acceso_adb
git checkout feature/reportes
cp .env.ejemplo .env
chmod 600 .env
nano .env
```

- `git clone`: copia el repositorio. `git checkout`: elige la rama (usa `main` cuando ya esté fusionada).
- `chmod 600`: solo tu usuario puede leer el archivo con las claves.
- `nano`: editor de texto. Guardar con Ctrl+O y salir con Ctrl+X.

### Cambiar las contraseñas de demostración

En `.env` reemplaza **cada** `CAMBIAR`. Reglas: 12 caracteres o más, solo letras, números, guion y guion bajo.

Para generar claves y la clave secreta del panel:

```
python3 -c "import secrets; print(secrets.token_urlsafe(15))"      # una clave; repetir por cada una
python3 -c "import secrets; print(secrets.token_hex(32))"          # PANEL_SECRET_KEY
```

| Variable | Qué es |
|---|---|
| `ORACLE_DSN` | Dirección de la base: `localhost:1521/FREEPDB1` |
| `CONTENEDOR_ORACLE` | Nombre del contenedor: `oracle-free` |
| `ORACLE_SYSTEM_PASSWORD` | Clave de `system` (la base se crea con ella) |
| `ORACLE_OWNER_PASSWORD` | Clave del dueño de los objetos |
| `DB_PASSWORD_ADMIN`, `_DOCENTE`, `_VIGILANTE`, `_PUNTO` | Claves de los usuarios de la base |
| `PANEL_PASSWORD_ADMIN`, `_VIGILANTE`, `_DOCENTE` | Claves para entrar al panel |
| `PANEL_ENTORNO` | `produccion`: exige clave secreta y apaga el modo debug |
| `PANEL_SECRET_KEY` | Firma las sesiones. Sin ella el panel no arranca |
| `PANEL_COOKIE_SEGURA` | Forma A: `0`. Forma B (HTTPS): `1` |
| `PANEL_PROXY` | Forma A: `0`. Forma B (con Caddy): `1` |

## 6. Levantar Oracle Database Free

Opción con un solo comando `docker run` (sin compose). Carga primero la clave desde `.env`:

```
export ORACLE_SYSTEM_PASSWORD=$(sed -n 's/^ORACLE_SYSTEM_PASSWORD=//p' .env)
docker run -d --name oracle-free --restart unless-stopped \
  -p 127.0.0.1:1521:1521 \
  -e ORACLE_PASSWORD="$ORACLE_SYSTEM_PASSWORD" \
  -v oracle-datos:/opt/oracle/oradata \
  gvenzl/oracle-free:23-slim
docker logs -f oracle-free
```

- `-d`: en segundo plano. `--name`: nombre del contenedor.
- `--restart unless-stopped`: vuelve a arrancar si se reinicia la VM.
- `-p 127.0.0.1:1521:1521`: la base solo responde **dentro** de la VM. No quites `127.0.0.1`: Docker publica puertos saltándose `iptables`.
- `-e ORACLE_PASSWORD`: clave de `system`. Solo se aplica la primera vez.
- `-v oracle-datos:...`: un **volumen**, el disco donde viven los datos aunque el contenedor se borre.
- `logs -f`: espera `DATABASE IS READY TO USE!` (la primera vez tarda varios minutos) y sal con Ctrl+C.

La imagen `gvenzl/oracle-free` publica versión ARM. Si la etiqueta `23-slim` ya no existiera, revisa las disponibles en [Docker Hub](https://hub.docker.com/r/gvenzl/oracle-free/tags).

## 7. Cargar los scripts 00 a 10

```
deploy/cargar_base.sh
```

El script lee `.env`, ejecuta `00_admin.sql` como `system`, pone tus claves a los usuarios y ejecuta `01` a `10` como `acceso_owner`, todo con el `sqlplus` que está dentro del contenedor. Cada script debe terminar en `ok` y al final `Base cargada.`

En producción **rechaza** las claves de demostración y las que sigan diciendo `CAMBIAR`.

Si falla un script, muestra las líneas con `ORA-` o `SP2-`. Para repetir desde cero:

```
deploy/cargar_base.sh --reiniciar            # borra los datos; pide escribir BORRAR
deploy/cargar_base.sh --reiniciar --demo     # además genera filas para los reportes de control
```

Los archivos `sql/test_*.sql` son para la computadora local (usan las claves de demostración y `XEPDB1`). No los ejecutes en el servidor.

## 8. Instalar la aplicación con gunicorn y systemd

**Gunicorn** es el servidor que atiende el panel en producción. **systemd** lo mantiene encendido.

```
sudo apt-get install -y python3-venv
cd /home/ubuntu/acceso_adb
python3 -m venv venv
./venv/bin/pip install -r deploy/requirements-servidor.txt
```

- `python3 -m venv venv`: crea un entorno aislado de Python.
- `requirements-servidor.txt`: solo lo que necesita el panel (sin librerías de cámara).

Prueba manual, antes de crear el servicio:

```
./venv/bin/gunicorn --chdir src --bind 127.0.0.1:8000 --workers 2 app:app
```

- `--chdir src`: carpeta del código. `--bind`: dónde escuchar (solo dentro de la VM). `--workers 2`: dos procesos. `app:app`: el archivo `app.py` y su objeto `app`.

Si arranca sin errores, detenlo con Ctrl+C. Instala el servicio:

```
sudo cp deploy/control-acceso.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now control-acceso
sudo systemctl status control-acceso
```

- `cp`: copia la definición del servicio (ya apunta a `/home/ubuntu/acceso_adb` y al usuario `ubuntu`).
- `daemon-reload`: systemd relee sus archivos.
- `enable --now`: arranca ahora y en cada reinicio.
- `status`: debe decir `active (running)`. Salir con `q`.

## 9. HTTPS con Caddy (solo la forma B)

Necesitas un nombre de dominio que apunte a tu IP pública. Un subdominio gratuito (por ejemplo de DuckDNS) sirve.

```
sudo apt-get install -y debian-keyring debian-archive-keyring apt-transport-https
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list
sudo apt-get update && sudo apt-get install -y caddy
printf 'TU_DOMINIO {\n    reverse_proxy 127.0.0.1:8000\n}\n' | sudo tee /etc/caddy/Caddyfile
sudo systemctl restart caddy
```

- Las primeras cuatro líneas instalan Caddy desde su repositorio oficial ([instrucciones de Caddy](https://caddyserver.com/docs/install)).
- El `Caddyfile` dice: lo que llegue a tu dominio se pasa al panel. Caddy obtiene el certificado HTTPS solo.

Luego, en `.env`: `PANEL_COOKIE_SEGURA=1` y `PANEL_PROXY=1`, y `sudo systemctl restart control-acceso`.

No publiques el panel sin HTTPS: las claves viajarían sin cifrar.

## 10. Comprobar que funciona

| Comprobación | Comando | Resultado esperado |
|---|---|---|
| Base encendida | `docker ps` | `oracle-free` con estado `Up` y `healthy` |
| Panel encendido | `systemctl is-active control-acceso` | `active` |
| Panel responde | `curl -sI http://127.0.0.1:8000/login` | `HTTP/1.1 200 OK` |
| Base solo local | `sudo ss -ltnp \| grep 1521` | solo `127.0.0.1:1521` |
| Desde fuera (en tu PC) | `nc -zv -w 5 IP_PUBLICA 1521` | falla (tiempo agotado o rechazado) |
| Un acceso | `./venv/bin/python src/punto_acceso.py --simular 90000001` | requiere el `requirements.txt` completo; ver nota |
| En el navegador | entrar con cada rol y abrir un reporte | el PDF aparece en la página |

Nota: el programa del punto de acceso usa las librerías de cámara. Para probarlo en el servidor instala `./venv/bin/pip install -r requirements.txt` y `sudo apt-get install -y libgl1 libglib2.0-0`. Lo normal es que el punto de acceso corra en la computadora con cámara, no en el servidor.

## 11. Reiniciar, revisar y actualizar

```
sudo systemctl restart control-acceso       # reiniciar el panel (también tras cambiar .env)
docker restart oracle-free                  # reiniciar la base (esperar a que esté lista)
journalctl -u control-acceso -n 50 --no-pager   # últimos mensajes del panel
docker logs --tail 50 oracle-free           # últimos mensajes de la base
sudo reboot                                 # reiniciar la VM; ambos vuelven solos
```

Actualizar el código:

```
cd /home/ubuntu/acceso_adb && git pull && sudo systemctl restart control-acceso
```

Si cambiaron archivos de `sql/`, además hay que recargar la base (`deploy/cargar_base.sh --reiniciar`, borra los datos).

El mensaje `Control server error: Permission denied` de gunicorn no impide que el panel funcione.

## Alternativa: todo con docker compose (no probada)

`deploy/docker-compose.yml` levanta Oracle y el panel en contenedores. Reemplaza los pasos 6 y 8. **No lo uses en la computadora donde corre `oracle-xe`**: ambos usan el puerto 1521.

```
docker compose --env-file .env -f deploy/docker-compose.yml up -d oracle     # 1. base
docker logs -f oracle-free                                                   # 2. esperar a que esté lista
deploy/cargar_base.sh                                                        # 3. scripts 00 a 10
docker compose --env-file .env -f deploy/docker-compose.yml up -d --build panel   # 4. panel en 127.0.0.1:8000
docker compose --env-file .env -f deploy/docker-compose.yml ps               # estado
docker compose --env-file .env -f deploy/docker-compose.yml stop             # detener sin borrar
```

- `--env-file .env`: de ahí salen las variables.
- `up -d`: crear y arrancar en segundo plano. `--build`: construir la imagen del panel.

## Notas de seguridad

- El puerto 1521 no se abre nunca. Para usar `sqlplus` desde fuera, entra por SSH.
- Con `--workers 2`, el límite de 5 intentos fallidos de ingreso se cuenta por separado en cada proceso.
- El panel no guarda datos biométricos: las fotos y modelos viven en el equipo del punto de acceso.
- Los datos de prueba son ficticios. No cargues datos de personas reales sin su permiso.
- No hay copias de seguridad automáticas.

## Plan B

Decide **dos días antes** de presentar.

### B1. Demo en tu computadora (recomendado como respaldo)

Es lo que ya funciona hoy.

1. Sigue el `README.md` en tu computadora y el `docs/GUION_DEMO.md`.
2. El día anterior **graba un video** de la demo completa (en Ubuntu: Ctrl+Alt+Shift+R inicia y detiene la grabación de pantalla; en versiones recientes, la tecla Imprimir Pantalla abre la herramienta).
3. Lleva en una memoria USB: el video, las capturas y varios PDF descargados desde el panel.
4. Todo funciona sin internet (las librerías web están incluidas en el proyecto).

### B2. Una máquina más chica

- La VM gratuita AMD (`VM.Standard.E2.1.Micro`) tiene **1 GB** de memoria: no alcanza para Oracle Database. No la uses para la base.
- Si no hay capacidad ARM, sirve cualquier VM Intel o AMD con 2 CPU y 4 GB o más (suele ser de pago), con el mismo contenedor `oracle-xe` del `README.md` publicado en `127.0.0.1`, `ORACLE_DSN=localhost:1521/XEPDB1`, `CONTENEDOR_ORACLE=oracle-xe` y los pasos 7 a 11 de esta guía.
- Oracle Autonomous Database (también gratuita) no es un reemplazo directo: no permite crear los tablespaces de `00_admin.sql`, que son parte de lo evaluado. Habría que adaptar scripts y conexión.
