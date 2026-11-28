"""Reglas del panel web: roles, permisos por pantalla y catalogo de reportes.

La seguridad real la da Oracle: cada rol se conecta con su propio usuario
(u_admin, u_vigilante o u_docente), que solo puede ejecutar los procedimientos
que le concede sql/10_permisos.sql. Los permisos de este modulo solo deciden
que pantallas, botones y reportes se muestran en el menu.
"""
import hmac
import os
import re
from datetime import date, datetime

_ENTERO = re.compile(r"[0-9]{1,9}")
_CODIGO = re.compile(r"[0-9]{8}")

# rol -> nombre para mostrar
ROLES = {
    "admin": "Administrador",
    "vigilante": "Vigilante",
    "docente": "Docente",
}

# pantalla -> roles que pueden entrar
PERMISOS = {
    "dashboard": {"admin", "vigilante", "docente"},
    "personas": {"admin", "vigilante"},          # el vigilante solo busca
    "personas_editar": {"admin"},                # alta, edicion y baja
    "accesos": {"admin", "vigilante"},
    "asistencia": {"admin", "docente"},
    "sesiones_gestionar": {"admin"},             # programar y cerrar sesiones
    "incidencias": {"admin", "vigilante"},
    "pases": {"admin", "vigilante"},
    "restricciones": {"admin", "vigilante"},
    "reportes": {"admin", "vigilante", "docente"},
}

# (titulo del grupo, [(endpoint, etiqueta, icono, pantalla, prefijo de endpoint activo)])
_MENU = [
    ("Principal", [
        ("dashboard", "Dashboard", "fa-gauge", "dashboard", "dashboard"),
    ]),
    ("Seguridad", [
        ("accesos", "Bitácora de accesos", "fa-door-open", "accesos", "accesos"),
        ("incidencias", "Incidencias", "fa-triangle-exclamation", "incidencias", "incidencia"),
        ("pases", "Pases de visitantes", "fa-id-badge", "pases", "pase"),
        ("restricciones", "Restricciones", "fa-ban", "restricciones", "restriccion"),
    ]),
    ("Académico", [
        ("asistencia", "Asistencia", "fa-clipboard-user", "asistencia", "asistencia"),
    ]),
    ("Administración", [
        ("personas", "Personas", "fa-users", "personas", "persona"),
    ]),
    ("Análisis", [
        ("reportes", "Reportes", "fa-chart-column", "reportes", "reporte"),
    ]),
]


def puede(rol, pantalla):
    return rol in PERMISOS.get(pantalla, ())


def menu_para(rol):
    """Menu lateral filtrado por rol: lista de (titulo, [item, ...])."""
    menu = []
    for titulo, items in _MENU:
        visibles = [
            {"endpoint": e, "etiqueta": et, "icono": ic, "prefijo": pre}
            for (e, et, ic, pantalla, pre) in items if puede(rol, pantalla)
        ]
        if visibles:
            menu.append((titulo, visibles))
    return menu


# ---------------------------------------------------------------------
# Claves de acceso al panel (en .env; no son las claves de Oracle)
# ---------------------------------------------------------------------
def clave_panel(rol):
    """Clave del panel para el rol (variable PANEL_PASSWORD_<ROL>) o None."""
    return os.environ.get(f"PANEL_PASSWORD_{rol.upper()}") or None


def clave_correcta(rol, clave):
    esperada = clave_panel(rol)
    if not esperada:
        return False
    return hmac.compare_digest(esperada.encode("utf-8"), (clave or "").encode("utf-8"))


# ---------------------------------------------------------------------
# Catalogo de reportes (procedimientos r_*)
# ---------------------------------------------------------------------
ESTADOS_INCIDENCIA = ("abierta", "en_revision", "resuelta")
GRAVEDADES = ("baja", "media", "alta")
TIPOS_PERSONA = ("estudiante", "docente", "visitante", "vigilante", "administrativo")
ESTADOS_PERSONA = ("activo", "inactivo", "suspendido")
ESTADOS_RESTRICCION = ("vigente", "levantada")

# (id, titulo, descripcion): los reportes se muestran agrupados en este orden
CATEGORIAS = (
    ("basicos", "Básicos", "Consultas sobre una sola tabla con funciones de Oracle."),
    ("especificos", "Específicos", "Consultas sobre varias tablas con lógica propia."),
    ("completos", "Completos", "Programas PL/SQL con cursores, bucles, condiciones y funciones."),
    ("control", "De control", "Reportes alimentados por disparadores (triggers)."),
)

