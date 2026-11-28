# Esqueleto del tutorial (documento Word)

Copia cada capítulo a Word, ajusta la redacción a tu manera y reemplaza cada marcador `[CAPTURA: ...]` por tu imagen. Pon un título bajo cada imagen. Antes de capturar, carga datos limpios: `deploy/cargar_base.sh --reiniciar --demo`.

Portada: universidad, facultad, curso, título del proyecto, autor, docente y fecha.
Luego: índice automático de Word (usa los estilos "Título 1" y "Título 2").

---

## Capítulo 1. La idea

El proyecto es un **Sistema de Control de Acceso, Asistencia y Seguridad Universitaria**. Cada persona de la universidad tiene un código QR. Al pasar por un punto de control, el sistema lee el QR, compara el rostro y registra el acceso.

En ese mismo momento la base de datos decide tres cosas: si la persona puede entrar, si su ingreso cuenta como asistencia a una clase y si debe crearse una incidencia de seguridad. Todo ocurre en una sola transacción: se guarda completo o no se guarda.

El sistema tiene tres partes. La base de datos Oracle contiene las tablas y toda la lógica. Un panel web permite gestionar y consultar la información según el rol. Un programa de consola atiende el punto de acceso con la cámara.

Los reportes se dividen en cuatro categorías, 35 en total, y se muestran como documentos PDF dentro del panel.

[CAPTURA: pantalla de inicio del panel como Administrador, con las tarjetas del día]

## Capítulo 2. Modelo de datos

El modelo tiene 18 tablas del sistema, relacionadas por 24 claves foráneas, organizadas en cuatro grupos:

- **Núcleo:** escuelas, personas, estudiantes, docentes, zonas, puntos de control y accesos.
- **Académico:** cursos, secciones, inscripciones, sesiones y asistencias.
- **Seguridad:** permisos por zona, restricciones, pases e incidencias.
- **Administración:** parámetros y auditoría.

La tabla `personas` es la central. Estudiantes y docentes son casos particulares de una persona y comparten su identificador. Cada lectura en un punto de control crea una fila en `accesos`, incluso si se deniega. La asistencia une una sesión de clase con un estudiante, y esa pareja es su clave primaria, por lo que no puede repetirse.

Las reglas básicas están en la propia tabla mediante restricciones: claves primarias y foráneas, valores únicos (código y DNI) y validaciones `check` (por ejemplo, los estados permitidos).

Para los reportes de control se agregan cuatro tablas `ctl_*` y dos tablas temporales.

[CAPTURA: diagrama entidad-relación de docs/RESUMEN.md visto en GitHub]

### Tablespaces

Un tablespace es una zona de almacenamiento en disco. El proyecto usa tres: `ts_acceso_datos` para los datos maestros y académicos, `ts_acceso_log` para las tablas que crecen mucho y `ts_acceso_idx` para los índices secundarios.

[CAPTURA: salida de la parte "Tablas creadas y su tablespace" al ejecutar sql/01_esquema.sql]

### Usuarios y roles

El usuario `acceso_owner` es dueño de todos los objetos. Hay cuatro roles (administrador, docente, vigilante y punto de control), cada uno con un usuario. Los roles solo pueden ejecutar procedimientos.

[CAPTURA: final de la salida de sql/00_admin.sql con los tablespaces, usuarios y roles]

## Capítulo 3. Scripts de la base de datos

La base se construye con scripts que se ejecutan en orden numérico:

| Script | Función |
|---|---|
| `00_admin.sql` | Tablespaces, usuarios y roles |
| `01_esquema.sql` | Tablas, índices y funciones de hora local |
| `02_datos.sql` | Datos de prueba ficticios |
| `03_procedimientos.sql` | Operaciones del sistema |
| `04_reportes.sql` | Reportes específicos y consultas del panel |
| `05_triggers.sql` | Auditoría |
| `07_reportes_basicos.sql` | Reportes básicos |
| `08_reportes_completos.sql` | Reportes completos |
| `09_control.sql` | Reportes de control |
| `10_permisos.sql` | Permisos por rol |

El script de permisos va al final porque otorga permisos sobre todo lo creado antes. Un único comando ejecuta los scripts en orden y se detiene si hay un error.

[CAPTURA: terminal con deploy/cargar_base.sh --reiniciar mostrando cada script en "ok" y "Base cargada."]

