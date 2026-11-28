# Mapa de lectura del proyecto

Guía para entender el código y defenderlo. Los números de línea son de la rama `feature/reportes` al 27 de noviembre de 2026, incluidos los cambios todavía no guardados en Git (sin commit). Si editas un archivo, las líneas se mueven.

Palabras que verás desde el inicio:

- **Front**: lo que la persona ve (páginas web y menú de consola).
- **Back**: el programa Python que recibe pedidos y habla con la base.
- **Procedimiento**: un programa guardado dentro de Oracle.
- **PL/SQL**: el lenguaje de esos programas (SQL más variables, condiciones y bucles).
- **Trigger**: código que Oracle ejecuta solo cuando cambia una tabla.
- **Flask**: librería de Python para hacer páginas web.

Hay más términos en la sección 6.

## 0. Qué existe hoy y qué no

| Parte | Estado |
|---|---|
| Base de datos: 18 tablas del sistema (más 4 de control y 2 temporales), 62 procedimientos, 10 funciones, 2 paquetes, 7 triggers | Existe |
| 18 reportes y consultas en `sql/04_reportes.sql` | Existen. 10 son los reportes específicos del panel; `r_asistencia_sesion` se abre desde la pantalla de una clase; los otros 7 llenan listas y pantallas |
| 10 reportes básicos en `sql/07_reportes_basicos.sql` | Existen y están en el panel |
| 2 reportes específicos nuevos y 10 completos (`sql/08_reportes_completos.sql`) | Existen y están en el panel |
| 5 reportes de control (`sql/09_control.sql`) | Existen y están en el panel |
| Reportes en PDF dentro del panel | Existe para los 35 reportes: PDF incrustado, descarga PDF y CSV |
| Archivos de despliegue (`deploy/`) y guías en `docs/` | Existen. El despliegue en un servidor no se ha probado |

## 1. Vista general

```mermaid
flowchart LR
    subgraph FRONT["Front: lo que se ve"]
        T["Plantillas HTML<br/>src/templates/"]
        S["CSS y JS<br/>src/static/"]
        M["Menú de consola<br/>src/main.py"]
        PA["Punto de acceso<br/>src/punto_acceso.py"]
    end

    subgraph BACK["Back: Python"]
        APP["src/app.py<br/>rutas web"]
        PAN["src/panel.py<br/>reglas y catálogo"]
        PDF["src/reporte_pdf.py<br/>genera el PDF"]
        REP["src/repositorio.py<br/>llama procedimientos"]
        DB["src/db.py<br/>abre la conexión"]
        CFG["src/config.py<br/>lee .env"]
        CAM["Cámara y rostro<br/>escanear_qr, acceder_rostro, biometria"]
    end

    subgraph ORA["Base de datos Oracle (en orden de carga)"]
        A00["00_admin<br/>tablespaces, usuarios, roles"]
        A01["01_esquema<br/>tablas"]
        A02["02_datos<br/>datos de prueba"]
        A03["03_procedimientos<br/>operaciones p_*"]
        A04["04_reportes<br/>reportes r_*"]
        A05["05_triggers<br/>auditoría"]
        A07["07_reportes_basicos<br/>10 reportes"]
        A08["08_reportes_completos<br/>paquete y 10 reportes"]
        A09["09_control<br/>triggers y 5 reportes"]
        A10["10_permisos<br/>quién ejecuta qué (al final)"]
        A00 --> A01 --> A02 --> A03 --> A04 --> A05 --> A07 --> A08 --> A09 --> A10
    end

    T --> APP
    S --> T
    M --> PA
    M --> REP
    PA --> REP
    PA --> CAM
    APP --> PAN
    APP --> PDF
    APP --> REP
    REP --> DB
    DB --> CFG
    DB -->|"usuario según el rol"| ORA
```

### Front, una línea por archivo

| Archivo | Qué hace |
|---|---|
| `src/templates/base.html` | Marco común: barra superior, menú lateral y mensajes |
| `src/templates/login.html` | Pantalla de ingreso |
| `src/templates/dashboard.html` | Inicio del administrador y del vigilante |
| `src/templates/dashboard_docente.html` | Inicio del docente |
| `src/templates/personas.html` | Búsqueda y lista de personas |
| `src/templates/persona_form.html` | Alta y edición de una persona |
| `src/templates/accesos.html` | Bitácora (historial) de accesos |
| `src/templates/asistencia.html` | Lista de secciones |
| `src/templates/asistencia_seccion.html` | Resumen y sesiones de una sección |
| `src/templates/asistencia_sesion.html` | Detalle de una clase |
| `src/templates/incidencias.html` | Incidencias de seguridad |
| `src/templates/pases.html` | Pases de visitantes |
| `src/templates/restricciones.html` | Personas restringidas |
| `src/templates/reportes.html` | Tarjetas con los reportes disponibles |
| `src/templates/reporte.html` | Formulario, PDF incrustado y tabla de un reporte |
| `src/templates/error.html` | Página de error |
| `src/templates/_macros.html` | Piezas reutilizables: tabla, etiqueta de color, botón |
| `src/static/css/panel.css` | Estilos propios (por ejemplo el gráfico por hora) |
| `src/static/js/panel.js` | Confirmaciones y campos según el tipo de persona |
| `src/static/vendor/` | Librerías de terceros (diseño e íconos) |
| `src/main.py` | Menú de consola: acceder, registrar y administrar |
| `src/punto_acceso.py` | Equipo de la puerta: lee QR, mira el rostro y muestra el resultado |

### Back, una línea por archivo

