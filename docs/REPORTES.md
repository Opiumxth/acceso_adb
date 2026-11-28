# Modulo de reportes

Requisito del profesor: 35 reportes, cada uno mostrado en un PDF incrustado en la aplicacion con opcion de descarga.

| Grupo | Cantidad | Que son | Script |
|---|---:|---|---|
| Basicos | 10 | consultas simples sobre UNA tabla con funciones de Oracle | `sql/07_reportes_basicos.sql` |
| Especificos | 10 | consultas con varias tablas y logica propia | `sql/04_reportes.sql` |
| Completos | 10 | programas PL/SQL (procedimientos y funciones) con los controles vistos en clase | `sql/08_reportes_completos.sql` |
| De control | 5 | creados a partir de disparadores, con tablas de control, vistas y temporales | `sql/09_control.sql` |

Estado: **los 35 reportes estan disponibles en el panel como PDF.**

## Supuestos

1. **"Controles vistos"** = cursores explicitos, `LOOP`/`WHILE`/`FOR`, `IF`/`CASE`, excepciones, funciones, procedimientos, colecciones con `BULK COLLECT` y un paquete.
2. **Tablas temporales (reportes de control).** Los triggers escriben en tablas de control permanentes (`ctl_*`), porque una tabla temporal global solo guarda datos dentro de la sesion que los escribio y el panel usa otra sesion. `r_ctl_auditoria` y `r_ctl_cambios_asistencia` arman su resultado en una temporal global (`ON COMMIT DELETE ROWS`), asi que **no hacen `commit`**: el cursor debe leerse antes de cualquier `commit` o cierre de conexion.
3. **Permisos.** `grant execute` sobre un paquete es todo o nada, asi que cada reporte completo es un `r_*` suelto que llama a `pkg_reportes`; el paquete no se otorga a ningun rol.
4. **Orden de scripts.** Se cargan en orden numerico: `00` a `05`, `07`, `08`, `09` y **`10_permisos.sql` al final**, porque otorga los permisos de todos los reportes. `10` es re-ejecutable y avisa si un objeto aun no existe.
5. **Reportes que no cuentan** (siguen existiendo para el panel): `r_accesos_bitacora`, `r_asistencia_sesion` (tambien en PDF, desde la pantalla de una sesion) y los catalogos (`r_escuelas`, `r_zonas`, `r_secciones`, `r_sesiones`, `r_restricciones`, `r_resumen_hoy`).
6. **Horas.** Se guardan en hora del servidor (UTC); los reportes interpretan las fechas como dias de la hora local (`ZONA_HORARIA`) y muestran horas locales (`f_desfase`).

## Reportes en el panel (PDF)

- **Donde:** menu Reportes. Se agrupan en Basicos, Especificos, Completos y De control; cada rol ve solo los suyos.
- **Uso:** elegir el reporte, completar sus parametros y Ejecutar. El PDF aparece incrustado en la pagina, con botones **Descargar PDF** y **Descargar CSV**; debajo queda la tabla plegable.
- **Contenido del PDF:** titulo, fecha y hora local (`p_obtener_hora_local`), usuario, procedimiento, parametros usados, tabla y numero de pagina. Se genera en memoria (`src/reporte_pdf.py`, reportlab).
- **Limites:** 1000 filas y 400 caracteres por celda en el PDF (el CSV trae todo). La pagina y el PDF ejecutan el reporte cada uno, asi que en datos que cambian al instante podrian diferir.
- **Seguridad:** el nombre del procedimiento sale del catalogo (lista blanca); los parametros se validan por tipo; el texto de la base se escapa; los formularios de consulta usan GET (no modifican nada) y los POST del panel mantienen el token CSRF. Ademas Oracle niega la ejecucion al rol sin permiso.
- **Agregar un reporte:** una entrada en `REPORTES` de `src/panel.py` (parametros en el orden del procedimiento) y su `grant` en `sql/10_permisos.sql`. Si tiene parametros obligatorios, un ejemplo en `EJEMPLOS` de `tests/test_reportes_pdf.py`.

