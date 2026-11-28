#!/usr/bin/env bash
# Carga la base de datos con sqlplus: scripts 00 a 10 en orden numerico.
#
#   deploy/cargar_base.sh                  carga una base vacia
#   deploy/cargar_base.sh --reiniciar      BORRA las tablas y vuelve a cargar
#   deploy/cargar_base.sh --reiniciar --si sin preguntar
#   deploy/cargar_base.sh --reiniciar --demo   y genera datos para los reportes de control
#   deploy/cargar_base.sh --claves         solo pone a los usuarios las claves de .env (no toca datos)
#
# Lee la configuracion de .env (o del archivo indicado en ENV_FILE); las
# variables ya definidas en el entorno tienen prioridad.
#   ORACLE_DSN             host:puerto/SERVICIO (XEPDB1 local, FREEPDB1 en el servidor)
#   CONTENEDOR_ORACLE      contenedor donde esta sqlplus; "ninguno" usa el sqlplus instalado
#   ORACLE_SYSTEM_PASSWORD, ORACLE_OWNER_PASSWORD, DB_PASSWORD_<ROL>
# Despues de 00_admin.sql pone a los usuarios las claves de .env.
set -euo pipefail

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ENV_FILE=${ENV_FILE:-$RAIZ/.env}

error() { echo "ERROR: $*" >&2; exit 1; }

# valor de una variable: primero el entorno, luego el archivo .env
leer() {
    local nombre=$1 valor
    if [[ -n ${!nombre+definida} ]]; then
        printf '%s' "${!nombre}"
        return
    fi
    [[ -f $ENV_FILE ]] || return 0
    valor=$(sed -n "s/^[[:space:]]*${nombre}[[:space:]]*=//p" "$ENV_FILE" | head -n 1 | tr -d '\r')
    valor="${valor#"${valor%%[![:space:]]*}"}"
    valor="${valor%"${valor##*[![:space:]]}"}"
    if [[ ${#valor} -ge 2 && ( ( $valor == \"*\" ) || ( $valor == \'*\' ) ) ]]; then
        valor=${valor:1:${#valor}-2}
    fi
    printf '%s' "$valor"
}

REINICIAR=0 SIN_PREGUNTAR=0 DEMO=0 SOLO_CLAVES=0
for opcion in "$@"; do
    case $opcion in
        --reiniciar) REINICIAR=1 ;;
        --si)        SIN_PREGUNTAR=1 ;;
        --demo)      DEMO=1 ;;
        --claves)    SOLO_CLAVES=1 ;;
        -h|--help)   sed -n '2,15p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *)           error "opcion desconocida: $opcion (use --help)" ;;
    esac
done

ENTORNO=$(leer PANEL_ENTORNO); ENTORNO=${ENTORNO:-local}
DSN=$(leer ORACLE_DSN);        DSN=${DSN:-localhost:1521/XEPDB1}
SERVICIO=${DSN##*/}
CONTENEDOR=$(leer CONTENEDOR_ORACLE)
if [[ -z $CONTENEDOR ]]; then
    [[ $SERVICIO == FREEPDB1 ]] && CONTENEDOR=oracle-free || CONTENEDOR=oracle-xe
fi

# ---- claves ----------------------------------------------------------
declare -A CLAVE
CLAVE[system]=$(leer ORACLE_SYSTEM_PASSWORD)
CLAVE[acceso_owner]=$(leer ORACLE_OWNER_PASSWORD)
for rol in admin docente vigilante punto; do
    CLAVE[u_$rol]=$(leer "DB_PASSWORD_${rol^^}")
done

if [[ $ENTORNO == produccion ]]; then
    for usuario in "${!CLAVE[@]}"; do
        case ${CLAVE[$usuario]} in
            ""|*CAMBIAR*|admin123|"Owner#2026"|"Admin#2026"|"Docente#2026"|"Vigil#2026"|"Punto#2026")
                error "produccion: ponga en .env una clave propia para el usuario $usuario" ;;
        esac
    done
    for rol in ADMIN VIGILANTE DOCENTE; do
        case $(leer "PANEL_PASSWORD_$rol") in
            ""|*CAMBIAR*|"PanelAdmin#2026"|"PanelVigil#2026"|"PanelDocente#2026")
                error "produccion: ponga en .env una clave propia en PANEL_PASSWORD_$rol" ;;
        esac
    done
