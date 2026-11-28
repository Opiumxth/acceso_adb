# Modulo de reportes

Requisito del profesor: 35 reportes, cada uno mostrado en un PDF incrustado en la aplicacion con opcion de descarga.

| Grupo | Cantidad | Que son | Script |
|---|---:|---|---|
| Basicos | 10 | consultas simples sobre UNA tabla con funciones de Oracle | `sql/07_reportes_basicos.sql` |
| Especificos | 10 | consultas con varias tablas y logica propia | `sql/04_reportes.sql` (8 existentes) y 2 nuevos (Etapa 2) |
| Completos | 10 | programas PL/SQL (procedimientos y funciones) con los controles vistos en clase | `sql/08_reportes_completos.sql` |
| De control | 5 | creados a partir de disparadores, con tablas de control, vistas y temporales | `sql/09_control.sql` |

Estado: **10 basicos y 8 especificos disponibles en el panel como PDF.** Faltan 2 especificos, los 10 completos y los 5 de control.

## Supuestos

1. **"Controles vistos"** = cursores explicitos, `LOOP`/`WHILE`/`FOR`, `IF`/`CASE`, excepciones, funciones, procedimientos, colecciones con `BULK COLLECT` y un paquete.
2. **Tablas temporales (reportes de control).** Los triggers escriben en tablas de control permanentes (`ctl_*`), porque una tabla temporal global solo guarda datos dentro de la sesion que los escribio y el panel usa otra sesion. El reporte puede procesar con una tabla temporal global (`ON COMMIT DELETE ROWS`) y una vista. Consecuencia: esos `r_ctl_*` **no hacen `commit`**; el cursor debe leerse antes de cualquier `commit` o cierre de conexion.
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
