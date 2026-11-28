set sqlblanklines on
set define off
set serveroutput on size unlimited
set linesize 220
set pagesize 100
whenever sqlerror continue

-- =====================================================================
-- 07_reportes_basicos.sql
-- REPORTES BASICOS (10): consultas sobre UNA sola tabla con funciones de
-- Oracle (agregacion, fechas, cadenas, analiticas). Cada uno es un
-- procedimiento r_xxx(..., o_cursor out sys_refcursor), como en 04.
-- Ejecutar como ACCESO_OWNER despues de 01 a 05 (necesita f_desfase):
--   docker cp sql/07_reportes_basicos.sql oracle-xe:/tmp/07_reportes_basicos.sql
--   docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/07_reportes_basicos.sql
-- Despues hay que volver a ejecutar 06_permisos.sql para otorgarlos.
--
-- Errores: -20001 entrada invalida, -20002 registro inexistente,
-- -20099 error inesperado. Las fechas desde/hasta son dias de la hora local
-- (ZONA_HORARIA), inclusivas; nulo = sin limite. Las horas se muestran en
-- hora local.
--
--   B01 r_personas_por_tipo          personas      admin
--   B02 r_personas_nuevas_por_mes    personas      admin
--   B03 r_listado_personas_activas   personas      admin
--   B04 r_accesos_por_resultado      accesos       admin, vigilante
--   B05 r_denegados_por_motivo       accesos       admin, vigilante
--   B06 r_incidencias_por_gravedad   incidencias   admin, vigilante
--   B07 r_restricciones_duracion     restricciones admin, vigilante
--   B08 r_zonas_resumen              zonas         admin, vigilante
--   B09 r_sesiones_por_estado        sesiones      admin, docente
--   B10 r_auditoria_por_usuario      auditoria     admin
-- =====================================================================

-- B01 r_personas_por_tipo
-- Que hace: cuenta las personas por tipo con su porcentaje sobre el total.
-- Funciones: COUNT, RATIO_TO_REPORT, ROUND, INITCAP, MIN/MAX.
create or replace procedure r_personas_por_tipo (
    p_estado in  varchar2,
    o_cursor out sys_refcursor
) is
    v_off interval day to second;
begin
    if p_estado is not null and p_estado not in ('activo', 'inactivo', 'suspendido') then
        raise_application_error(-20001, 'Estado no valido: ' || p_estado);
    end if;
    v_off := numtodsinterval(f_desfase * 1440, 'minute');

    open o_cursor for
        select initcap(tipo)                                       as tipo,
               count(*)                                            as total,
               round(ratio_to_report(count(*)) over () * 100, 1)   as porcentaje,
               sum(case when estado = 'activo' then 1 else 0 end)  as activos,
               to_char(min(fecha_registro) - v_off, 'YYYY-MM-DD')  as primer_registro,
               to_char(max(fecha_registro) - v_off, 'YYYY-MM-DD')  as ultimo_registro
          from personas
         where (p_estado is null or estado = p_estado)
         group by tipo
         order by count(*) desc, tipo;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_personas_por_tipo: ' || sqlerrm);
end r_personas_por_tipo;
/

-- B02 r_personas_nuevas_por_mes
-- Que hace: cuantas personas se registraron en cada uno de los ultimos N meses.
-- Funciones: TRUNC(fecha, 'MM'), ADD_MONTHS, TO_CHAR, SUM analitica acumulada.
create or replace procedure r_personas_nuevas_por_mes (
    p_meses  in  number,
    o_cursor out sys_refcursor
) is
    v_meses number;
    v_off   interval day to second;
    v_desde date;
begin
    v_meses := nvl(p_meses, 12);
    if v_meses < 1 or v_meses > 60 or v_meses <> trunc(v_meses) then
        raise_application_error(-20001, 'Los meses deben ser un entero entre 1 y 60');
    end if;
    v_off   := numtodsinterval(f_desfase * 1440, 'minute');
    v_desde := add_months(trunc(sysdate - f_desfase, 'MM'), -(v_meses - 1));

    open o_cursor for
        select to_char(mes, 'YYYY-MM')              as mes,
               altas,
               sum(altas) over (order by mes)       as acumulado
          from (select trunc(cast(fecha_registro - v_off as date), 'MM') as mes,
                       count(*)                                          as altas
                  from personas
                 where cast(fecha_registro - v_off as date) >= v_desde
                 group by trunc(cast(fecha_registro - v_off as date), 'MM'))
         order by mes;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_personas_nuevas_por_mes: ' || sqlerrm);
end r_personas_nuevas_por_mes;
/

