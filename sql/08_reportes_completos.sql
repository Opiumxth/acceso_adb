set sqlblanklines on
set define off
set serveroutput on size unlimited
set linesize 220
set pagesize 100
whenever sqlerror continue

-- =====================================================================
-- 08_reportes_completos.sql
-- REPORTES COMPLETOS (10): programas PL/SQL con cursores, bucles, IF/CASE,
-- excepciones, registros, colecciones, BULK COLLECT, funciones,
-- procedimientos y un paquete.
-- Ejecutar como ACCESO_OWNER despues de 01 a 05:
--   docker cp sql/08_reportes_completos.sql oracle-xe:/tmp/08_reportes_completos.sql
--   docker exec -i oracle-xe sqlplus -s 'acceso_owner/"Owner#2026"@XEPDB1' @/tmp/08_reportes_completos.sql
-- Despues hay que volver a ejecutar 10_permisos.sql para otorgarlos.
--
-- Como funciona cada reporte:
--   1. una funcion de pkg_reportes recorre los datos y llena una COLECCION
--      (lista en memoria de registros);
--   2. el procedimiento r_xxx llama a la funcion y abre el REF CURSOR sobre
--      esa coleccion con TABLE().
-- No se escribe en ninguna tabla. Los roles solo ejecutan los r_xxx: el
-- paquete y las funciones sueltas no se otorgan (salvo al administrador, las
-- funciones).
--
-- Errores: -20001 entrada invalida, -20002 registro inexistente,
-- -20099 error inesperado. Fechas y horas en hora local (ZONA_HORARIA).
--
--   C01 r_ficha_estudiante                    admin, docente
--   C02 r_proyeccion_inhabilitacion           admin, docente
--   C03 r_cierre_asistencia_seccion           admin, docente
--   C04 r_indice_puntualidad                  admin, docente
--   C05 r_mapa_semanal_accesos                admin, vigilante
--   C06 r_patrones_sospechosos                admin, vigilante
--   C07 r_conciliacion_accesos_asistencias    admin, docente
--   C08 r_zonas_permitidas_ahora              admin, vigilante
--   C09 r_ocupacion_vs_aforo                  admin, vigilante
--   C10 r_resumen_ejecutivo                   admin
-- =====================================================================

-- f_indice_puntualidad
-- Que hace: puntaje de 0 a 100 de un estudiante en una seccion (presente = 1, tardanza = 0.5, falta = 0).
-- Controles: cursor explicito, bucle FOR, CASE e IF. Devuelve nulo si no hay sesiones cerradas.
create or replace function f_indice_puntualidad (
    p_id_seccion    in number,
    p_id_estudiante in number
) return number is
    cursor c_sesiones is
        select a.estado
          from sesiones s
          left join asistencias a
                 on a.id_sesion = s.id_sesion
                and a.id_estudiante = p_id_estudiante
         where s.id_seccion = p_id_seccion
           and s.estado = 'cerrada';
    v_puntos number := 0;
    v_total  number := 0;
begin
    for r in c_sesiones loop
        v_total := v_total + 1;
        case r.estado
            when 'presente' then v_puntos := v_puntos + 1;
            when 'tardanza' then v_puntos := v_puntos + 0.5;
            else null;
        end case;
    end loop;

    if v_total = 0 then
        return null;
    end if;
    return round(100 * v_puntos / v_total, 1);
end f_indice_puntualidad;
/

-- f_puede_acceder
-- Que hace: dice si una persona podria ingresar AHORA a una zona: 'permitido' o el motivo de denegacion.
-- Controles: SELECT INTO con excepciones, IF encadenados. Repite las reglas b, d y e de p_registrar_acceso (sin rostro).
create or replace function f_puede_acceder (
    p_codigo  in varchar2,
    p_id_zona in number
) return varchar2 is
    v_id_persona  personas.id_persona%type;
    v_tipo        personas.tipo%type;
    v_estado      personas.estado%type;
    v_tipo_zona   zonas.tipo%type;
    v_desde       permisos_zona.hora_desde%type;
    v_hasta       permisos_zona.hora_hasta%type;
    v_zona_horaria varchar2(60);
    v_hora_local  varchar2(5);
    v_ahora       timestamp := systimestamp;
    v_n           number;
begin
    begin
        select tipo into v_tipo_zona from zonas where id_zona = p_id_zona;
    exception
        when no_data_found then
            raise_application_error(-20002, 'La zona ' || p_id_zona || ' no existe');
    end;

    begin
        select id_persona, tipo, estado
          into v_id_persona, v_tipo, v_estado
          from personas
         where codigo = trim(p_codigo);
    exception
        when no_data_found then
            return 'codigo_inexistente';
    end;

    if v_estado <> 'activo' then
        return 'persona_inactiva';
    end if;

    select count(*)
      into v_n
      from restricciones
     where id_persona = v_id_persona
       and estado = 'vigente'
       and (fecha_fin is null or fecha_fin > sysdate);
    if v_n > 0 then
        return 'persona_restringida';
    end if;

    if v_tipo = 'visitante' then
        select count(*)
          into v_n
          from pases
         where id_visitante = v_id_persona
           and estado = 'activo'
           and v_ahora >= vigente_desde
           and v_ahora <= vigente_hasta
           and (v_tipo_zona = 'puerta' or id_zona_destino = p_id_zona);
        if v_n = 0 then
            return 'sin_pase_vigente';
        end if;
        return 'permitido';
    end if;

    v_zona_horaria := f_parametro('ZONA_HORARIA');
    v_hora_local   := to_char(systimestamp at time zone v_zona_horaria, 'HH24:MI');
    begin
        select hora_desde, hora_hasta
          into v_desde, v_hasta
          from permisos_zona
         where tipo_persona = v_tipo
           and id_zona = p_id_zona;
    exception
        when no_data_found then
            return 'zona_no_autorizada';
    end;
    if v_hora_local < v_desde or v_hora_local > v_hasta then
        return 'fuera_de_horario';
    end if;
    return 'permitido';
end f_puede_acceder;
/

