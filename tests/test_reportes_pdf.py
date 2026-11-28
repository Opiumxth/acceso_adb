"""Pruebas de los reportes en PDF del panel y de su catalogo.

    ./venv/bin/python -m unittest tests.test_reportes_pdf -v

Las primeras no necesitan Oracle. Las demas usan el cliente de pruebas de Flask
con cada rol contra la base real.
"""
import inspect
import re
import sys
import unittest
from datetime import datetime, timedelta
from pathlib import Path
from unittest import mock
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

import oracledb

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import app as panel_app  # noqa: E402
import db  # noqa: E402
import panel  # noqa: E402
import reporte_pdf  # noqa: E402
import repositorio  # noqa: E402
from test_panel import ROLES, Sesion, requiere_panel  # noqa: E402

# valores para los parametros obligatorios (y algunos opcionales de ejemplo).
# Un reporte nuevo con parametros obligatorios necesita una entrada aqui.
EJEMPLOS = {
    "asistencia-seccion": {"id_seccion": "1"},
    "asistencia-sesion": {"id_sesion": "6"},
    "ficha-estudiante": {"codigo": "25200001"},
    "proyeccion-inhabilitacion": {"id_seccion": "1"},
    "cierre-asistencia": {"id_seccion": "1"},
    "indice-puntualidad": {"id_seccion": "1"},
    "conciliacion-sesion": {"id_sesion": "6"},
    "zonas-permitidas": {"codigo": "25200001"},
}


def pdf(filas, cabeceras=("Código", "Nombre"), titulo="Reporte de prueba", parametros=()):
    return reporte_pdf.generar_pdf(
        titulo=titulo, cabeceras=list(cabeceras), filas=filas, parametros=list(parametros),
        generado=datetime(2026, 12, 1, 9, 30), usuario="Administrador",
        procedimiento="r_prueba", comprimir=False)


def texto_dibujado(documento):
    """Une los trozos de texto que el PDF dibuja (reportlab parte los parrafos)."""
    return b"".join(re.findall(rb"\(((?:\\.|[^\\()])*)\) Tj", documento))


def paginas(documento):
    return len(re.findall(rb"/Type /Page\b", documento))


class TestGeneradorPDF(unittest.TestCase):
    def test_empieza_y_termina_como_un_pdf(self):
        documento = pdf([["25200001", "Ana Torres"]])
        self.assertTrue(documento.startswith(b"%PDF-"))
        self.assertIn(b"%%EOF", documento[-32:])

    def test_titulo_fecha_parametros_tabla_y_numero_de_pagina(self):
        documento = pdf([["25200001", "Ana Torres"]], parametros=[("Estado", "activo")])
        for texto in (b"Reporte de prueba", b"2026-12-01 09:30", b"Estado: activo",
                      b"r_prueba", b"25200001", b"Ana Torres", b"Filas: 1", b"gina 1"):
            with self.subTest(texto=texto):
                self.assertIn(texto, documento)

    def test_varias_paginas_numeradas(self):
        documento = pdf([[str(n), "fila"] for n in range(200)])
        self.assertGreaterEqual(paginas(documento), 3)
        self.assertIn(b"gina 3", documento)

    def test_los_datos_no_se_interpretan_como_etiquetas(self):
        peligroso = "<img src='/etc/hostname'/> <b>negrita</b> & <para>"
        documento = pdf([[peligroso, "</font>"]], titulo="<i>t</i>",
                        parametros=[("<b>", "<br/>")])
        self.assertNotIn(b"/Subtype /Image", documento)
        texto = texto_dibujado(documento)             # aparece tal cual, como texto
        self.assertIn(b"<b>negrita</b>", texto)
        self.assertIn(b"<img src='/etc/hostname'/>", texto)

    def test_celdas_enormes_muchas_columnas_y_caracteres_raros(self):
        cabeceras = [f"Columna {n}" for n in range(14)]
        fila = ["x" * 4000, "palabra " * 600, "\x00\x07 \U0001F600 漢", "-"] + ["dato"] * 10
        documento = pdf([fila] * 5, cabeceras=cabeceras)
        self.assertTrue(documento.startswith(b"%PDF-"))

    def test_sin_filas_y_limite_de_filas(self):
        self.assertIn(b"Sin resultados", pdf([], cabeceras=()))
        with mock.patch.object(reporte_pdf, "MAX_FILAS", 5):
            documento = pdf([[str(n), "fila"] for n in range(9)])
        self.assertIn(b"primeras 5 de 9 filas", documento)