-- B03 r_listado_personas_activas
-- Que hace: lista las personas activas con el nombre normalizado y el DNI oculto.
-- Funciones: INITCAP, UPPER, SUBSTR, INSTR, LENGTH, NVL, MONTHS_BETWEEN.
create or replace procedure r_listado_personas_activas (
    p_tipo   in  varchar2,
    o_cursor out sys_refcursor
) is
    v_off  interval day to second;
    v_desf number;
begin
    if p_tipo is not null
       and p_tipo not in ('estudiante', 'docente', 'visitante', 'vigilante', 'administrativo') then
        raise_application_error(-20001, 'Tipo de persona no valido: ' || p_tipo);
    end if;
    v_desf := f_desfase;
    v_off  := numtodsinterval(v_desf * 1440, 'minute');

    open o_cursor for
        select codigo,
               initcap(nombre)                                        as nombre,
               upper(substr(nombre, 1, instr(nombre || ' ', ' ') - 1)) as primer_nombre,
               length(nombre)                                         as largo_nombre,
               tipo,
               substr(dni, 1, 3) || '*****'                           as dni,
               nvl(correo, '(sin correo)')                            as correo,
               trunc(months_between(sysdate - v_desf,
                                    cast(fecha_registro - v_off as date)), 1) as meses_registrado
          from personas
         where estado = 'activo'
           and (p_tipo is null or tipo = p_tipo)
         order by tipo, nombre;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_listado_personas_activas: ' || sqlerrm);
end r_listado_personas_activas;
/

-- B04 r_accesos_por_resultado
-- Que hace: total de accesos permitidos y denegados por metodo de lectura.
-- Funciones: COUNT, COUNT DISTINCT, AVG, MIN/MAX, RATIO_TO_REPORT, ROUND.
create or replace procedure r_accesos_por_resultado (
    p_desde  in  date,
    p_hasta  in  date,
    o_cursor out sys_refcursor
) is
    v_desf number;
    v_off  interval day to second;
    v_ini  timestamp;
    v_fin  timestamp;
begin
    if p_desde is not null and p_hasta is not null and p_desde > p_hasta then
        raise_application_error(-20001, 'La fecha desde no puede ser posterior a la fecha hasta');
    end if;
    v_desf := f_desfase;
    v_off  := numtodsinterval(v_desf * 1440, 'minute');
    v_ini  := case when p_desde is null then null
                   else cast(trunc(p_desde) + v_desf as timestamp) end;
    v_fin  := case when p_hasta is null then null
                   else cast(trunc(p_hasta) + 1 + v_desf as timestamp) end;

    open o_cursor for
        select resultado,
               metodo,
               count(*)                                          as total,
               round(ratio_to_report(count(*)) over () * 100, 1) as porcentaje,
               count(distinct id_persona)                        as personas_distintas,
               round(avg(confianza), 2)                          as confianza_promedio,
               min(confianza)                                    as confianza_minima,
               max(confianza)                                    as confianza_maxima,
               to_char(max(fecha_hora) - v_off, 'YYYY-MM-DD HH24:MI') as ultimo
          from accesos
         where (v_ini is null or fecha_hora >= v_ini)
           and (v_fin is null or fecha_hora <  v_fin)
         group by resultado, metodo
         order by resultado, count(*) desc;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_accesos_por_resultado: ' || sqlerrm);
end r_accesos_por_resultado;
/

-- B05 r_denegados_por_motivo
-- Que hace: motivos de denegacion ordenados por frecuencia, con los codigos leidos.
-- Funciones: COUNT, RATIO_TO_REPORT, LISTAGG DISTINCT con ON OVERFLOW, ROUND.
create or replace procedure r_denegados_por_motivo (
    p_desde  in  date,
    p_hasta  in  date,
    o_cursor out sys_refcursor
) is
    v_desf number;
    v_off  interval day to second;
    v_ini  timestamp;
    v_fin  timestamp;
begin
    if p_desde is not null and p_hasta is not null and p_desde > p_hasta then
        raise_application_error(-20001, 'La fecha desde no puede ser posterior a la fecha hasta');
    end if;
    v_desf := f_desfase;
    v_off  := numtodsinterval(v_desf * 1440, 'minute');
    v_ini  := case when p_desde is null then null
                   else cast(trunc(p_desde) + v_desf as timestamp) end;
    v_fin  := case when p_hasta is null then null
                   else cast(trunc(p_hasta) + 1 + v_desf as timestamp) end;

    open o_cursor for
        select motivo,
               count(*)                                          as total,
               round(ratio_to_report(count(*)) over () * 100, 1) as porcentaje,
               count(distinct codigo_leido)                      as codigos_distintos,
               listagg(distinct codigo_leido, ', ' on overflow truncate '...')
                   within group (order by codigo_leido)          as codigos,
               to_char(max(fecha_hora) - v_off, 'YYYY-MM-DD HH24:MI') as ultimo
          from accesos
         where resultado = 'denegado'
           and (v_ini is null or fecha_hora >= v_ini)
           and (v_fin is null or fecha_hora <  v_fin)
         group by motivo
         order by count(*) desc, motivo;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_denegados_por_motivo: ' || sqlerrm);