-- =====================================================================
-- Paquete: un tipo de registro, una coleccion y una funcion por reporte.
-- "orden" fija el orden en que se muestran las filas.
-- =====================================================================
create or replace package pkg_reportes as

    -- C01
    type t_ficha is record (
        orden number, seccion varchar2(20), dato varchar2(40), valor varchar2(200));
    type t_fichas is table of t_ficha;
    function ficha_estudiante (p_codigo in varchar2) return t_fichas;

    -- C02
    type t_proyeccion is record (
        orden number, codigo varchar2(8), nombre varchar2(100), faltas number,
        sesiones_cerradas number, pct_faltas number, faltas_para_inhabilitar number,
        pct_si_falta_a_todas number, situacion varchar2(80));
    type t_proyecciones is table of t_proyeccion;
    function proyeccion_inhabilitacion (p_id_seccion in number, p_sesiones in number)
        return t_proyecciones;

    -- C03
    type t_cierre is record (
        orden number, codigo varchar2(8), nombre varchar2(100), sesiones_por_cerrar number,
        faltas_actuales number, faltas_nuevas number, faltas_finales number, pct_final number,
        estado_actual varchar2(12), estado_final varchar2(12), observacion varchar2(40));
    type t_cierres is table of t_cierre;
    function cierre_asistencia (p_id_seccion in number) return t_cierres;

    -- C04
    type t_puntualidad is record (
        orden number, codigo varchar2(8), nombre varchar2(100), presentes number,
        tardanzas number, faltas number, indice number, categoria varchar2(12));
    type t_puntualidades is table of t_puntualidad;
    function indice_puntualidad (p_id_seccion in number) return t_puntualidades;

    -- C05
    type t_mapa is record (
        orden number, dia varchar2(10), madrugada number, manana number, tarde number,
        noche number, total number, denegados number);
    type t_mapas is table of t_mapa;
    function mapa_semanal (p_semanas in number) return t_mapas;

    -- C06
    type t_patron is record (
        orden number, fecha_hora varchar2(16), patron varchar2(30), nivel varchar2(6),
        codigo varchar2(20), persona varchar2(100), zona varchar2(80), detalle varchar2(200));
    type t_patrones is table of t_patron;
    function patrones_sospechosos (p_dias in number) return t_patrones;

    -- C07
    type t_conciliacion is record (
        orden number, codigo varchar2(8), nombre varchar2(100), relacion varchar2(12),
        asistencia varchar2(12), primer_acceso varchar2(8), conciliacion varchar2(40));
    type t_conciliaciones is table of t_conciliacion;
    function conciliacion (p_id_sesion in number) return t_conciliaciones;

    -- C08
    type t_zona_permitida is record (
        orden number, zona varchar2(80), tipo_zona varchar2(15), puede varchar2(2),
        motivo varchar2(30), horario varchar2(40));
    type t_zonas_permitidas is table of t_zona_permitida;
    function zonas_permitidas (p_codigo in varchar2) return t_zonas_permitidas;

    -- C09
    type t_ocupacion is record (
        orden number, zona varchar2(80), tipo_zona varchar2(15), aforo number,
        personas_del_dia number, hora_pico varchar2(5), personas_hora_pico number,
        ocupacion_pct number, nivel varchar2(15));
    type t_ocupaciones is table of t_ocupacion;
    function ocupacion_vs_aforo (p_fecha in date) return t_ocupaciones;

    -- C10
    type t_indicador is record (
        orden number, area varchar2(12), indicador varchar2(60), valor varchar2(80));
    type t_indicadores is table of t_indicador;
    function resumen_ejecutivo (p_desde in date, p_hasta in date) return t_indicadores;

end pkg_reportes;
/