Los datos de prueba son relativos a la fecha de carga: clases de las seis semanas anteriores, accesos del día, un pase vigente, uno vencido y una restricción. Así los reportes siempre tienen información reciente. Las horas se guardan en la hora del servidor y se muestran en la hora de Lima.

## Capítulo 4. Procedimientos almacenados

Un procedimiento almacenado es un programa guardado en la base. Todas las operaciones del sistema son procedimientos, con convenciones comunes: los errores propios usan códigos entre -20001 y -20099, los que modifican datos confirman con `commit` y deshacen con `rollback` ante cualquier fallo.

### 4.1 Registrar un acceso

`p_registrar_acceso` es el corazón del sistema. Evalúa las reglas en este orden: el código existe, la persona está activa, el rostro coincide, no tiene una restricción vigente y está autorizada para la zona y la hora (los visitantes necesitan un pase). La primera regla que falla determina el motivo del rechazo.

Si se permite el ingreso a un aula o laboratorio, registra la asistencia: presente hasta 15 minutos después del inicio y tardanza hasta 30. Si se deniega tres veces en diez minutos, crea una incidencia. Estos límites están en la tabla de parámetros.

[CAPTURA: fragmento de p_registrar_acceso con la decisión (reglas a a e)]
[CAPTURA: terminal con un ACCESO PERMITIDO y un ACCESO DENEGADO usando punto_acceso.py --simular]

### 4.2 Cerrar una sesión de clase

`p_cerrar_sesion` marca falta a quienes no registraron asistencia e inhabilita a quien llega al 30 % de faltas.

[CAPTURA: en el panel, el aviso al cerrar una sesión con las faltas e inhabilitados]

### 4.3 Otras operaciones

Hay procedimientos para personas (alta, modificación y baja), sesiones, pases, restricciones e incidencias.

[CAPTURA: pantalla de Pases de visitantes con un pase emitido]

## Capítulo 5. Reportes

Cada reporte es un procedimiento `r_*` que valida sus parámetros y devuelve un REF CURSOR, es decir, un puntero a las filas del resultado.

### 5.1 Básicos

Diez consultas sobre una sola tabla que usan funciones de Oracle de agregación, fechas, cadenas y analíticas.

[CAPTURA: PDF de "Denegados por motivo" dentro del panel]
[CAPTURA: código de r_zonas_resumen en sql/07_reportes_basicos.sql]

### 5.2 Específicos

Diez consultas sobre varias tablas con una lógica propia. Por ejemplo, "Estudiantes que superan su asistencia" separa las clases en dos tramos, los últimos 21 días y los anteriores, y muestra a quienes mejoraron frente a su propio historial.

[CAPTURA: PDF de "Estudiantes que superan su asistencia"]
[CAPTURA: PDF de "Secciones que superan su historial"]

### 5.3 Completos

Diez programas PL/SQL. Una función del paquete `pkg_reportes` recorre los datos con cursores, bucles y condiciones, y arma una colección; el procedimiento del reporte la devuelve como cursor. No modifican datos.

Por ejemplo, "Proyección de inhabilitación" suma faltas una por una hasta alcanzar el límite, e indica cuántas puede tener todavía cada estudiante. "Vista previa del cierre" simula el cierre de las sesiones abiertas antes de hacerlo.

[CAPTURA: código de la función proyeccion_inhabilitacion]
[CAPTURA: PDF de "Proyección de inhabilitación" de la sección SIS301]
[CAPTURA: PDF de "Ocupación frente al aforo" de un día con clases]

### 5.4 De control

Cinco reportes alimentados por disparadores (triggers), que son programas que Oracle ejecuta solos cuando cambia una tabla. El recorrido es: cambio, trigger, tabla de control, vista y reporte. Los triggers solo anotan; nunca cambian la operación original.

El control de pases usa un trigger compuesto para detectar pases solapados sin provocar el error de tabla mutante. El de presencia estima cuántas personas hay en cada zona; es una estimación, porque depende de que cada persona lea su QR al salir. Dos reportes arman su resultado en una tabla temporal global.

[CAPTURA: código del trigger trg_ctl_pases]
[CAPTURA: PDF de "Cambios en pases e incidencias" mostrando un pase solapado]
[CAPTURA: PDF de "Presencia estimada por zona"]
[CAPTURA: PDF de "Historial de inhabilitaciones"]

