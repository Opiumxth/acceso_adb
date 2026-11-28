"""Pruebas de los 2 reportes especificos nuevos y de los 10 completos.

Se ejecutan por repositorio.consultar_cursor con el usuario Oracle de cada rol
y sus resultados se contrastan con otros procedimientos del sistema. Esperan
datos de prueba cargados hace menos de dos semanas.

    ./venv/bin/python -m unittest tests.test_reportes_completos -v

La comprobacion de la vista previa del cierre contra p_cerrar_sesion esta en
sql/test_08.sql (necesita una seccion temporal creada por el dueno).
"""
import random
import sys
import unittest
from datetime import date, datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

import oracledb

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import db  # noqa: E402
import repositorio  # noqa: E402
import utiles  # noqa: E402
from test_reportes_basicos import requiere_db  # noqa: E402

ADMIN = {"admin"}
ASISTENCIA = {"admin", "docente"}
SEGURIDAD = {"admin", "vigilante"}

# nombre -> (parametros validos, columnas, roles con permiso)
NUEVOS = {
    "r_estudiantes_superan_su_asistencia": ((None, None), (
        "puesto", "codigo", "nombre", "escuela", "ciclo", "curso", "grupo", "sesiones_antes",
        "pct_antes", "sesiones_recientes", "pct_reciente", "mejora", "estado_inscripcion"), ASISTENCIA),
    "r_secciones_superan_su_historial": ((None,), (
        "puesto", "curso", "nombre_curso", "grupo", "docente", "aula", "inscritos", "sesiones_antes",
        "pct_antes", "sesiones_recientes", "pct_reciente", "mejora"), ASISTENCIA),
    "r_ficha_estudiante": (("25200001",), ("seccion", "dato", "valor"), ASISTENCIA),
    "r_proyeccion_inhabilitacion": ((1, None), (
        "codigo", "nombre", "faltas", "sesiones_cerradas", "pct_faltas", "faltas_para_inhabilitar",
        "pct_si_falta_a_todas", "situacion"), ASISTENCIA),
    "r_cierre_asistencia_seccion": ((1,), (
        "codigo", "nombre", "sesiones_por_cerrar", "faltas_actuales", "faltas_nuevas",
        "faltas_finales", "pct_final", "estado_actual", "estado_final", "observacion"), ASISTENCIA),
    "r_indice_puntualidad": ((1,), (
        "puesto", "codigo", "nombre", "presentes", "tardanzas", "faltas", "indice", "categoria"), ASISTENCIA),
    "r_mapa_semanal_accesos": ((None,), (
        "dia", "madrugada", "manana", "tarde", "noche", "total", "denegados"), SEGURIDAD),
    "r_patrones_sospechosos": ((None,), (
        "fecha_hora", "patron", "nivel", "codigo", "persona", "zona", "detalle"), SEGURIDAD),
    "r_conciliacion_accesos_asistencias": ((6,), (
        "codigo", "nombre", "relacion", "asistencia", "primer_acceso", "conciliacion"), ASISTENCIA),
    "r_zonas_permitidas_ahora": (("25200001",), (
        "zona", "tipo_zona", "puede", "motivo", "horario"), SEGURIDAD),
    "r_ocupacion_vs_aforo": ((None,), (
        "zona", "tipo_zona", "aforo", "personas_del_dia", "hora_pico", "personas_hora_pico",
        "ocupacion_pct", "nivel"), SEGURIDAD),
    "r_resumen_ejecutivo": ((None, None), ("area", "indicador", "valor"), ADMIN),
}


def redondear(valor):
    """Redondeo a 1 decimal como el ROUND de Oracle (mitad hacia arriba)."""
    return float(Decimal(str(valor)).quantize(Decimal("0.1"), rounding=ROUND_HALF_UP))


@requiere_db
class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.con = {rol: db.get_connection(rol) for rol in ("admin", "vigilante", "docente", "punto")}
        cls.hoy = repositorio.obtener_hora_local(cls.con["admin"]).date()

    @classmethod
    def tearDownClass(cls):
        for conn in cls.con.values():
            conn.close()

    def rep(self, rol, nombre, *params):
        return repositorio.consultar_cursor(self.con[rol], nombre, *params)