create or replace package body pkg_reportes as

    -- procedimiento privado: valida que la seccion exista
    procedure validar_seccion (p_id_seccion in number) is
        v_n number;
    begin
        if p_id_seccion is null then
            raise_application_error(-20001, 'La seccion es obligatoria');
        end if;
        select count(*) into v_n from secciones where id_seccion = p_id_seccion;
        if v_n = 0 then
            raise_application_error(-20002, 'La seccion ' || p_id_seccion || ' no existe');
        end if;
    end validar_seccion;

    -- funcion privada: valor entero dentro de un rango, con valor por defecto
    function entero_en_rango (
        p_valor in number, p_defecto in number, p_min in number, p_max in number,
        p_nombre in varchar2
    ) return number is
        v_valor number := nvl(p_valor, p_defecto);
    begin
        if v_valor < p_min or v_valor > p_max or v_valor <> trunc(v_valor) then
            raise_application_error(-20001,
                p_nombre || ' deben ser un entero entre ' || p_min || ' y ' || p_max);
        end if;
        return v_valor;
    end entero_en_rango;

    -- ---------------- C01 ----------------
    function ficha_estudiante (p_codigo in varchar2) return t_fichas is
        cursor c_secciones (cp_estudiante number) is
            select s.id_seccion, c.codigo as curso, s.grupo, c.nombre, i.faltas, i.estado
              from inscripciones i
              join secciones s on s.id_seccion = i.id_seccion
              join cursos c    on c.id_curso = s.id_curso
             where i.id_estudiante = cp_estudiante
             order by c.codigo, s.grupo;
        v_filas     t_fichas := t_fichas();
        v_persona   personas%rowtype;
        v_escuela   escuelas.nombre%type;
        v_ciclo     estudiantes.ciclo%type;
        v_presentes number;
        v_tardanzas number;
        v_cerradas  number;
        v_n         number;
        v_denegados number;
        v_ultimo    timestamp;
        v_off       interval day to second;
        v_seccion   varchar2(20);

        procedure agregar (p_seccion in varchar2, p_dato in varchar2, p_valor in varchar2) is
        begin
            v_filas.extend;
            v_filas(v_filas.count).orden   := v_filas.count;
            v_filas(v_filas.count).seccion := p_seccion;
            v_filas(v_filas.count).dato    := p_dato;
            v_filas(v_filas.count).valor   := p_valor;
        end agregar;
    begin
        if trim(p_codigo) is null then
            raise_application_error(-20001, 'El codigo es obligatorio');
        end if;
        begin
            select p.*
              into v_persona
              from personas p
              join estudiantes e on e.id_estudiante = p.id_persona
             where p.codigo = trim(p_codigo);
        exception
            when no_data_found then
                raise_application_error(-20002,
                    'No existe un estudiante con el codigo ' || trim(p_codigo));
        end;
        select es.nombre, e.ciclo
          into v_escuela, v_ciclo
          from estudiantes e
          join escuelas es on es.id_escuela = e.id_escuela
         where e.id_estudiante = v_persona.id_persona;

        agregar('Datos', 'Codigo', v_persona.codigo);
        agregar('Datos', 'Nombre', v_persona.nombre);
        agregar('Datos', 'DNI', substr(v_persona.dni, 1, 3) || '*****');
        agregar('Datos', 'Correo', nvl(v_persona.correo, '(sin correo)'));
        agregar('Datos', 'Estado', v_persona.estado);
        agregar('Datos', 'Escuela', v_escuela);
        agregar('Datos', 'Ciclo', to_char(v_ciclo));

        for r in c_secciones(v_persona.id_persona) loop
            v_seccion := r.curso || '-' || r.grupo;
            select count(case when a.estado = 'presente' then 1 end),
                   count(case when a.estado = 'tardanza' then 1 end)
              into v_presentes, v_tardanzas
              from asistencias a
              join sesiones s on s.id_sesion = a.id_sesion
             where s.id_seccion = r.id_seccion
               and s.estado = 'cerrada'
               and a.id_estudiante = v_persona.id_persona;
            select count(*) into v_cerradas
              from sesiones
             where id_seccion = r.id_seccion and estado = 'cerrada';

            agregar(v_seccion, 'Curso', r.nombre);
            agregar(v_seccion, 'Inscripcion', r.estado);
            agregar(v_seccion, 'Presentes / tardanzas / faltas',
                    v_presentes || ' / ' || v_tardanzas || ' / ' || r.faltas);
            if v_cerradas = 0 then
                agregar(v_seccion, 'Asistencia', 'Sin sesiones cerradas');
            else
                agregar(v_seccion, 'Asistencia',
                    round(100 * (v_presentes + v_tardanzas) / v_cerradas, 1)
                    || ' % de ' || v_cerradas || ' sesiones');
            end if;
        end loop;

        select count(*) into v_n
          from restricciones
         where id_persona = v_persona.id_persona
           and estado = 'vigente'
           and (fecha_fin is null or fecha_fin > sysdate);
        agregar('Seguridad', 'Restriccion vigente', case when v_n > 0 then 'SI' else 'No' end);

        select count(*), count(case when resultado = 'denegado' then 1 end), max(fecha_hora)
          into v_n, v_denegados, v_ultimo
          from accesos
         where id_persona = v_persona.id_persona;
        v_off := numtodsinterval(f_desfase * 1440, 'minute');
        agregar('Seguridad', 'Accesos registrados', v_n || ' (' || v_denegados || ' denegados)');
        agregar('Seguridad', 'Ultimo acceso',
                nvl(to_char(v_ultimo - v_off, 'YYYY-MM-DD HH24:MI'), 'Ninguno'));
        return v_filas;
    end ficha_estudiante;

    -- ---------------- C02 ----------------
    function proyeccion_inhabilitacion (p_id_seccion in number, p_sesiones in number)
        return t_proyecciones is
        cursor c_inscritos is
            select p.codigo, p.nombre, i.faltas, i.estado
              from inscripciones i
              join personas p on p.id_persona = i.id_estudiante
             where i.id_seccion = p_id_seccion
               and i.estado in ('activa', 'inhabilitado')
             order by i.faltas desc, p.codigo;
        v_filas     t_proyecciones := t_proyecciones();
        v_fila      t_proyeccion;
        v_sesiones  number;
        v_cerradas  number;
        v_limite    number;
        k           number;
        v_alcanza   boolean;
    begin
        validar_seccion(p_id_seccion);
        v_sesiones := entero_en_rango(p_sesiones, 4, 1, 30, 'Las sesiones futuras');
        v_limite   := f_parametro_num('LIMITE_FALTAS_PCT');
        select count(*) into v_cerradas
          from sesiones
         where id_seccion = p_id_seccion and estado = 'cerrada';

        for r in c_inscritos loop
            v_fila := null;
            v_fila.codigo            := r.codigo;
            v_fila.nombre            := r.nombre;
            v_fila.faltas            := r.faltas;
            v_fila.sesiones_cerradas := v_cerradas;
            v_fila.pct_faltas        := round(r.faltas * 100 / nullif(v_cerradas, 0), 1);
            v_fila.pct_si_falta_a_todas :=
                round((r.faltas + v_sesiones) * 100 / (v_cerradas + v_sesiones), 1);

            if r.estado = 'inhabilitado' then
                v_fila.situacion := 'ya inhabilitado';
            else
                -- agrega faltas seguidas, una por una, hasta llegar al limite
                -- (misma regla que aplica p_cerrar_sesion)
                k := 0;
                v_alcanza := false;
                while k < v_sesiones and not v_alcanza loop
                    k := k + 1;
                    v_alcanza := (r.faltas + k) * 100 / (v_cerradas + k) >= v_limite;
                end loop;

                if v_alcanza then
                    v_fila.faltas_para_inhabilitar := k;
                    v_fila.situacion := case
                        when k = 1 then 'en riesgo: la proxima falta lo inhabilita'
                        else 'se inhabilita con ' || k || ' faltas seguidas'
                    end;
                else
                    v_fila.situacion := 'no se inhabilita en las proximas '
                                        || v_sesiones || ' sesiones';
                end if;
            end if;

            v_filas.extend;
            v_fila.orden := v_filas.count;
            v_filas(v_filas.count) := v_fila;
        end loop;
        return v_filas;
    end proyeccion_inhabilitacion;

    -- ---------------- C03 ----------------
    -- vista previa: que pasaria al cerrar las sesiones ya iniciadas y abiertas
    function cierre_asistencia (p_id_seccion in number) return t_cierres is
        cursor c_inscritos is
            select i.id_estudiante, p.codigo, p.nombre, i.faltas, i.estado
              from inscripciones i
              join personas p on p.id_persona = i.id_estudiante
             where i.id_seccion = p_id_seccion
               and i.estado in ('activa', 'inhabilitado')
             order by p.codigo;
        cursor c_abiertas (cp_ahora timestamp) is
            select id_sesion
              from sesiones
             where id_seccion = p_id_seccion
               and estado <> 'cerrada'
               and hora_inicio <= cp_ahora
             order by hora_inicio, id_sesion;
        v_filas    t_cierres := t_cierres();
        v_fila     t_cierre;
        v_ahora    timestamp := systimestamp;
        v_limite   number;
        v_base     number;
        v_cerradas number;
        v_n        number;
    begin
        validar_seccion(p_id_seccion);
        v_limite := f_parametro_num('LIMITE_FALTAS_PCT');
        select count(*) into v_base
          from sesiones
         where id_seccion = p_id_seccion and estado = 'cerrada';

        for r in c_inscritos loop
            v_fila := null;
            v_fila.codigo              := r.codigo;
            v_fila.nombre              := r.nombre;
            v_fila.sesiones_por_cerrar := 0;
            v_fila.faltas_actuales     := r.faltas;
            v_fila.faltas_nuevas       := 0;
            v_fila.faltas_finales      := r.faltas;
            v_fila.estado_actual       := r.estado;
            v_fila.estado_final        := r.estado;
            v_cerradas                 := v_base;

            -- cierra las sesiones abiertas una por una, como p_cerrar_sesion
            for s in c_abiertas(v_ahora) loop
                v_fila.sesiones_por_cerrar := v_fila.sesiones_por_cerrar + 1;
                v_cerradas := v_cerradas + 1;
                if v_fila.estado_final = 'activa' then
                    select count(*) into v_n
                      from asistencias
                     where id_sesion = s.id_sesion
                       and id_estudiante = r.id_estudiante;
                    if v_n = 0 then
                        v_fila.faltas_nuevas  := v_fila.faltas_nuevas + 1;
                        v_fila.faltas_finales := v_fila.faltas_finales + 1;
                    end if;
                    if v_fila.faltas_finales * 100 / v_cerradas >= v_limite then
                        v_fila.estado_final := 'inhabilitado';
                    end if;
                end if;
            end loop;

            v_fila.pct_final := round(v_fila.faltas_finales * 100 / nullif(v_cerradas, 0), 1);
            v_fila.observacion := case
                when v_fila.estado_actual = 'inhabilitado' then 'ya inhabilitado'
                when v_fila.estado_final = 'inhabilitado'  then 'se inhabilitaria'
                when v_fila.faltas_nuevas > 0              then 'recibiria falta'
                else 'sin cambios'
            end;

            v_filas.extend;
            v_fila.orden := v_filas.count;
            v_filas(v_filas.count) := v_fila;
        end loop;
        return v_filas;
    end cierre_asistencia;

    -- ---------------- C04 ----------------
    function indice_puntualidad (p_id_seccion in number) return t_puntualidades is
        v_filas t_puntualidades := t_puntualidades();
        v_fila  t_puntualidad;
    begin
        validar_seccion(p_id_seccion);
        for r in (select i.id_estudiante, p.codigo, p.nombre
                    from inscripciones i
                    join personas p on p.id_persona = i.id_estudiante
                   where i.id_seccion = p_id_seccion
                   order by p.codigo) loop
            v_fila := null;
            v_fila.codigo := r.codigo;
            v_fila.nombre := r.nombre;
            select count(case when a.estado = 'presente' then 1 end),
                   count(case when a.estado = 'tardanza' then 1 end),
                   count(case when a.estado = 'falta' then 1 end)
              into v_fila.presentes, v_fila.tardanzas, v_fila.faltas
              from asistencias a
              join sesiones s on s.id_sesion = a.id_sesion
             where s.id_seccion = p_id_seccion
               and s.estado = 'cerrada'
               and a.id_estudiante = r.id_estudiante;

            v_fila.indice := f_indice_puntualidad(p_id_seccion, r.id_estudiante);
            if v_fila.indice is null then
                v_fila.categoria := 'sin datos';
            elsif v_fila.indice >= 85 then
                v_fila.categoria := 'puntual';
            elsif v_fila.indice >= 60 then
                v_fila.categoria := 'regular';
            else
                v_fila.categoria := 'irregular';
            end if;

            v_filas.extend;
            v_fila.orden := v_filas.count;
            v_filas(v_filas.count) := v_fila;
        end loop;
        return v_filas;
    end indice_puntualidad;

    -- ---------------- C05 ----------------
    function mapa_semanal (p_semanas in number) return t_mapas is
        -- contador por casilla: clave = dia * 10 + franja
        type t_contadores is table of pls_integer index by pls_integer;
        v_celdas    t_contadores;
        v_denegados t_contadores;
        v_filas     t_mapas := t_mapas();
        v_semanas   number;
        v_desf      number;
        v_off       interval day to second;
        v_ini       timestamp;
        v_fin       timestamp;
        v_local     date;
        v_dia       pls_integer;
        v_franja    pls_integer;
    begin
        v_semanas := entero_en_rango(p_semanas, 4, 1, 52, 'Las semanas');
        v_desf := f_desfase;
        v_off  := numtodsinterval(v_desf * 1440, 'minute');
        v_ini  := cast(trunc(sysdate - v_desf) - 7 * v_semanas + 1 + v_desf as timestamp);
        v_fin  := cast(trunc(sysdate - v_desf) + 1 + v_desf as timestamp);

        for d in 1 .. 7 loop
            v_denegados(d) := 0;
            for f in 1 .. 4 loop
                v_celdas(d * 10 + f) := 0;
            end loop;
        end loop;

        for r in (select fecha_hora, resultado
                    from accesos
                   where fecha_hora >= v_ini and fecha_hora < v_fin) loop
            v_local := cast(r.fecha_hora - v_off as date);
            -- 1 = lunes ... 7 = domingo (no depende del idioma de la sesion)
            v_dia := trunc(v_local) - trunc(v_local, 'IW') + 1;
            v_franja := case
                when to_number(to_char(v_local, 'HH24')) < 6  then 1
                when to_number(to_char(v_local, 'HH24')) < 12 then 2
                when to_number(to_char(v_local, 'HH24')) < 18 then 3
                else 4
            end;
            v_celdas(v_dia * 10 + v_franja) := v_celdas(v_dia * 10 + v_franja) + 1;
            if r.resultado = 'denegado' then
                v_denegados(v_dia) := v_denegados(v_dia) + 1;
            end if;
        end loop;

        for d in 1 .. 7 loop
            v_filas.extend;
            v_filas(d).orden := d;
            v_filas(d).dia := case d
                when 1 then 'Lunes'   when 2 then 'Martes' when 3 then 'Miercoles'
                when 4 then 'Jueves'  when 5 then 'Viernes' when 6 then 'Sabado'
                else 'Domingo'
            end;
            v_filas(d).madrugada := v_celdas(d * 10 + 1);
            v_filas(d).manana    := v_celdas(d * 10 + 2);
            v_filas(d).tarde     := v_celdas(d * 10 + 3);
            v_filas(d).noche     := v_celdas(d * 10 + 4);
            v_filas(d).total     := v_celdas(d * 10 + 1) + v_celdas(d * 10 + 2)
                                    + v_celdas(d * 10 + 3) + v_celdas(d * 10 + 4);
            v_filas(d).denegados := v_denegados(d);
        end loop;
        return v_filas;
    end mapa_semanal;

    -- ---------------- C06 ----------------
    function patrones_sospechosos (p_dias in number) return t_patrones is
        cursor c_accesos (cp_desde timestamp) is
            select a.codigo_leido, a.id_persona, a.fecha_hora, a.resultado, a.motivo,
                   z.id_zona, z.nombre as zona
              from accesos a
              join puntos_control pc on pc.id_punto = a.id_punto
              join zonas z           on z.id_zona = pc.id_zona
             where a.fecha_hora >= cp_desde
             order by a.codigo_leido, a.fecha_hora, a.id_acceso;
        type t_horas is table of timestamp index by pls_integer;
        v_negados   t_horas;          -- denegados recientes del codigo actual
        v_primero   pls_integer := 1;
        v_ultimo    pls_integer := 0;
        v_fila      c_accesos%rowtype;
        v_anterior  c_accesos%rowtype;
        v_filas     t_patrones := t_patrones();
        v_dias      number;
        v_intentos  number;
        v_minutos   number;
        v_desf      number;
        v_off       interval day to second;

        function nombre_de (p_id_persona in number) return varchar2 is
            v_nombre personas.nombre%type;
        begin
            select nombre into v_nombre from personas where id_persona = p_id_persona;
            return v_nombre;
        exception
            when no_data_found then
                return 'No registrado';
        end nombre_de;

        procedure agregar (p_patron in varchar2, p_nivel in varchar2, p_detalle in varchar2) is
            n pls_integer;
        begin
            v_filas.extend;
            n := v_filas.count;
            v_filas(n).orden      := n;
            v_filas(n).fecha_hora := to_char(v_fila.fecha_hora - v_off, 'YYYY-MM-DD HH24:MI');
            v_filas(n).patron     := p_patron;
            v_filas(n).nivel      := p_nivel;
            v_filas(n).codigo     := v_fila.codigo_leido;
            v_filas(n).persona    := nombre_de(v_fila.id_persona);
            v_filas(n).zona       := v_fila.zona;
            v_filas(n).detalle    := p_detalle;
        end agregar;
    begin
        v_dias     := entero_en_rango(p_dias, 14, 1, 90, 'Los dias');
        v_intentos := f_parametro_num('INTENTOS_PARA_INCIDENCIA');
        v_minutos  := f_parametro_num('MIN_VENTANA_INTENTOS');
        v_desf     := f_desfase;
        v_off      := numtodsinterval(v_desf * 1440, 'minute');

        open c_accesos(cast(trunc(sysdate - v_desf) - v_dias + v_desf as timestamp));
        loop
            fetch c_accesos into v_fila;
            exit when c_accesos%notfound;

            -- al cambiar de codigo se olvidan los intentos del anterior
            if v_anterior.codigo_leido is null
               or v_anterior.codigo_leido <> v_fila.codigo_leido then
                v_negados.delete;
                v_primero := 1;
                v_ultimo  := 0;
            -- patron 1: el mismo QR permitido en dos zonas en menos de un minuto
            elsif v_fila.resultado = 'permitido' and v_anterior.resultado = 'permitido'
                  and v_fila.id_zona <> v_anterior.id_zona
                  and v_fila.fecha_hora <= v_anterior.fecha_hora + interval '1' minute then
                agregar('dos_zonas_a_la_vez', 'alto',
                        'Tambien ingreso a ' || v_anterior.zona
                        || ' menos de un minuto antes: posible QR copiado');
            end if;

            if v_fila.resultado = 'denegado' then
                -- patron 2: varios rechazos seguidos dentro de la ventana
                v_ultimo := v_ultimo + 1;
                v_negados(v_ultimo) := v_fila.fecha_hora;
                while v_negados(v_primero)
                      < v_fila.fecha_hora - numtodsinterval(v_minutos, 'minute') loop
                    v_primero := v_primero + 1;
                end loop;
                if v_ultimo - v_primero + 1 = v_intentos then
                    agregar('intentos_reiterados', 'medio',
                            v_intentos || ' rechazos en ' || v_minutos || ' minutos o menos');
                end if;

                -- patron 3: motivos que ameritan revision
                case v_fila.motivo
                    when 'rostro_no_coincide' then
                        agregar('rostro_no_coincide', 'alto',
                                'El rostro no corresponde al QR: posible prestamo');
                    when 'persona_restringida' then
                        agregar('persona_restringida', 'alto',
                                'Persona con restriccion vigente intento ingresar');
                    else
                        null;
                end case;
            end if;

            v_anterior := v_fila;
        end loop;
        close c_accesos;
        return v_filas;
    exception
        when others then
            if c_accesos%isopen then
                close c_accesos;
            end if;
            raise;
    end patrones_sospechosos;

    -- ---------------- C07 ----------------
    function conciliacion (p_id_sesion in number) return t_conciliaciones is
        v_filas    t_conciliaciones := t_conciliaciones();
        v_seccion  secciones%rowtype;
        v_inicio   sesiones.hora_inicio%type;
        v_fin      sesiones.hora_fin%type;
        v_desde    timestamp;
        v_acceso   timestamp;
        v_off      interval day to second;

        procedure agregar (
            p_codigo in varchar2, p_nombre in varchar2, p_relacion in varchar2,
            p_asistencia in varchar2, p_acceso in timestamp, p_resultado in varchar2
        ) is
            n pls_integer;
        begin
            v_filas.extend;
            n := v_filas.count;
            v_filas(n).orden         := n;
            v_filas(n).codigo        := p_codigo;
            v_filas(n).nombre        := p_nombre;
            v_filas(n).relacion      := p_relacion;
            v_filas(n).asistencia    := p_asistencia;
            v_filas(n).primer_acceso := to_char(p_acceso - v_off, 'HH24:MI:SS');
            v_filas(n).conciliacion  := p_resultado;
        end agregar;
    begin
        if p_id_sesion is null then
            raise_application_error(-20001, 'La sesion es obligatoria');
        end if;
        begin
            select sec.*
              into v_seccion
              from secciones sec
             where sec.id_seccion = (select id_seccion from sesiones
                                      where id_sesion = p_id_sesion);
            select hora_inicio, hora_fin
              into v_inicio, v_fin
              from sesiones
             where id_sesion = p_id_sesion;
        exception
            when no_data_found then
                raise_application_error(-20002, 'La sesion ' || p_id_sesion || ' no existe');
        end;
        v_desde := v_inicio - interval '10' minute;
        v_off   := numtodsinterval(f_desfase * 1440, 'minute');

        -- primera pasada: cada inscrito, con su asistencia y su ingreso al aula
        for r in (select i.id_estudiante, p.codigo, p.nombre, a.estado
                    from inscripciones i
                    join personas p on p.id_persona = i.id_estudiante
                    left join asistencias a on a.id_sesion = p_id_sesion
                                           and a.id_estudiante = i.id_estudiante
                   where i.id_seccion = v_seccion.id_seccion
                   order by p.codigo) loop
            select min(a.fecha_hora)
              into v_acceso
              from accesos a
              join puntos_control pc on pc.id_punto = a.id_punto
             where a.id_persona = r.id_estudiante
               and a.resultado = 'permitido'
               and pc.id_zona = v_seccion.id_aula
               and a.fecha_hora between v_desde and v_fin;

            agregar(r.codigo, r.nombre, 'inscrito', nvl(r.estado, 'sin registro'), v_acceso,
                case
                    when r.estado in ('presente', 'tardanza') and v_acceso is not null
                        then 'coincide'
                    when r.estado in ('presente', 'tardanza')
                        then 'REVISAR: asistencia sin acceso'
                    when r.estado = 'falta' and v_acceso is not null
                        then 'REVISAR: falta pero entro al aula'
                    when r.estado = 'falta'
                        then 'coincide'
                    when v_acceso is not null
                        then 'REVISAR: entro sin asistencia'
                    else 'sin registro ni acceso'
                end);
        end loop;

        -- segunda pasada: quienes entraron al aula sin estar inscritos
        for r in (select p.codigo, p.nombre, min(a.fecha_hora) as primero
                    from accesos a
                    join puntos_control pc on pc.id_punto = a.id_punto
                    join personas p        on p.id_persona = a.id_persona
                   where a.resultado = 'permitido'
                     and pc.id_zona = v_seccion.id_aula
                     and a.fecha_hora between v_desde and v_fin
                     and a.id_persona <> v_seccion.id_docente
                     and not exists (select 1 from inscripciones i
                                      where i.id_seccion = v_seccion.id_seccion
                                        and i.id_estudiante = a.id_persona)
                   group by p.codigo, p.nombre
                   order by p.codigo) loop
            agregar(r.codigo, r.nombre, 'no inscrito', '-', r.primero,
                    'REVISAR: ingreso de no inscrito');
        end loop;
        return v_filas;
    end conciliacion;

    -- ---------------- C08 ----------------
    function zonas_permitidas (p_codigo in varchar2) return t_zonas_permitidas is
        v_filas      t_zonas_permitidas := t_zonas_permitidas();
        v_id_persona personas.id_persona%type;
        v_tipo       personas.tipo%type;
        v_resultado  varchar2(30);
        v_horario    varchar2(40);
        v_n          pls_integer;
    begin
        if trim(p_codigo) is null then
            raise_application_error(-20001, 'El codigo es obligatorio');
        end if;
        begin
            select id_persona, tipo into v_id_persona, v_tipo
              from personas
             where codigo = trim(p_codigo);
        exception
            when no_data_found then
                raise_application_error(-20002,
                    'No existe una persona con el codigo ' || trim(p_codigo));
        end;

        for z in (select id_zona, nombre, tipo from zonas order by id_zona) loop
            v_resultado := f_puede_acceder(p_codigo, z.id_zona);

            if v_tipo = 'visitante' then
                v_horario := 'segun su pase';
            else
                begin
                    select hora_desde || ' a ' || hora_hasta
                      into v_horario
                      from permisos_zona
                     where tipo_persona = v_tipo and id_zona = z.id_zona;
                exception
                    when no_data_found then
                        v_horario := '-';
                end;
            end if;

            v_filas.extend;
            v_n := v_filas.count;
            v_filas(v_n).orden     := v_n;
            v_filas(v_n).zona      := z.nombre;
            v_filas(v_n).tipo_zona := z.tipo;
            v_filas(v_n).puede     := case when v_resultado = 'permitido' then 'SI' else 'NO' end;
            v_filas(v_n).motivo    := case when v_resultado = 'permitido' then '-'
                                           else v_resultado end;
            v_filas(v_n).horario   := v_horario;
        end loop;
        return v_filas;
    end zonas_permitidas;

    -- ---------------- C09 ----------------
    -- aproximacion: personas distintas que INGRESARON en cada hora (no mide
    -- cuanto tiempo se quedaron)
    function ocupacion_vs_aforo (p_fecha in date) return t_ocupaciones is
        cursor c_zonas is
            select id_zona, nombre, tipo, aforo
              from zonas
             where aforo is not null
             order by id_zona;
        v_filas t_ocupaciones := t_ocupaciones();
        v_fila  t_ocupacion;
        v_desf  number;
        v_off   interval day to second;
        v_dia   date;
        v_ini   timestamp;
        v_fin   timestamp;
    begin
        v_desf := f_desfase;
        v_off  := numtodsinterval(v_desf * 1440, 'minute');
        v_dia  := nvl(trunc(p_fecha), trunc(sysdate - v_desf));
        v_ini  := cast(v_dia + v_desf as timestamp);
        v_fin  := cast(v_dia + 1 + v_desf as timestamp);

        for z in c_zonas loop
            v_fila := null;
            v_fila.zona               := z.nombre;
            v_fila.tipo_zona          := z.tipo;
            v_fila.aforo              := z.aforo;
            v_fila.hora_pico          := '-';
            v_fila.personas_hora_pico := 0;

            select count(distinct a.id_persona)
              into v_fila.personas_del_dia
              from accesos a
              join puntos_control pc on pc.id_punto = a.id_punto
             where pc.id_zona = z.id_zona
               and pc.sentido <> 'salida'
               and a.resultado = 'permitido'
               and a.fecha_hora >= v_ini and a.fecha_hora < v_fin;

            for h in (select hora, count(distinct id_persona) as personas
                        from (select to_char(a.fecha_hora - v_off, 'HH24') as hora,
                                     a.id_persona
                                from accesos a
                                join puntos_control pc on pc.id_punto = a.id_punto
                               where pc.id_zona = z.id_zona
                                 and pc.sentido <> 'salida'
                                 and a.resultado = 'permitido'
                                 and a.fecha_hora >= v_ini and a.fecha_hora < v_fin)
                       group by hora
                       order by hora) loop
                if h.personas > v_fila.personas_hora_pico then
                    v_fila.personas_hora_pico := h.personas;
                    v_fila.hora_pico := h.hora || ':00';
                end if;
            end loop;

            v_fila.ocupacion_pct := round(100 * v_fila.personas_hora_pico / z.aforo, 1);
            v_fila.nivel := case
                when v_fila.personas_hora_pico = 0 then 'sin actividad'
                when v_fila.ocupacion_pct > 100    then 'excede el aforo'
                when v_fila.ocupacion_pct >= 80    then 'alto'
                else 'normal'
            end;

            v_filas.extend;
            v_fila.orden := v_filas.count;
            v_filas(v_filas.count) := v_fila;
        end loop;
        return v_filas;
    end ocupacion_vs_aforo;

    -- ---------------- C10 ----------------
    function resumen_ejecutivo (p_desde in date, p_hasta in date) return t_indicadores is
        type t_registro is record (
            resultado accesos.resultado%type,
            motivo    accesos.motivo%type,
            hora      varchar2(2),
            persona   accesos.id_persona%type);
        type t_registros is table of t_registro;
        type t_por_texto  is table of pls_integer index by varchar2(40);
        type t_por_numero is table of pls_integer index by pls_integer;
        v_accesos    t_registros;
        v_motivos    t_por_texto;
        v_horas      t_por_texto;
        v_personas   t_por_numero;
        v_filas      t_indicadores := t_indicadores();
        v_permitidos pls_integer := 0;
        v_denegados  pls_integer := 0;
        v_clave      varchar2(40);
        v_motivo_top varchar2(60) := 'ninguno';
        v_hora_top   varchar2(60) := 'ninguna';
        v_mayor      pls_integer;
        v_n          number;
        v_n2         number;
        v_n3         number;
        v_desf       number;
        v_off        interval day to second;
        v_ini        timestamp;
        v_fin        timestamp;
        v_ahora      timestamp := systimestamp;

        procedure agregar (p_area in varchar2, p_indicador in varchar2, p_valor in varchar2) is
            n pls_integer;
        begin
            v_filas.extend;
            n := v_filas.count;
            v_filas(n).orden     := n;
            v_filas(n).area      := p_area;
            v_filas(n).indicador := p_indicador;
            v_filas(n).valor     := p_valor;
        end agregar;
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

        -- BULK COLLECT: trae todos los accesos del periodo de una sola vez
        select resultado, motivo, to_char(fecha_hora - v_off, 'HH24'), id_persona
          bulk collect into v_accesos
          from accesos
         where (v_ini is null or fecha_hora >= v_ini)
           and (v_fin is null or fecha_hora <  v_fin);

        -- arreglos asociativos como contadores
        for i in 1 .. v_accesos.count loop
            if v_accesos(i).resultado = 'permitido' then
                v_permitidos := v_permitidos + 1;
            else
                v_denegados := v_denegados + 1;
                v_clave := v_accesos(i).motivo;
                if v_motivos.exists(v_clave) then
                    v_motivos(v_clave) := v_motivos(v_clave) + 1;
                else
                    v_motivos(v_clave) := 1;
                end if;
            end if;
            v_clave := v_accesos(i).hora;
            if v_horas.exists(v_clave) then
                v_horas(v_clave) := v_horas(v_clave) + 1;
            else
                v_horas(v_clave) := 1;
            end if;
            if v_accesos(i).persona is not null then
                v_personas(v_accesos(i).persona) := 1;
            end if;
        end loop;

        -- recorre los arreglos para hallar el mayor
        v_mayor := 0;
        v_clave := v_motivos.first;
        while v_clave is not null loop
            if v_motivos(v_clave) > v_mayor then
                v_mayor := v_motivos(v_clave);
                v_motivo_top := v_clave || ' (' || v_mayor || ')';
            end if;
            v_clave := v_motivos.next(v_clave);
        end loop;
        v_mayor := 0;
        v_clave := v_horas.first;
        while v_clave is not null loop
            if v_horas(v_clave) > v_mayor then
                v_mayor := v_horas(v_clave);
                v_hora_top := v_clave || ':00 (' || v_mayor || ' accesos)';
            end if;
            v_clave := v_horas.next(v_clave);
        end loop;

        agregar('Accesos', 'Total de lecturas', v_accesos.count);
        agregar('Accesos', 'Permitidos', v_permitidos);
        agregar('Accesos', 'Denegados', v_denegados);
        agregar('Accesos', 'Porcentaje de denegados',
                case when v_accesos.count = 0 then 'sin datos'
                     else round(100 * v_denegados / v_accesos.count, 1) || ' %' end);
        agregar('Accesos', 'Personas registradas distintas', v_personas.count);
        agregar('Accesos', 'Motivo de denegacion mas frecuente', v_motivo_top);
        agregar('Accesos', 'Hora con mas lecturas', v_hora_top);

        select count(*),
               count(case when estado <> 'resuelta' then 1 end),
               count(case when gravedad = 'alta' then 1 end)
          into v_n, v_n2, v_n3
          from incidencias
         where (v_ini is null or fecha_hora >= v_ini)
           and (v_fin is null or fecha_hora <  v_fin);
        agregar('Incidencias', 'Registradas en el periodo', v_n);
        agregar('Incidencias', 'Sin resolver', v_n2);
        agregar('Incidencias', 'De gravedad alta', v_n3);

        select count(distinct s.id_sesion),
               count(case when a.estado in ('presente', 'tardanza') then 1 end),
               count(a.id_estudiante)
          into v_n, v_n2, v_n3
          from sesiones s
          left join asistencias a on a.id_sesion = s.id_sesion
         where s.estado = 'cerrada'
           and (v_ini is null or s.hora_inicio >= v_ini)
           and (v_fin is null or s.hora_inicio <  v_fin);
        agregar('Academico', 'Sesiones cerradas en el periodo', v_n);
        agregar('Academico', 'Asistencia promedio',
                case when v_n3 = 0 then 'sin datos'
                     else round(100 * v_n2 / v_n3, 1) || ' %' end);

        select count(*) into v_n
          from inscripciones where estado = 'inhabilitado';
        agregar('Academico', 'Inscripciones inhabilitadas (hoy)', v_n);

        select count(*) into v_n
          from restricciones
         where estado = 'vigente' and (fecha_fin is null or fecha_fin > sysdate);
        agregar('Seguridad', 'Restricciones vigentes (hoy)', v_n);
        select count(*) into v_n
          from pases
         where estado = 'activo' and v_ahora between vigente_desde and vigente_hasta;
        agregar('Seguridad', 'Pases vigentes (ahora)', v_n);
        return v_filas;
    end resumen_ejecutivo;

