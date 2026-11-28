set sqlblanklines on
set define off
set serveroutput on size unlimited
whenever sqlerror exit failure rollback

-- =====================================================================
-- 99_reset.sql
-- Borra TODAS las vistas y tablas del esquema ACCESO_OWNER (con sus datos,
-- constraints, indices y secuencias de identity), incluidas las de control y
-- las temporales de 09. Ejecutar como ACCESO_OWNER. Despues se vuelve a
-- cargar desde 01.
--
-- No borra procedimientos ni los permisos EXECUTE de los roles. Los triggers
-- se eliminan junto con sus tablas: despues de recargar 01 y 02 hay que
-- volver a ejecutar 05_triggers.sql y 09_control.sql. Los scripts 03, 04, 07,
-- 08 y 10 se pueden repetir sin problema.
-- Orden de recarga: 01, 02, 03, 04, 05, 07, 08, 09 y al final 10.
-- =====================================================================
begin
    for v in (select view_name
                from user_views
               order by view_name) loop
        execute immediate 'drop view "' || v.view_name || '"';
        dbms_output.put_line('Vista borrada: ' || v.view_name);
    end loop;
    for t in (select table_name
                from user_tables
               order by table_name) loop
        execute immediate 'drop table "' || t.table_name || '" cascade constraints purge';
        dbms_output.put_line('Tabla borrada: ' || t.table_name);
    end loop;
end;
/

select count(*) as tablas_restantes from user_tables;
select count(*) as vistas_restantes from user_views;

commit;
