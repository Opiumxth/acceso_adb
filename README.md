# Sistema de Control de Acceso, Asistencia y Seguridad Universitaria

Proyecto del curso de Administración de Base de Datos (Ingeniería de Sistemas, UNMSM).

## Qué es

Una persona pasa por un punto de control (puerta, aula o laboratorio) con un código QR y reconocimiento facial. Oracle decide en **una sola transacción** si se autoriza el ingreso, si cuenta como asistencia a una clase y si debe generarse una incidencia de seguridad.

El proyecto tiene tres partes:

- **Base de datos Oracle:** 18 tablas del sistema, la lógica en PL/SQL, 35 reportes, triggers de auditoría y control, 4 roles y 3 tablespaces. Los roles solo ejecutan procedimientos; ninguno lee ni escribe tablas.
- **Panel web (Flask):** cada rol inicia sesión, gestiona lo suyo y ve sus reportes como PDF dentro de la página, con descarga en PDF o CSV.
- **Programa de consola (Python):** punto de acceso con QR y rostro, registro de personas y administración.

## Requisitos

- Linux (probado en Ubuntu) con Docker.
- Oracle XE 21c en contenedor (`gvenzl/oracle-xe:21-slim`), nombre `oracle-xe`, puerto 1521, servicio `XEPDB1`.
- Python 3.12.
- Una cámara web solo para el punto de acceso con rostro; todo lo demás funciona sin ella.

Para instalarlo en un servidor (Oracle Database Free, servicio `FREEPDB1`) ver [docs/DESPLIEGUE.md](docs/DESPLIEGUE.md).

## Puesta en marcha

Todos los comandos se ejecutan desde la raíz del repositorio.

### 1. Levantar Oracle

```
docker run -d --name oracle-xe -p 127.0.0.1:1521:1521 -e ORACLE_PASSWORD=admin123 gvenzl/oracle-xe:21-slim   # solo la primera vez
docker start oracle-xe            # las siguientes veces
docker logs -f oracle-xe          # esperar "DATABASE IS READY TO USE!" y salir con Ctrl+C
```

Si Docker no responde: `docker desktop start`.

### 2. Preparar Python y la configuración

```
python3 -m venv venv
./venv/bin/pip install -r requirements.txt
cp .env.example .env              # claves de demostración; .env no se sube a Git
```

### 3. Cargar la base

```
deploy/cargar_base.sh                     # base vacía
deploy/cargar_base.sh --reiniciar         # BORRA los datos y vuelve a cargar (pide escribir BORRAR)
```

El script ejecuta con `sqlplus`, en este orden:

| Orden | Script | Usuario | Qué crea |
|---|---|---|---|
| 1 | `sql/00_admin.sql` | `system` | Tablespaces, esquema `acceso_owner`, roles y usuarios |
| 2 | `sql/01_esquema.sql` | `acceso_owner` | 18 tablas, índices y funciones de hora local |
| 3 | `sql/02_datos.sql` | `acceso_owner` | Datos de prueba |
| 4 | `sql/03_procedimientos.sql` | `acceso_owner` | Operaciones del sistema (`p_*`) |
| 5 | `sql/04_reportes.sql` | `acceso_owner` | Reportes específicos y consultas del panel |
| 6 | `sql/05_triggers.sql` | `acceso_owner` | Auditoría de personas y restricciones |
| 7 | `sql/07_reportes_basicos.sql` | `acceso_owner` | 10 reportes básicos |
| 8 | `sql/08_reportes_completos.sql` | `acceso_owner` | Paquete y 10 reportes completos |
| 9 | `sql/09_control.sql` | `acceso_owner` | Triggers de control y 5 reportes |
| 10 | `sql/10_permisos.sql` | `acceso_owner` | Permisos de cada rol (siempre al final) |

No existe el número 06: ese script pasó a ser el 10. `sql/99_reset.sql` borra tablas y vistas (lo usa `--reiniciar`).

<details><summary>Cargar a mano, sin el script</summary>

