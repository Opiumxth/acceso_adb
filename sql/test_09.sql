set sqlblanklines on
set define off
set serveroutput on size unlimited
set linesize 230
set pagesize 200
set feedback off
whenever sqlerror continue

-- =====================================================================
-- test_09.sql - Prueba de los 5 reportes de control (09_control.sql).
-- Los triggers se disparan con las operaciones reales del sistema y cada
-- bloque imprime RESULTADO Kxx: OK o FALLO.
--
-- Ejecutar como ACCESO_OWNER con datos recien cargados, despues de 10:
--   docker cp sql/test_09.sql oracle-xe:/tmp/test_09.sql
--   docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/test_09.sql
--
-- Modifica datos: pases, una incidencia, una persona de prueba (85000002) y
-- una seccion temporal (991) que se borra al terminar.
-- =====================================================================

column fecha_hora      format a19
column origen          format a11
column id_registro     format 99999
column evento          format a24
column nivel           format a15
column persona         format a20
column zona            format a26
column detalle         format a62 word_wrapped
column usuario         format a12
column bloque          format a8
column tabla           format a13
column operacion       format a9
column importancia     format a11
column curso           format a7
column grupo           format a5
column codigo          format a9
column nombre          format a22
column estado_anterior format a15
column estado_nuevo    format a12
column seccion         format a10
column cambio          format a20
column tipo_zona       format a14
column primer_ingreso  format a14

variable c  refcursor
variable p1 number
variable p2 number
variable p3 number
variable ii number
variable ip number
variable acc varchar2(20)
variable f  number
variable i  number

prompt =====================================================================
prompt 1. K02: u_vigilante emite pases (el segundo se solapa con el primero y
prompt    el tercero no), revoca uno y gestiona una incidencia
prompt =====================================================================
connect u_vigilante/"Vigil#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
exec p_emitir_pase(31, 5, 2, systimestamp + interval '40' day, systimestamp + interval '41' day, 'Prueba K02 uno', :p1)
exec p_emitir_pase(31, 5, 2, systimestamp + interval '40' day, systimestamp + interval '42' day, 'Prueba K02 dos', :p2)
exec p_emitir_pase(31, 5, 2, systimestamp + interval '50' day, systimestamp + interval '51' day, 'Prueba K02 tres', :p3)
exec p_revocar_pase(:p1)
exec p_registrar_incidencia(2, null, null, 'prueba_control', 'media', 'Prueba K02', :ii)
exec p_resolver_incidencia(:ii, 'en_revision', 'revisando')
exec p_resolver_incidencia(:ii, 'resuelta', 'cerrada')
exec r_ctl_seguridad(1, null, :c)
print c

connect acceso_owner/"Owner#2026"@XEPDB1
set serveroutput on size unlimited
declare
    v_ok boolean := true;

    procedure esperar (p_origen in varchar2, p_id in number, p_evento in varchar2, p_veces in number) is
        v_n number;
    begin
        select count(*) into v_n
          from ctl_cambios_seguridad
         where origen = p_origen and id_registro = p_id and evento = p_evento;
        if v_n <> p_veces then
            v_ok := false;
            dbms_output.put_line('  ' || p_origen || ' ' || p_id || ' "' || p_evento
                || '": ' || v_n || ' (se esperaba ' || p_veces || ')');
        end if;
    end esperar;
begin
    esperar('pases', :p1, 'pase emitido', 1);
    esperar('pases', :p1, 'pases solapados', 0);
    esperar('pases', :p1, 'pase revocado', 1);
    esperar('pases', :p2, 'pase emitido', 1);
    esperar('pases', :p2, 'pases solapados', 1);
    esperar('pases', :p3, 'pases solapados', 0);
    esperar('incidencias', :ii, 'incidencia nueva', 1);
    esperar('incidencias', :ii, 'incidencia en_revision', 1);
    esperar('incidencias', :ii, 'incidencia resuelta', 1);
    dbms_output.put_line('RESULTADO K02: ' || case when v_ok then 'OK' else 'FALLO' end);
end;
/

prompt -- 1.1 un UPDATE de varias filas no produce el error de tabla mutante
update pases set motivo = motivo where id_visitante = 31;
select count(*) as eventos_de_modificacion
  from ctl_cambios_seguridad where evento = 'pase modificado';
rollback;
exec p_revocar_pase(:p2)
exec p_revocar_pase(:p3)