| Archivo | Qué hace |
|---|---|
| `src/app.py` | Rutas web (qué función responde a cada dirección) |
| `src/panel.py` | Roles, permisos de pantalla, catálogo de reportes y formato |
| `src/reporte_pdf.py` | Convierte las filas de un reporte en un PDF (librería reportlab) |
| `src/repositorio.py` | Una función Python por cada llamada a la base |
| `src/db.py` | Abre la conexión con el usuario del rol y traduce errores |
| `src/config.py` | Lee `.env` (archivo local con claves y ajustes) |
| `src/admin.py` | Acciones de administración del menú de consola |
| `src/registro.py` | Alta de una persona con su rostro |
| `src/biometria.py` | Guarda y borra fotos, modelo facial y QR en `datos/` |
| `src/camara.py` | Abre la cámara y carga el detector de rostros |
| `src/escanear_qr.py` | Lee un QR con la cámara |
| `src/acceder_rostro.py` | Compara el rostro con el modelo guardado |
| `src/grabar_modelo.py` | Captura fotos del rostro con la cámara |
| `src/video_pregrabado.py` | Saca fotos del rostro desde un video |
| `src/generar_qr.py` | Entrena el modelo facial y genera la imagen QR |

### Base de datos, en orden de carga

| Orden | Archivo | Qué hace |
|---|---|---|
| 1 | `sql/00_admin.sql` | Crea tablespaces (zonas de disco), esquema dueño, 4 roles y 4 usuarios. Se ejecuta como SYSTEM |
| 2 | `sql/01_esquema.sql` | Crea las 18 tablas, 8 índices y 2 funciones de hora local |
| 3 | `sql/02_datos.sql` | Inserta datos ficticios |
| 4 | `sql/03_procedimientos.sql` | Operaciones del sistema (`p_*`) |
| 5 | `sql/04_reportes.sql` | 18 reportes y consultas (`r_*`) |
| 6 | `sql/05_triggers.sql` | Auditoría automática de personas y restricciones |
| 7 | `sql/07_reportes_basicos.sql` | 10 reportes de una sola tabla |
| 8 | `sql/08_reportes_completos.sql` | 10 reportes con programas PL/SQL |
| 9 | `sql/09_control.sql` | Triggers, tablas de control, vistas y 5 reportes |
| 10 | `sql/10_permisos.sql` | Da a cada rol permiso de ejecución. **Va al final** |
| aparte | `sql/99_reset.sql` | Borra todas las tablas para empezar de nuevo |

Los scripts se ejecutan en orden numérico. El 10 va al final porque otorga permisos sobre todos los procedimientos, incluidos los de los reportes.

## 2. Inventario

Qué significa la columna "Lectura": **entero** (léelo completo), **hojear** (mira títulos y las partes citadas), **saltar** (no lo necesitas para la defensa).

### Base de datos

| Archivo | Para qué sirve | Líneas | Lectura |
|---|---|---|---|
| `sql/00_admin.sql` | Tablespaces, usuarios y roles | 164 | entero |
| `sql/01_esquema.sql` | Tablas, índices y hora local | 377 | entero |
| `sql/02_datos.sql` | Datos de prueba | 570 | hojear |
| `sql/03_procedimientos.sql` | Operaciones `p_*` | 1297 | hojear (partes citadas) |
| `sql/04_reportes.sql` | Reportes `r_*` | 925 | hojear (partes citadas) |
| `sql/05_triggers.sql` | Auditoría | 144 | entero |
| `sql/08_reportes_completos.sql` | 10 reportes completos | 1376 | hojear (Etapa 11) |
| `sql/09_control.sql` | 5 reportes de control | 724 | hojear (Etapa 12) |
| `sql/demo_control.sql` | Datos para demostrar los controles (opcional) | 81 | hojear |
| `sql/10_permisos.sql` | Permisos por rol | 194 | entero |
| `sql/07_reportes_basicos.sql` | 10 reportes básicos | 448 | hojear (lee 3 o 4) |
| `sql/test_08.sql` | Prueba de específicos nuevos y completos | 307 | hojear |
| `sql/test_09.sql` | Prueba de los reportes de control | 305 | hojear |
| `deploy/cargar_base.sh` | Carga los scripts 00 a 10 | 181 | hojear |
| `deploy/docker-compose.yml`, `deploy/Dockerfile` | Alternativa con contenedores (no probada) | no aplica | saltar |
| `deploy/control-acceso.service` | Mantiene el panel encendido en un servidor | 19 | saltar |
| `sql/99_reset.sql` | Borrar tablas | 38 | entero |
| `sql/test_03.sql` | Prueba de procedimientos | 439 | hojear |
| `sql/test_04.sql` | Prueba de reportes | 261 | hojear |
| `sql/test_05_06.sql` | Prueba de permisos y auditoría | 235 | hojear |
| `sql/test_07.sql` | Prueba de reportes básicos | 222 | hojear |

### Back (Python)

| Archivo | Para qué sirve | Líneas | Lectura |
|---|---|---|---|
| `src/config.py` | Ajustes y claves desde `.env` | 132 | entero |
| `src/db.py` | Conexión y errores | 67 | entero |
| `src/repositorio.py` | Llamadas a procedimientos | 270 | entero |
| `src/panel.py` | Reglas del panel y catálogo | 666 | entero |
| `src/reporte_pdf.py` | PDF de un reporte | 124 | entero |
| `src/app.py` | Rutas web | 766 | hojear (partes citadas) |
| `src/admin.py` | Administración por consola | 53 | hojear |
| `src/registro.py` | Alta con rostro | 113 | hojear |
| `src/biometria.py` | Archivos biométricos | 66 | hojear |
| `src/acceder_rostro.py` | Comparación de rostro | 104 | hojear |
| `src/escanear_qr.py` | Lectura de QR | 51 | hojear |
| `src/camara.py` | Cámara y detector | 61 | saltar |
| `src/grabar_modelo.py` | Captura de fotos | 50 | saltar |
| `src/video_pregrabado.py` | Fotos desde video | 51 | saltar |
| `src/generar_qr.py` | Entrenamiento y QR | 79 | saltar |

