# Guion de la demostración (1 de diciembre)

Duración: 13 minutos, con margen hasta 15. Los resultados que se citan se ensayaron el 27 de noviembre con datos recién cargados.

## Antes de entrar (30 minutos antes)

**Hazlo entre las 07:00 y las 21:00** (hora de Lima): fuera de ese horario la estudiante no puede entrar al aula.

1. Conecta el cargador. Cierra programas innecesarios.
2. Terminal 1:
   ```
   cd ~/Projects/acceso-abd
   docker start oracle-xe
   docker logs -f oracle-xe          # esperar "DATABASE IS READY TO USE!", Ctrl+C
   ```
3. **10 minutos antes de empezar**, carga los datos con los controles llenos:
   ```
   deploy/cargar_base.sh --reiniciar --si --demo
   ./venv/bin/python src/app.py
   ```
4. Anota la **fecha de hace 7 días** (es un día con clases; sirve para el reporte de ocupación): `date -d '7 days ago' +%d/%m/%Y`.
5. Navegador: una ventana normal en `http://127.0.0.1:5000` y una ventana privada para el segundo rol.
6. Terminal 2 lista, en la carpeta del proyecto, con letra grande (Ctrl + `+`).
7. Abre en el editor: `sql/03_procedimientos.sql` (línea 146) y `sql/09_control.sql` (línea 291).

La sesión de clase "en curso" dura poco: la asistencia se marca solo hasta 25 minutos después de la carga. Si pasó más tiempo, ejecuta justo antes del paso 3:

```
docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' <<'SQL'
update sesiones set hora_inicio = systimestamp - interval '5' minute, hora_fin = systimestamp + interval '85' minute, estado = 'en_curso' where id_sesion = 900;
commit;
SQL
```

## La demostración

### 1. La idea (1 minuto)

**Di:** "Es un sistema de control de acceso universitario. Una persona pasa por una puerta o aula con un QR y su rostro. Oracle decide en una sola transacción si entra, si cuenta como asistencia y si hay una incidencia. Python y la web solo piden y muestran."

### 2. El modelo de datos (1 minuto y medio)

Muestra el diagrama de `docs/RESUMEN.md` (en GitHub se ve dibujado).

**Di:** "Son 18 tablas en cuatro grupos: personas, académico, accesos y seguridad. Las tablas que más crecen están en un tablespace aparte, y los índices secundarios en otro. Para los reportes de control agregué tablas propias."

### 3. Un acceso en vivo (3 minutos), terminal 2

**Permitido, con asistencia:**

```
./venv/bin/python src/punto_acceso.py --simular 25200001 --rostro-ok 1 --confianza 24.5 --punto 4
```

Debe decir `ACCESO PERMITIDO`, Ana Torres Quispe.
**Di:** "Es el aula A-101. Además de dejarla entrar, Oracle marcó su asistencia y puso la clase en curso. No tengo cámara conectada, así que simulo la lectura; el método queda registrado como 'simulado'."

**Rostro que no coincide (ejecútalo 3 veces, flecha arriba):**

```
./venv/bin/python src/punto_acceso.py --simular 25200001 --rostro-ok 0 --confianza 68.5 --punto 1
```

`ACCESO DENEGADO`, motivo `rostro_no_coincide`.
**Di:** "Alguien usa el QR de otra persona. Al tercer intento en 10 minutos se crea sola una incidencia."

**Persona restringida:**

```
./venv/bin/python src/punto_acceso.py --simular 25200010 --rostro-ok 1 --confianza 22 --punto 1
```

Motivo `persona_restringida` y se genera una incidencia de gravedad alta.

Muestra en el editor `p_registrar_acceso`. **Di:** "Las reglas se evalúan en orden y la primera que falla da el motivo. Si algo falla a la mitad, se hace rollback: no queda nada a medias."

### 4. El panel (1 minuto)

Entra como **Administrador** (`PanelAdmin#2026`).

- Inicio: accesos del día, denegados e incidencias abiertas.
- Asistencia > SIS301 > sesión 900: Ana figura `presente`.

### 5. Los reportes (4 minutos y medio)

Menú **Reportes**. **Di:** "Son 35, en cuatro categorías. Cada uno es un procedimiento que devuelve un REF CURSOR y se muestra como PDF."

| Categoría | Reporte y parámetros | Qué se ve | Qué decir |
|---|---|---|---|
| Básico | **Denegados por motivo**, Desde y Hasta = hoy | `rostro_no_coincide` 3 y `persona_restringida` 1 | "Una sola tabla, con funciones de agregación. Son los intentos que acabo de hacer." |
| Específico | **Estudiantes que superan su asistencia**, valores por defecto | 3 estudiantes que pasan de 66.7 % a 100 % | "Es el ejemplo de quien supera su propio historial: comparo los últimos 21 días contra lo anterior, en la misma sección." |
| Completo | **Proyección de inhabilitación**, sección SIS301 | Sofia se inhabilita con 2 faltas seguidas | "Un programa PL/SQL: un cursor recorre los inscritos y un WHILE suma faltas hasta el límite." |
| Completo | **Ocupación frente al aforo**, Fecha = hace 7 días | Aula A-101: pico a las 08:00 | "Busca la hora con más ingresos de cada zona. Es una aproximación." |
| Control | Ver abajo | Pase solapado | |