## Especificos

Varias tablas y logica propia. Estan en `sql/04_reportes.sql`.

| # | Reporte | Tablas | Tecnica | Parametros | Rol | Como explicarlo |
|---|---|---|---|---|---|---|
| E01 | `r_asistencia_seccion` | inscripciones, personas, sesiones, asistencias | `COUNT(CASE)`, `LEFT JOIN`, subconsulta | seccion | A, D | Asistencia de cada inscrito en las clases ya cerradas, con su porcentaje. |
| E02 | `r_alumnos_en_riesgo` | inscripciones, secciones, cursos, personas, sesiones | subconsulta agrupada, `CASE` | seccion (opcional) | A, D | Quien ya esta inhabilitado o lo estaria con una falta mas. |
| E03 | `r_ranking_tardanzas` | asistencias, sesiones, personas | `RANK()`, `HAVING` | desde, hasta | A, D | Quienes llegan tarde mas veces, con su puesto. |
| E04 | `r_accesos_denegados` | accesos, puntos_control, zonas | `GROUP BY ROLLUP`, `GROUPING` | desde, hasta | A, V | Rechazos por motivo y zona, con subtotales y total general. |
| E05 | `r_incidencias` | incidencias, zonas, personas | `LEFT JOIN`, orden por `CASE` | estado, gravedad | A, V | Lista de incidencias con las mas graves primero. |
| E06 | `r_pases_vigentes` | pases, personas (dos veces), zonas | personas unida dos veces con alias, comparacion de fechas | ninguno | A, V | Que visitantes pueden entrar ahora, quien los invito y cuanto les queda. |
| E07 | `r_uso_aulas_vs_sesiones` | zonas, sesiones, secciones, inscripciones, accesos, puntos_control, asistencias | subconsultas con `WITH`, `CASE` | fecha | A | Compara las clases programadas en cada aula con el uso real. |
| E08 | `r_flujo_por_hora` | accesos, puntos_control | `CONNECT BY` para las 24 horas, `LEFT JOIN` | fecha, zona | A, V | Cuantas personas pasan en cada hora del dia. |
| E09 | `r_estudiantes_superan_su_asistencia` | asistencias, sesiones, inscripciones, personas, estudiantes, escuelas, secciones, cursos | `WITH`, `AVG(CASE)`, `RANK()` | dias (def. 21), seccion | A, D | Estudiantes que mejoraron frente a su propia asistencia anterior. |
| E10 | `r_secciones_superan_su_historial` | asistencias, sesiones, secciones, cursos, personas, zonas, inscripciones | `WITH`, `AVG(CASE)`, subconsulta, `RANK()` | dias (def. 21) | A, D | Secciones cuya asistencia reciente es mejor que la de su propio historial. |

En E09 y E10 el "tramo reciente" son las sesiones cerradas desde la medianoche de hace N dias; "antes" son todas las anteriores. Si falta uno de los dos tramos, la fila no aparece. Con los datos de prueba (6 sesiones semanales por seccion) y 21 dias se comparan 3 sesiones contra 3: salen 3 estudiantes y 2 secciones. No hizo falta agregar sesiones simuladas.

## Completos

Programas PL/SQL en `sql/08_reportes_completos.sql`. Cada uno sigue el mismo camino: una funcion del paquete `pkg_reportes` recorre los datos y llena una **coleccion** (lista en memoria); el procedimiento `r_*` abre el REF CURSOR sobre ella con `TABLE()`. No escriben en ninguna tabla y los roles no pueden usar el paquete directamente.