prompt =====================================================================
prompt 2. K01: u_admin crea, modifica y elimina una persona
prompt =====================================================================
connect u_admin/"Admin#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
exec p_registrar_persona('85000002', 'Control Prueba SQL', '85000002', null, 'visitante', null, null, null, :ip)
exec p_modificar_persona('85000002', p_estado => 'suspendido')
exec p_eliminar_persona('85000002', :acc)
exec r_ctl_auditoria(trunc(sysdate - 1), trunc(sysdate + 1), 'PERSONAS', :c)
print c

connect acceso_owner/"Owner#2026"@XEPDB1
set serveroutput on size unlimited
declare
    v_n number;
begin
    select count(distinct importancia) into v_n
      from v_ctl_auditoria
     where usuario = 'U_ADMIN' and detalle like '%codigo=85000002%';
    dbms_output.put_line('RESULTADO K01: ' || case when v_n = 3 then 'OK (importancias baja, media y alta)'
                                                  else 'FALLO ' || v_n end);
end;
/

prompt -- 2.1 la tabla temporal tiene filas antes del commit y queda vacia despues
exec r_ctl_auditoria(null, null, null, :c)
select count(*) as filas_antes_del_commit from tmp_ctl_auditoria;
commit;
select count(*) as filas_despues_del_commit from tmp_ctl_auditoria;

prompt =====================================================================
prompt 3. K03 y K05: seccion temporal 991; u_admin cierra una sesion
prompt =====================================================================
declare
    v_ahora timestamp := systimestamp;
begin
    insert into secciones (id_seccion, id_curso, id_docente, id_aula, periodo, grupo, cupo)
    values (991, 1, 1, 6, '2026-II', 'U', 10);
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (991, 10, 0, 'activa');
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (991, 11, 2, 'activa');
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (991, 12, 2, 'activa');
    for k in 1 .. 8 loop
        insert into sesiones (id_sesion, id_seccion, hora_inicio, hora_fin, estado)
        values (99100 + k, 991, v_ahora - numtodsinterval(20 - k, 'day'),
                v_ahora - numtodsinterval(20 - k, 'day') + interval '90' minute, 'cerrada');
    end loop;
    insert into sesiones (id_sesion, id_seccion, hora_inicio, hora_fin, estado)
    values (99109, 991, v_ahora - interval '1' day,
            v_ahora - interval '1' day + interval '90' minute, 'en_curso');
    -- el estudiante 12 asiste: dispara el trigger de asistencias con un alta
    insert into asistencias (id_sesion, id_estudiante, estado, hora_registro)
    values (99109, 12, 'presente', v_ahora - interval '1' day);
    commit;
end;
/

connect u_admin/"Admin#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
exec p_cerrar_sesion(99109, :f, :i)
select :f as faltas_registradas, :i as inhabilitados from dual;

connect acceso_owner/"Owner#2026"@XEPDB1
set serveroutput on size unlimited
prompt -- 3.1 una correccion y un borrado
update asistencias set estado = 'tardanza' where id_sesion = 99109 and id_estudiante = 10;
delete from asistencias where id_sesion = 99109 and id_estudiante = 12;
commit;
exec r_ctl_inhabilitaciones(991, :c)
print c
exec r_ctl_cambios_asistencia(991, null, :c)
print c
declare
    v_inh number;
    v_cambios varchar2(200);
begin
    select count(*) into v_inh
      from ctl_inhabilitaciones
     where id_seccion = 991 and id_estudiante = 11 and estado_nuevo = 'inhabilitado'
       and faltas = 3 and sesiones_cerradas = 9;
    dbms_output.put_line('RESULTADO K03: ' || case when v_inh = 1 then 'OK' else 'FALLO ' || v_inh end);
    select listagg(operacion || ':' || id_estudiante, ' ') within group (order by id_cambio)
      into v_cambios
      from ctl_cambios_asistencia
     where id_sesion = 99109;
    dbms_output.put_line('RESULTADO K05: ' || case
        when v_cambios in ('INSERT:12 INSERT:10 INSERT:11 UPDATE:10 DELETE:12',
                           'INSERT:12 INSERT:11 INSERT:10 UPDATE:10 DELETE:12') then 'OK'
        else 'FALLO ' || v_cambios end);
end;
/

prompt -- 3.2 limpieza de la seccion temporal y de su historia de control
delete from asistencias where id_sesion between 99101 and 99109;
delete from sesiones where id_seccion = 991;
delete from inscripciones where id_seccion = 991;
delete from secciones where id_seccion = 991;
delete from ctl_cambios_asistencia where id_sesion between 99101 and 99109;
delete from ctl_inhabilitaciones where id_seccion = 991;
commit;
select count(*) as restos_seccion_991 from sesiones where id_seccion = 991;