```
docker cp sql/00_admin.sql oracle-xe:/tmp/00_admin.sql
docker exec -i oracle-xe sqlplus -s 'system/"admin123"@XEPDB1' @/tmp/00_admin.sql

for n in 01_esquema 02_datos 03_procedimientos 04_reportes 05_triggers 07_reportes_basicos 08_reportes_completos 09_control 10_permisos; do
  docker cp sql/$n.sql oracle-xe:/tmp/$n.sql
  docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/$n.sql < /dev/null
done
```

Para empezar de nuevo: ejecutar `99_reset.sql` como `acceso_owner` y repetir el bucle.
</details>

Los datos de prueba son **relativos a la fecha de carga** (clases de las últimas 6 semanas, accesos de hoy). Conviene recargar el mismo día de una demostración.

### 4. Correr el panel web

```
./venv/bin/python src/app.py      # http://127.0.0.1:5000
```

### 5. Correr el programa de consola

```
./venv/bin/python src/main.py                                                             # menú: acceder, registrar, administrar
./venv/bin/python src/punto_acceso.py                                                     # punto de acceso con cámara
./venv/bin/python src/punto_acceso.py --simular 25200001 --rostro-ok 1 --confianza 24.5   # un acceso sin cámara
```

Las personas de prueba no tienen rostro registrado. Para usar la cámara con una: menú de consola, opción 2.3.

### 6. Correr las pruebas

Con la base **recién cargada** (sin `--demo`) y en este orden:

```
for t in test_03 test_04 test_05_06 test_07 test_08 test_09; do docker cp sql/$t.sql oracle-xe:/tmp/$t.sql; docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/$t.sql < /dev/null > /tmp/$t.txt; done
./venv/bin/python -m unittest discover -s tests        # termina con: Ran 185 tests ... OK
```

Las pruebas **modifican datos** (crean personas, pases y cierran sesiones). Después, recargar con `deploy/cargar_base.sh --reiniciar`. No correrlas en un servidor con datos que importen.

## Usuarios y roles de demostración

Solo para el curso. En un servidor se cambian todas (ver `docs/DESPLIEGUE.md`).

| Para qué | Usuario | Clave |
|---|---|---|
| Panel: Administrador | rol Administrador | `PanelAdmin#2026` |
| Panel: Vigilante | rol Vigilante | `PanelVigil#2026` |
| Panel: Docente | rol Docente | `PanelDocente#2026` |
| Oracle: administrador de la base | `system` | `admin123` |
| Oracle: dueño de los objetos | `acceso_owner` | `Owner#2026` |
| Oracle: rol `rol_admin` | `u_admin` | `Admin#2026` |
| Oracle: rol `rol_docente` | `u_docente` | `Docente#2026` |
| Oracle: rol `rol_vigilante` | `u_vigilante` | `Vigil#2026` |
| Oracle: rol `rol_punto_control` | `u_punto` | `Punto#2026` |

| Rol | Pantallas del panel |
|---|---|
| Administrador | Todas |
| Vigilante | Inicio, bitácora, incidencias, pases, restricciones, personas (solo búsqueda) y reportes de seguridad |
| Docente | Inicio, asistencia (solo lectura) y reportes de asistencia |

Personas útiles de los datos de prueba (código del QR): `25200001` Ana (estudiante), `25200010` (restringido), `25200009` (inactiva), `90000001` (vigilante), `10000001` (docente), `99000001` (visitante con pase), `99000002` (visitante con pase vencido).

## Los 35 reportes

A = administrador, V = vigilante, D = docente. Detalle de tablas, técnica y cómo explicar cada uno en [docs/REPORTES.md](docs/REPORTES.md).

### Básicos (una sola tabla, funciones de Oracle)

| # | Reporte | Procedimiento | Rol | Parámetros |
|---|---|---|---|---|
| B01 | Personas por tipo | `r_personas_por_tipo` | A | Estado |
| B02 | Personas nuevas por mes | `r_personas_nuevas_por_mes` | A | Meses |
| B03 | Listado de personas activas | `r_listado_personas_activas` | A | Tipo |
| B04 | Accesos por resultado | `r_accesos_por_resultado` | A, V | Desde, hasta |
| B05 | Denegados por motivo | `r_denegados_por_motivo` | A, V | Desde, hasta |
| B06 | Incidencias por gravedad | `r_incidencias_por_gravedad` | A, V | Estado |
| B07 | Restricciones por duración | `r_restricciones_duracion` | A, V | Estado |
| B08 | Resumen de zonas | `r_zonas_resumen` | A, V | Ninguno |
| B09 | Sesiones por estado | `r_sesiones_por_estado` | A, D | Sección |
| B10 | Auditoría por usuario | `r_auditoria_por_usuario` | A | Desde, hasta |