end pkg_reportes;
/

-- =====================================================================
-- Un procedimiento r_ por reporte: llama al paquete y abre el cursor
-- =====================================================================

-- C01 r_ficha_estudiante
-- Que hace: ficha de un estudiante: datos, asistencia en cada seccion y situacion de seguridad.
-- Controles: cursor explicito con parametro, FOR, registro %ROWTYPE, IF y excepciones.
create or replace procedure r_ficha_estudiante (
    p_codigo in  varchar2,
    o_cursor out sys_refcursor
) is
    v_filas pkg_reportes.t_fichas;
begin
    v_filas := pkg_reportes.ficha_estudiante(p_codigo);
    open o_cursor for
        select seccion, dato, valor from table(v_filas) order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_ficha_estudiante: ' || sqlerrm);
end r_ficha_estudiante;
/

-- C02 r_proyeccion_inhabilitacion
-- Que hace: cuantas faltas seguidas mas aguanta cada estudiante antes de quedar inhabilitado.
-- Controles: cursor explicito, bucle WHILE, IF/CASE y la misma regla de p_cerrar_sesion.
create or replace procedure r_proyeccion_inhabilitacion (
    p_id_seccion in  number,
    p_sesiones   in  number,
    o_cursor     out sys_refcursor
) is
    v_filas pkg_reportes.t_proyecciones;