_ADMIN = {"admin"}
_SEGURIDAD = {"admin", "vigilante"}
_ASISTENCIA = {"admin", "docente"}

# COMO AGREGAR UN REPORTE: basta una entrada en este diccionario (y su GRANT en
# sql/10_permisos.sql si lo usa un rol distinto del administrador).
#   categoria     id de CATEGORIAS (None: no aparece en el indice de reportes)
#   procedimiento r_xxx(parametros..., o_cursor out sys_refcursor)
#   parametros    EN EL MISMO ORDEN que en el procedimiento
#     tipo        seccion, zona (listas), sesion, numero, codigo (8 digitos),
#                 fecha u opcion (con "opciones")
#     vacio       texto que describe lo que pasa si se deja en blanco
# Los nombres "clave", "ejecutar", "formato" y "descargar" estan reservados.
REPORTES = {
    # ---- Basicos (sql/07_reportes_basicos.sql) ----
    "personas-por-tipo": {
        "categoria": "basicos",
        "titulo": "Personas por tipo",
        "procedimiento": "r_personas_por_tipo",
        "descripcion": "Cantidad y porcentaje de personas de cada tipo.",
        "roles": _ADMIN,
        "parametros": [
            {"nombre": "estado", "etiqueta": "Estado", "tipo": "opcion", "opciones": ESTADOS_PERSONA},
        ],
    },
    "personas-nuevas": {
        "categoria": "basicos",
        "titulo": "Personas nuevas por mes",
        "procedimiento": "r_personas_nuevas_por_mes",
        "descripcion": "Altas de cada mes y acumulado de los últimos meses.",
        "roles": _ADMIN,
        "parametros": [
            {"nombre": "meses", "etiqueta": "Meses (1 a 60)", "tipo": "numero", "vacio": "12"},
        ],
    },
    "personas-activas": {
        "categoria": "basicos",
        "titulo": "Listado de personas activas",
        "procedimiento": "r_listado_personas_activas",
        "descripcion": "Personas activas con el nombre normalizado y el DNI oculto.",
        "roles": _ADMIN,
        "parametros": [
            {"nombre": "tipo", "etiqueta": "Tipo", "tipo": "opcion", "opciones": TIPOS_PERSONA},
        ],
    },
    "accesos-por-resultado": {
        "categoria": "basicos",
        "titulo": "Accesos por resultado",
        "procedimiento": "r_accesos_por_resultado",
        "descripcion": "Permitidos y denegados según el método de lectura, con su confianza.",
        "roles": _SEGURIDAD,
        "parametros": [
            {"nombre": "desde", "etiqueta": "Desde", "tipo": "fecha"},
            {"nombre": "hasta", "etiqueta": "Hasta", "tipo": "fecha"},
        ],
    },
    "denegados-por-motivo": {
        "categoria": "basicos",
        "titulo": "Denegados por motivo",
        "procedimiento": "r_denegados_por_motivo",
        "descripcion": "Motivos de denegación, su frecuencia y los códigos involucrados.",
        "roles": _SEGURIDAD,
        "parametros": [
            {"nombre": "desde", "etiqueta": "Desde", "tipo": "fecha"},
            {"nombre": "hasta", "etiqueta": "Hasta", "tipo": "fecha"},
        ],
    },
    "incidencias-por-gravedad": {
        "categoria": "basicos",
        "titulo": "Incidencias por gravedad",
        "procedimiento": "r_incidencias_por_gravedad",
        "descripcion": "Incidencias por gravedad con su estado, origen y antigüedad.",
        "roles": _SEGURIDAD,
        "parametros": [
            {"nombre": "estado", "etiqueta": "Estado", "tipo": "opcion", "opciones": ESTADOS_INCIDENCIA},
        ],
    },
    "restricciones-por-duracion": {
        "categoria": "basicos",
        "titulo": "Restricciones por duración",
        "procedimiento": "r_restricciones_duracion",
        "descripcion": "Días que dura cada restricción y su clasificación.",
        "roles": _SEGURIDAD,
        "parametros": [
            {"nombre": "estado", "etiqueta": "Estado", "tipo": "opcion", "opciones": ESTADOS_RESTRICCION},
        ],
    },
    "zonas-resumen": {
        "categoria": "basicos",
        "titulo": "Resumen de zonas",
        "procedimiento": "r_zonas_resumen",
        "descripcion": "Zonas por tipo con su aforo total y promedio.",
        "roles": _SEGURIDAD,
        "parametros": [],
    },
    "sesiones-por-estado": {
        "categoria": "basicos",
        "titulo": "Sesiones por estado",
        "procedimiento": "r_sesiones_por_estado",
        "descripcion": "Clases programadas, en curso y cerradas, con su duración promedio.",
        "roles": _ASISTENCIA,
        "parametros": [
            {"nombre": "id_seccion", "etiqueta": "Sección", "tipo": "seccion", "vacio": "Todas"},
        ],
    },
    "auditoria-por-usuario": {
        "categoria": "basicos",
        "titulo": "Auditoría por usuario",
        "procedimiento": "r_auditoria_por_usuario",
        "descripcion": "Cambios sobre personas y restricciones por usuario de Oracle.",
        "roles": _ADMIN,
        "parametros": [
            {"nombre": "desde", "etiqueta": "Desde", "tipo": "fecha"},
            {"nombre": "hasta", "etiqueta": "Hasta", "tipo": "fecha"},
        ],
    },
    # ---- Especificos (sql/04_reportes.sql) ----
    "asistencia-seccion": {
        "categoria": "especificos",
        "titulo": "Asistencia por sección",
        "procedimiento": "r_asistencia_seccion",
        "descripcion": "Presentes, tardanzas, faltas y porcentaje de asistencia de cada estudiante (solo sesiones cerradas).",
        "roles": _ASISTENCIA,
        "parametros": [
            {"nombre": "id_seccion", "etiqueta": "Sección", "tipo": "seccion", "obligatorio": True},
        ],
    },
    "alumnos-en-riesgo": {
        "categoria": "especificos",
        "titulo": "Alumnos en riesgo",
        "procedimiento": "r_alumnos_en_riesgo",
        "descripcion": "Estudiantes inhabilitados o a una falta de serlo, según el límite de faltas.",
        "roles": _ASISTENCIA,
        "parametros": [
            {"nombre": "id_seccion", "etiqueta": "Sección", "tipo": "seccion", "vacio": "Todas"},
        ],
    },
    "ranking-tardanzas": {
        "categoria": "especificos",
        "titulo": "Ranking de tardanzas",
        "procedimiento": "r_ranking_tardanzas",
        "descripcion": "Estudiantes con más tardanzas entre dos fechas, con posición (RANK).",
        "roles": _ASISTENCIA,
        "parametros": [
            {"nombre": "desde", "etiqueta": "Desde", "tipo": "fecha"},
            {"nombre": "hasta", "etiqueta": "Hasta", "tipo": "fecha"},
        ],
    },
    "accesos-denegados": {
        "categoria": "especificos",
        "titulo": "Accesos denegados",
        "procedimiento": "r_accesos_denegados",
        "descripcion": "Denegados agrupados por motivo y zona, con subtotales y total general.",
        "roles": _SEGURIDAD,
        "parametros": [
            {"nombre": "desde", "etiqueta": "Desde", "tipo": "fecha"},
            {"nombre": "hasta", "etiqueta": "Hasta", "tipo": "fecha"},
        ],
    },
    "incidencias": {
        "categoria": "especificos",
        "titulo": "Incidencias",
        "procedimiento": "r_incidencias",
        "descripcion": "Incidencias con filtro por estado y gravedad; las más graves primero.",
        "roles": _SEGURIDAD,
        "parametros": [
            {"nombre": "estado", "etiqueta": "Estado", "tipo": "opcion", "opciones": ESTADOS_INCIDENCIA},
            {"nombre": "gravedad", "etiqueta": "Gravedad", "tipo": "opcion", "opciones": GRAVEDADES,
             "vacio": "Todas"},
        ],
    },
    "pases-vigentes": {
        "categoria": "especificos",
        "titulo": "Pases vigentes",
        "procedimiento": "r_pases_vigentes",
        "descripcion": "Pases de visitantes activos y dentro de su vigencia en este momento.",
        "roles": _SEGURIDAD,
        "parametros": [],
    },
    "uso-aulas": {
        "categoria": "especificos",
        "titulo": "Uso de aulas frente a sesiones",
        "procedimiento": "r_uso_aulas_vs_sesiones",
        "descripcion": "Por aula y laboratorio: sesiones programadas frente a accesos, asistentes y ocupación.",
        "roles": _ADMIN,
        "parametros": [
            {"nombre": "fecha", "etiqueta": "Fecha", "tipo": "fecha", "vacio": "Hoy"},
        ],
    },
    "flujo-por-hora": {
        "categoria": "especificos",
        "titulo": "Flujo de personas por hora",
        "procedimiento": "r_flujo_por_hora",
        "descripcion": "Las 24 horas de un día con permitidos, denegados, entradas y salidas.",
        "roles": _SEGURIDAD,
        "parametros": [
            {"nombre": "fecha", "etiqueta": "Fecha", "tipo": "fecha", "vacio": "Hoy"},
            {"nombre": "id_zona", "etiqueta": "Zona", "tipo": "zona", "vacio": "Todas"},
        ],
    },
    # ---- No es uno de los 35: se abre desde la pantalla de una sesion ----
    "asistencia-sesion": {
        "categoria": None,
        "titulo": "Asistencia de una sesión",
        "procedimiento": "r_asistencia_sesion",
        "descripcion": "Un registro por inscrito: presente, tardanza, falta o sin registro (hora local).",
        "roles": _ASISTENCIA,
        "parametros": [
            {"nombre": "id_sesion", "etiqueta": "Número de sesión", "tipo": "sesion", "obligatorio": True},
        ],
    },
}