| # | Reporte | Tablas | Controles PL/SQL | Parametros | Rol | Como explicarlo |
|---|---|---|---|---|---|---|
| C01 | `r_ficha_estudiante` | personas, estudiantes, inscripciones, asistencias, restricciones, accesos | cursor con parametro, `FOR`, `%ROWTYPE`, excepciones | codigo | A, D | Toda la situacion de un estudiante en una sola hoja. |
| C02 | `r_proyeccion_inhabilitacion` | inscripciones, sesiones, parametros | cursor, `WHILE`, `IF`, `CASE` | seccion, sesiones futuras (def. 4) | A, D | Suma faltas de una en una hasta llegar al limite y dice cuantas soporta cada uno. |
| C03 | `r_cierre_asistencia_seccion` | inscripciones, sesiones, asistencias | dos cursores en bucles anidados | seccion | A, D | Simula el cierre de las clases abiertas antes de hacerlo, sin cambiar nada. |
| C04 | `r_indice_puntualidad` (con `f_indice_puntualidad`) | inscripciones, sesiones, asistencias | funcion con cursor y `CASE`, `FOR`, `ELSIF` | seccion | A, D | Puntua presente 1, tardanza 0.5 y falta 0, y ordena a los estudiantes. |
| C05 | `r_mapa_semanal_accesos` | accesos | arreglos asociativos, `FOR` anidados | semanas (def. 4) | A, V | Cuenta accesos por dia de la semana y franja horaria. |
| C06 | `r_patrones_sospechosos` | accesos, puntos_control, zonas, personas | `OPEN`/`FETCH`/`CLOSE`, `WHILE`, `CASE`, `NO_DATA_FOUND` | dias (def. 14) | A, V | Recorre los accesos en orden y avisa de comportamientos raros. |
| C07 | `r_conciliacion_accesos_asistencias` | sesiones, inscripciones, asistencias, accesos | dos pasadas `FOR`, procedimiento local, `CASE` | sesion | A, D | Comprueba que quien figura presente realmente entro al aula, y al reves. |
| C08 | `r_zonas_permitidas_ahora` (con `f_puede_acceder`) | personas, zonas, restricciones, pases, permisos_zona | funcion con excepciones, `FOR`, `IF` | codigo | A, V | Responde a donde puede entrar una persona en este momento y por que no. |
| C09 | `r_ocupacion_vs_aforo` | zonas, accesos, puntos_control | cursor, bucle anidado para el maximo, `CASE` | fecha | A, V | Busca la hora con mas ingresos de cada zona y la compara con su aforo. |
| C10 | `r_resumen_ejecutivo` | accesos, incidencias, sesiones, asistencias, inscripciones, restricciones, pases | `BULK COLLECT`, arreglos asociativos, `WHILE` con `FIRST`/`NEXT` | desde, hasta | A | Una sola hoja con las cifras principales del periodo. |

Limites que conviene decir:
- C03 supone que las sesiones abiertas se cierran en orden de inicio.
- C08 no verifica el rostro; repite las demas reglas de `p_registrar_acceso`. Si esas reglas cambian, hay que cambiar tambien `f_puede_acceder`.
- C09 cuenta quienes **ingresaron** en cada hora, no cuanto tiempo se quedaron. Con la fecha de hoy los datos de prueba solo tienen movimientos en la puerta (sin aforo): para mostrarlo, elegir una fecha con clases, por ejemplo siete dias antes de la carga.

## De control

Nacen de disparadores. Estan en `sql/09_control.sql`. El camino es siempre el mismo: **cambio en una tabla -> trigger -> tabla de control -> vista -> procedimiento `r_ctl_*`**. Los triggers solo anotan: nunca cambian ni rechazan la operacion original.

