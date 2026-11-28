set sqlblanklines on
set define off
set serveroutput on size unlimited
set linesize 200
set pagesize 100
whenever sqlerror continue

-- =====================================================================
-- demo_control.sql  (OPCIONAL, NO forma parte de la carga)
-- Deja filas en los reportes de control para la demostracion, haciendo
-- operaciones reales del sistema con los usuarios de la aplicacion.
--
-- MODIFICA DATOS: registra dos personas de demostracion (85000098 y 85000099),
-- emite pases, registra una incidencia y programa y cierra 2 sesiones de la
-- seccion 3 (dos estudiantes quedan inhabilitados). No ejecutar antes de las
-- pruebas. Lo normal:
--   deploy/cargar_base.sh --reiniciar --demo
-- A mano, sobre datos recien cargados y con las claves de demostracion:
--   docker cp sql/demo_control.sql oracle-xe:/tmp/demo_control.sql
--   docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/demo_control.sql
-- Para volver a datos limpios: deploy/cargar_base.sh --reiniciar
-- =====================================================================

variable iv number
variable p1 number
variable p2 number
variable ii number
variable ip number
variable ir number
variable s1 number
variable s2 number
variable f  number
variable i  number
variable r  varchar2(20)
variable m  varchar2(40)
variable id number
variable acc varchar2(20)

prompt -- administrador: un visitante propio de la demostracion (no altera a los de prueba)
connect u_admin/"Admin#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
exec p_registrar_persona('85000098', 'Visitante De Demostracion', '85000098', null, 'visitante', null, null, null, :iv)

prompt -- vigilante: dos pases solapados, una incidencia en revision
connect u_vigilante/"Vigil#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
exec p_emitir_pase(:iv, 5, 2, systimestamp, systimestamp + interval '5' day, 'Visita a la biblioteca', :p1)
exec p_emitir_pase(:iv, 1, 2, systimestamp, systimestamp + interval '3' day, 'Asesoria con el docente', :p2)
exec p_revocar_pase(:p1)
exec p_registrar_incidencia(5, null, null, 'equipo_sin_apagar', 'media', 'Equipos encendidos fuera de clase', :ii)
exec p_resolver_incidencia(:ii, 'en_revision', 'Se aviso al encargado')

prompt -- administrador: cambios auditados y cierre de 2 sesiones de la seccion 3
connect u_admin/"Admin#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
exec p_registrar_persona('85000099', 'Persona Auditada De Demostracion', '85000099', null, 'visitante', null, null, null, :ip)
exec p_registrar_restriccion(:ip, 'Restriccion de demostracion', null, :ir)
exec p_levantar_restriccion(:ir)
exec p_eliminar_persona('85000099', :acc)
exec p_crear_sesion(3, systimestamp - interval '3' day, systimestamp - interval '3' day + interval '90' minute, :s1)
exec p_cerrar_sesion(:s1, :f, :i)
exec p_crear_sesion(3, systimestamp - interval '2' day, systimestamp - interval '2' day + interval '90' minute, :s2)
exec p_cerrar_sesion(:s2, :f, :i)

prompt -- punto de acceso: el vigilante entra por la puerta y pasa a la biblioteca
connect u_punto/"Punto#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
exec p_registrar_acceso('90000001', 2, 1, 20, 'simulado', :r, :m, :id)
exec p_registrar_acceso('90000001', 1, 1, 20, 'simulado', :r, :m, :id)
exec p_registrar_acceso('90000001', 3, 1, 20, 'simulado', :r, :m, :id)

connect acceso_owner/"Owner#2026"@XEPDB1
prompt
prompt === Filas en las tablas de control ===
select (select count(*) from ctl_cambios_seguridad)  as seguridad,
       (select count(*) from ctl_inhabilitaciones)   as inhabilitaciones,
       (select count(*) from ctl_cambios_asistencia) as asistencias,
       (select count(*) from ctl_presencia)          as presencia,
       (select count(*) from auditoria)              as auditoria
  from dual;
commit;