else
    # en la computadora de desarrollo valen las claves de demostracion
    CLAVE[system]=${CLAVE[system]:-admin123}
    CLAVE[acceso_owner]=${CLAVE[acceso_owner]:-Owner#2026}
fi
for usuario in "${!CLAVE[@]}"; do
    [[ ${CLAVE[$usuario]} != *\"* ]] || error "la clave de $usuario no puede contener comillas"
done

# ---- sqlplus ---------------------------------------------------------
SALIDAS=$(mktemp -d)
trap 'rm -rf "$SALIDAS"' EXIT

if [[ $CONTENEDOR == ninguno ]]; then
    command -v sqlplus >/dev/null || error "no hay sqlplus instalado"
    DESTINO=//$DSN
    sqlplus_nolog() { sqlplus -s /nolog; }
    llevar() { printf '%s' "$1"; }
else
    docker inspect -f '{{.State.Running}}' "$CONTENEDOR" 2>/dev/null | grep -q true \
        || error "el contenedor $CONTENEDOR no esta encendido (docker start $CONTENEDOR)"
    DESTINO=//localhost:1521/$SERVICIO
    sqlplus_nolog() { docker exec -i "$CONTENEDOR" sqlplus -s /nolog; }
    llevar() { docker cp "$1" "$CONTENEDOR:/tmp/$(basename "$1")" >/dev/null && printf '/tmp/%s' "$(basename "$1")"; }
fi

# revisar <nombre> <archivo de salida>: corta si hubo errores de Oracle o de sqlplus
revisar() {
    if grep -qE 'ORA-[0-9]{5}|SP2-[0-9]{4}|compilation errors' "$2"; then
        grep -E -B3 'ORA-[0-9]{5}|SP2-[0-9]{4}|compilation errors' "$2" | head -n 30 >&2
        error "fallo $1"
    fi
    echo "  ok  $1"
}

# La conexion (con la clave) viaja por la entrada estandar, no como argumento.
ejecutar() {    # ejecutar <usuario> <archivo.sql>
    local usuario=$1 archivo=$2 destino salida
    destino=$(llevar "$archivo")
    salida=$SALIDAS/$(basename "$archivo").txt
    printf 'connect %s/"%s"@%s\n@%s\nexit\n' "$usuario" "${CLAVE[$usuario]}" "$DESTINO" "$destino" \
        | sqlplus_nolog > "$salida" 2>&1 || true
    revisar "$(basename "$archivo")" "$salida"
}

echo "Base: servicio $SERVICIO ($([[ $CONTENEDOR == ninguno ]] && echo "sqlplus local" || echo "contenedor $CONTENEDOR")), entorno $ENTORNO"

# 00: tablespaces, esquema dueno, roles y usuarios (se puede repetir)
ejecutar system "$RAIZ/sql/00_admin.sql"

{
    printf 'connect system/"%s"@%s\n' "${CLAVE[system]}" "$DESTINO"
    for usuario in acceso_owner u_admin u_docente u_vigilante u_punto; do
        if [[ -n ${CLAVE[$usuario]} ]]; then
            printf 'alter user %s identified by "%s";\n' "$usuario" "${CLAVE[$usuario]}"
        fi
    done
    printf 'exit\n'
} | sqlplus_nolog > "$SALIDAS/claves.txt" 2>&1 || true
revisar "claves de los usuarios (segun .env)" "$SALIDAS/claves.txt"
if (( SOLO_CLAVES )); then
    echo "Claves actualizadas. No se tocaron los datos."
    exit 0
fi

tablas=$(printf 'connect acceso_owner/"%s"@%s\nset heading off feedback off\nselect %s || count(*) from user_tables;\nexit\n' \
    "${CLAVE[acceso_owner]}" "$DESTINO" "'TABLAS='" | sqlplus_nolog | sed -n 's/.*TABLAS=\([0-9]\+\).*/\1/p')
[[ -n $tablas ]] || error "no se pudo entrar como acceso_owner"

if (( tablas > 0 )); then
    (( REINICIAR )) || error "la base ya tiene $tablas tablas. Use --reiniciar para borrarlas y cargar de nuevo."
    if (( ! SIN_PREGUNTAR )); then
        echo "Se borraran las $tablas tablas de ACCESO_OWNER con TODOS sus datos."
        read -r -p "Escriba BORRAR para continuar: " respuesta
        [[ $respuesta == BORRAR ]] || error "cancelado"
    fi
    ejecutar acceso_owner "$RAIZ/sql/99_reset.sql"
fi

for archivo in "$RAIZ"/sql/0[1-9]_*.sql "$RAIZ"/sql/10_permisos.sql; do
    ejecutar acceso_owner "$archivo"
done

if (( DEMO )); then
    # sql/demo_control.sql se conecta con cada usuario: sus lineas "connect" se
    # reemplazan con las claves y el servicio de esta instalacion
    {
        while IFS= read -r linea || [[ -n $linea ]]; do
            if [[ $linea =~ ^connect\ ([a-z_]+)/ ]]; then
                usuario=${BASH_REMATCH[1]}
                printf 'connect %s/"%s"@%s\n' "$usuario" "${CLAVE[$usuario]:-}" "$DESTINO"
            else
                printf '%s\n' "$linea"
            fi
        done < "$RAIZ/sql/demo_control.sql"
        printf 'exit\n'
    } | sqlplus_nolog > "$SALIDAS/demo.txt" 2>&1 || true
    revisar "demo_control.sql" "$SALIDAS/demo.txt"
fi

echo "Base cargada."