class TestContrato(Base):
    def test_columnas_filas_y_permisos(self):
        for nombre, (params, columnas, permitidos) in NUEVOS.items():
            for rol in ("admin", "vigilante", "docente", "punto"):
                with self.subTest(reporte=nombre, rol=rol):
                    if rol in permitidos:
                        filas = self.rep(rol, nombre, *params)
                        self.assertGreater(len(filas), 0, "el reporte no devolvio filas")
                        self.assertEqual(tuple(filas[0].keys()), columnas)
                    else:
                        with self.assertRaises(oracledb.DatabaseError) as ctx:
                            self.rep(rol, nombre, *params)
                        self.assertIn("PLS-00201", str(ctx.exception))

    def test_el_paquete_no_es_accesible_para_los_roles(self):
        for rol in ("admin", "vigilante", "docente"):
            with self.subTest(rol=rol), self.con[rol].cursor() as cur:
                with self.assertRaises(oracledb.DatabaseError):
                    cur.execute("select count(*) from table(pkg_reportes.indice_puntualidad(1))")

    def test_parametros_invalidos(self):
        casos = [
            ("r_estudiantes_superan_su_asistencia", (0, None), 20001),
            ("r_estudiantes_superan_su_asistencia", (21, 999), 20002),
            ("r_secciones_superan_su_historial", (366,), 20001),
            ("r_ficha_estudiante", (None,), 20001),
            ("r_ficha_estudiante", ("10000001",), 20002),       # es docente
            ("r_proyeccion_inhabilitacion", (None, 4), 20001),
            ("r_proyeccion_inhabilitacion", (1, 0), 20001),
            ("r_cierre_asistencia_seccion", (999,), 20002),
            ("r_indice_puntualidad", (999,), 20002),
            ("r_mapa_semanal_accesos", (53,), 20001),
            ("r_patrones_sospechosos", (0,), 20001),
            ("r_conciliacion_accesos_asistencias", (None,), 20001),
            ("r_conciliacion_accesos_asistencias", (999999,), 20002),
            ("r_zonas_permitidas_ahora", ("00000000",), 20002),
            ("r_resumen_ejecutivo", (date(2026, 12, 31), date(2026, 1, 1)), 20001),
        ]
        for nombre, params, codigo in casos:
            with self.subTest(reporte=nombre, params=params):
                with self.assertRaises(db.ErrorAplicacion) as ctx:
                    self.rep("admin", nombre, *params)
                self.assertEqual(ctx.exception.codigo, codigo)

    def test_no_modifican_datos(self):
        def foto():
            return (repositorio.consultar_cursor(self.con["admin"], "r_sesiones", 1),
                    repositorio.consultar_cursor(self.con["admin"], "r_asistencia_seccion", 1))
        antes = foto()
        for nombre, (params, _, _) in NUEVOS.items():
            self.rep("admin", nombre, *params)
        self.assertEqual(foto(), antes)


class TestComparacionConElHistorial(Base):
    """E09 y E10 recalculados en Python a partir de otros reportes."""

    def sesiones_cerradas(self, id_seccion, dias):
        corte = self.hoy - timedelta(days=dias)
        for s in self.rep("docente", "r_sesiones", id_seccion):
            if s["estado"] == "cerrada":
                inicio = datetime.strptime(str(s["inicio"])[:16], "%Y-%m-%d %H:%M").date()
                yield s, inicio >= corte

    def test_estudiantes_que_superan_su_asistencia(self):
        for dias in (14, 21, 30):
            for id_seccion in (1, 2, 3, 4):
                with self.subTest(dias=dias, seccion=id_seccion):
                    marcas = {}
                    for sesion, reciente in self.sesiones_cerradas(id_seccion, dias):
                        for f in self.rep("docente", "r_asistencia_sesion", sesion["id_sesion"]):
                            if f["asistencia"] != "sin_registro":
                                tramos = marcas.setdefault(f["codigo"], ([], []))
                                tramos[reciente].append(100 if f["asistencia"] in ("presente", "tardanza") else 0)
                    esperado = {}
                    for codigo, (antes, ahora) in marcas.items():
                        if antes and ahora and sum(ahora) / len(ahora) > sum(antes) / len(antes):
                            esperado[codigo] = (redondear(sum(antes) / len(antes)),
                                                redondear(sum(ahora) / len(ahora)))
                    filas = self.rep("docente", "r_estudiantes_superan_su_asistencia", dias, id_seccion)
                    self.assertEqual({f["codigo"]: (f["pct_antes"], f["pct_reciente"]) for f in filas},
                                     esperado)

    def test_secciones_que_superan_su_historial(self):
        esperado = {}
        for s in self.rep("docente", "r_secciones"):
            tramos = [[0, 0], [0, 0]]      # [asistieron, registros]
            for sesion, reciente in self.sesiones_cerradas(s["id_seccion"], 21):
                asistieron = sesion["presentes"] + sesion["tardanzas"]
                tramos[reciente][0] += asistieron
                tramos[reciente][1] += asistieron + sesion["faltas"]
            if tramos[0][1] and tramos[1][1]:
                antes, ahora = (100 * a / n for a, n in tramos)
                if ahora > antes:
                    esperado[(s["curso"], s["grupo"])] = (redondear(antes), redondear(ahora))
        filas = self.rep("docente", "r_secciones_superan_su_historial", 21)
        self.assertEqual({(f["curso"], f["grupo"]): (f["pct_antes"], f["pct_reciente"]) for f in filas},
                         esperado)
        mejoras = [f["mejora"] for f in filas]
        self.assertEqual(mejoras, sorted(mejoras, reverse=True))