prompt =====================================================================
prompt 4. K04: presencia estimada. El vigilante (persona 4) pasa por varios
prompt    puntos con p_registrar_acceso
prompt =====================================================================
declare
    v_res varchar2(10);
    v_mot varchar2(40);
    v_id  number;
    v_ok  boolean := true;

    procedure paso (p_punto in number, p_esperado in varchar2) is
        v_zonas varchar2(40);
    begin
        p_registrar_acceso('90000001', p_punto, 1, 20, 'simulado', v_res, v_mot, v_id);
        select nvl(listagg(id_zona, ',') within group (order by id_zona), '-')
          into v_zonas
          from ctl_presencia
         where id_persona = 4;
        dbms_output.put_line('  punto ' || p_punto || ' (' || v_res || ') -> zonas: ' || v_zonas);
        if v_zonas <> p_esperado then
            v_ok := false;
            dbms_output.put_line('    se esperaba: ' || p_esperado);
        end if;
    end paso;
begin
    paso(2, '-');     -- salida del campus
    paso(1, '1');     -- entra por la puerta
    paso(3, '1,2');   -- entra a la biblioteca
    paso(3, '1');     -- sale de la biblioteca (punto mixto)
    paso(3, '1,2');   -- vuelve a entrar
    paso(4, '1,3');   -- pasa al aula A-101: deja la biblioteca
    paso(2, '-');     -- sale del campus
    paso(1, '1');
    -- un acceso de ayer no cambia la presencia de hoy
    insert into accesos (id_persona, codigo_leido, id_punto, fecha_hora, resultado, metodo)
    values (4, '90000001', 6, systimestamp - interval '2' day, 'permitido', 'simulado');
    select count(*) into v_id from ctl_presencia where id_persona = 4 and id_zona = 5;
    v_ok := v_ok and v_id = 0;
    rollback;
    dbms_output.put_line('RESULTADO K04: ' || case when v_ok then 'OK' else 'FALLO' end);
end;
/
exec r_ctl_ocupacion_actual(:c)
print c

prompt =====================================================================
prompt 5. Errores controlados
prompt =====================================================================
declare
    procedure probar (p_caso in varchar2, p_llamada in varchar2) is
        v_c sys_refcursor;
    begin
        execute immediate 'begin ' || p_llamada || '; end;' using out v_c;
        dbms_output.put_line(rpad(p_caso, 36) || ' -> NO DIO ERROR (FALLO)');
    exception
        when others then
            dbms_output.put_line(rpad(p_caso, 36) || ' -> '
                || substr(sqlerrm, 1, instr(sqlerrm || chr(10), chr(10)) - 1));
    end probar;
begin
    probar('5.1 K01 fechas al reves',
           'r_ctl_auditoria(date ''2026-12-31'', date ''2026-01-01'', null, :c)');
    probar('5.2 K01 tabla no valida', 'r_ctl_auditoria(null, null, ''PASES'', :c)');
    probar('5.3 K02 dias 0', 'r_ctl_seguridad(0, null, :c)');
    probar('5.4 K02 nivel no valido', 'r_ctl_seguridad(7, ''critico'', :c)');
    probar('5.5 K03 seccion inexistente', 'r_ctl_inhabilitaciones(999, :c)');
    probar('5.6 K05 seccion inexistente', 'r_ctl_cambios_asistencia(999, 7, :c)');
    probar('5.7 K05 dias 366', 'r_ctl_cambios_asistencia(null, 366, :c)');
end;
/

prompt =====================================================================
prompt 6. Permisos por rol (PLS-00201 = el rol no tiene EXECUTE)
prompt =====================================================================
connect u_docente/"Docente#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
prompt -- 6.1 u_docente: asistencias OK; seguridad y auditoria: PLS-00201
exec r_ctl_cambios_asistencia(null, null, :c)
exec r_ctl_seguridad(null, null, :c)
exec r_ctl_auditoria(null, null, null, :c)

connect u_vigilante/"Vigil#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
prompt -- 6.2 u_vigilante: presencia OK; inhabilitaciones y auditoria: PLS-00201
exec r_ctl_ocupacion_actual(:c)
exec r_ctl_inhabilitaciones(null, :c)
exec r_ctl_auditoria(null, null, null, :c)

prompt -- 6.3 ningun rol toca las tablas de control (ORA-00942)
select count(*) from ctl_presencia;

connect acceso_owner/"Owner#2026"@XEPDB1
set serveroutput on size unlimited
commit;