begin
    v_filas := pkg_reportes.proyeccion_inhabilitacion(p_id_seccion, p_sesiones);
    open o_cursor for
        select codigo, nombre, faltas, sesiones_cerradas, pct_faltas,
               faltas_para_inhabilitar, pct_si_falta_a_todas, situacion
          from table(v_filas)
         order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_proyeccion_inhabilitacion: ' || sqlerrm);
end r_proyeccion_inhabilitacion;
/

-- C03 r_cierre_asistencia_seccion
-- Que hace: vista previa de lo que pasaria al cerrar las sesiones abiertas de una seccion (no cambia datos).
-- Controles: dos cursores explicitos en bucles anidados, IF y CASE.
create or replace procedure r_cierre_asistencia_seccion (
    p_id_seccion in  number,
    o_cursor     out sys_refcursor
) is
    v_filas pkg_reportes.t_cierres;
begin
    v_filas := pkg_reportes.cierre_asistencia(p_id_seccion);
    open o_cursor for
        select codigo, nombre, sesiones_por_cerrar, faltas_actuales, faltas_nuevas,
               faltas_finales, pct_final, estado_actual, estado_final, observacion
          from table(v_filas)
         order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_cierre_asistencia_seccion: ' || sqlerrm);
end r_cierre_asistencia_seccion;
/