### Front

| Archivo | Para qué sirve | Líneas | Lectura |
|---|---|---|---|
| `src/punto_acceso.py` | Programa de la puerta | 202 | entero |
| `src/main.py` | Menú de consola | 196 | hojear |
| `src/templates/base.html` | Marco común | 75 | entero |
| `src/templates/_macros.html` | Tabla, etiqueta, botón | 38 | entero |
| `src/templates/reportes.html` | Lista de reportes | 28 | entero |
| `src/templates/reporte.html` | Un reporte | 76 | entero |
| `src/templates/login.html` | Ingreso | 64 | hojear |
| `src/templates/dashboard.html` | Inicio | 126 | hojear |
| `src/templates/dashboard_docente.html` | Inicio docente | 34 | saltar |
| `src/templates/personas.html` | Personas | 79 | saltar |
| `src/templates/persona_form.html` | Formulario de persona | 82 | saltar |
| `src/templates/accesos.html` | Bitácora | 80 | saltar |
| `src/templates/asistencia.html` | Secciones | 32 | saltar |
| `src/templates/asistencia_seccion.html` | Sección | 85 | hojear |
| `src/templates/asistencia_sesion.html` | Sesión | 37 | saltar |
| `src/templates/incidencias.html` | Incidencias | 111 | saltar |
| `src/templates/pases.html` | Pases | 74 | saltar |
| `src/templates/restricciones.html` | Restricciones | 58 | saltar |
| `src/templates/error.html` | Error | 28 | saltar |
| `src/static/css/panel.css` | Estilos propios | 19 | saltar |
| `src/static/js/panel.js` | JavaScript propio | 21 | hojear |
| `src/static/vendor/` | Código de terceros | no aplica | saltar |

### Pruebas, documentos y otros

| Archivo o carpeta | Para qué sirve | Líneas | Lectura |
|---|---|---|---|
| `tests/test_etapa6.py` | Pruebas del punto de acceso y datos | 581 | hojear |
| `tests/test_panel.py` | Pruebas del panel web | 925 | hojear |
| `tests/test_reportes_basicos.py` | Pruebas de los 10 básicos | 196 | hojear |
| `tests/test_reportes_pdf.py` | Pruebas del PDF y del catálogo | 263 | hojear |
| `tests/test_reportes_completos.py` | Pruebas de los 12 reportes nuevos | 307 | hojear |
| `tests/test_reportes_control.py` | Pruebas de los reportes de control | 241 | hojear |
| `tests/test_despliegue.py` | Pruebas de configuración y del cargador | 142 | saltar |
| `tests/utiles.py` | Ayudas de las pruebas | 34 | saltar |
| `docs/GUION_DEMO.md` | Guion de la presentación y preguntas | 152 | entero |
| `docs/GUIA_CAMBIOS_MENORES.md` | Mantenimiento y errores comunes | 238 | entero |
| `docs/DESPLIEGUE.md` | Instalación en un servidor | 376 | hojear |
| `docs/TUTORIAL_GUIA.md` | Esqueleto del tutorial en Word | 210 | hojear |
| `README.md` | Instalación y evaluación | 261 | entero |
| `docs/RESUMEN.md` | Resumen con diagrama de tablas | 286 | entero |
| `docs/REPORTES.md` | Catálogo de básicos con "cómo explicarlo" | 125 | entero |
| `docs/AVANCE.md` | Decisiones por etapa | 470 | hojear |
| `requirements.txt` | Librerías de Python | 9 | hojear |
| `.env.example` | Modelo del archivo `.env` | 48 | hojear |
| `.gitignore` | Qué no se sube a Git | 14 | hojear |
| `docs/evidencia/` | Salidas reales de pruebas y capturas | no aplica | saltar (consultar si dudas) |
| `latex_document/` | Informe del proyecto anterior (QR y rostro) | `main.tex`: 699 | saltar |
| `venv/` | Librerías instaladas | no aplica | saltar |
| `__pycache__/` | Archivos que Python genera solo | no aplica | saltar |
| `.env` | Tus claves locales. No lo muestres ni lo subas | no aplica | saltar |

## 3. Orden de lectura

Son 12 etapas. Ninguna pasa de 40 minutos. En total son unas 7 horas. Anota tus respuestas antes de seguir.

### Etapa 1. Las tablas (40 min)

Abrir:

- `docs/RESUMEN.md:11-165`: diagrama de las tablas.
- `sql/01_esquema.sql:19-109`: personas, zonas, puntos de control y accesos.
- `sql/01_esquema.sql:111-191`: cursos, secciones, inscripciones, sesiones y asistencias.
- `sql/01_esquema.sql:193-292`: permisos de zona, restricciones, pases, incidencias, parámetros y auditoría.

Qué buscar:

- `primary key` (identifica cada fila), `foreign key` (apunta a otra tabla) y `check` (valores permitidos).
- Por qué `accesos.id_persona` puede estar vacío (líneas 90 y 93).
- Qué tablas usan `tablespace ts_acceso_log` (líneas 109, 191 y 292).

Pregunta: ¿qué tablas conectan a un estudiante con la asistencia de una clase, y qué columna las une?

### Etapa 2. Datos, usuarios y tablespaces (30 min)

Abrir:

- `sql/00_admin.sql:26-60`: tablespaces.
- `sql/00_admin.sql:90-127`: usuarios, roles y privilegios.
- `sql/02_datos.sql:19-40`: parámetros del sistema.
- `sql/02_datos.sql:52-90`: zonas, puntos y permisos.
- `sql/02_datos.sql:194-211`: un pase vigente, uno vencido y una restricción.
- `sql/01_esquema.sql:294-344`: índices y funciones de hora local.

Qué buscar:

