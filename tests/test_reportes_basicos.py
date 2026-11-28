"""Pruebas de los 10 reportes basicos (sql/07_reportes_basicos.sql).

Cada reporte se ejecuta a traves de repositorio.consultar_cursor con el usuario
Oracle de cada rol: los roles con permiso reciben filas con las columnas
esperadas; los demas reciben PLS-00201 (no tienen EXECUTE). Los totales se
contrastan con otros procedimientos del sistema.

    ./venv/bin/python -m unittest tests.test_reportes_basicos -v
"""
import re
import sys
import unittest
from datetime import date, timedelta
from pathlib import Path

import oracledb

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))

import db  # noqa: E402
import repositorio  # noqa: E402


def _hay_db():
    try:
        for rol in ("admin", "vigilante", "docente"):
            db.get_connection(rol).close()
        return True
    except Exception:
        return False


requiere_db = unittest.skipUnless(_hay_db(), "Oracle no disponible o faltan claves en .env")

# nombre -> (parametros validos, columnas, roles con permiso)
BASICOS = {
    "r_personas_por_tipo": ((None,), ("tipo", "total", "porcentaje", "activos", "primer_registro", "ultimo_registro"), {"admin"}),
    "r_personas_nuevas_por_mes": ((None,), ("mes", "altas", "acumulado"), {"admin"}),
    "r_listado_personas_activas": ((None,), ("codigo", "nombre", "primer_nombre", "largo_nombre", "tipo", "dni", "correo", "meses_registrado"), {"admin"}),
    "r_accesos_por_resultado": ((None, None), ("resultado", "metodo", "total", "porcentaje", "personas_distintas", "confianza_promedio", "confianza_minima", "confianza_maxima", "ultimo"), {"admin", "vigilante"}),
    "r_denegados_por_motivo": ((None, None), ("motivo", "total", "porcentaje", "codigos_distintos", "codigos", "ultimo"), {"admin", "vigilante"}),
    "r_incidencias_por_gravedad": ((None,), ("gravedad", "total", "abiertas", "en_revision", "resueltas", "del_sistema", "del_vigilante", "dias_pendiente_mas_antigua", "ultima"), {"admin", "vigilante"}),
    "r_restricciones_duracion": ((None,), ("id_restriccion", "id_persona", "estado", "desde", "hasta", "dias", "duracion", "motivo"), {"admin", "vigilante"}),
    "r_zonas_resumen": ((), ("tipo", "zonas", "aforo_total", "aforo_promedio", "aforo_maximo", "puesto", "nombres"), {"admin", "vigilante"}),
    "r_sesiones_por_estado": ((None,), ("estado", "total", "secciones", "primera", "ultima", "duracion_prom_min"), {"admin", "docente"}),
    "r_auditoria_por_usuario": ((None, None), ("usuario", "tabla", "operacion", "total", "primera", "ultima"), {"admin"}),
}