-- C04 r_indice_puntualidad
-- Que hace: ranking de puntualidad de una seccion con un indice de 0 a 100 y su categoria.
-- Controles: bucle FOR, funcion f_indice_puntualidad, IF/ELSIF; el puesto sale de RANK().
create or replace procedure r_indice_puntualidad (
    p_id_seccion in  number,
    o_cursor     out sys_refcursor
) is
    v_filas pkg_reportes.t_puntualidades;
begin
    v_filas := pkg_reportes.indice_puntualidad(p_id_seccion);
    open o_cursor for
        select rank() over (order by indice desc nulls last) as puesto,
               codigo, nombre, presentes, tardanzas, faltas, indice, categoria
          from table(v_filas)
         order by puesto, codigo;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_indice_puntualidad: ' || sqlerrm);
end r_indice_puntualidad;
/

-- C05 r_mapa_semanal_accesos
-- Que hace: tabla de accesos por dia de la semana y franja horaria en las ultimas N semanas.
-- Controles: arreglos asociativos como contadores, bucles FOR anidados y CASE.
create or replace procedure r_mapa_semanal_accesos (
    p_semanas in  number,
    o_cursor  out sys_refcursor
) is
    v_filas pkg_reportes.t_mapas;
begin
    v_filas := pkg_reportes.mapa_semanal(p_semanas);
    open o_cursor for
        select dia, madrugada, manana, tarde, noche, total, denegados
          from table(v_filas)
         order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_mapa_semanal_accesos: ' || sqlerrm);