- Los usuarios de aplicación no son dueños de tablas.
- El parámetro `LIMITE_FALTAS_PCT` vale 30.
- La base guarda la hora del servidor (UTC, 5 horas más que Lima). `f_desfase` da esa diferencia.

Pregunta: ¿para qué hay tres tablespaces y qué usuario es dueño de los objetos?

### Etapa 3. Un procedimiento corto (30 min)

Abrir:

- Sección 5 de este documento.
- `sql/03_procedimientos.sql:13-28`: reglas comunes y códigos de error.
- `sql/03_procedimientos.sql:586-627`: `p_cancelar_sesion`.
- `sql/03_procedimientos.sql:95-129`: `p_verificar_persona`.

Qué buscar: entradas (`in`) y salidas (`out`), `raise_application_error` (lanza un error propio), `commit` (confirma los cambios) y `rollback` (los deshace).

Pregunta: ¿qué pasa si pido cancelar una sesión que ya está cerrada, y quién deshace los cambios?

### Etapa 4. La regla principal: registrar un acceso (40 min)

Abrir:

- `sql/03_procedimientos.sql:131-144`: las reglas en orden.
- `sql/03_procedimientos.sql:146-212`: parámetros, variables y cursor (consulta que se recorre fila por fila).
- `sql/03_procedimientos.sql:218-274`: validaciones y búsqueda de datos.
- `sql/03_procedimientos.sql:276-329`: decisión y registro.
- `sql/03_procedimientos.sql:331-421`: asistencia e incidencias.
- `sql/03_procedimientos.sql:423-438`: cierre y errores.

Qué buscar: el orden de los `if` (líneas 277 a 320). La primera regla que falla decide el motivo.

Pregunta: si una persona restringida además falla el rostro, ¿qué motivo se registra y se crea la incidencia de restricción? (Pista: líneas 281 y 380.)

### Etapa 5. Un reporte (35 min)

Abrir:

- `sql/07_reportes_basicos.sql:315-337`: `r_zonas_resumen`, el más corto.
- `sql/07_reportes_basicos.sql:339-375`: `r_sesiones_por_estado`, con parámetro y validación.
- `sql/04_reportes.sql:29-77`: `r_asistencia_seccion`, con varias tablas.
- `docs/REPORTES.md:23-46`: los 10 básicos explicados en una frase.

Qué buscar: `open o_cursor for` (prepara el resultado), `group by` (agrupa filas), `left join` (une sin perder filas).

Pregunta: ¿por qué `r_asistencia_seccion` usa `left join` para las asistencias (línea 61)?

### Etapa 6. Triggers y permisos (35 min)

Abrir:

- `sql/05_triggers.sql:15-22`: ideas clave.
- `sql/05_triggers.sql:25-73`: trigger de personas.
- `sql/10_permisos.sql:15-40`: principio de permisos.
- `sql/10_permisos.sql:45-98`: revocar y otorgar.
- `sql/10_permisos.sql:102-155`: reportes nuevos y administrador.
- `sql/test_05_06.sql:70-101`: pruebas del usuario del punto de acceso.

Qué buscar: `:old` y `:new` (valor antes y después), `SESSION_USER` (quién inició sesión), `grant execute` (permiso para ejecutar).

Pregunta: ¿cómo puede el docente ver un reporte si no tiene permiso para leer ninguna tabla?

### Etapa 7. Python y la conexión (35 min)

Abrir:

- `src/config.py:20-40`: lectura de `.env`.
- `src/config.py:49-67`: usuario y clave por rol.
- `src/db.py:19-67`: errores y conexión.
- `src/repositorio.py:29-40`: traducción de errores.
- `src/repositorio.py:46-75`: dos llamadas con parámetros de salida.
- `src/repositorio.py:95-112`: llamada de un reporte.

Qué buscar: `callproc` (llama un procedimiento), `cur.var` (caja donde Oracle deja una salida), la expresión de la línea 43.

Pregunta: ¿qué impide que alguien haga ejecutar un procedimiento con un nombre raro, y cuál es la protección real si eso fallara?

### Etapa 8. El punto de acceso y la consola (30 min)

Abrir:

- `src/punto_acceso.py:1-18`: resumen del flujo.
- `src/punto_acceso.py:60-103`: procesar y mostrar.
- `src/punto_acceso.py:106-199`: ciclo y argumentos.
- `src/acceder_rostro.py:27-49` y `src/acceder_rostro.py:63-99`: comparación del rostro.
- `src/main.py:174-196`: menú.

Qué buscar: LBPH (método que compara rostros; un número menor significa más parecido).

Pregunta: ¿quién decide si se permite el ingreso, Python u Oracle? Señala la línea.

### Etapa 9. El panel web (40 min)

Abrir:

- `src/app.py:37-105`: configuración, CSRF (protección de formularios, ver glosario) y permisos.
- `src/app.py:111-128`: una conexión por pedido.
- `src/app.py:200-265`: acciones de formulario, ingreso y salida.
- `src/app.py:612-716`: reportes.
- `src/panel.py:23-35` y `src/panel.py:60-89`: permisos y claves del panel.
- `src/panel.py:122-555`: catálogo de reportes y conversión de parámetros.
- `src/reporte_pdf.py:63-124`: cómo se arma el PDF.

Qué buscar: `@app.route` (une una dirección con una función), `@requiere` (exige sesión y permiso).

Pregunta: ¿qué tendrías que cambiar en `panel.py` para que un reporte nuevo aparezca en el panel?

### Etapa 10. Las plantillas (25 min)

Abrir:

- `src/templates/base.html:12-60`: barra, menú, mensajes y hueco del contenido.
- `src/templates/reportes.html:1-28`
- `src/templates/reporte.html:1-76`
- `src/templates/_macros.html:8-38`

Qué buscar: `{% extends %}` (hereda el marco), `{% block %}` (hueco que se rellena), `{{ }}` (muestra un valor), `{% for %}` (repite).