### Específicos (varias tablas, lógica propia)

| # | Reporte | Procedimiento | Rol | Parámetros |
|---|---|---|---|---|
| E01 | Asistencia por sección | `r_asistencia_seccion` | A, D | Sección |
| E02 | Alumnos en riesgo | `r_alumnos_en_riesgo` | A, D | Sección |
| E03 | Ranking de tardanzas | `r_ranking_tardanzas` | A, D | Desde, hasta |
| E04 | Accesos denegados | `r_accesos_denegados` | A, V | Desde, hasta |
| E05 | Incidencias | `r_incidencias` | A, V | Estado, gravedad |
| E06 | Pases vigentes | `r_pases_vigentes` | A, V | Ninguno |
| E07 | Uso de aulas frente a sesiones | `r_uso_aulas_vs_sesiones` | A | Fecha |
| E08 | Flujo de personas por hora | `r_flujo_por_hora` | A, V | Fecha, zona |
| E09 | Estudiantes que superan su asistencia | `r_estudiantes_superan_su_asistencia` | A, D | Días, sección |
| E10 | Secciones que superan su historial | `r_secciones_superan_su_historial` | A, D | Días |

### Completos (programas PL/SQL)

| # | Reporte | Procedimiento | Rol | Parámetros |
|---|---|---|---|---|
| C01 | Ficha del estudiante | `r_ficha_estudiante` | A, D | Código |
| C02 | Proyección de inhabilitación | `r_proyeccion_inhabilitacion` | A, D | Sección, sesiones futuras |
| C03 | Vista previa del cierre de asistencia | `r_cierre_asistencia_seccion` | A, D | Sección |
| C04 | Índice de puntualidad | `r_indice_puntualidad` | A, D | Sección |
| C05 | Mapa semanal de accesos | `r_mapa_semanal_accesos` | A, V | Semanas |
| C06 | Patrones sospechosos | `r_patrones_sospechosos` | A, V | Días |
| C07 | Conciliación de accesos y asistencia | `r_conciliacion_accesos_asistencias` | A, D | Sesión |
| C08 | Zonas permitidas ahora | `r_zonas_permitidas_ahora` | A, V | Código |
| C09 | Ocupación frente al aforo | `r_ocupacion_vs_aforo` | A, V | Fecha |
| C10 | Resumen ejecutivo | `r_resumen_ejecutivo` | A | Desde, hasta |

### De control (nacen de triggers)

| # | Reporte | Procedimiento | Rol | Parámetros |
|---|---|---|---|---|
| K01 | Auditoría de cambios | `r_ctl_auditoria` | A | Desde, hasta, tabla |
| K02 | Cambios en pases e incidencias | `r_ctl_seguridad` | A, V | Días, nivel |
| K03 | Historial de inhabilitaciones | `r_ctl_inhabilitaciones` | A, D | Sección |
| K04 | Presencia estimada por zona | `r_ctl_ocupacion_actual` | A, V | Ninguno |
| K05 | Cambios de asistencia | `r_ctl_cambios_asistencia` | A, D | Sección, días |

En una carga nueva los reportes de control casi no tienen filas, porque solo anotan cambios posteriores. Para generarlos (borra y recarga los datos, y luego hace operaciones reales):

```
deploy/cargar_base.sh --reiniciar --demo
```

## Cómo evaluarlo

Con el contenedor encendido y la base recién cargada:

