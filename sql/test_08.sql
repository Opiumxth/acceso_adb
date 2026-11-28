set sqlblanklines on
set define off
set serveroutput on size unlimited
set linesize 230
set pagesize 200
set feedback off
whenever sqlerror continue

-- =====================================================================
-- test_08.sql - Prueba de los 2 reportes especificos nuevos (04) y de los
-- 10 reportes completos (08).
--
-- Ejecutar como ACCESO_OWNER con datos recien cargados (menos de dos
-- semanas), despues de 10 para la parte de roles:
--   docker cp sql/test_08.sql oracle-xe:/tmp/test_08.sql
--   docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/test_08.sql
--
-- La seccion 13 crea una seccion temporal (990) para comprobar la vista
-- previa del cierre contra p_cerrar_sesion y la borra al terminar.
-- =====================================================================

column puesto       format 999
column codigo       format a9
column nombre       format a22
column escuela      format a26
column curso        format a7
column grupo        format a5
column nombre_curso format a31
column docente      format a20
column aula         format a12
column seccion      format a10
column dato         format a31
column valor        format a40
column situacion    format a44
column observacion  format a18
column dia          format a10
column fecha_hora   format a16
column patron       format a20
column persona      format a22
column zona         format a26
column detalle      format a60 word_wrapped
column conciliacion format a34
column asistencia   format a12
column relacion     format a11
column motivo       format a20
column horario      format a14
column tipo_zona    format a14
column nivel        format a15
column area         format a11
column indicador    format a36

variable c refcursor

prompt =====================================================================
prompt 1. r_estudiantes_superan_su_asistencia (21 dias, todas; y 21 dias, seccion 1)
prompt =====================================================================
exec r_estudiantes_superan_su_asistencia(null, null, :c)
print c
exec r_estudiantes_superan_su_asistencia(21, 1, :c)
print c

prompt =====================================================================
prompt 2. r_secciones_superan_su_historial (21 dias y 14 dias)
prompt =====================================================================
exec r_secciones_superan_su_historial(null, :c)
print c
exec r_secciones_superan_su_historial(14, :c)
print c

prompt =====================================================================
prompt 3. C01 r_ficha_estudiante (25200004)
prompt =====================================================================
exec r_ficha_estudiante('25200004', :c)
print c

prompt =====================================================================
prompt 4. C02 r_proyeccion_inhabilitacion (seccion 1, 4 y 1 sesiones)
prompt =====================================================================
exec r_proyeccion_inhabilitacion(1, null, :c)
print c
exec r_proyeccion_inhabilitacion(1, 1, :c)
print c

prompt =====================================================================
prompt 5. C03 r_cierre_asistencia_seccion (seccion 1)
prompt =====================================================================
exec r_cierre_asistencia_seccion(1, :c)
print c

prompt =====================================================================
prompt 6. C04 r_indice_puntualidad (seccion 1)
prompt =====================================================================
exec r_indice_puntualidad(1, :c)
print c

prompt =====================================================================
prompt 7. C05 r_mapa_semanal_accesos (4 semanas)
prompt =====================================================================
exec r_mapa_semanal_accesos(null, :c)
print c

prompt =====================================================================
prompt 8. C06 r_patrones_sospechosos (14 dias)
prompt =====================================================================
exec r_patrones_sospechosos(null, :c)
print c

prompt =====================================================================
prompt 9. C07 r_conciliacion_accesos_asistencias (sesion 6)
prompt =====================================================================
exec r_conciliacion_accesos_asistencias(6, :c)
print c

prompt =====================================================================
prompt 10. C08 r_zonas_permitidas_ahora (estudiante y visitante)
prompt =====================================================================
exec r_zonas_permitidas_ahora('25200001', :c)
print c
exec r_zonas_permitidas_ahora('99000001', :c)
print c

prompt =====================================================================
prompt 11. C09 r_ocupacion_vs_aforo (hace 7 dias)
prompt =====================================================================
exec r_ocupacion_vs_aforo(trunc(sysdate - f_desfase) - 7, :c)
print c

prompt =====================================================================
prompt 12. C10 r_resumen_ejecutivo (todo el historial)
prompt =====================================================================
exec r_resumen_ejecutivo(null, null, :c)
print c

