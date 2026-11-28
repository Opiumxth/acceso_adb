set sqlblanklines on
set define off
set serveroutput on size unlimited
set linesize 230
set pagesize 200
set feedback off
whenever sqlerror continue

-- =====================================================================
-- test_07.sql - Prueba de los 10 reportes basicos de 07_reportes_basicos.sql
--
-- Ejecutar como ACCESO_OWNER (despues de 10 para la parte de roles):
--   docker cp sql/test_07.sql oracle-xe:/tmp/test_07.sql
--   docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/test_07.sql
--
-- Crea y elimina una persona de prueba (codigo 86000001) para que la
-- auditoria tenga filas. Abre sesiones de los usuarios u_vigilante,
-- u_docente y u_admin (claves de 00_admin.sql) para probar los permisos.
-- =====================================================================

column tipo           format a15
column nombre         format a22
column primer_nombre  format a13
column codigo         format a9
column codigos        format a40
column motivo         format a40
column estado         format a12
column gravedad       format a9
column mes            format a8
column resultado      format a10
column metodo         format a10
column nombres        format a60 word_wrapped
column usuario        format a14
column tabla          format a14
column operacion      format a9
column correo         format a28
column desde          format a16
column hasta          format a16
column duracion       format a9
column primera        format a19
column ultima         format a19
column ultimo         format a16
column primer_registro format a15
column ultimo_registro format a15

variable c   refcursor
variable idp number
variable acc varchar2(20)

prompt
prompt =====================================================================
prompt 0. PREPARACION: filas de auditoria (alta, cambio y baja de una persona)
prompt =====================================================================
begin
    p_registrar_persona('86000001', 'Prueba Reportes Basicos', '86000001', null, 'visitante', null, null, null, :idp);
    p_modificar_persona('86000001', p_nombre => 'Prueba Reportes Modificada');
    p_eliminar_persona('86000001', :acc);
exception
    when others then
        dbms_output.put_line('Aviso: ' || sqlerrm);
end;
/

prompt
prompt =====================================================================
prompt B01 r_personas_por_tipo
prompt =====================================================================
prompt -- todas las personas
exec r_personas_por_tipo(null, :c)
print c
prompt -- solo las activas
exec r_personas_por_tipo('activo', :c)
print c

prompt
prompt =====================================================================
prompt B02 r_personas_nuevas_por_mes
prompt =====================================================================
prompt -- ultimos 12 meses (parametro nulo = 12)
exec r_personas_nuevas_por_mes(null, :c)
print c
prompt -- ultimos 3 meses
exec r_personas_nuevas_por_mes(3, :c)
print c

prompt
prompt =====================================================================
prompt B03 r_listado_personas_activas
prompt =====================================================================
prompt -- visitantes y docentes
exec r_listado_personas_activas('docente', :c)
print c
exec r_listado_personas_activas('visitante', :c)
print c

prompt
prompt =====================================================================
prompt B04 r_accesos_por_resultado
prompt =====================================================================
prompt -- toda la historia
exec r_accesos_por_resultado(null, null, :c)
print c
prompt -- ultimos 7 dias (dias de la hora local)
exec r_accesos_por_resultado(f_hoy_local - 7, f_hoy_local, :c)
print c

prompt
prompt =====================================================================
prompt B05 r_denegados_por_motivo
prompt =====================================================================
exec r_denegados_por_motivo(null, null, :c)
print c

prompt
prompt =====================================================================
prompt B06 r_incidencias_por_gravedad
prompt =====================================================================
prompt -- todas
exec r_incidencias_por_gravedad(null, :c)
print c
prompt -- solo las abiertas
exec r_incidencias_por_gravedad('abierta', :c)
print c

prompt
prompt =====================================================================
prompt B07 r_restricciones_duracion
prompt =====================================================================
exec r_restricciones_duracion(null, :c)
print c

prompt
prompt =====================================================================
prompt B08 r_zonas_resumen
prompt =====================================================================
exec r_zonas_resumen(:c)
print c

prompt
prompt =====================================================================
prompt B09 r_sesiones_por_estado
prompt =====================================================================
prompt -- todas las secciones
exec r_sesiones_por_estado(null, :c)
print c
prompt -- seccion 1
exec r_sesiones_por_estado(1, :c)
print c

prompt
prompt =====================================================================
prompt B10 r_auditoria_por_usuario
prompt =====================================================================
exec r_auditoria_por_usuario(null, null, :c)
print c

prompt
prompt =====================================================================
prompt 11. ERRORES CONTROLADOS (los parametros invalidos no rompen nada)
prompt =====================================================================
declare
    v_c sys_refcursor;
    procedure probar (p_nombre in varchar2, p_bloque in varchar2) is
    begin
        execute immediate p_bloque using out v_c;
        dbms_output.put_line(p_nombre || ' -> ERROR: debio fallar');
    exception
        when others then
            dbms_output.put_line(p_nombre || ' -> ' || sqlerrm);
    end probar;
begin
    probar('11.1 B01 estado invalido      ', 'begin r_personas_por_tipo(''quizas'', :c); end;');
    probar('11.2 B02 meses = 0            ', 'begin r_personas_nuevas_por_mes(0, :c); end;');
    probar('11.3 B02 meses = 61           ', 'begin r_personas_nuevas_por_mes(61, :c); end;');
    probar('11.4 B03 tipo invalido        ', 'begin r_listado_personas_activas(''alien'', :c); end;');
    probar('11.5 B04 fechas al reves      ', 'begin r_accesos_por_resultado(date ''2026-12-31'', date ''2026-01-01'', :c); end;');
    probar('11.6 B05 fechas al reves      ', 'begin r_denegados_por_motivo(date ''2026-12-31'', date ''2026-01-01'', :c); end;');
    probar('11.7 B06 estado invalido      ', 'begin r_incidencias_por_gravedad(''cerrada'', :c); end;');
    probar('11.8 B07 estado invalido      ', 'begin r_restricciones_duracion(''activa'', :c); end;');
    probar('11.9 B09 seccion inexistente  ', 'begin r_sesiones_por_estado(999, :c); end;');
    probar('11.10 B10 fechas al reves     ', 'begin r_auditoria_por_usuario(date ''2026-12-31'', date ''2026-01-01'', :c); end;');
end;
/

prompt
prompt =====================================================================
prompt 12. PERMISOS POR ROL (PLS-00201 = el rol no tiene EXECUTE sobre ese reporte)
prompt =====================================================================
prompt -- 12.1 u_vigilante: reportes de seguridad SI; datos de personas y asistencia NO
connect u_vigilante/"Vigil#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
show user
exec r_accesos_por_resultado(null, null, :c)
print c
exec r_zonas_resumen(:c)
print c
prompt -- debe FALLAR (PLS-00201): B01, B09 y B10
exec r_personas_por_tipo(null, :c)
exec r_sesiones_por_estado(null, :c)
exec r_auditoria_por_usuario(null, null, :c)

prompt -- 12.2 u_docente: asistencia SI; seguridad NO
connect u_docente/"Docente#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
show user
exec r_sesiones_por_estado(1, :c)
print c
prompt -- debe FALLAR (PLS-00201): B04 y B05
exec r_accesos_por_resultado(null, null, :c)
exec r_denegados_por_motivo(null, null, :c)

prompt -- 12.3 u_admin: los 10 reportes
connect u_admin/"Admin#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
show user
exec r_personas_por_tipo('activo', :c)
print c
exec r_auditoria_por_usuario(null, null, :c)
print c

connect acceso_owner/"Owner#2026"@XEPDB1
commit;
