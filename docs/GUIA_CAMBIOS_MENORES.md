# Guía de cambios menores

Para quien mantiene el proyecto solo. Todos los comandos se ejecutan desde la raíz del repositorio, con el contenedor `oracle-xe` encendido.

## Dónde está cada cosa

| Quiero cambiar... | Archivo |
|---|---|
| Un reporte (la consulta) | `sql/04_reportes.sql`, `07_...`, `08_...` o `09_control.sql` |
| Quién puede ejecutar un reporte | `sql/10_permisos.sql` y `roles` en `src/panel.py` |
| Título, descripción o parámetros de un reporte | `REPORTES` en `src/panel.py` |
| Encabezados de las columnas | `ETIQUETAS_COLUMNAS` en `src/panel.py` |
| Menú lateral y permisos de pantallas | `_MENU` y `PERMISOS` en `src/panel.py` |
| Textos de una pantalla | `src/templates/<pantalla>.html` |
| Colores y tamaños | `src/static/css/panel.css` |
| Aspecto del PDF | `src/reporte_pdf.py` |
| Reglas de acceso (quién entra y cuándo) | `p_registrar_acceso` en `sql/03_procedimientos.sql` |
| Límites (tardanza, faltas, intentos) | filas de `parametros` en `sql/02_datos.sql` |
| Claves y conexión | `.env` |

No edites `src/static/vendor/`: son librerías de terceros.

## Cómo agregar un reporte

Ejemplo completo: un reporte "Cursos por escuela" para el administrador y el docente.

### 1. El procedimiento

Agrega esto en `sql/04_reportes.sql`, justo antes del comentario `-- Verificacion de compilacion`. En los `.sql` no uses tildes ni la letra ñ.

```sql
-- r_cursos_por_escuela
-- Que hace: cursos y creditos que ofrece cada escuela.
-- Logica: une escuelas con cursos y agrupa.
create or replace procedure r_cursos_por_escuela (
    p_id_escuela in  number,
    o_cursor     out sys_refcursor
) is
    v_n number;
begin
    if p_id_escuela is not null then
        select count(*) into v_n from escuelas where id_escuela = p_id_escuela;
        if v_n = 0 then
            raise_application_error(-20002, 'La escuela ' || p_id_escuela || ' no existe');
        end if;
    end if;

    open o_cursor for
        select e.nombre          as escuela,
               count(c.id_curso) as cursos,
               sum(c.creditos)   as creditos
          from escuelas e
          left join cursos c on c.id_escuela = e.id_escuela
         where (p_id_escuela is null or e.id_escuela = p_id_escuela)
         group by e.nombre
         order by e.nombre;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_cursos_por_escuela: ' || sqlerrm);
end r_cursos_por_escuela;
/
```

Reglas que siguen todos los reportes:

- El nombre empieza con `r_` y solo usa minúsculas, números y guion bajo.
- El último parámetro es `o_cursor out sys_refcursor`.
- Errores: `-20001` dato inválido, `-20002` no existe, `-20099` inesperado.

### 2. El permiso

En `sql/10_permisos.sql`, sección 4 (docente), agrega:

```sql
grant execute on r_cursos_por_escuela to rol_docente;
```

El administrador lo recibe solo. Para el vigilante sería `rol_vigilante`, en la sección 3.

Aplica los dos cambios a la base sin borrar datos:

```
for n in 04_reportes 10_permisos; do
  docker cp sql/$n.sql oracle-xe:/tmp/$n.sql
  docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/$n.sql < /dev/null | grep -E "ORA-|compilation|Aviso"
done
```

Si no imprime nada, todo compiló. (No uses este atajo con `09_control.sql`: ese necesita recargar la base.)

### 3. La entrada en el catálogo

En `src/panel.py`, dentro de `REPORTES`, antes del comentario `# ---- No es uno de los 35`:

```python
    "cursos-por-escuela": {
        "categoria": "especificos",
        "titulo": "Cursos por escuela",
        "procedimiento": "r_cursos_por_escuela",
        "descripcion": "Cursos y créditos de cada escuela.",
        "roles": _ASISTENCIA,
        "parametros": [
            {"nombre": "id_escuela", "etiqueta": "Número de escuela", "tipo": "numero", "vacio": "Todas"},
        ],
    },
```

