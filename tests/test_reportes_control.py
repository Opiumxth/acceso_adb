"""Pruebas de los 5 reportes de control (sql/09_control.sql).

Los triggers se disparan con operaciones reales (repositorio.py y el usuario
Oracle de cada rol) y los reportes se leen por repositorio.consultar_cursor,
que trae todas las filas antes de cualquier commit o cierre de conexion
(r_ctl_auditoria y r_ctl_cambios_asistencia usan tablas temporales que se
vacian con el commit).

    ./venv/bin/python -m unittest tests.test_reportes_control -v

La preparacion registra una persona y una incidencia de prueba y cierra 2
sesiones nuevas de la seccion 3 (sobre datos recien cargados inhabilita a dos
estudiantes).
"""
import random
import sys
import unittest
from datetime import date, timedelta
from pathlib import Path

import oracledb

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import db  # noqa: E402
import repositorio  # noqa: E402
import utiles  # noqa: E402
from test_reportes_basicos import requiere_db  # noqa: E402

ROLES = ("admin", "vigilante", "docente", "punto")
ADMIN = {"admin"}
ASISTENCIA = {"admin", "docente"}
SEGURIDAD = {"admin", "vigilante"}

# nombre -> (parametros validos, columnas, roles con permiso)
CONTROL = {
    "r_ctl_auditoria": ((None, None, None), (
        "bloque", "fecha_hora", "usuario", "tabla", "operacion", "importancia", "detalle"), ADMIN),
    "r_ctl_seguridad": ((None, None), (
        "fecha_hora", "origen", "id_registro", "evento", "nivel", "persona", "zona", "detalle",
        "usuario"), SEGURIDAD),
    "r_ctl_inhabilitaciones": ((None,), (
        "fecha_hora", "curso", "grupo", "codigo", "nombre", "estado_anterior", "estado_nuevo",
        "faltas", "sesiones_cerradas", "pct_faltas", "usuario"), ASISTENCIA),
    "r_ctl_ocupacion_actual": ((), (
        "zona", "tipo_zona", "aforo", "presencia_estimada", "ocupacion_pct", "nivel",
        "primer_ingreso"), SEGURIDAD),
    "r_ctl_cambios_asistencia": ((None, None), (
        "bloque", "fecha_hora", "seccion", "id_sesion", "codigo", "nombre", "cambio",
        "estado_anterior", "estado_nuevo", "usuario"), ASISTENCIA),
}


def digitos(prefijo):
    return prefijo + "".join(random.choices("0123456789", k=8 - len(prefijo)))