Pregunta: ¿cómo una sola plantilla muestra tablas con columnas distintas para cada reporte?

### Etapa 11. Un reporte completo (40 min)

Un **paquete** agrupa funciones y tipos bajo un nombre. Una **colección** es una lista en memoria.

Abrir:

- `sql/08_reportes_completos.sql:18-25`: cómo funcionan todos.
- `sql/08_reportes_completos.sql:171-178`: el tipo de fila y la función que anuncia el paquete.
- `sql/08_reportes_completos.sql:373-437`: la función que calcula la proyección.
- `sql/08_reportes_completos.sql:1140-1163`: el procedimiento que abre el cursor.
- `sql/08_reportes_completos.sql:42-73`: `f_indice_puntualidad`, una función suelta y corta.
- `docs/REPORTES.md`: la tabla de completos, columna "Como explicarlo".

Qué buscar: `cursor`, `for ... loop`, `while`, `v_filas.extend` (agrega un lugar a la lista) y `table(v_filas)` (usa la lista como tabla).

Pregunta: en la proyección, ¿cuándo se detiene el `while` y por qué la regla debe ser igual a la de `p_cerrar_sesion`?

### Etapa 12. Los reportes de control (40 min)

Una **vista** es una consulta guardada que se usa como tabla. Una **tabla temporal global** guarda filas solo hasta el `commit`.

Abrir:

- `sql/09_control.sql:8-33`: la idea general.
- `sql/09_control.sql:373-380`: el trigger más corto, el de presencia.
- `sql/09_control.sql:188-240`: las reglas de presencia.
- `sql/09_control.sql:287-348`: el trigger compuesto de pases.
- `sql/09_control.sql:460-520`: un reporte que usa la tabla temporal.
- `docs/REPORTES.md`: la sección "De control", con el límite de la presencia estimada.

Qué buscar: `after insert ... for each row` (se ejecuta por cada fila), `compound trigger` (espera al final de la sentencia para poder consultar la misma tabla) y por qué `r_ctl_auditoria` no hace `commit`.

Pregunta: ¿qué pasa con la cuenta de presencia si alguien sale sin leer su QR?

## 4. Recorridos de punta a punta

### 4a. Un acceso

Comando de ejemplo:

```
./venv/bin/python src/punto_acceso.py --simular 25200001 --rostro-ok 1 --confianza 24.5 --punto 1
```

| Paso | Archivo y líneas | Qué ocurre |
|---|---|---|
| 1 | `src/punto_acceso.py:201-202` | Python entra a `main` |
| 2 | `src/punto_acceso.py:165-175` | Lee las opciones del comando |
| 3 | `src/punto_acceso.py:178-184` | Como hay `--simular`, prepara un QR y un rostro falsos. El método queda como `simulado` |
| 4 | `src/acceder_rostro.py:15-18` | Forma del resultado del rostro |
| 5 | `src/punto_acceso.py:115-124` | Elige el punto y pide conexión con el rol `punto` |
| 6 | `src/db.py:53-67` | Busca usuario y clave, conecta y fija el esquema dueño |
| 7 | `src/config.py:61-67` | Entrega `u_punto` y su clave desde `.env` |
| 8 | `src/punto_acceso.py:125` | Pide el umbral del rostro |
| 9 | `src/repositorio.py:87-89` y `src/repositorio.py:79-84` | Llama a `p_obtener_parametro` |
| 10 | `sql/03_procedimientos.sql:55-72` | Oracle devuelve el valor (usa `f_parametro`, líneas 31-40) |
| 11 | `src/punto_acceso.py:132` y `src/punto_acceso.py:143` | Obtiene el código y llama a `procesar_lectura` |
| 12 | `src/punto_acceso.py:66` | Primera consulta: ¿existe la persona? |
| 13 | `src/repositorio.py:47-57` | Llama a `p_verificar_persona` |
| 14 | `sql/03_procedimientos.sql:112-121` | Busca por código en `personas` |
| 15 | `src/punto_acceso.py:69-75` | Solo si está activa se verifica el rostro |
| 16 | `src/punto_acceso.py:77` | Pide registrar el acceso |
| 17 | `src/repositorio.py:66-74` | Prepara 3 salidas y llama a `p_registrar_acceso` |
| 18 | `sql/10_permisos.sql:59` | El rol del punto tiene permiso para ejecutarlo |
| 19 | `sql/03_procedimientos.sql:218-236` | Valida los datos de entrada |
| 20 | `sql/03_procedimientos.sql:239-253` | El punto existe y está activo |
| 21 | `sql/03_procedimientos.sql:256-274` | Lee umbrales, hora local y persona |
| 22 | `sql/03_procedimientos.sql:277-322` | Aplica las reglas y decide |
| 23 | `sql/03_procedimientos.sql:325-329` | Inserta la fila en `accesos`, se permita o no |
| 24 | `sql/03_procedimientos.sql:331-377` | Si se permitió en aula o laboratorio, marca asistencia |
| 25 | `sql/03_procedimientos.sql:378-421` | Si se negó, puede crear incidencias |
| 26 | `sql/03_procedimientos.sql:423-427` | `commit` y devuelve resultado, motivo e id |
| 27 | `src/repositorio.py:75` | Python arma `ResultadoAcceso` |
| 28 | `src/punto_acceso.py:78` y `src/punto_acceso.py:152` | Arma la lectura y la envía a pantalla |
| 29 | `src/punto_acceso.py:81-103` | Imprime `ACCESO PERMITIDO` o `ACCESO DENEGADO` |
| 30 | `src/punto_acceso.py:159-161` y `src/punto_acceso.py:199` | Cierra la conexión y termina |