# texto de un parametro opcional que se deja en blanco, si la entrada no da "vacio"
_VACIOS = {"fecha": "Sin límite", "opcion": "Todos", "seccion": "Todas", "zona": "Todas"}


def texto_vacio(parametro):
    return parametro.get("vacio") or _VACIOS.get(parametro["tipo"], "Sin filtro")


def reportes_para(rol):
    """[(clave, definicion)] de los reportes que el rol puede ejecutar."""
    return [(clave, r) for clave, r in REPORTES.items() if rol in r["roles"]]


def reportes_por_categoria(rol):
    """[(id, titulo, descripcion, [(clave, definicion), ...])] para el indice."""
    permitidos = reportes_para(rol)
    return [(cat, titulo, descripcion, [(c, r) for c, r in permitidos if r["categoria"] == cat])
            for cat, titulo, descripcion in CATEGORIAS]


def titulo_categoria(categoria):
    return next((titulo for cat, titulo, _ in CATEGORIAS if cat == categoria), None)


def convertir_parametro(definicion, texto):
    """Convierte el texto de un formulario al valor del parametro del procedimiento.

    Devuelve None si esta vacio y no es obligatorio; lanza ValueError con un
    mensaje para el usuario si el dato no es valido.
    """
    etiqueta = definicion["etiqueta"]
    texto = (texto or "").strip()
    if not texto:
        if definicion.get("obligatorio"):
            raise ValueError(f"Falta el dato: {etiqueta}.")
        return None
    tipo = definicion["tipo"]
    if tipo in ("seccion", "sesion", "zona", "numero"):
        if not _ENTERO.fullmatch(texto):
            raise ValueError(f"{etiqueta} debe ser un número.")
        return int(texto)
    if tipo == "codigo":
        if not _CODIGO.fullmatch(texto):
            raise ValueError(f"{etiqueta} debe tener 8 dígitos.")
        return texto
    if tipo == "fecha":
        try:
            return datetime.strptime(texto, "%Y-%m-%d").date()
        except ValueError:
            raise ValueError(f"{etiqueta}: la fecha debe tener el formato AAAA-MM-DD.") from None
    if tipo == "opcion":
        if texto not in definicion["opciones"]:
            raise ValueError(f"{etiqueta}: valor no válido.")
        return texto
    raise ValueError(f"Tipo de parámetro no soportado: {tipo}")