end r_mapa_semanal_accesos;
/

-- C06 r_patrones_sospechosos
-- Que hace: detecta QR usado en dos zonas a la vez, rechazos reiterados, rostro distinto y restringidos.
-- Controles: cursor OPEN/FETCH/CLOSE, arreglo de horas, WHILE, CASE y excepcion NO_DATA_FOUND.
create or replace procedure r_patrones_sospechosos (
    p_dias   in  number,
    o_cursor out sys_refcursor
) is
    v_filas pkg_reportes.t_patrones;
begin
    v_filas := pkg_reportes.patrones_sospechosos(p_dias);
    open o_cursor for
        select fecha_hora, patron, nivel, codigo, persona, zona, detalle
          from table(v_filas)
         order by fecha_hora desc, orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_patrones_sospechosos: ' || sqlerrm);
end r_patrones_sospechosos;
/

-- C07 r_conciliacion_accesos_asistencias
-- Que hace: compara, para una sesion, la asistencia registrada con los ingresos reales al aula.
-- Controles: dos pasadas con bucles FOR, procedimiento local, CASE y excepciones.
create or replace procedure r_conciliacion_accesos_asistencias (
    p_id_sesion in  number,
    o_cursor    out sys_refcursor
) is
    v_filas pkg_reportes.t_conciliaciones;