Si algo falla: Oracle lanza un error propio (`sql/03_procedimientos.sql:428-437`), `src/repositorio.py:29-40` lo convierte, `src/db.py:34-44` extrae el mensaje y `src/punto_acceso.py:144-150` lo muestra.

En el punto 1 no hay asistencia porque la zona es una puerta (línea 333 del procedimiento).

Al insertar la fila en `accesos` (paso 23) se dispara además `trg_ctl_presencia` (`sql/09_control.sql:373-380`), que actualiza la presencia estimada dentro de la misma transacción.

### 4b. Un reporte en el panel: asistencia por sección

| Paso | Archivo y líneas | Qué ocurre |
|---|---|---|
| 1 | `src/panel.py:55` y `src/templates/base.html:29-38` | El menú muestra "Reportes" |
| 2 | `src/app.py:615-618` | La dirección `/reportes` responde |
| 3 | `src/app.py:94-105` y `src/panel.py:60-61` | Exige sesión y permiso |
| 4 | `src/panel.py:509-518` | Filtra los reportes del rol y los agrupa en 4 categorías |
| 5 | `src/templates/reportes.html:6-27` | Dibuja una tarjeta por reporte. El enlace está en la línea 19 |
| 6 | `src/app.py:664-667` y `src/app.py:632-639` | `/reportes/asistencia-seccion`: la clave debe estar en el catálogo (404) y el rol permitido (403) |
| 7 | `src/panel.py:226-235` | La entrada del catálogo: categoría, procedimiento, roles y parámetro `id_seccion` |
| 8 | `src/app.py:668-671` | La primera vez no ejecuta. Solo muestra el formulario |
| 9 | `src/app.py:686-690` y `src/templates/reporte.html:13-49` | Pide la lista de secciones y dibuja el formulario |
| 10 | `src/templates/reporte.html:15` | Al pulsar Ejecutar se envía `ejecutar=1`. Es un envío GET (los datos van en la dirección), por eso no usa token CSRF (`src/app.py:75`) |
| 11 | `src/app.py:672-673` y `src/app.py:642-649` | Convierte cada texto en el tipo correcto y lo valida (`src/panel.py:531-541`) |
| 12 | `src/app.py:650` y `src/app.py:127-128` | Llama a `consultar` con el nombre que sale del catálogo |
| 13 | `src/app.py:111-114` y `src/db.py:47-67` | Conecta con el usuario Oracle del rol |
| 14 | `src/repositorio.py:104-109` | Revisa el nombre y llama al procedimiento con un cursor vacío |
| 15 | `sql/10_permisos.sql:89` | El docente tiene permiso (el administrador lo recibe en las líneas 145-155) |
| 16 | `sql/04_reportes.sql:37-43` | Oracle valida la sección |
| 17 | `sql/04_reportes.sql:45-69` | Abre el cursor con la consulta |
| 18 | `src/repositorio.py:95-97` y `src/repositorio.py:110-112` | Convierte las filas en diccionarios y cierra el cursor |
| 19 | `src/app.py:651-654` | Si hubo error, devuelve el mensaje |
| 20 | `src/app.py:677-685` | Arma las direcciones del PDF, de su descarga y del CSV |
| 21 | `src/templates/reporte.html:55-66` | Muestra los botones y un `iframe` (ventana dentro de la página) con el PDF |
| 22 | `src/app.py:693-702` | El navegador pide el PDF: otra vez valida el permiso y ejecuta el reporte |
| 23 | `src/app.py:703-710` | Entrega título, columnas, filas, parámetros y hora local (`p_obtener_hora_local`) |
| 24 | `src/reporte_pdf.py:63-124` | Arma el PDF en memoria con número de página |
| 25 | `src/app.py:711-715` | `inline` lo muestra dentro de la página; `attachment` lo descarga |
| 26 | `src/templates/reporte.html:69-74` | Debajo queda la misma información como tabla plegable |
| 27 | `src/app.py:117-124` | Cierra la conexión al terminar cada pedido |

Descarga CSV (archivo de texto que abre una hoja de cálculo): el botón está en `src/templates/reporte.html:62`. Entra por la ruta del paso 6, pasa por `src/app.py:674-675` y arma el archivo en `src/app.py:621-629`.

Protecciones del PDF: el texto de la base se escapa antes de dibujarlo (`src/reporte_pdf.py:39-40` y `src/reporte_pdf.py:92`), para que un dato no se interprete como código.

Para agregar un reporte basta una entrada en el catálogo (`src/panel.py:113-121` explica los campos) y su permiso en `sql/10_permisos.sql`.

## 5. Cómo leer un procedimiento PL/SQL

Todo procedimiento tiene hasta cuatro partes:

| Parte | Dónde empieza | Para qué |
|---|---|---|
| Cabecera | `create or replace procedure` | Nombre y parámetros |
| Declaraciones | entre `is` y `begin` | Variables. En un procedimiento no se escribe `declare` |
| Cuerpo | `begin` | Las instrucciones |
| Excepciones | `exception` | Qué hacer si algo falla |

La palabra `declare` aparece solo en bloques sin nombre, por ejemplo en `sql/10_permisos.sql:102`.

Ejemplo real: `p_cancelar_sesion`, en `sql/03_procedimientos.sql:586-627`.