def describir_parametros(definicion, valores, secciones=(), zonas=()):
    """[(etiqueta, texto)] con los parametros usados, para imprimirlos en el PDF."""
    nombres = {
        "seccion": {str(s["id_seccion"]): f"{s['curso']}-{s['grupo']} {s['nombre_curso']}" for s in secciones},
        "zona": {str(z["id_zona"]): z["nombre"] for z in zonas},
    }
    usados = []
    for p in definicion["parametros"]:
        texto = (valores.get(p["nombre"]) or "").strip()
        if not texto:
            texto = texto_vacio(p)
        elif p["tipo"] == "opcion":
            texto = texto.replace("_", " ")
        else:
            texto = nombres.get(p["tipo"], {}).get(texto, texto)
        usados.append((p["etiqueta"], texto))
    return usados


# ---------------------------------------------------------------------
# Formato para las plantillas
# ---------------------------------------------------------------------
def valor(v):
    """Texto para mostrar en una celda: None -> '-', 3.0 -> '3'."""
    if v is None:
        return "-"
    if isinstance(v, float) and v.is_integer():
        return str(int(v))
    if isinstance(v, datetime):
        return v.strftime("%Y-%m-%d %H:%M")
    if isinstance(v, date):
        return v.isoformat()
    return str(v).strip()