| Campo | Valores |
|---|---|
| `categoria` | `basicos`, `especificos`, `completos` o `control` |
| `roles` | `_ADMIN`, `_SEGURIDAD` (admin y vigilante) o `_ASISTENCIA` (admin y docente) |
| `parametros` | En el **mismo orden** que en el procedimiento |
| `tipo` | `seccion`, `zona`, `sesion`, `numero`, `codigo`, `fecha` u `opcion` (con `opciones`) |
| `obligatorio` | `True` si no se puede dejar vacío |

No uses `clave`, `ejecutar`, `formato` ni `descargar` como nombre de parámetro.

Reinicia el panel. Ya aparece en Reportes, con su PDF y su CSV.

### 4. La prueba

Dos listas guardan los permisos esperados. En `tests/test_panel.py`, en la prueba `test_los_reportes_por_rol_coinciden_con_los_permisos_de_oracle`, agrega `"r_cursos_por_escuela"` al conjunto de cada rol que **no sea admin** (aquí, el de `docente`).

Solo si tu reporte tiene parámetros **obligatorios**, agrega un ejemplo en `EJEMPLOS` de `tests/test_reportes_pdf.py` y en `consultas` de `tests/test_panel.py`.

Con datos recién cargados (sin `--demo`), corre:

```
./venv/bin/python -m unittest tests.test_panel tests.test_reportes_pdf
```

Esas pruebas comprueban que cada rol del catálogo puede ejecutar el procedimiento en Oracle y que los demás reciben `PLS-00201`.

Por último, anota el reporte en `docs/REPORTES.md`.

## Cómo cambiar textos y estilos del panel

1. Para que las páginas se recarguen solas mientras editas: `PANEL_DEBUG=1 ./venv/bin/python src/app.py`. Úsalo solo en tu computadora.
2. Textos: edita el `.html` en `src/templates/`. Lo que está entre `{{ }}` o `{% %}` es código: no lo cambies si no sabes qué hace.
3. El marco común (barra, menú, pie) está en `src/templates/base.html`.
4. Nombres del menú: `_MENU` en `src/panel.py`.
5. Estilos: agrega reglas en `src/static/css/panel.css`. Recarga con Ctrl+F5.
6. Cambios en archivos `.py` requieren detener (Ctrl+C) y volver a arrancar si no usas `PANEL_DEBUG=1`.

Algunas pruebas buscan textos concretos. Si fallan tras cambiar un texto, el mensaje dice cuál.

## Cómo cambiar contraseñas

### Claves del panel

Edita `PANEL_PASSWORD_ADMIN`, `PANEL_PASSWORD_VIGILANTE` o `PANEL_PASSWORD_DOCENTE` en `.env` y reinicia el panel.

### Claves de los usuarios de Oracle

1. Edita en `.env`: `DB_PASSWORD_...` y, si quieres, `ORACLE_OWNER_PASSWORD`. Sin comillas dentro de la clave.
2. Ejecuta `deploy/cargar_base.sh --claves` (no toca datos).
3. Reinicia el panel.

Las pruebas SQL (`sql/test_*.sql`) y los comandos de esta guía usan las claves de demostración. Si las cambias en tu computadora, esos archivos dejan de conectar. Cámbialas solo en un servidor.

### Clave de `system`

El script la usa para entrar, así que se cambia primero a mano:

```
docker exec -i oracle-xe sqlplus -s 'system/"CLAVE_ACTUAL"@XEPDB1' <<'SQL'
alter user system identified by "CLAVE_NUEVA";
SQL
```

Luego pon la nueva en `ORACLE_SYSTEM_PASSWORD` de `.env`.

## Cómo recargar los datos de demostración limpios

```
deploy/cargar_base.sh --reiniciar            # pide escribir BORRAR
deploy/cargar_base.sh --reiniciar --demo     # además llena los reportes de control
```

- **Borra todos los datos** de las tablas, incluidos los que hayas creado. No borra el contenedor ni la carpeta `datos/` (fotos y modelos).
- Los datos son relativos a la fecha de carga. Recarga el mismo día de la presentación.
- Si borraste personas que tenían rostro registrado, sus archivos siguen en `datos/`.

## Cómo correr las pruebas

```
deploy/cargar_base.sh --reiniciar
for t in test_03 test_04 test_05_06 test_07 test_08 test_09; do docker cp sql/$t.sql oracle-xe:/tmp/$t.sql; docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/$t.sql < /dev/null > /tmp/$t.txt; done
grep -h "RESULTADO" /tmp/test_08.txt /tmp/test_09.txt      # todos deben decir OK
grep -c "^ORA-" /tmp/test_03.txt                          # 0
./venv/bin/python -m unittest discover -s tests            # debe terminar en OK
deploy/cargar_base.sh --reiniciar                          # dejar los datos limpios
```