prompt =====================================================================
prompt 13. Seccion temporal 990: vista previa frente al cierre real
prompt =====================================================================
declare
    v_ahora timestamp := systimestamp;
begin
    insert into secciones (id_seccion, id_curso, id_docente, id_aula, periodo, grupo, cupo)
    values (990, 1, 1, 6, '2026-II', 'T', 10);
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (990, 10, 0, 'activa');
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (990, 11, 1, 'activa');
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (990, 12, 2, 'activa');
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (990, 13, 3, 'inhabilitado');
    insert into inscripciones (id_seccion, id_estudiante, faltas, estado) values (990, 14, 2, 'activa');
    -- 8 sesiones cerradas y 2 abiertas ya iniciadas
    for k in 1 .. 8 loop
        insert into sesiones (id_sesion, id_seccion, hora_inicio, hora_fin, estado)
        values (99000 + k, 990, v_ahora - numtodsinterval(20 - k, 'day'),
                v_ahora - numtodsinterval(20 - k, 'day') + interval '90' minute, 'cerrada');
    end loop;
    insert into sesiones (id_sesion, id_seccion, hora_inicio, hora_fin, estado)
    values (99009, 990, v_ahora - interval '2' day,
            v_ahora - interval '2' day + interval '90' minute, 'programada');
    insert into sesiones (id_sesion, id_seccion, hora_inicio, hora_fin, estado)
    values (99010, 990, v_ahora - interval '1' day,
            v_ahora - interval '1' day + interval '90' minute, 'en_curso');
    insert into asistencias (id_sesion, id_estudiante, estado, hora_registro)
    values (99009, 11, 'presente', v_ahora - interval '2' day);
    insert into asistencias (id_sesion, id_estudiante, estado, hora_registro)
    values (99009, 12, 'presente', v_ahora - interval '2' day);
    -- ingresos al aula de la sesion 99009: el 10 entra sin asistencia y el 15 no esta inscrito
    insert into accesos (id_persona, codigo_leido, id_punto, fecha_hora, resultado, metodo)
    values (10, '25200001', 7, v_ahora - interval '2' day + interval '1' minute, 'permitido', 'simulado');
    insert into accesos (id_persona, codigo_leido, id_punto, fecha_hora, resultado, metodo)
    values (12, '25200003', 7, v_ahora - interval '2' day + interval '2' minute, 'permitido', 'simulado');
    insert into accesos (id_persona, codigo_leido, id_punto, fecha_hora, resultado, metodo)
    values (15, '25200006', 7, v_ahora - interval '2' day + interval '3' minute, 'permitido', 'simulado');
    commit;
end;
/

prompt -- 13.1 conciliacion de la sesion 99009: coincide, entro sin asistencia,
prompt --      asistencia sin acceso y persona no inscrita
exec r_conciliacion_accesos_asistencias(99009, :c)
print c

prompt -- 13.2 vista previa del cierre
exec r_cierre_asistencia_seccion(990, :c)
print c

prompt -- 13.3 se cierran las dos sesiones con p_cerrar_sesion y se compara
declare
    type t_previsto is record (faltas number, estado varchar2(12));
    type t_previstos is table of t_previsto index by varchar2(8);
    v_previsto  t_previstos;
    c           sys_refcursor;
    v_codigo    varchar2(8);
    v_nombre    varchar2(100);
    v_sesiones  number;
    v_actuales  number;
    v_nuevas    number;
    v_finales   number;
    v_pct       number;
    v_est_act   varchar2(12);
    v_est_fin   varchar2(12);
    v_obs       varchar2(40);
    v_faltas    number;
    v_inhab     number;
    v_total     number := 0;
    v_iguales   number := 0;