_CLASES = {
    # resultados y estados
    "permitido": "success", "denegado": "danger",
    "activo": "success", "activa": "success", "inactivo": "secondary", "suspendido": "warning",
    "inhabilitado": "danger", "retirado": "secondary", "en_riesgo": "warning",
    "abierta": "danger", "en_revision": "warning", "resuelta": "success",
    "programada": "info", "en_curso": "primary", "cerrada": "secondary",
    "presente": "success", "tardanza": "warning", "falta": "danger", "sin_registro": "secondary",
    # gravedad
    "alta": "danger", "media": "warning", "baja": "info",
    # origen
    "sistema": "secondary", "vigilante": "primary",
}


def clase_insignia(v):
    """Color de Bootstrap para una insignia segun el valor."""
    return _CLASES.get(str(v).strip(), "secondary")


def celda_csv(v):
    """Valor para un CSV; neutraliza las celdas que Excel leeria como formula."""
    texto = valor(v)
    if texto == "-" and v is None:
        return ""
    if texto and texto[0] in "=+-@\t\r" and isinstance(v, str):
        return "'" + texto
    return texto


# ---------------------------------------------------------------------
# Encabezados de columna (las claves de los cursores no llevan tildes)
# ---------------------------------------------------------------------
ETIQUETAS_COLUMNAS = {
    "id_persona": "ID", "id_acceso": "N.º acceso", "id_seccion": "Sección", "id_sesion": "Sesión",
    "id_incidencia": "N.º", "id_pase": "N.º", "id_restriccion": "N.º", "codigo": "Código",
    "dni": "DNI", "fecha_registro": "Registro", "pct_asistencia": "% asistencia",
    "pct_faltas": "% faltas", "pct_tardanza": "% tardanza", "limite_pct": "Límite %",
    "estado_inscripcion": "Inscripción", "hora_registro": "Hora de registro",
    "sesiones_cerradas": "Sesiones cerradas", "sesiones_abiertas": "Sesiones abiertas",
    "tardanzas": "Tardanzas", "codigos_distintos": "Códigos distintos",
    "codigo_persona": "Código persona", "codigo_visitante": "Código visitante",
    "zona_destino": "Zona de destino", "horas_restantes": "Horas restantes",
    "inscritos_esperados": "Inscritos esperados", "accesos_permitidos": "Accesos permitidos",
    "personas_distintas": "Personas distintas", "ocupacion_pct": "Ocupación %",
    "observacion": "Observación", "descripcion": "Descripción", "nombre_curso": "Curso",
    "curso": "Curso", "tipo_persona": "Tipo", "fecha_hora": "Fecha y hora",
    "puesto": "Puesto", "asistidas": "Asistidas", "motivo": "Motivo",
    "sesiones": "Sesiones", "inscritos": "Inscritos", "confianza": "Confianza",
    "metodo": "Método", "hora": "Hora", "especialidad": "Especialidad",
    "ultimo": "Último", "primero": "Primero", "fecha": "Fecha", "zona": "Zona",
    "primer_registro": "Primer registro", "ultimo_registro": "Último registro",
    "ultima": "Última", "operacion": "Operación", "dias": "Días", "duracion": "Duración",
    "dias_pendiente_mas_antigua": "Días de la pendiente más antigua",
    "en_revision": "En revisión", "confianza_minima": "Confianza mínima",
    "confianza_maxima": "Confianza máxima", "duracion_prom_min": "Duración prom. (min)",
    "codigos": "Códigos", "largo_nombre": "Largo del nombre",
}


def etiqueta_columna(clave):
    """Encabezado legible para una columna de un cursor."""
    return ETIQUETAS_COLUMNAS.get(clave) or clave.replace("_", " ").capitalize()