Pulsa **Descargar PDF** en uno y ábrelo.

**Control en vivo:** menú **Pases de visitantes** > emite uno: visitante `99000001`, anfitrión `10000001`, zona `Biblioteca Central`, "hasta" dentro de 2 horas. Luego Reportes > **Cambios en pases e incidencias**, nivel `Alta`: aparece `pases solapados` para Elena Paz.
**Di:** "No escribí nada en el reporte: un trigger vio el cambio. Esa visitante ya tenía un pase en el mismo horario. Es un trigger compuesto, para poder consultar la misma tabla sin el error de tabla mutante." (Muestra `trg_ctl_pases` en el editor.)

### 6. Seguridad y permisos (1 minuto y medio)

En la ventana privada entra como **Docente** (`PanelDocente#2026`): solo ve Asistencia y reportes académicos.

En la terminal 2:

```
docker exec -i oracle-xe sqlplus -s 'u_docente/"Docente#2026"@XEPDB1' <<'SQL'
alter session set current_schema = ACCESO_OWNER;
select count(*) from personas;
variable c refcursor
exec r_incidencias(null, null, :c)
SQL
```

Deben salir `ORA-00942` y `PLS-00201`.
**Di:** "Estos dos errores son lo correcto. El docente no puede leer tablas ni ejecutar reportes de seguridad. La seguridad está en la base, no en la web."

### 7. Cierre (30 segundos)

**Di:** "En resumen: la lógica en PL/SQL, 35 reportes en PDF, permisos por rol, tres tablespaces y triggers de auditoría y control. Pendiente: probar con cámara real y desplegarlo en un servidor; la guía está escrita."

## Si algo falla

| Problema | Qué hacer |
|---|---|
| El panel dice que no hay base | `docker start oracle-xe` y esperar |
| La asistencia no aparece | Ejecutar el `update` de la sesión 900 y repetir el primer acceso |
| Sale `fuera_de_horario` | Es una regla correcta: explícalo y usa el vigilante `90000001` |
| El PDF no se ve en la página | "Ábralo en otra pestaña" o "Descargar PDF" |
| Se descuadran los datos | `deploy/cargar_base.sh --reiniciar --si --demo` (unos 15 segundos) |
| Nada funciona | Video grabado y PDF guardados (plan B de `DESPLIEGUE.md`) |

**El día anterior:** ensaya todo dos veces, graba un video y guarda 5 PDF en una memoria USB.

## 15 preguntas probables

1. **¿Por qué la lógica está en la base y no en Python?** Las reglas quedan en un solo lugar, se aplican en una transacción y ningún cliente puede saltárselas.
2. **¿Cómo ejecuta un reporte quien no puede leer tablas?** El procedimiento corre con los permisos de su dueño (derechos del definidor). El rol solo tiene `EXECUTE`.
3. **¿Qué es un REF CURSOR?** Un puntero a un resultado. El procedimiento abre la consulta y el programa recorre las filas.
4. **¿Qué pasa si algo falla dentro de `p_registrar_acceso`?** Se ejecuta `rollback` y se informa un error propio. Se guarda todo o nada.
5. **¿Un acceso denegado es un error?** No. Se registra y se devuelve en parámetros de salida. Los errores (`-20001` a `-20099`) son para datos inválidos o fallos.
6. **¿Para qué tres tablespaces?** Para separar datos maestros, tablas que crecen mucho (accesos, asistencias, auditoría y control) e índices secundarios.
7. **¿Cuándo se inhabilita un estudiante?** Al cerrar una sesión, si faltas por 100 entre sesiones cerradas llega a 30 (parámetro `LIMITE_FALTAS_PCT`).
8. **¿Cómo evita una asistencia duplicada?** La clave primaria es sesión más estudiante, y el procedimiento atrapa `dup_val_on_index`.
9. **¿Qué triggers hay?** Siete: dos de auditoría (personas y restricciones) y cinco de control (incidencias, pases, inscripciones, accesos y asistencias).
10. **¿Qué es el error de tabla mutante?** Un trigger por fila no puede consultar la tabla que se está cambiando. En pases uso un trigger compuesto que consulta al terminar la sentencia.
11. **¿Los triggers pueden afectar las operaciones?** Solo anotan. Comparé la salida de las pruebas con y sin ellos y fue igual salvo fechas y horas.
12. **¿Qué es una tabla temporal global y dónde la usa?** Guarda filas propias de cada sesión hasta el `commit`. La usan dos reportes de control, que por eso no hacen `commit`.
13. **¿Diferencia entre un reporte específico y uno completo?** El específico es una consulta de varias tablas con lógica propia. El completo es un programa PL/SQL con cursores, bucles, condiciones y colecciones.
14. **¿Cómo se protege contra datos maliciosos?** Los valores van como parámetros (no se pegan en el SQL), el nombre del procedimiento sale de una lista fija, cada dato se valida y el texto se escapa en la web y en el PDF.
15. **¿Qué límites tiene el sistema?** La presencia por zona es estimada, todos los docentes comparten un usuario, no hay copias de seguridad automáticas y no se probó con cámara real ni en un servidor.