end r_denegados_por_motivo;
/

-- B06 r_incidencias_por_gravedad
-- Que hace: incidencias por gravedad, su estado, su origen y la pendiente mas antigua.
-- Funciones: SUM(CASE), DECODE, COUNT, MIN/MAX, ROUND, ordenamiento con DECODE.
create or replace procedure r_incidencias_por_gravedad (
    p_estado in  varchar2,
    o_cursor out sys_refcursor
) is
    v_off interval day to second;
begin
    if p_estado is not null and p_estado not in ('abierta', 'en_revision', 'resuelta') then
        raise_application_error(-20001, 'Estado no valido: ' || p_estado);
    end if;
    v_off := numtodsinterval(f_desfase * 1440, 'minute');

    open o_cursor for
        select gravedad,
               count(*)                                                  as total,
               sum(case when estado = 'abierta'     then 1 else 0 end)   as abiertas,
               sum(case when estado = 'en_revision' then 1 else 0 end)   as en_revision,
               sum(case when estado = 'resuelta'    then 1 else 0 end)   as resueltas,
               sum(decode(origen, 'sistema', 1, 0))                      as del_sistema,
               sum(decode(origen, 'vigilante', 1, 0))                    as del_vigilante,
               round(sysdate - cast(min(case when estado <> 'resuelta'
                                             then fecha_hora end) as date), 1) as dias_pendiente_mas_antigua,
               to_char(max(fecha_hora) - v_off, 'YYYY-MM-DD HH24:MI')    as ultima
          from incidencias
         where (p_estado is null or estado = p_estado)
         group by gravedad
         order by decode(gravedad, 'alta', 1, 'media', 2, 3);
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_incidencias_por_gravedad: ' || sqlerrm);
end r_incidencias_por_gravedad;
/

-- B07 r_restricciones_duracion
-- Que hace: lista cada restriccion con sus dias de duracion y la clasifica (corta, media, larga).
-- Funciones: resta de fechas, NVL, ROUND, CASE, TO_CHAR, SUBSTR.
create or replace procedure r_restricciones_duracion (
    p_estado in  varchar2,
    o_cursor out sys_refcursor
) is
    v_desf number;
begin
    if p_estado is not null and p_estado not in ('vigente', 'levantada') then
        raise_application_error(-20001, 'Estado no valido: ' || p_estado);
    end if;
    v_desf := f_desfase;

    open o_cursor for
        select id_restriccion,
               id_persona,
               estado,
               to_char(fecha_inicio - v_desf, 'YYYY-MM-DD HH24:MI')  as desde,
               nvl(to_char(fecha_fin - v_desf, 'YYYY-MM-DD HH24:MI'),
                   'indefinida')                                      as hasta,
               round(nvl(fecha_fin, sysdate) - fecha_inicio, 1)       as dias,
               case when nvl(fecha_fin, sysdate) - fecha_inicio < 1 then 'corta'
                    when nvl(fecha_fin, sysdate) - fecha_inicio < 7 then 'media'
                    else 'larga' end                                  as duracion,
               substr(motivo, 1, 60)                                  as motivo
          from restricciones
         where (p_estado is null or estado = p_estado)
         order by nvl(fecha_fin, sysdate) - fecha_inicio desc, id_restriccion;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_restricciones_duracion: ' || sqlerrm);
end r_restricciones_duracion;
/

-- B08 r_zonas_resumen
-- Que hace: resume las zonas por tipo: cuantas son, su aforo total y promedio, y cuales son.
-- Funciones: COUNT, SUM, AVG, MAX, NVL, RANK, LISTAGG.
create or replace procedure r_zonas_resumen (
    o_cursor out sys_refcursor
) is
begin
    open o_cursor for
        select tipo,
               count(*)                                              as zonas,
               sum(nvl(aforo, 0))                                    as aforo_total,
               round(avg(aforo), 1)                                  as aforo_promedio,
               max(aforo)                                            as aforo_maximo,
               rank() over (order by sum(nvl(aforo, 0)) desc)        as puesto,
               listagg(nombre, ', ') within group (order by nombre)  as nombres
          from zonas
         group by tipo
         order by puesto, tipo;
exception
    when others then
        raise_application_error(-20099, 'r_zonas_resumen: ' || sqlerrm);
end r_zonas_resumen;
/