class TestCatalogo(unittest.TestCase):
    def test_entradas_bien_formadas(self):
        categorias = {c for c, _, _ in panel.CATEGORIAS}
        self.assertEqual(len(panel.CATEGORIAS), 4)
        for clave, r in panel.REPORTES.items():
            with self.subTest(reporte=clave):
                self.assertRegex(clave, r"^[a-z0-9-]+$")
                self.assertRegex(r["procedimiento"], r"^r_[a-z0-9_]+$")
                self.assertIn(r["categoria"], categorias | {None})
                self.assertTrue(r["roles"] <= set(panel.ROLES) and "admin" in r["roles"])
                for p in r["parametros"]:
                    self.assertIn(p["tipo"], ("seccion", "zona", "sesion", "numero", "codigo",
                                              "fecha", "opcion"))
                    self.assertNotIn(p["nombre"], ("clave", "ejecutar", "formato", "descargar"))
                    if p["tipo"] == "opcion":
                        self.assertTrue(p["opciones"])

    def test_los_35_reportes_en_sus_categorias(self):
        # los minimos que pide el curso: 10 + 10 + 10 + 5 (se pueden agregar mas)
        por_categoria = {cat: len(lista) for cat, _, _, lista in panel.reportes_por_categoria("admin")}
        for categoria, minimo in (("basicos", 10), ("especificos", 10), ("completos", 10), ("control", 5)):
            self.assertGreaterEqual(por_categoria[categoria], minimo, categoria)
        procedimientos = [r["procedimiento"] for r in panel.REPORTES.values() if r["categoria"]]
        self.assertEqual(len(set(procedimientos)), len(procedimientos), "procedimiento repetido")

    def test_tipos_numero_y_codigo(self):
        numero = {"nombre": "n", "etiqueta": "Meses", "tipo": "numero"}
        codigo = {"nombre": "c", "etiqueta": "Código", "tipo": "codigo", "obligatorio": True}
        self.assertEqual(panel.convertir_parametro(numero, "12"), 12)
        self.assertEqual(panel.convertir_parametro(codigo, "25200001"), "25200001")
        for definicion, texto in ((numero, "-1"), (numero, "1.5"), (numero, "²"),
                                  (numero, "9" * 50), (codigo, "123"), (codigo, "2520000a"), (codigo, "")):
            with self.subTest(texto=texto):
                with self.assertRaises(ValueError):
                    panel.convertir_parametro(definicion, texto)

    def test_el_generador_no_arma_nombres_con_texto_del_usuario(self):
        fuente = inspect.getsource(panel_app._ejecutar_reporte)
        self.assertIn('consultar(definicion["procedimiento"]', fuente)