| # | Reporte | Trigger(s) y tabla de control | Otras piezas | Parametros | Rol | Como explicarlo |
|---|---|---|---|---|---|---|
| K01 | `r_ctl_auditoria` | `trg_aud_personas`, `trg_aud_restricciones` (05) sobre `auditoria` | vista `v_ctl_auditoria`, `f_ctl_importancia`, temporal `tmp_ctl_auditoria` | desde, hasta, tabla | A | Quien cambio personas o restricciones, que tan delicado fue y un resumen por usuario. |
| K02 | `r_ctl_seguridad` | `trg_ctl_incidencias`, `trg_ctl_pases` (compuesto) en `ctl_cambios_seguridad` | vista `v_ctl_seguridad` | dias (def. 7), nivel | A, V | Todo lo que paso con pases e incidencias, y avisa si un visitante tiene dos pases a la vez. |
| K03 | `r_ctl_inhabilitaciones` | `trg_ctl_inhabilitaciones` en `ctl_inhabilitaciones` | vista `v_ctl_inhabilitaciones`, `f_ctl_pct` | seccion | A, D | Cuando quedo inhabilitado cada estudiante y con cuantas faltas. |
| K04 | `r_ctl_ocupacion_actual` | `trg_ctl_presencia` en `ctl_presencia` | `pkg_control`, vista `v_ocupacion_actual`, `f_ctl_nivel_ocupacion` | ninguno | A, V | Presencia estimada por zona frente al aforo, actualizada con cada acceso. |
| K05 | `r_ctl_cambios_asistencia` | `trg_ctl_asistencias` en `ctl_cambios_asistencia` | vista `v_ctl_cambios_asistencia`, `f_ctl_tipo_cambio`, temporal `tmp_ctl_asistencia` | seccion, dias (def. 7) | A, D | Quien registro, corrigio o borro asistencias. |

### Presencia estimada (K04) y su limite

Reglas: una lectura permitida en un punto de **entrada** marca a la persona en el campus; en uno de **salida** la retira de todas las zonas; en un punto **mixto** la primera lectura es entrada y la siguiente salida, y entrar a un ambiente la saca del anterior. Solo cuenta el dia de hoy.

**Es una estimacion.** Si alguien sale sin leer su QR (puntos mixtos o puerta), la cuenta queda descuadrada hasta el dia siguiente, y una lectura repetida se interpreta como salida. Al cargar `09` se reconstruye con los accesos de hoy, porque ocurrieron antes de que existiera el trigger.

### Otros limites

- Las tablas `ctl_*` solo contienen cambios **posteriores** a la carga de `09`: en una base recien cargada casi todo esta vacio. `sql/demo_control.sql` (opcional) genera cambios reales para la demostracion.
- K02 considera solapados dos pases activos del mismo visitante cuyos horarios se cruzan. No lo impide: solo lo avisa.
- Un trigger forma parte de la misma transaccion: si la operacion se deshace (`rollback`), la anotacion tambien.

## Basicos (Etapa 1)

Todos son `r_xxx(..., o_cursor out sys_refcursor)`, validan con `-20001`/`-20002` y envuelven errores inesperados en `-20099`. Roles: A = administrador, V = vigilante, D = docente.