begin
    v_filas := pkg_reportes.conciliacion(p_id_sesion);
    open o_cursor for
        select codigo, nombre, relacion, asistencia, primer_acceso, conciliacion
          from table(v_filas)
         order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_conciliacion_accesos_asistencias: ' || sqlerrm);
end r_conciliacion_accesos_asistencias;
/

-- C08 r_zonas_permitidas_ahora
-- Que hace: para una persona, a que zonas puede entrar en este momento y por que no a las demas.
-- Controles: bucle FOR, funcion f_puede_acceder, IF y excepciones (no verifica el rostro).
create or replace procedure r_zonas_permitidas_ahora (
    p_codigo in  varchar2,
    o_cursor out sys_refcursor
) is
    v_filas pkg_reportes.t_zonas_permitidas;
begin
    v_filas := pkg_reportes.zonas_permitidas(p_codigo);
    open o_cursor for
        select zona, tipo_zona, puede, motivo, horario
          from table(v_filas)
         order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_zonas_permitidas_ahora: ' || sqlerrm);
end r_zonas_permitidas_ahora;
/

-- C09 r_ocupacion_vs_aforo
-- Que hace: para un dia, la hora con mas ingresos de cada zona comparada con su aforo (es una aproximacion).
-- Controles: cursor explicito, bucle anidado para hallar el maximo, IF y CASE.
create or replace procedure r_ocupacion_vs_aforo (
    p_fecha  in  date,
    o_cursor out sys_refcursor
) is
    v_filas pkg_reportes.t_ocupaciones;
begin
    v_filas := pkg_reportes.ocupacion_vs_aforo(p_fecha);
    open o_cursor for
        select zona, tipo_zona, aforo, personas_del_dia, hora_pico, personas_hora_pico,
               ocupacion_pct, nivel
          from table(v_filas)
         order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_ocupacion_vs_aforo: ' || sqlerrm);
end r_ocupacion_vs_aforo;
/

-- C10 r_resumen_ejecutivo
-- Que hace: indicadores de accesos, incidencias, academicos y de seguridad para un periodo.
-- Controles: BULK COLLECT, arreglos asociativos, FOR, WHILE con FIRST/NEXT y procedimiento local.
create or replace procedure r_resumen_ejecutivo (
    p_desde  in  date,
    p_hasta  in  date,
    o_cursor out sys_refcursor
) is
    v_filas pkg_reportes.t_indicadores;
begin
    v_filas := pkg_reportes.resumen_ejecutivo(p_desde, p_hasta);
    open o_cursor for
        select area, indicador, valor from table(v_filas) order by orden;
exception
    when others then
        if sqlcode between -20999 and -20000 then
            raise;
        end if;
        raise_application_error(-20099, 'r_resumen_ejecutivo: ' || sqlerrm);
end r_resumen_ejecutivo;
/

-- ---------------------------------------------------------------------
-- Verificacion
-- ---------------------------------------------------------------------
prompt
prompt === Errores de compilacion (debe salir vacio) ===
column name format a36
column type format a14
column text format a90
select name, type, line, position, text
  from user_errors
 order by name, type, sequence;

prompt
prompt === Reportes completos ===
column object_name format a38
column object_type format a14
select object_name, object_type, status
  from user_objects
 where object_name in ('PKG_REPORTES', 'F_INDICE_PUNTUALIDAD', 'F_PUEDE_ACCEDER',
       'R_FICHA_ESTUDIANTE', 'R_PROYECCION_INHABILITACION', 'R_CIERRE_ASISTENCIA_SECCION',
       'R_INDICE_PUNTUALIDAD', 'R_MAPA_SEMANAL_ACCESOS', 'R_PATRONES_SOSPECHOSOS',
       'R_CONCILIACION_ACCESOS_ASISTENCIAS', 'R_ZONAS_PERMITIDAS_AHORA',
       'R_OCUPACION_VS_AFORO', 'R_RESUMEN_EJECUTIVO')
 order by object_name, object_type;

commit;
