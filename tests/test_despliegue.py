"""Pruebas de lo necesario para desplegar: configuracion por variables de
entorno y deploy/cargar_base.sh (solo sus rechazos: no toca la base).

    ./venv/bin/python -m unittest tests.test_despliegue -v
"""
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RAIZ / "src"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import app as panel_app  # noqa: E402
import config  # noqa: E402
import db  # noqa: E402
import repositorio  # noqa: E402
from test_panel import Sesion, requiere_panel  # noqa: E402

SECRETO = "s" * 40


def variables(ruta):
    return {linea.split("=", 1)[0].strip() for linea in ruta.read_text(encoding="utf-8").splitlines()
            if "=" in linea and not linea.lstrip().startswith("#")}


class TestOpcionesDelPanel(unittest.TestCase):
    def test_en_local_nada_cambia(self):
        opciones = config.opciones_panel({})
        self.assertFalse(opciones["produccion"] or opciones["debug"]
                         or opciones["cookie_segura"] or opciones["proxy"])
        self.assertEqual((opciones["host"], opciones["puerto"]), ("127.0.0.1", 5000))

    def test_produccion_exige_clave_secreta_larga(self):
        for secreto in (None, "", "corta"):
            with self.subTest(secreto=secreto), self.assertRaises(config.ConfiguracionInsegura):
                config.opciones_panel({"PANEL_ENTORNO": "produccion", "PANEL_SECRET_KEY": secreto})

    def test_produccion_apaga_debug_y_usa_cookies_seguras(self):
        opciones = config.opciones_panel(
            {"PANEL_ENTORNO": "produccion", "PANEL_SECRET_KEY": SECRETO, "PANEL_DEBUG": "1"})
        self.assertFalse(opciones["debug"])
        self.assertTrue(opciones["cookie_segura"])
        tunel = config.opciones_panel({"PANEL_ENTORNO": "produccion", "PANEL_SECRET_KEY": SECRETO,
                                       "PANEL_COOKIE_SEGURA": "0", "PANEL_PROXY": "1"})
        self.assertFalse(tunel["cookie_segura"])
        self.assertTrue(tunel["proxy"])

    def test_debug_solo_en_esta_maquina(self):
        self.assertTrue(config.opciones_panel({"PANEL_DEBUG": "1"})["debug"])
        self.assertFalse(config.opciones_panel({"PANEL_DEBUG": "1", "PANEL_HOST": "0.0.0.0"})["debug"])


class TestVariablesDeEntorno(unittest.TestCase):
    def test_el_servicio_oracle_sale_del_entorno(self):
        codigo = "import sys; sys.path.insert(0, 'src'); import config; print(config.ORACLE_DSN)"
        salida = subprocess.run(
            [sys.executable, "-c", codigo], cwd=RAIZ, capture_output=True, text=True, check=True,
            env={**os.environ, "ORACLE_DSN": "servidor:1521/FREEPDB1"})
        self.assertEqual(salida.stdout.strip(), "servidor:1521/FREEPDB1")

    def test_las_claves_salen_del_entorno(self):
        with mock.patch.dict(os.environ, {"DB_PASSWORD_DOCENTE": "otra", "DB_USER_DOCENTE": "u_x"}):
            self.assertEqual(config.credenciales("docente"), ("u_x", "otra"))

    def test_las_plantillas_de_env_tienen_las_mismas_variables_obligatorias(self):
        necesarias = {"ORACLE_DSN", "ORACLE_SYSTEM_PASSWORD", "ORACLE_OWNER_PASSWORD",
                      "DB_PASSWORD_ADMIN", "DB_PASSWORD_DOCENTE", "DB_PASSWORD_VIGILANTE",
                      "DB_PASSWORD_PUNTO", "PANEL_PASSWORD_ADMIN", "PANEL_PASSWORD_VIGILANTE",
                      "PANEL_PASSWORD_DOCENTE"}
        for nombre in (".env.example", ".env.ejemplo"):
            with self.subTest(plantilla=nombre):
                self.assertLessEqual(necesarias, variables(RAIZ / nombre))
        self.assertIn("PANEL_SECRET_KEY", variables(RAIZ / ".env.ejemplo"))


class TestCargarBase(unittest.TestCase):
    """El script debe negarse ANTES de tocar la base."""

    def ejecutar(self, contenido, *opciones):
        with tempfile.TemporaryDirectory() as carpeta:
            archivo = Path(carpeta) / "env"
            archivo.write_text(contenido, encoding="utf-8")
            # sin las variables de .env que config ya cargo en este proceso
            entorno = {"PATH": os.environ["PATH"], "ENV_FILE": str(archivo)}
            return subprocess.run(["bash", "deploy/cargar_base.sh", *opciones], cwd=RAIZ,
                                  capture_output=True, text=True, timeout=30, env=entorno)

    def test_produccion_rechaza_la_plantilla_sin_completar(self):
        salida = self.ejecutar((RAIZ / ".env.ejemplo").read_text(encoding="utf-8"))
        self.assertEqual(salida.returncode, 1)
        self.assertIn("ponga en .env una clave propia", salida.stderr)

    def test_produccion_rechaza_las_claves_de_demostracion(self):
        demo = (RAIZ / ".env.example").read_text(encoding="utf-8") + "\nPANEL_ENTORNO=produccion\n"
        salida = self.ejecutar(demo)
        self.assertEqual(salida.returncode, 1)
        self.assertIn("clave propia", salida.stderr)

    def test_rechaza_comillas_en_una_clave_y_opciones_desconocidas(self):
        self.assertIn("no puede contener comillas", self.ejecutar('DB_PASSWORD_ADMIN=a"b\n').stderr)
        self.assertIn("opcion desconocida", self.ejecutar("", "--borrar").stderr)

    def test_la_ayuda_lista_las_opciones(self):
        salida = self.ejecutar("", "--help")
        self.assertEqual(salida.returncode, 0)
        for opcion in ("--reiniciar", "--si", "--demo", "--claves"):
            self.assertIn(opcion, salida.stdout)

    def test_incluye_todos_los_scripts_en_orden(self):
        scripts = sorted(p.name for p in (RAIZ / "sql").glob("[0-9][0-9]_*.sql"))
        self.assertEqual(
            [s[:2] for s in scripts],
            ["00", "01", "02", "03", "04", "05", "07", "08", "09", "10", "99"])
        texto = (RAIZ / "deploy" / "cargar_base.sh").read_text(encoding="utf-8")
        self.assertIn('"$RAIZ"/sql/0[1-9]_*.sql "$RAIZ"/sql/10_permisos.sql', texto)


@requiere_panel
class TestServidorSinCamara(unittest.TestCase):
    def test_borrar_una_persona_funciona_sin_opencv(self):
        admin = Sesion("admin")
        codigo = "82" + os.urandom(3).hex().translate(str.maketrans("abcdef", "012345"))
        conn = db.get_connection("admin")
        try:
            repositorio.registrar_persona(conn, codigo, "Sin Camara", codigo, "visitante")
        finally:
            conn.close()
        with mock.patch.dict(sys.modules, {"biometria": None}):    # import biometria falla
            with self.assertLogs(panel_app.app.logger, "WARNING"):
                estado, html = admin.post(f"/personas/{codigo}/eliminar")
        self.assertEqual(estado, 200)
        self.assertIn(f"Persona {codigo} eliminada", html)


if __name__ == "__main__":
    unittest.main()