| # | Reporte | Tabla | Funciones de Oracle | Parametros | Rol | Como explicarlo |
|---|---|---|---|---|---|---|
| B01 | `r_personas_por_tipo` | personas | `COUNT`, `RATIO_TO_REPORT`, `ROUND`, `INITCAP`, `MIN`/`MAX` | estado (opcional) | A | Cuantas personas hay de cada tipo y que porcentaje del total representan. |
| B02 | `r_personas_nuevas_por_mes` | personas | `TRUNC(fecha,'MM')`, `ADD_MONTHS`, `TO_CHAR`, `SUM` analitica | meses (def. 12) | A | Cuantas personas se registraron cada mes y el acumulado de la ventana. |
| B03 | `r_listado_personas_activas` | personas | `INITCAP`, `UPPER`, `SUBSTR`, `INSTR`, `LENGTH`, `NVL`, `MONTHS_BETWEEN` | tipo (opcional) | A | Lista de personas activas con el nombre normalizado y el DNI oculto. |
| B04 | `r_accesos_por_resultado` | accesos | `COUNT`, `COUNT DISTINCT`, `AVG`, `MIN`/`MAX`, `RATIO_TO_REPORT` | desde, hasta | A, V | Cuantos accesos fueron permitidos o denegados segun el metodo de lectura. |
| B05 | `r_denegados_por_motivo` | accesos | `COUNT`, `RATIO_TO_REPORT`, `LISTAGG DISTINCT ... ON OVERFLOW` | desde, hasta | A, V | Por que se deniega el acceso, con que frecuencia y con que codigos. |
| B06 | `r_incidencias_por_gravedad` | incidencias | `SUM(CASE)`, `DECODE`, `MIN`/`MAX`, `ROUND` | estado (opcional) | A, V | Incidencias por gravedad, su estado, su origen y la pendiente mas antigua. |
| B07 | `r_restricciones_duracion` | restricciones | resta de fechas, `NVL`, `ROUND`, `CASE`, `SUBSTR` | estado (opcional) | A, V | Cuantos dias dura cada restriccion y si es corta, media o larga. |
| B08 | `r_zonas_resumen` | zonas | `COUNT`, `SUM`, `AVG`, `MAX`, `NVL`, `RANK`, `LISTAGG` | ninguno | A, V | Resumen de zonas por tipo: cuantas hay y cuanto aforo suman. |
| B09 | `r_sesiones_por_estado` | sesiones | `COUNT`, `COUNT DISTINCT`, `MIN`/`MAX`, `AVG`, `DECODE` | seccion (opcional) | A, D | Sesiones de clase programadas, en curso y cerradas, con su duracion promedio. |
| B10 | `r_auditoria_por_usuario` | auditoria | `COUNT`, `MIN`/`MAX`, `TO_CHAR` | desde, hasta | A | Quien hizo que cambios sobre personas y restricciones, y cuando fue el ultimo. |

Notas:
- B09 valida la seccion consultando `secciones`; el reporte en si lee solo `sesiones`.
- B10 esta vacio en una carga nueva: las filas aparecen cuando los triggers de auditoria (`05`) registran cambios; `test_07.sql` crea y elimina una persona para generarlas.

### Pruebas y evidencia
- `sql/test_07.sql` (salida en `docs/evidencia/test_07.txt`): ejecuta los 10 reportes con y sin filtros, 10 errores controlados y los permisos por rol (`PLS-00201` = el rol no tiene `EXECUTE`).
- `tests/test_reportes_basicos.py` (13 pruebas, `docs/evidencia/reportes_basicos_python.txt`): cada reporte via `repositorio.py` con cada rol, columnas esperadas, totales contrastados con otros procedimientos, errores y permisos.
- `tests/test_reportes_pdf.py` (21 pruebas, salida en `docs/evidencia/tanda1.txt`): el PDF empieza con `%PDF`, estado 200, permisos de cada reporte por rol (en el panel y en Oracle), parametros invalidos, escape de datos y paginas.
- `sql/test_08.sql`: E09, E10 y los 10 completos, 14 errores controlados, permisos, y una seccion temporal que comprueba que C03 coincide con `p_cerrar_sesion` (5 de 5) y cubre los casos de C07.
- `tests/test_reportes_completos.py` (16 pruebas, salida en `docs/evidencia/tanda2.txt`): columnas, permisos, errores y resultados contrastados con otros reportes; C08 se compara con la decision real de `p_registrar_acceso` (8 personas por 6 zonas).
- `sql/test_09.sql` (salida en `docs/evidencia/test_09.txt`): dispara los cinco controles con operaciones reales e imprime `RESULTADO K01` a `K05: OK`; muestra que la temporal se vacia con el `commit`.
- `tests/test_reportes_control.py` (9 pruebas, salida en `docs/evidencia/tanda3.txt`): lectura por `repositorio.py` antes del commit y del cierre, permisos, errores y cada trigger.