1. **Pruebas** (paso 6). `test_08` imprime `RESULTADO C03: OK` y `test_09` imprime `RESULTADO K01` a `K05: OK`. La salida de referencia está en `docs/evidencia/`.
2. **Acceso permitido:** `./venv/bin/python src/punto_acceso.py --simular 90000001 --rostro-ok 1 --confianza 21.5` imprime `ACCESO PERMITIDO`.
3. **Acceso denegado:** `./venv/bin/python src/punto_acceso.py --simular 25200001 --rostro-ok 0 --confianza 68.5` imprime `ACCESO DENEGADO` con el motivo `rostro_no_coincide`. Con `--simular 00000000` el motivo es `codigo_inexistente`.
4. **Acceso con asistencia** (entre 07:00 y 22:00, hora de Lima). Poner la sesión 900 en curso y pasar a la estudiante por el aula A-101:
   ```
   docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' <<'SQL'
   update sesiones set hora_inicio = systimestamp - interval '5' minute, hora_fin = systimestamp + interval '85' minute, estado = 'en_curso' where id_sesion = 900;
   commit;
   SQL
   ./venv/bin/python src/punto_acceso.py --simular 25200001 --rostro-ok 1 --confianza 24.5 --punto 4
   ```
   En el panel (Administrador): Asistencia, sección SIS301, sesión 900: Ana Torres Quispe figura `presente`.
5. **Panel con cada rol.** El Vigilante no puede abrir `/personas/nueva` y el Docente no ve reportes de seguridad (`403`).
6. **Reportes en PDF.** Menú Reportes: cuatro categorías, 35 reportes. El PDF aparece dentro de la página con título, hora local, parámetros, tabla y número de página.
7. **Permisos de Oracle.** `u_punto` no puede leer tablas pero sí registrar accesos (sección 1 de `test_05_06.sql`).

### Errores esperados en las pruebas SQL

- `ORA-00942: table or view does not exist`: el rol **no tiene privilegios sobre las tablas**. Debe aparecer: ningún rol las lee ni las escribe.
- `PLS-00201: identifier ... must be declared`: el rol **no tiene `EXECUTE`** sobre ese procedimiento.
- `ORA-00904` en `test_08`: un rol intenta usar el paquete interno.

Si estos errores no aparecieran, los permisos estarían mal.

## Estructura de carpetas

| Carpeta o archivo | Contenido |
|---|---|
| `sql/` | Scripts `00` a `10`, `99_reset`, `demo_control` y pruebas `test_*.sql` |
| `src/` | `app.py` (panel), `panel.py` (roles y catálogo), `reporte_pdf.py`, `repositorio.py`, `db.py`, `config.py`, `main.py` y el punto de acceso |
| `src/templates/`, `src/static/` | Páginas HTML, estilos y librerías de terceros con sus licencias |
| `tests/` | Pruebas automáticas de Python |
| `deploy/` | `cargar_base.sh`, `docker-compose.yml`, `Dockerfile`, servicio systemd y dependencias del servidor |
| `docs/` | Documentación (ver abajo) y `evidencia/` con salidas reales y capturas |
| `.env.example` / `.env.ejemplo` | Plantilla de `.env` para tu computadora / para un servidor |
| `datos/` | Rostros, modelos y QR. No se versiona |
| `latex_document/` | Informe del proyecto anterior (no forma parte de este) |

## Documentación

| Documento | Para qué |
|---|---|
| [docs/RESUMEN.md](docs/RESUMEN.md) | Resumen con diagrama de tablas |
| [docs/REPORTES.md](docs/REPORTES.md) | Catálogo de los 35 reportes |
| [docs/MAPA_DE_LECTURA.md](docs/MAPA_DE_LECTURA.md) | Cómo estudiar el código, por etapas |
| [docs/GUIA_CAMBIOS_MENORES.md](docs/GUIA_CAMBIOS_MENORES.md) | Mantenimiento y errores comunes |
| [docs/DESPLIEGUE.md](docs/DESPLIEGUE.md) | Instalación en un servidor |
| [docs/GUION_DEMO.md](docs/GUION_DEMO.md) | Guion de la presentación y preguntas probables |
| [docs/TUTORIAL_GUIA.md](docs/TUTORIAL_GUIA.md) | Esqueleto del tutorial en Word |
| [docs/AVANCE.md](docs/AVANCE.md) | Historial de decisiones |

## Notas y límites

- Las marcas de tiempo se guardan en hora del servidor (UTC en el contenedor). Los reportes y el panel usan la hora local del parámetro `ZONA_HORARIA` (`America/Lima`).
- No se probó con una cámara real ni el despliegue en un servidor. El panel se comprobó con pruebas automáticas, con gunicorn en esta máquina y con Firefox sin interfaz.