@requiere_db
class TestReportesBasicos(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.con = {rol: db.get_connection(rol) for rol in ("admin", "vigilante", "docente")}
        # una persona creada y eliminada deja filas de auditoria de U_ADMIN
        cls._generar_auditoria()

    @classmethod
    def tearDownClass(cls):
        for conn in cls.con.values():
            conn.close()

    @classmethod
    def _generar_auditoria(cls):
        admin = cls.con["admin"]
        codigo = "86" + "".join(__import__("random").choices("0123456789", k=6))
        repositorio.registrar_persona(admin, codigo, "Prueba Reportes Python", codigo, "visitante")
        repositorio.modificar_persona(admin, codigo, nombre="Prueba Reportes Cambiada")
        repositorio.eliminar_persona(admin, codigo)

    def rep(self, rol, nombre, *params):
        return repositorio.consultar_cursor(self.con[rol], nombre, *params)

    # ---- columnas, filas y permisos de cada reporte ----
    def test_columnas_filas_y_permisos_de_cada_reporte(self):
        for nombre, (params, columnas, permitidos) in BASICOS.items():
            for rol in ("admin", "vigilante", "docente"):
                with self.subTest(reporte=nombre, rol=rol):
                    if rol in permitidos:
                        filas = self.rep(rol, nombre, *params)
                        self.assertGreater(len(filas), 0, "el reporte no devolvio filas")
                        self.assertEqual(tuple(filas[0].keys()), columnas)
                    else:
                        with self.assertRaises(oracledb.DatabaseError) as ctx:
                            self.rep(rol, nombre, *params)
                        self.assertIn("PLS-00201", str(ctx.exception))

    # ---- contraste con otros procedimientos ----
    def test_b01_totales_coinciden_con_la_lista_de_personas(self):
        filas = self.rep("admin", "r_personas_por_tipo", None)
        self.assertEqual(sum(f["total"] for f in filas), len(repositorio.listar_personas(self.con["admin"])))
        self.assertAlmostEqual(sum(f["porcentaje"] for f in filas), 100, delta=0.5)
        activos = self.rep("admin", "r_personas_por_tipo", "activo")
        self.assertTrue(all(f["total"] == f["activos"] for f in activos))

    def test_b02_acumulado_y_ventana(self):
        doce = self.rep("admin", "r_personas_nuevas_por_mes", None)
        self.assertEqual(doce[-1]["acumulado"], sum(f["altas"] for f in doce))
        self.assertEqual(doce, self.rep("admin", "r_personas_nuevas_por_mes", 12))
        meses = [f["mes"] for f in doce]
        self.assertEqual(meses, sorted(meses))
        uno = self.rep("admin", "r_personas_nuevas_por_mes", 1)
        self.assertLessEqual(len(uno), 1)

    def test_b03_solo_activos_y_dni_oculto(self):
        filas = self.rep("admin", "r_listado_personas_activas", None)
        activos = [p for p in repositorio.listar_personas(self.con["admin"]) if p["estado"] == "activo"]
        self.assertEqual(len(filas), len(activos))
        for f in filas:
            self.assertRegex(f["dni"], r"^\d{3}\*{5}$")
            self.assertEqual(f["primer_nombre"], f["primer_nombre"].upper())
            self.assertEqual(f["largo_nombre"], len(f["nombre"]))
        solo = self.rep("admin", "r_listado_personas_activas", "docente")
        self.assertTrue(solo and all(f["tipo"] == "docente" for f in solo))

    def test_b04_y_b05_son_coherentes_entre_si(self):
        por_resultado = self.rep("vigilante", "r_accesos_por_resultado", None, None)
        self.assertAlmostEqual(sum(f["porcentaje"] for f in por_resultado), 100, delta=0.5)
        denegados = sum(f["total"] for f in por_resultado if f["resultado"] == "denegado")
        por_motivo = self.rep("vigilante", "r_denegados_por_motivo", None, None)
        self.assertEqual(sum(f["total"] for f in por_motivo), denegados)
        self.assertEqual(por_motivo, sorted(por_motivo, key=lambda f: (-f["total"], f["motivo"])))

    def test_b04_filtro_de_fechas(self):
        manana = date.today() + timedelta(days=2)
        self.assertEqual(self.rep("admin", "r_accesos_por_resultado", manana, manana + timedelta(days=1)), [])
        self.assertEqual(self.rep("admin", "r_denegados_por_motivo", manana, manana), [])

    def test_b06_total_coincide_con_r_incidencias(self):
        filas = self.rep("vigilante", "r_incidencias_por_gravedad", None)
        self.assertEqual(sum(f["total"] for f in filas), len(self.rep("vigilante", "r_incidencias", None, None)))
        self.assertEqual([f["gravedad"] for f in filas], [g for g in ("alta", "media", "baja") if g in {f["gravedad"] for f in filas}])
        for f in filas:
            self.assertEqual(f["total"], f["abiertas"] + f["en_revision"] + f["resueltas"])
            self.assertEqual(f["total"], f["del_sistema"] + f["del_vigilante"])

    def test_b07_clasificacion_y_vigentes(self):
        todas = self.rep("vigilante", "r_restricciones_duracion", None)
        vigentes = self.rep("vigilante", "r_restricciones_duracion", "vigente")
        self.assertEqual(len(vigentes), len(self.rep("vigilante", "r_restricciones")))
        for f in todas:
            esperado = "corta" if f["dias"] < 1 else "media" if f["dias"] < 7 else "larga"
            self.assertEqual(f["duracion"], esperado)
        dias = [f["dias"] for f in todas]
        self.assertEqual(dias, sorted(dias, reverse=True))

    def test_b08_zonas(self):
        filas = self.rep("vigilante", "r_zonas_resumen")
        self.assertEqual(sum(f["zonas"] for f in filas), len(self.rep("vigilante", "r_zonas")))
        self.assertEqual(sum(f["aforo_total"] for f in filas), 120 + 40 + 40 + 30 + 15)
        self.assertEqual(filas[0]["puesto"], 1)

    def test_b09_sesiones_por_estado(self):
        todas = self.rep("docente", "r_sesiones_por_estado", None)
        seccion1 = self.rep("docente", "r_sesiones_por_estado", 1)
        self.assertEqual(sum(f["total"] for f in seccion1), len(self.rep("docente", "r_sesiones", 1)))
        self.assertGreaterEqual(sum(f["total"] for f in todas), sum(f["total"] for f in seccion1))
        self.assertTrue(all(f["duracion_prom_min"] > 0 for f in todas))

    def test_b10_registra_al_usuario_que_hizo_el_cambio(self):
        filas = self.rep("admin", "r_auditoria_por_usuario", None, None)
        claves = {(f["usuario"], f["tabla"], f["operacion"]) for f in filas}
        for op in ("INSERT", "UPDATE", "DELETE"):
            self.assertIn(("U_ADMIN", "PERSONAS", op), claves)
        futuro = date.today() + timedelta(days=30)
        self.assertEqual(self.rep("admin", "r_auditoria_por_usuario", futuro, futuro), [])

    # ---- errores controlados ----
    def test_parametros_invalidos(self):
        casos = [
            ("r_personas_por_tipo", ("quizas",), 20001),
            ("r_personas_nuevas_por_mes", (0,), 20001),
            ("r_personas_nuevas_por_mes", (61,), 20001),
            ("r_listado_personas_activas", ("alien",), 20001),
            ("r_accesos_por_resultado", (date(2026, 12, 31), date(2026, 1, 1)), 20001),
            ("r_denegados_por_motivo", (date(2026, 12, 31), date(2026, 1, 1)), 20001),
            ("r_incidencias_por_gravedad", ("cerrada",), 20001),
            ("r_restricciones_duracion", ("activa",), 20001),
            ("r_sesiones_por_estado", (999,), 20002),
            ("r_auditoria_por_usuario", (date(2026, 12, 31), date(2026, 1, 1)), 20001),
        ]
        for nombre, params, codigo in casos:
            with self.subTest(reporte=nombre, params=params):
                with self.assertRaises(db.ErrorAplicacion) as ctx:
                    self.rep("admin", nombre, *params)
                self.assertEqual(ctx.exception.codigo, codigo)

    def test_los_reportes_no_modifican_datos(self):
        antes = len(repositorio.listar_personas(self.con["admin"]))
        for nombre, (params, _, permitidos) in BASICOS.items():
            self.rep("admin", nombre, *params)
        self.assertEqual(len(repositorio.listar_personas(self.con["admin"])), antes)


if __name__ == "__main__":
    unittest.main()