begin
    r_cierre_asistencia_seccion(990, c);
    loop
        fetch c into v_codigo, v_nombre, v_sesiones, v_actuales, v_nuevas, v_finales,
                     v_pct, v_est_act, v_est_fin, v_obs;
        exit when c%notfound;
        v_previsto(v_codigo).faltas := v_finales;
        v_previsto(v_codigo).estado := v_est_fin;
    end loop;
    close c;

    p_cerrar_sesion(99009, v_faltas, v_inhab);
    p_cerrar_sesion(99010, v_faltas, v_inhab);

    for r in (select p.codigo, i.faltas, i.estado
                from inscripciones i
                join personas p on p.id_persona = i.id_estudiante
               where i.id_seccion = 990
               order by p.codigo) loop
        v_total := v_total + 1;
        if v_previsto(r.codigo).faltas = r.faltas and v_previsto(r.codigo).estado = r.estado then
            v_iguales := v_iguales + 1;
        end if;
        dbms_output.put_line(r.codigo || '  previsto: ' || v_previsto(r.codigo).faltas || ' '
            || v_previsto(r.codigo).estado || '   real: ' || r.faltas || ' ' || r.estado);
    end loop;
    dbms_output.put_line(case when v_total = 5 and v_iguales = 5
        then 'RESULTADO C03: OK, la vista previa coincide en 5 de 5'
        else 'RESULTADO C03: FALLO, coinciden ' || v_iguales || ' de ' || v_total end);
end;
/

prompt -- 13.4 limpieza de la seccion temporal
delete from asistencias where id_sesion between 99001 and 99010;
delete from sesiones where id_seccion = 990;
delete from inscripciones where id_seccion = 990;
delete from secciones where id_seccion = 990;
delete from accesos where id_punto = 7 and metodo = 'simulado' and id_persona in (10, 12, 15)
   and fecha_hora between systimestamp - interval '3' day and systimestamp - interval '1' day;
commit;
select count(*) as restos_seccion_990 from sesiones where id_seccion = 990;

prompt =====================================================================
prompt 14. Errores controlados
prompt =====================================================================
declare
    c sys_refcursor;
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
    probar('14.1 superan: dias 0', 'r_estudiantes_superan_su_asistencia(0, null, :c)');
    probar('14.2 superan: seccion inexistente', 'r_estudiantes_superan_su_asistencia(21, 999, :c)');
    probar('14.3 secciones: dias 400', 'r_secciones_superan_su_historial(400, :c)');
    probar('14.4 C01 codigo vacio', 'r_ficha_estudiante(null, :c)');
    probar('14.5 C01 no es estudiante', 'r_ficha_estudiante(''10000001'', :c)');
    probar('14.6 C02 seccion nula', 'r_proyeccion_inhabilitacion(null, 4, :c)');
    probar('14.7 C02 sesiones 31', 'r_proyeccion_inhabilitacion(1, 31, :c)');
    probar('14.8 C03 seccion inexistente', 'r_cierre_asistencia_seccion(999, :c)');
    probar('14.9 C04 seccion inexistente', 'r_indice_puntualidad(999, :c)');
    probar('14.10 C05 semanas 1.5', 'r_mapa_semanal_accesos(1.5, :c)');
    probar('14.11 C06 dias 91', 'r_patrones_sospechosos(91, :c)');
    probar('14.12 C07 sesion inexistente', 'r_conciliacion_accesos_asistencias(999999, :c)');
    probar('14.13 C08 codigo inexistente', 'r_zonas_permitidas_ahora(''00000000'', :c)');
    probar('14.14 C10 fechas al reves',
           'r_resumen_ejecutivo(date ''2026-12-31'', date ''2026-01-01'', :c)');
end;
/

prompt =====================================================================
prompt 15. Permisos por rol (PLS-00201 = el rol no tiene EXECUTE)
prompt =====================================================================
connect u_docente/"Docente#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
prompt -- 15.1 u_docente: reporte academico OK; mapa semanal y resumen: PLS-00201
exec r_indice_puntualidad(2, :c)
print c
exec r_mapa_semanal_accesos(null, :c)
exec r_resumen_ejecutivo(null, null, :c)
prompt -- 15.2 u_docente no puede usar el paquete directamente (debe FALLAR)
select count(*) from table(pkg_reportes.indice_puntualidad(1));

connect u_vigilante/"Vigil#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
prompt -- 15.3 u_vigilante: reporte de seguridad OK; ficha y resumen: PLS-00201
exec r_zonas_permitidas_ahora('90000001', :c)
print c
exec r_ficha_estudiante('25200001', :c)
exec r_resumen_ejecutivo(null, null, :c)

connect u_admin/"Admin#2026"@XEPDB1
alter session set current_schema = ACCESO_OWNER;
prompt -- 15.4 u_admin ejecuta los completos
exec r_resumen_ejecutivo(null, null, :c)
print c

connect acceso_owner/"Owner#2026"@XEPDB1
commit;