@requiere_panel
class TestPDFEnElPanel(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sesiones = {rol: Sesion(rol) for rol in ROLES}

    def pedir(self, rol, clave, sufijo="/pdf", **parametros):
        consulta = urlencode(parametros)
        return self.sesiones[rol].c.get(f"/reportes/{clave}{sufijo}" + (f"?{consulta}" if consulta else ""))

    def test_cada_reporte_y_rol(self):
        for clave, definicion in panel.REPORTES.items():
            for rol in ROLES:
                with self.subTest(reporte=clave, rol=rol):
                    respuesta = self.pedir(rol, clave, **EJEMPLOS.get(clave, {}))
                    if rol not in definicion["roles"]:
                        self.assertEqual(respuesta.status_code, 403)
                        self.assertNotEqual(respuesta.mimetype, "application/pdf")
                        continue
                    self.assertEqual(respuesta.status_code, 200)
                    self.assertEqual(respuesta.mimetype, "application/pdf")
                    self.assertTrue(respuesta.data.startswith(b"%PDF-"))
                    self.assertEqual(respuesta.headers["Content-Disposition"],
                                     f'inline; filename="{clave}.pdf"')
                    self.assertEqual(respuesta.headers["Cache-Control"], "no-store")

    def test_los_roles_del_catalogo_coinciden_con_oracle(self):
        conexiones = {rol: db.get_connection(rol) for rol in ROLES}
        try:
            for clave, definicion in panel.REPORTES.items():
                argumentos = [panel.convertir_parametro(p, EJEMPLOS.get(clave, {}).get(p["nombre"], ""))
                              for p in definicion["parametros"]]
                for rol, conn in conexiones.items():
                    with self.subTest(reporte=clave, rol=rol):
                        if rol in definicion["roles"]:
                            repositorio.consultar_cursor(conn, definicion["procedimiento"], *argumentos)
                        else:
                            with self.assertRaises(oracledb.DatabaseError) as ctx:
                                repositorio.consultar_cursor(conn, definicion["procedimiento"], *argumentos)
                            self.assertIn("PLS-00201", str(ctx.exception))
        finally:
            for conn in conexiones.values():
                conn.close()

    def test_descarga(self):
        respuesta = self.pedir("admin", "zonas-resumen", descargar=1)
        self.assertEqual(respuesta.status_code, 200)
        self.assertEqual(respuesta.headers["Content-Disposition"], 'attachment; filename="zonas-resumen.pdf"')
        self.assertTrue(respuesta.data.startswith(b"%PDF-"))

    def test_parametros_invalidos_dan_400(self):
        casos = [
            ("asistencia-seccion", {}, "Falta el dato"),
            ("asistencia-seccion", {"id_seccion": "abc"}, "debe ser un número"),
            ("asistencia-seccion", {"id_seccion": "999"}, "La seccion 999 no existe"),
            ("ranking-tardanzas", {"desde": "2026-12-31", "hasta": "2026-01-01"}, "no puede ser posterior"),
            ("accesos-por-resultado", {"desde": "ayer"}, "AAAA-MM-DD"),
            ("incidencias", {"estado": "' or 1=1 --"}, "valor no válido"),
            ("personas-nuevas", {"meses": "0"}, "entre 1 y 60"),
            ("flujo-por-hora", {"id_zona": "99"}, "La zona 99 no existe"),
        ]
        for clave, parametros, mensaje in casos:
            with self.subTest(reporte=clave, parametros=parametros):
                respuesta = self.pedir("admin", clave, **parametros)
                self.assertEqual(respuesta.status_code, 400)
                self.assertNotEqual(respuesta.mimetype, "application/pdf")
                self.assertIn(mensaje, respuesta.get_data(as_text=True))

    def test_reporte_inexistente_y_sin_sesion(self):
        self.assertEqual(self.pedir("admin", "no-existe").status_code, 404)
        self.assertEqual(self.pedir("admin", "r_zonas_resumen").status_code, 404)
        respuesta = panel_app.app.test_client().get("/reportes/zonas-resumen/pdf")
        self.assertEqual(respuesta.status_code, 302)
        self.assertIn("/login", respuesta.headers["Location"])

    def test_la_pagina_incrusta_el_pdf_con_sus_botones(self):
        _, html = self.sesiones["docente"].get("/reportes/asistencia-seccion?ejecutar=1&id_seccion=1")
        self.assertIn('<iframe class="visor-pdf" src="/reportes/asistencia-seccion/pdf?id_seccion=1"', html)
        self.assertIn("/reportes/asistencia-seccion/pdf?descargar=1&amp;id_seccion=1", html)
        self.assertIn("Descargar PDF", html)
        self.assertIn("Descargar CSV", html)

    def test_sin_ejecutar_o_con_error_no_hay_visor(self):
        for ruta in ("/reportes/asistencia-seccion", "/reportes/asistencia-seccion?ejecutar=1&id_seccion=999"):
            with self.subTest(ruta=ruta):
                estado, html = self.sesiones["admin"].get(ruta)
                self.assertEqual(estado, 200)
                self.assertNotIn("<iframe", html)

    def test_parametros_ajenos_no_llegan_a_los_enlaces(self):
        estado, html = self.sesiones["admin"].get(
            "/reportes/zonas-resumen?clave=x&_scheme=javascript&_external=1&extra=%3Cscript%3E")
        self.assertEqual(estado, 200)
        self.assertNotIn("javascript:", html)
        self.assertNotIn("extra=", html)

    def test_el_indice_agrupa_en_cuatro_categorias(self):
        for rol in ROLES:
            with self.subTest(rol=rol):
                _, html = self.sesiones[rol].get("/reportes")
                for categoria, _, _ in panel.CATEGORIAS:
                    self.assertIn(f'id="{categoria}"', html)
                self.assertNotIn("r_asistencia_sesion", html)

    def test_el_docente_no_ve_reportes_de_seguridad(self):
        _, html = self.sesiones["docente"].get("/reportes")
        for procedimiento in ("r_accesos_denegados", "r_incidencias", "r_pases_vigentes",
                              "r_accesos_por_resultado", "r_restricciones_duracion"):
            self.assertNotIn(procedimiento, html)

    def test_el_pdf_recibe_hora_local_y_parametros_legibles(self):
        with mock.patch.object(reporte_pdf, "generar_pdf", wraps=reporte_pdf.generar_pdf) as espia:
            self.assertEqual(self.pedir("docente", "sesiones-por-estado", id_seccion="1").status_code, 200)
        datos = espia.call_args.kwargs
        ahora = datetime.now(ZoneInfo("America/Lima")).replace(tzinfo=None)
        self.assertLess(abs(datos["generado"] - ahora), timedelta(minutes=2))
        self.assertEqual(datos["usuario"], "Docente")
        self.assertEqual(datos["parametros"][0][0], "Sección")
        self.assertIn("SIS301", datos["parametros"][0][1])


if __name__ == "__main__":
    unittest.main()