El catálogo completo con tablas, técnica, parámetros y rol de cada reporte está en el anexo (`docs/REPORTES.md`).

## Capítulo 6. El panel web

El panel está hecho con Flask, una librería de Python para páginas web. Cada rol ingresa con su clave, y todas sus consultas se hacen con su propio usuario de Oracle: la base decide qué puede hacer.

La aplicación no escribe SQL sobre las tablas: llama a procedimientos. Los formularios que modifican datos llevan un código secreto contra envíos falsificados (CSRF).

[CAPTURA: pantalla de ingreso]
[CAPTURA: menú del Administrador]
[CAPTURA: menú del Vigilante]
[CAPTURA: menú del Docente]
[CAPTURA: bitácora de accesos con filtros]
[CAPTURA: asistencia de una sesión]

### Reportes en PDF

Los reportes aparecen agrupados en las cuatro categorías. Al ejecutar uno, el PDF se genera en memoria con título, fecha y hora local, parámetros usados, tabla y número de página. Se muestra dentro de la página y se puede descargar en PDF o CSV.

[CAPTURA: índice de reportes con las cuatro categorías]
[CAPTURA: un reporte con su formulario y el PDF incrustado]
[CAPTURA: el PDF descargado, abierto en el visor del sistema]

### Permisos en acción

[CAPTURA: página "403 Sin permiso" al intentar una pantalla de otro rol]
[CAPTURA: SQL*Plus como u_docente con ORA-00942 y PLS-00201]

## Capítulo 7. Despliegue

En la computadora de desarrollo se usa Oracle XE 21c en un contenedor Docker. Para un servidor gratuito con procesador ARM se prevé Oracle Database Free, con la aplicación atendida por gunicorn y mantenida por systemd. El puerto de la base no se expone a internet y las contraseñas de demostración se reemplazan.

La configuración (servicio de la base, contraseñas, clave secreta, modo de producción) se lee del archivo `.env`.

Estado: el procedimiento está documentado en `docs/DESPLIEGUE.md`. En la computadora de desarrollo se probaron el script de carga y el panel con gunicorn en modo producción. **Si no realizas el despliegue en un servidor, escribe aquí que no se probó.**

[CAPTURA: contenido de .env.ejemplo (nunca tu .env con claves)]
[CAPTURA: gunicorn arrancando en la terminal]
[CAPTURA: solo si despliegas: panel funcionando en el servidor y salida de systemctl status]

## Capítulo 8. Pruebas

El proyecto tiene dos grupos de pruebas automáticas.

Las pruebas SQL ejecutan procedimientos, reportes y permisos y muestran resultados `OK`. Algunos errores aparecen a propósito: `ORA-00942` demuestra que un rol no puede leer tablas y `PLS-00201` que no puede ejecutar un procedimiento ajeno.

Las pruebas de Python usan la base real: comprueban el panel, los reportes en PDF, los permisos por rol, los datos inválidos y la configuración de despliegue.

También se verificó que la vista previa del cierre coincide con el cierre real, que el reporte de zonas permitidas coincide con la decisión de `p_registrar_acceso` y que los triggers de control no cambian la salida de las pruebas anteriores.

[CAPTURA: final de sql/test_08.sql con "RESULTADO C03: OK"]
[CAPTURA: líneas "RESULTADO K01" a "K05: OK" de sql/test_09.sql]
[CAPTURA: terminal con "Ran 185 tests ... OK"]

## Conclusiones

Escribe con tus palabras (3 a 5 ideas). Sugerencias: qué ventaja tiene poner la lógica en la base; qué aprendiste de roles y tablespaces; qué fue lo más difícil; qué mejorarías (usuario por docente, copias de seguridad, prueba con cámara real, depurar las tablas de control).

## Anexos

- A. Enlace al repositorio.
- B. Catálogo de los 35 reportes (`docs/REPORTES.md`).

## Lista de capturas

| Capítulo | Cantidad | Cómo obtenerlas |
|---|---|---|
| 1 a 3 | 5 | GitHub y terminal |
| 4 | 4 | Editor, terminal y panel como Administrador |
| 5 | 11 | Editor y panel como Administrador |
| 6 | 11 | Panel con cada rol, visor de PDF y terminal |
| 7 | 3 | Editor y terminal |
| 8 | 3 | Terminal |