| Línea | Código | Qué significa |
|---|---|---|
| 586 | `create or replace procedure p_cancelar_sesion (` | Crea el procedimiento, o lo reemplaza si existe |
| 587 | `p_id_sesion in number` | Un parámetro de entrada: un número |
| 588 | `) is` | Fin de la cabecera. Siguen las variables |
| 589 | `v_estado sesiones.estado%type;` | Variable con el mismo tipo que la columna `sesiones.estado` |
| 590 | `v_n number;` | Variable para contar |
| 591 | `begin` | Empieza el cuerpo |
| 592 | `if p_id_sesion is null then` | ¿No llegó el dato? |
| 593 | `raise_application_error(-20001, 'La sesion es obligatoria');` | Lanza un error propio con código y mensaje, y salta a las excepciones |
| 594 | `end if;` | Fin de la condición |
| 596 | `begin` | Bloque interno, para atrapar un error de esta consulta |
| 597 | `select estado into v_estado` | Lee el estado y lo guarda en la variable |
| 598 | `from sesiones` | De la tabla de sesiones |
| 599 | `where id_sesion = p_id_sesion` | Solo la sesión pedida |
| 600 | `for update;` | Bloquea la fila para que otra persona no la cambie a la vez |
| 601 | `exception` | Errores del bloque interno |
| 602 | `when no_data_found then` | La consulta no encontró ninguna fila |
| 603 | `raise_application_error(-20002, ...);` | Avisa que la sesión no existe. `\|\|` une textos |
| 604 | `end;` | Fin del bloque interno |
| 605 | `if v_estado <> 'programada' then` | `<>` significa "distinto de" |
| 606 a 608 | `raise_application_error(-20003, ...);` | El estado no permite cancelar |
| 609 | `end if;` | Fin de la condición |
| 611 | `select count(*) into v_n from asistencias where id_sesion = p_id_sesion;` | Cuenta asistencias de esa sesión |
| 612 | `if v_n > 0 then` | ¿Ya hay alguna? |
| 613 y 614 | `raise_application_error(-20003, ...);` | No se borra historial |
| 615 | `end if;` | Fin de la condición |
| 617 | `delete from sesiones where id_sesion = p_id_sesion;` | Borra la sesión |
| 618 | `commit;` | Confirma: el cambio queda guardado |
| 619 | `exception` | Errores de todo el procedimiento |
| 620 | `when others then` | Cualquier error |
| 621 | `rollback;` | Deshace lo pendiente y libera la fila bloqueada |
| 622 | `if sqlcode between -20999 and -20000 then` | ¿Es un error propio? (`sqlcode` es el número del error) |
| 623 | `raise;` | Lo vuelve a lanzar igual |
| 624 | `end if;` | Fin de la condición |
| 625 | `raise_application_error(-20099, 'p_cancelar_sesion: ' \|\| sqlerrm);` | Si fue inesperado, informa nombre y detalle (`sqlerrm` es el texto del error) |
| 626 | `end p_cancelar_sesion;` | Fin del procedimiento |
| 627 | `/` | Orden a SQL*Plus (la consola de Oracle) para compilarlo |

Truco para leer cualquiera: primero la cabecera (qué entra y qué sale), luego las excepciones (qué puede fallar), y al final el cuerpo.

En un reporte cambia una cosa: no hay `commit`, porque solo lee. En su lugar hay `open o_cursor for select ...`.

## 6. Glosario

| Término | En una línea |
|---|---|
| Tabla | Datos en filas y columnas |
| Esquema | Conjunto de objetos de un usuario; aquí el dueño es `ACCESO_OWNER` |
| Tablespace | Zona de almacenamiento en disco donde Oracle guarda datos |
| Índice | Estructura que acelera las búsquedas |
| Rol | Grupo de permisos que se entrega a usuarios |
| Grant | Instrucción que da un permiso |
| Definer rights | El procedimiento corre con los permisos de su dueño, no de quien lo llama |
| Procedimiento | Programa guardado en Oracle que se llama por su nombre |
| Función | Como un procedimiento, pero devuelve un valor |
| Parámetro IN / OUT | Dato que entra / dato que sale |
| REF CURSOR | Puntero a un resultado de consulta que Python recorre |
| Trigger | Código que Oracle ejecuta solo cuando cambia una tabla |
| Commit / rollback | Confirmar / deshacer cambios |
| Transacción | Grupo de cambios que se guarda completo o no se guarda |
| Excepción | Error que el código puede atrapar y tratar |
| Ruta | Función de Flask que responde a una dirección web |
| Sesión web | Datos que recuerdan quién ingresó al panel |
| CSRF | Ataque que envía formularios a tu nombre; se evita con un código secreto en cada formulario |
| Plantilla Jinja | Archivo HTML con huecos y bucles que Flask rellena |
| `.env` | Archivo local con claves y ajustes que no se sube a Git |

## 7. Cinco experimentos seguros

Antes de empezar, desde la raíz del repositorio:

```
docker start oracle-xe
docker logs -f oracle-xe      # esperar "DATABASE IS READY TO USE!" y salir con Ctrl+C
```

Si Docker no responde, enciéndelo primero con `docker desktop start`.

| Experimento | ¿Altera la base? | ¿Altera archivos? |
|---|---|---|
| 1. Reporte en SQL*Plus | No | No |
| 2. Permisos por rol | No | No |
| 3. Trigger con rollback | No deja cambios si haces `rollback` | No |
| 4. Cambiar un texto del panel | No | Sí, una plantilla |
| 5. Simular accesos | **Sí** | No |

Qué se comprobó al escribir esto: los experimentos 1 y 2 se ejecutaron y la salida es la real. Los experimentos 3, 4 y 5 **no se ejecutaron** para no alterar nada; lo que debes ver se dedujo leyendo el código.

### Experimento 1. Un reporte desde SQL*Plus

```
docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' <<'SQL'
set linesize 200 pagesize 100
column tipo format a16
column nombres format a40
variable c refcursor
exec r_zonas_resumen(:c)
print c
exec r_sesiones_por_estado(999, :c)
SQL
```

Debes ver:

- Cinco filas. La primera es `biblioteca`, 1 zona, aforo 120, puesto 1. `aula` tiene 2 zonas y aforo 80. La última es `puerta`, aforo 0, puesto 5.
- Luego un error esperado: `ORA-20002: La seccion 999 no existe`.

### Experimento 2. Permisos del docente