@requiere_db
class TestReportesDeControl(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.con = {rol: db.get_connection(rol) for rol in ROLES}
        admin = cls.con["admin"]
        cls.ahora_servidor = (repositorio.obtener_hora_local(admin)
                              + timedelta(minutes=repositorio.obtener_desfase(admin)))
        # K01: alta, cambio de estado y borrado de una persona
        cls.codigo = digitos("84")
        repositorio.registrar_persona(admin, cls.codigo, "Control Prueba Python", cls.codigo, "visitante")
        repositorio.modificar_persona(admin, cls.codigo, estado="suspendido")
        repositorio.eliminar_persona(admin, cls.codigo)
        # K02: una incidencia registrada y resuelta
        vigilante = cls.con["vigilante"]
        incidencia = repositorio.registrar_incidencia(
            vigilante, 2, None, None, "prueba_control", "baja", "Preparacion de la prueba")
        repositorio.resolver_incidencia(vigilante, incidencia, "resuelta", "Cerrada")
        # K03 y K05: dos sesiones pasadas de la seccion 3, cerradas ahora
        cls.sesiones, cls.faltas = [], []
        for atras in (3, 2):
            inicio = cls.ahora_servidor - timedelta(days=atras, seconds=random.randint(0, 3000))
            id_sesion = repositorio.crear_sesion(admin, 3, inicio, inicio + timedelta(minutes=90))
            cls.sesiones.append(id_sesion)
            cls.faltas.append(repositorio.cerrar_sesion(admin, id_sesion)[0])

    @classmethod
    def tearDownClass(cls):
        for conn in cls.con.values():
            conn.close()

    def rep(self, rol, nombre, *params):
        return repositorio.consultar_cursor(self.con[rol], nombre, *params)

    def test_columnas_y_permisos(self):
        for nombre, (params, columnas, permitidos) in CONTROL.items():
            for rol in ROLES:
                with self.subTest(reporte=nombre, rol=rol):
                    if rol in permitidos:
                        filas = self.rep(rol, nombre, *params)
                        self.assertGreater(len(filas), 0, "el reporte no devolvio filas")
                        self.assertEqual(tuple(filas[0].keys()), columnas)
                    else:
                        with self.assertRaises(oracledb.DatabaseError) as ctx:
                            self.rep(rol, nombre, *params)
                        self.assertIn("PLS-00201", str(ctx.exception))

    def test_las_filas_se_leen_antes_del_commit_y_del_cierre(self):
        for nombre in ("r_ctl_auditoria", "r_ctl_cambios_asistencia"):
            with self.subTest(reporte=nombre):
                params = CONTROL[nombre][0]
                conn = db.get_connection("admin")
                try:
                    primera = repositorio.consultar_cursor(conn, nombre, *params)
                    # repetir en la misma transaccion no duplica filas en la temporal
                    self.assertEqual(repositorio.consultar_cursor(conn, nombre, *params), primera)
                    conn.commit()
                    self.assertEqual(repositorio.consultar_cursor(conn, nombre, *params), primera)
                finally:
                    conn.close()
                self.assertTrue(any(f["bloque"] == "Resumen" for f in primera))
                self.assertTrue(any(f["bloque"] == "Detalle" for f in primera))

    def test_k01_auditoria(self):
        filas = self.rep("admin", "r_ctl_auditoria", None, None, "PERSONAS")
        mias = {f["operacion"]: f["importancia"] for f in filas
                if f["bloque"] == "Detalle" and f"codigo={self.codigo}" in f["detalle"]}
        self.assertEqual(mias, {"INSERT": "baja", "UPDATE": "media", "DELETE": "alta"})
        self.assertEqual({f["tabla"] for f in filas}, {"PERSONAS"})
        resumen = [f for f in filas if f["bloque"] == "Resumen"]
        self.assertEqual(filas[:len(resumen)], resumen)
        self.assertEqual(sum(int(f["detalle"].split()[0]) for f in resumen), len(filas) - len(resumen))
        futuro = date.today() + timedelta(days=30)
        self.assertEqual(self.rep("admin", "r_ctl_auditoria", futuro, futuro, None), [])

    def test_k02_pases_e_incidencias(self):
        admin, vigilante = self.con["admin"], self.con["vigilante"]
        codigo = digitos("83")
        visitante = repositorio.registrar_persona(admin, codigo, "Visitante Control", codigo, "visitante")
        inicio = self.ahora_servidor + timedelta(days=60)
        desde_incidencia = utiles.maximo_incidencia()
        pases = []
        try:
            for horas_desde, horas_hasta in ((0, 5), (1, 3), (24, 25)):
                pases.append(repositorio.emitir_pase(
                    vigilante, visitante, 5, 2, inicio + timedelta(hours=horas_desde),
                    inicio + timedelta(hours=horas_hasta), "Prueba de control"))
            repositorio.revocar_pase(vigilante, pases[0])
            incidencia = repositorio.registrar_incidencia(
                vigilante, 2, None, None, "prueba_control", "baja", "Prueba de control")
            repositorio.resolver_incidencia(vigilante, incidencia, "resuelta", "Cerrada")
            filas = self.rep("vigilante", "r_ctl_seguridad", 1, None)
        finally:
            for id_pase in pases[1:]:
                repositorio.revocar_pase(vigilante, id_pase)
            utiles.cerrar_incidencias_nuevas(desde_incidencia)
            repositorio.eliminar_persona(admin, codigo)

        def eventos(origen, id_registro):
            return sorted(f["evento"] for f in filas
                          if f["origen"] == origen and f["id_registro"] == id_registro)

        self.assertEqual(eventos("pases", pases[0]), ["pase emitido", "pase revocado"])
        self.assertEqual(eventos("pases", pases[1]), ["pase emitido", "pases solapados"])
        self.assertEqual(eventos("pases", pases[2]), ["pase emitido"])
        self.assertEqual(eventos("incidencias", incidencia), ["incidencia nueva", "incidencia resuelta"])
        mias = [f for f in filas if f["origen"] == "pases" and f["id_registro"] in pases]
        self.assertEqual({f["usuario"] for f in mias}, {"U_VIGILANTE"})
        altas = self.rep("vigilante", "r_ctl_seguridad", 1, "alta")
        self.assertEqual({f["nivel"] for f in altas}, {"alta"})

    def test_k03_inhabilitaciones(self):
        limite = float(repositorio.obtener_parametro(self.con["punto"], "LIMITE_FALTAS_PCT"))
        filas = self.rep("docente", "r_ctl_inhabilitaciones", 3)
        self.assertTrue(filas)
        for f in filas:
            self.assertEqual((f["curso"], f["estado_anterior"], f["estado_nuevo"]),
                             ("SIS201", "activa", "inhabilitado"))
            self.assertGreaterEqual(f["pct_faltas"], limite)
        riesgo = {f["codigo"] for f in self.rep("docente", "r_alumnos_en_riesgo", 3)
                  if f["nivel"] == "inhabilitado"}
        self.assertEqual({f["codigo"] for f in filas}, riesgo)

    def test_k05_las_faltas_del_cierre_quedan_anotadas(self):
        filas = self.rep("docente", "r_ctl_cambios_asistencia", 3, 1)
        # una fila por cada falta que informo p_cerrar_sesion (puede ser 0 si la
        # suite ya se corrio antes y todos quedaron inhabilitados)
        for id_sesion, faltas in zip(self.sesiones, self.faltas):
            mias = [f for f in filas if f["bloque"] == "Detalle" and f["id_sesion"] == id_sesion]
            self.assertEqual(len(mias), faltas)
        faltas_anotadas = [f for f in filas if f["bloque"] == "Detalle" and f["usuario"] == "U_ADMIN"]
        self.assertTrue(faltas_anotadas)
        self.assertEqual({(f["cambio"], f["estado_nuevo"]) for f in faltas_anotadas},
                         {("falta registrada", "falta")})

    def test_k04_presencia_estimada(self):
        punto = self.con["punto"]

        def leer(id_punto):
            resultado = repositorio.registrar_acceso(punto, "90000001", id_punto, True, 20, "simulado")
            self.assertEqual(resultado.resultado, "permitido")
            return {f["zona"]: f["presencia_estimada"] for f in self.rep("vigilante", "r_ctl_ocupacion_actual")}

        base = leer(2)      # sale del campus: no cuenta en ninguna zona

        def diferencia(actual):
            return {z: n - base[z] for z, n in actual.items() if n != base[z]}

        puerta, biblioteca, aula = "Puerta Principal", "Biblioteca Central", "Aula A-101"
        self.assertEqual(diferencia(leer(1)), {puerta: 1})
        self.assertEqual(diferencia(leer(3)), {puerta: 1, biblioteca: 1})
        self.assertEqual(diferencia(leer(3)), {puerta: 1})                    # segunda lectura: salio
        self.assertEqual(diferencia(leer(3)), {puerta: 1, biblioteca: 1})
        self.assertEqual(diferencia(leer(4)), {puerta: 1, aula: 1})           # cambio de ambiente
        self.assertEqual(diferencia(leer(2)), {})

    def test_parametros_invalidos(self):
        casos = [
            ("r_ctl_auditoria", (date(2026, 12, 31), date(2026, 1, 1), None), 20001),
            ("r_ctl_auditoria", (None, None, "PASES"), 20001),
            ("r_ctl_seguridad", (0, None), 20001),
            ("r_ctl_seguridad", (7, "critico"), 20001),
            ("r_ctl_inhabilitaciones", (999,), 20002),
            ("r_ctl_cambios_asistencia", (999, 7), 20002),
            ("r_ctl_cambios_asistencia", (None, 366), 20001),
        ]
        for nombre, params, codigo in casos:
            with self.subTest(reporte=nombre, params=params):
                with self.assertRaises(db.ErrorAplicacion) as ctx:
                    self.rep("admin", nombre, *params)
                self.assertEqual(ctx.exception.codigo, codigo)

    def test_ningun_rol_toca_las_tablas_ni_el_paquete_de_control(self):
        for rol in ("admin", "vigilante", "docente", "punto"):
            with self.subTest(rol=rol), self.con[rol].cursor() as cur:
                with self.assertRaises(oracledb.DatabaseError):
                    cur.execute("delete from ctl_presencia")
                with self.assertRaises(oracledb.DatabaseError):
                    cur.execute("begin pkg_control.registrar_presencia(4, 1, systimestamp); end;")


if __name__ == "__main__":
    unittest.main()