class TestCompletos(Base):
    def test_c01_ficha(self):
        filas = self.rep("docente", "r_ficha_estudiante", "25200004")
        datos = {(f["seccion"], f["dato"]): f["valor"] for f in filas}
        self.assertEqual(datos[("Datos", "Nombre")], "Diego Castillo Rojas")
        self.assertEqual(datos[("Datos", "DNI")], "750*****")
        self.assertEqual(datos[("SIS301-A", "Inscripcion")], "inhabilitado")

    def test_c02_la_proyeccion_cumple_la_regla_del_limite(self):
        limite = float(repositorio.obtener_parametro(self.con["punto"], "LIMITE_FALTAS_PCT"))
        for id_seccion in (1, 2, 3, 4):
            for futuras in (1, 4, 30):
                for f in self.rep("docente", "r_proyeccion_inhabilitacion", id_seccion, futuras):
                    with self.subTest(seccion=id_seccion, futuras=futuras, codigo=f["codigo"]):
                        faltas, cerradas, k = f["faltas"], f["sesiones_cerradas"], f["faltas_para_inhabilitar"]
                        if f["situacion"] == "ya inhabilitado":
                            self.assertIsNone(k)
                        elif k is None:
                            self.assertLess((faltas + futuras) * 100 / (cerradas + futuras), limite)
                        else:
                            self.assertLessEqual(k, futuras)
                            self.assertGreaterEqual((faltas + k) * 100 / (cerradas + k), limite)
                            if k > 1:
                                self.assertLess((faltas + k - 1) * 100 / (cerradas + k - 1), limite)

    def test_c03_sumas_coherentes(self):
        for f in self.rep("docente", "r_cierre_asistencia_seccion", 1):
            self.assertEqual(f["faltas_finales"], f["faltas_actuales"] + f["faltas_nuevas"])
            self.assertLessEqual(f["faltas_nuevas"], f["sesiones_por_cerrar"])

    def test_c04_indice_coincide_con_la_asistencia_de_la_seccion(self):
        base = {f["codigo"]: f for f in self.rep("docente", "r_asistencia_seccion", 1)}
        filas = self.rep("docente", "r_indice_puntualidad", 1)
        self.assertEqual({f["codigo"] for f in filas}, set(base))
        for f in filas:
            b = base[f["codigo"]]
            self.assertEqual(f["indice"], redondear(
                100 * (b["presentes"] + 0.5 * b["tardanzas"]) / b["sesiones_cerradas"]))
        self.assertEqual([f["indice"] for f in filas], sorted((f["indice"] for f in filas), reverse=True))

    def test_c05_totales_coinciden_con_los_accesos(self):
        filas = self.rep("vigilante", "r_mapa_semanal_accesos", 4)
        self.assertEqual([f["dia"] for f in filas],
                         ["Lunes", "Martes", "Miercoles", "Jueves", "Viernes", "Sabado", "Domingo"])
        for f in filas:
            self.assertEqual(f["total"], f["madrugada"] + f["manana"] + f["tarde"] + f["noche"])
        otros = self.rep("vigilante", "r_accesos_por_resultado", self.hoy - timedelta(days=27), self.hoy)
        self.assertEqual(sum(f["total"] for f in filas), sum(f["total"] for f in otros))
        self.assertEqual(sum(f["denegados"] for f in filas),
                         sum(f["total"] for f in otros if f["resultado"] == "denegado"))

    def test_c06_detecta_patrones_provocados(self):
        desde = utiles.maximo_incidencia()
        codigo = "87" + "".join(random.choices("0123456789", k=6))
        punto = self.con["punto"]
        try:
            for id_punto in (1, 3):      # el mismo QR en puerta y biblioteca al instante
                self.assertEqual(repositorio.registrar_acceso(
                    punto, "90000001", id_punto, True, 20, "simulado").resultado, "permitido")
            for _ in range(3):           # tres rechazos seguidos
                repositorio.registrar_acceso(punto, codigo, 1, True, 20, "simulado")
        finally:
            utiles.cerrar_incidencias_nuevas(desde)
        filas = self.rep("vigilante", "r_patrones_sospechosos", 1)
        encontrados = {(f["patron"], f["codigo"]) for f in filas}
        self.assertIn(("dos_zonas_a_la_vez", "90000001"), encontrados)
        self.assertIn(("intentos_reiterados", codigo), encontrados)
        self.assertEqual(sum(1 for f in filas if f["codigo"] == codigo), 1)
        self.assertEqual({f["persona"] for f in filas if f["codigo"] == codigo}, {"No registrado"})

    def test_c07_un_renglon_por_inscrito(self):
        filas = self.rep("docente", "r_conciliacion_accesos_asistencias", 6)
        inscritos = [f for f in filas if f["relacion"] == "inscrito"]
        esperado = self.rep("docente", "r_asistencia_sesion", 6)
        self.assertEqual({f["codigo"] for f in inscritos}, {f["codigo"] for f in esperado})
        for f in inscritos:
            if f["asistencia"] in ("presente", "tardanza"):
                self.assertEqual(f["conciliacion"], "coincide")
                self.assertRegex(f["primer_acceso"], r"^\d\d:\d\d:\d\d$")

    def test_c08_coincide_con_la_decision_real_de_p_registrar_acceso(self):
        puntos = {z["nombre"]: p for z, p in zip(self.rep("vigilante", "r_zonas"), (1, 3, 4, 5, 6, 7))}
        desde = utiles.maximo_incidencia()
        try:
            for codigo in ("90000001", "10000001", "80000001", "25200001", "25200009",
                           "25200010", "99000001", "99000002"):
                for fila in self.rep("vigilante", "r_zonas_permitidas_ahora", codigo):
                    with self.subTest(codigo=codigo, zona=fila["zona"]):
                        real = repositorio.registrar_acceso(
                            self.con["punto"], codigo, puntos[fila["zona"]], True, 20, "simulado")
                        self.assertEqual(real.motivo or "-", fila["motivo"])
                        self.assertEqual(real.resultado == "permitido", fila["puede"] == "SI")
        finally:
            utiles.cerrar_incidencias_nuevas(desde)

    def test_c09_ocupacion(self):
        filas = self.rep("vigilante", "r_ocupacion_vs_aforo", self.hoy - timedelta(days=7))
        self.assertEqual(len(filas), sum(1 for z in self.rep("vigilante", "r_zonas") if z["aforo"]))
        self.assertTrue(any(f["personas_hora_pico"] > 0 for f in filas))
        for f in filas:
            self.assertLessEqual(f["personas_hora_pico"], f["personas_del_dia"])
            self.assertEqual(f["ocupacion_pct"], redondear(100 * f["personas_hora_pico"] / f["aforo"]))
        futuro = self.rep("vigilante", "r_ocupacion_vs_aforo", self.hoy + timedelta(days=5))
        self.assertEqual({f["nivel"] for f in futuro}, {"sin actividad"})

    def test_c10_coincide_con_otros_reportes(self):
        datos = {f["indicador"]: f["valor"] for f in self.rep("admin", "r_resumen_ejecutivo", None, None)}
        accesos = self.rep("admin", "r_accesos_por_resultado", None, None)
        self.assertEqual(int(datos["Total de lecturas"]), sum(f["total"] for f in accesos))
        self.assertEqual(int(datos["Denegados"]),
                         sum(f["total"] for f in accesos if f["resultado"] == "denegado"))
        self.assertEqual(int(datos["Registradas en el periodo"]),
                         len(self.rep("admin", "r_incidencias", None, None)))
        vacio = {f["indicador"]: f["valor"] for f in self.rep(
            "admin", "r_resumen_ejecutivo", self.hoy + timedelta(days=60), None)}
        self.assertEqual((vacio["Total de lecturas"], vacio["Porcentaje de denegados"]), ("0", "sin datos"))


if __name__ == "__main__":
    unittest.main()