-- B09 r_sesiones_por_estado
-- Que hace: sesiones de clase por estado, con primera, ultima y duracion promedio.
-- Funciones: COUNT, COUNT DISTINCT, MIN/MAX, AVG, ROUND, TO_CHAR. Valida la seccion en secciones.
create or replace procedure r_sesiones_por_estado (
    p_id_seccion in  number,
    o_cursor     out sys_refcursor
) is
    v_off interval day to second;
    v_n   number;
begin
    if p_id_seccion is not null then
        select count(*) into v_n from secciones where id_seccion = p_id_seccion;
        if v_n = 0 then
            raise_application_error(-20002, 'La seccion ' || p_id_seccion || ' no existe');
        end if;
    end if;
    v_off := numtodsinterval(f_desfase * 1440, 'minute');

    open o_cursor for
        select estado,
               count(*)                                                         as total,
               count(distinct id_seccion)                                       as secciones,
               to_char(min(hora_inicio) - v_off, 'YYYY-MM-DD HH24:MI')          as primera,
               to_char(max(hora_inicio) - v_off, 'YYYY-MM-DD HH24:MI')          as ultima,
               round(avg((cast(hora_fin as date) - cast(hora_inicio as date)) * 1440)) as duracion_prom_min
          from sesiones
         where (p_id_seccion is null or id_seccion = p_id_seccion)
         group by estado
         order by decode(estado, 'programada', 1, 'en_curso', 2, 3);
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_sesiones_por_estado: ' || sqlerrm);
end r_sesiones_por_estado;
/

-- B10 r_auditoria_por_usuario
-- Que hace: operaciones de auditoria por usuario, tabla y tipo, con la primera y la ultima.
-- Funciones: COUNT, MIN/MAX, TO_CHAR y filtro por fechas locales.
create or replace procedure r_auditoria_por_usuario (
    p_desde  in  date,
    p_hasta  in  date,
    o_cursor out sys_refcursor
) is
    v_desf number;
    v_off  interval day to second;
    v_ini  timestamp;
    v_fin  timestamp;
begin
    if p_desde is not null and p_hasta is not null and p_desde > p_hasta then
        raise_application_error(-20001, 'La fecha desde no puede ser posterior a la fecha hasta');
    end if;
    v_desf := f_desfase;
    v_off  := numtodsinterval(v_desf * 1440, 'minute');
    v_ini  := case when p_desde is null then null
                   else cast(trunc(p_desde) + v_desf as timestamp) end;
    v_fin  := case when p_hasta is null then null
                   else cast(trunc(p_hasta) + 1 + v_desf as timestamp) end;

    open o_cursor for
        select usuario,
               tabla,
               operacion,
               count(*)                                                as total,
               to_char(min(fecha) - v_off, 'YYYY-MM-DD HH24:MI:SS')    as primera,
               to_char(max(fecha) - v_off, 'YYYY-MM-DD HH24:MI:SS')    as ultima
          from auditoria
         where (v_ini is null or fecha >= v_ini)
           and (v_fin is null or fecha <  v_fin)
         group by usuario, tabla, operacion
         order by usuario, tabla, operacion;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_auditoria_por_usuario: ' || sqlerrm);
end r_auditoria_por_usuario;
/

-- ---------------------------------------------------------------------
-- Verificacion de compilacion (no debe listar errores)
-- ---------------------------------------------------------------------
prompt
prompt === Errores de compilacion (debe salir vacio) ===
column name format a30
column type format a12
column text format a90
select name, type, line, position, text
  from user_errors
 where name in ('R_PERSONAS_POR_TIPO', 'R_PERSONAS_NUEVAS_POR_MES', 'R_LISTADO_PERSONAS_ACTIVAS',
                'R_ACCESOS_POR_RESULTADO', 'R_DENEGADOS_POR_MOTIVO', 'R_INCIDENCIAS_POR_GRAVEDAD',
                'R_RESTRICCIONES_DURACION', 'R_ZONAS_RESUMEN', 'R_SESIONES_POR_ESTADO',
                'R_AUDITORIA_POR_USUARIO')
 order by name, sequence;

prompt
prompt === Reportes basicos ===
column object_name format a30
select object_name, status
  from user_objects
 where object_name in ('R_PERSONAS_POR_TIPO', 'R_PERSONAS_NUEVAS_POR_MES', 'R_LISTADO_PERSONAS_ACTIVAS',
                       'R_ACCESOS_POR_RESULTADO', 'R_DENEGADOS_POR_MOTIVO', 'R_INCIDENCIAS_POR_GRAVEDAD',
                       'R_RESTRICCIONES_DURACION', 'R_ZONAS_RESUMEN', 'R_SESIONES_POR_ESTADO',
                       'R_AUDITORIA_POR_USUARIO')
 order by object_name;

commit;