Una sola prueba: `./venv/bin/python -m unittest tests.test_panel.TestReportes -v`.

Si muchas pruebas aparecen como "skipped", Oracle está apagado o faltan claves en `.env`.

## Errores comunes y su solución

| Síntoma | Causa probable | Solución |
|---|---|---|
| El panel dice "Base de datos no disponible" | El contenedor está apagado o iniciando | `docker start oracle-xe`; esperar `DATABASE IS READY TO USE!` en `docker logs oracle-xe` |
| `docker` no responde | Docker Desktop apagado | `docker desktop start` |
| `DPY-6005` (no se puede conectar) | Contenedor apagado o `ORACLE_DSN` mal | Encenderlo; revisar `.env` |
| `DPY-6001` u `ORA-12514` (servicio desconocido) | La base aún arranca, o el servicio no es el correcto | Esperar; XE usa `XEPDB1`, Free usa `FREEPDB1` |
| `ORA-01017` (usuario o clave inválidos) | `.env` no coincide con la base | `deploy/cargar_base.sh --claves` |
| `ORA-28000` (cuenta bloqueada) | Demasiados intentos fallidos | Como `system`: `alter user u_admin account unlock;` |
| `ORA-28001` (clave vencida) | La instalación vence claves | `deploy/cargar_base.sh --claves` |
| "Configuración incompleta: falta la clave del rol" | Falta `DB_PASSWORD_<ROL>` | Completar `.env` |
| La pantalla de ingreso dice "No hay claves del panel configuradas" | Faltan `PANEL_PASSWORD_*` | Completar `.env` y reiniciar |
| "Demasiados intentos fallidos" | 5 ingresos fallidos | Esperar 5 minutos o reiniciar el panel |
| "El formulario venció o no es válido" en cada ingreso | `PANEL_COOKIE_SEGURA=1` usando `http://` | Poner `0`, o usar HTTPS |
| `ConfiguracionInsegura` al arrancar | Producción sin `PANEL_SECRET_KEY` | Generarla (ver `.env.ejemplo`) |
| `Address already in use` | Ya hay un panel en ese puerto | `ss -ltnp \| grep 5000` y detener ese proceso |
| `ModuleNotFoundError` | Python sin el entorno del proyecto | Usar `./venv/bin/python`; `./venv/bin/pip install -r requirements.txt` |
| `PLS-00201` en el panel o en SQL | El rol no tiene permiso, o falta ejecutar `10` | Revisar el `grant` y ejecutar `10_permisos.sql` |
| `ORA-00942` entrando como `u_admin` | Normal: los roles no leen tablas | Entrar como `acceso_owner` |
| `ORA-00955` al cargar | Las tablas ya existen | `deploy/cargar_base.sh --reiniciar` |
| `ORA-04098` (trigger inválido) | Un trigger no compiló | `select name, line, text from user_errors;` o recargar |
| `ORA-00979` al crear un reporte | Una variable dentro de `group by` | Calcular en una subconsulta y agrupar encima |
| Dashboard sin accesos de hoy, pases vencidos, reportes vacíos | Datos cargados hace días | Recargar |
| Reportes de control vacíos | Solo anotan cambios nuevos | `--reiniciar --demo` |
| "Ocupación frente al aforo" todo "sin actividad" | Hoy no hay clases en los datos | Elegir la fecha de 7 días antes de la carga |
| El PDF no aparece dentro de la página | El navegador está configurado para descargar los PDF | "Ábralo en otra pestaña", o cambiar el ajuste de PDF del navegador |
| "No se pudo abrir la camara" | Otra aplicación la usa o índice incorrecto | Cerrarla; probar `CAMERA_INDEX=1` |
| `module 'cv2' has no attribute 'face'` | OpenCV equivocado | `./venv/bin/pip install -r requirements.txt` (versión 4, `contrib`) |
| `Control server error` de gunicorn | No puede crear un archivo auxiliar | Ignorar: el panel funciona |
| Disco lleno | Poco espacio | `df -h /`. **No uses** `docker system prune` ni borres volúmenes: perderías la base |

## Antes de guardar cambios en Git

- `git status`: revisa que no aparezcan `.env` ni `datos/`.
- Corre las pruebas.
- Si cambiaste líneas citadas en `docs/MAPA_DE_LECTURA.md`, actualízalas.