```
docker exec -i oracle-xe sqlplus -s 'u_docente/"Docente#2026"@XEPDB1' <<'SQL'
alter session set current_schema = ACCESO_OWNER;
set linesize 200 pagesize 100
select count(*) from personas;
variable c refcursor
exec r_sesiones_por_estado(1, :c)
print c
exec r_incidencias(null, null, :c)
SQL
```

Debes ver, en orden:

1. `ORA-00942: table or view does not exist`: el docente no puede leer tablas.
2. Una tabla de sesiones de la sección 1 por estado. La cantidad cambia según los datos.
3. `PLS-00201: identifier 'R_INCIDENCIAS' must be declared`: no tiene permiso sobre ese reporte de seguridad.

Los errores 1 y 3 son lo correcto.

### Experimento 3. Ver actuar un trigger

```
docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' <<'SQL'
set linesize 200
column detalle format a110 word_wrapped
update personas set correo = 'prueba@campus.test' where codigo = '25200001';
select tabla, operacion, usuario, detalle from auditoria order by id_auditoria desc fetch first 1 rows only;
rollback;
select correo from personas where codigo = '25200001';
SQL
```

Debes ver:

- `1 row updated.`
- Una fila: `PERSONAS`, `UPDATE`, `ACCESO_OWNER`, con un detalle como `id=10 codigo=25200001 | correo: [ana.torres@campus.test] -> [prueba@campus.test]`.
- `Rollback complete.` y el correo original.

Importante: no quites el `rollback`. SQL*Plus confirma los cambios pendientes al salir. Lo único que queda es que se salta un número de `id_auditoria`.

### Experimento 4. Cambiar un texto y verlo en el panel

1. Comprueba que el archivo no tenga cambios tuyos sin guardar en Git: `git status --short src/templates/reportes.html` no debe imprimir nada.
2. En `src/templates/reportes.html:4` cambia `Reportes</h1>` por `Reportes del campus</h1>`.
3. Si el panel estaba abierto, detenlo con Ctrl+C. Si no arrancaste con `PANEL_DEBUG=1` (`src/app.py:766`), las plantillas no se recargan solas.
4. Arranca el panel: `./venv/bin/python src/app.py`
5. Abre `http://127.0.0.1:5000`, entra como Administrador (la clave está en tu `.env`) y pulsa Reportes.

Debes ver el título "Reportes del campus".

Para volver atrás: `git restore src/templates/reportes.html`, y reinicia el panel. Este comando borra todo cambio no guardado en Git de ese archivo; por eso el paso 1.

### Experimento 5. Simular accesos (altera datos)

Permitido (el vigilante en la puerta, a cualquier hora):

```
./venv/bin/python src/punto_acceso.py --simular 90000001 --rostro-ok 1 --confianza 21.5 --punto 1
```

Debes ver:

```
Punto de control 1 | umbral LBPH 40 | usuario Oracle u_punto
========================================================
  ACCESO PERMITIDO
  Persona   : Ricardo Salas Medina (vigilante)
  Punto     : 1
  Confianza : 21.50 (menor es mejor)
  Registro  : #<número>
========================================================
```

Denegado:

```
./venv/bin/python src/punto_acceso.py --simular 25200001 --rostro-ok 0 --confianza 68.5 --punto 1
```

Debes ver `ACCESO DENEGADO` y `Motivo    : rostro_no_coincide - El rostro no coincide con el del QR.`

Ejecuta el comando denegado hasta sumar 3 veces en menos de 10 minutos. En la tercera debe crearse una incidencia `intentos_reiterados`, si no había ya una sin resolver para esa persona en esa zona. La pantalla del punto no lo dice. Compruébalo:

```
docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' <<'SQL'
set linesize 200
column codigo_leido format a10
select id_acceso, codigo_leido, resultado, motivo, metodo from accesos order by id_acceso desc fetch first 4 rows only;
select id_incidencia, id_persona, tipo, estado from incidencias where tipo = 'intentos_reiterados' order by id_incidencia desc;
SQL
```

### Cómo volver a un estado limpio

**Borra todos los datos de las tablas del proyecto**, incluidos los que hayas creado. No borra el contenedor ni la carpeta `datos/`.

```
deploy/cargar_base.sh --reiniciar
```

Pide escribir `BORRAR`. Cada script debe terminar en `ok` y al final `Base cargada.`

Hazlo también el día de la presentación: los datos de prueba son relativos a la fecha de carga. Con una carga antigua, el dashboard no tiene accesos de hoy y la sesión 900 ya no está en curso.

## 8. Lo que debo saber explicar al profesor

1. El sistema controla ingresos con QR y rostro, registra asistencia y genera incidencias de seguridad.
2. La lógica está en Oracle: Python pide y muestra, y `p_registrar_acceso` decide en una sola transacción.
3. Las reglas de acceso se aplican en orden (código, estado, rostro, restricción, pase o permiso y horario), y la primera que falla da el motivo.
4. Hay 18 tablas del sistema relacionadas con claves foráneas y protegidas con `check` y `unique`; los reportes de control agregan tablas propias sin claves foráneas.
5. Uso tres tablespaces para separar datos maestros, tablas que crecen mucho e índices.
6. Los roles solo ejecutan procedimientos; no leen tablas, y funciona porque el procedimiento corre con los permisos de su dueño.
7. Los reportes son procedimientos que devuelven un REF CURSOR, y Python convierte sus filas en una tabla.
8. Los triggers de auditoría registran quién cambió personas y restricciones, dentro de la misma transacción.
9. Los errores propios usan códigos de -20001 a -20099, hacen `rollback` donde se modifican datos y llegan a la pantalla como mensajes.
10. Cada reporte se muestra como PDF generado en memoria, incrustado en el panel y con botón de descarga; los completos usan un paquete con cursores, bucles y colecciones, y los de control nacen de triggers que anotan los cambios.
