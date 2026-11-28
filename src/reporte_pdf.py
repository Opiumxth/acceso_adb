"""PDF de un reporte, generado en memoria con reportlab (no se guarda en disco).

Recibe las filas que devolvio el REF CURSOR y arma: titulo, fecha y hora local,
parametros usados, tabla y numero de pagina.

Todo texto pasa por escape(): reportlab interpreta etiquetas dentro de un
Paragraph, asi que un dato como "<img src=...>" no debe llegar sin escapar.
"""
import io
import re
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase.pdfmetrics import stringWidth
from reportlab.platypus import LongTable, Paragraph, SimpleDocTemplate, Spacer, TableStyle

MAX_FILAS = 1000      # el PDF muestra como maximo estas filas (el CSV trae todas)
MAX_TEXTO = 400       # y recorta las celdas mas largas
MARGEN = 14 * mm
RELLENO = 8           # espacio horizontal dentro de cada celda, en puntos
_CONTROL = re.compile(r"[\x00-\x1f\x7f]")

_NORMAL = ParagraphStyle("celda", fontName="Helvetica", fontSize=8, leading=10)
_NEGRITA = ParagraphStyle("cabecera", parent=_NORMAL, fontName="Helvetica-Bold")
_TITULO = ParagraphStyle("titulo", fontName="Helvetica-Bold", fontSize=15, leading=19)
_DATO = ParagraphStyle("dato", fontName="Helvetica", fontSize=9, leading=12)


def _limpiar(valor):
    texto = _CONTROL.sub(" ", str(valor))
    if len(texto) > MAX_TEXTO:
        texto = texto[:MAX_TEXTO] + " ... (recortado)"
    return texto


def _parrafo(valor, estilo=_NORMAL):
    return Paragraph(escape(_limpiar(valor)), estilo)


def _anchos(cabeceras, celdas, disponible):
    """Reparte el ancho de la hoja entre las columnas segun su contenido."""
    naturales, minimos = [], []
    for i, cabecera in enumerate(cabeceras):
        textos = [(cabecera, _NEGRITA.fontName)] + [(fila[i], _NORMAL.fontName) for fila in celdas]
        largo = max(stringWidth(t, fuente, _NORMAL.fontSize) for t, fuente in textos)
        palabra = max((stringWidth(p, fuente, _NORMAL.fontSize)
                       for t, fuente in textos for p in t.split()), default=0)
        naturales.append(min(largo, 220) + RELLENO + 1)
        minimos.append(min(palabra, 120) + RELLENO + 1)

    if sum(naturales) <= disponible:                      # sobra espacio: agrandar
        return [n * disponible / sum(naturales) for n in naturales]
    sobra = disponible - sum(minimos)
    if sobra <= 0:                                        # ni los minimos caben: achicar
        return [m * disponible / sum(minimos) for m in minimos]
    faltan = [n - m for n, m in zip(naturales, minimos)]
    return [m + sobra * f / sum(faltan) for m, f in zip(minimos, faltan)]


def generar_pdf(titulo, cabeceras, filas, parametros, generado, usuario, procedimiento,
                comprimir=True):
    """Devuelve los bytes de un PDF.

    cabeceras: nombres de las columnas; filas: lista de listas de texto;
    parametros: lista de (etiqueta, texto); generado: datetime en hora local;
    comprimir=False deja el texto legible dentro del archivo (para las pruebas).
    """
    visibles = [[_limpiar(v) for v in fila] for fila in filas[:MAX_FILAS]]

    # hoja horizontal cuando hay muchas columnas
    pagina = landscape(A4) if len(cabeceras) > 6 else A4
    ancho_util = pagina[0] - 2 * MARGEN

    contenido = [
        _parrafo(titulo, _TITULO),
        Spacer(1, 3 * mm),
        _parrafo(f"Generado: {generado:%Y-%m-%d %H:%M} (hora local del campus) por {usuario}", _DATO),
        _parrafo(f"Procedimiento: {procedimiento}", _DATO),
        _parrafo("Parámetros: " + ("; ".join(f"{e}: {t}" for e, t in parametros)
                                    if parametros else "ninguno"), _DATO),
        _parrafo(f"Filas: {len(filas)}", _DATO),
        Spacer(1, 5 * mm),
    ]

    if not visibles:
        contenido.append(_parrafo("Sin resultados para los parámetros indicados.", _DATO))
    else:
        datos = [[_parrafo(c, _NEGRITA) for c in cabeceras]]
        datos += [[Paragraph(escape(v), _NORMAL) for v in fila] for fila in visibles]
        tabla = LongTable(datos, colWidths=_anchos(list(cabeceras), visibles, ancho_util),
                          repeatRows=1, splitInRow=1)
        tabla.setStyle(TableStyle([
            ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#dbe4ee")),
            ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#f4f6f8")]),
            ("GRID", (0, 0), (-1, -1), 0.4, colors.HexColor("#9aa5b1")),
            ("VALIGN", (0, 0), (-1, -1), "TOP"),
            ("LEFTPADDING", (0, 0), (-1, -1), RELLENO / 2),
            ("RIGHTPADDING", (0, 0), (-1, -1), RELLENO / 2),
        ]))
        contenido.append(tabla)
        if len(filas) > MAX_FILAS:
            contenido.append(Spacer(1, 3 * mm))
            contenido.append(_parrafo(
                f"Se muestran las primeras {MAX_FILAS} de {len(filas)} filas. "
                "Descargue el CSV para verlas todas.", _DATO))

    def pie(lienzo, documento):
        lienzo.saveState()
        lienzo.setFont("Helvetica", 8)
        lienzo.setFillColor(colors.HexColor("#52606d"))
        lienzo.drawString(MARGEN, 8 * mm, f"Control de Acceso Universitario - {_limpiar(titulo)}")
        lienzo.drawRightString(pagina[0] - MARGEN, 8 * mm, f"Página {documento.page}")
        lienzo.restoreState()

    salida = io.BytesIO()
    documento = SimpleDocTemplate(
        salida, pagesize=pagina, leftMargin=MARGEN, rightMargin=MARGEN,
        topMargin=MARGEN, bottomMargin=16 * mm, title=titulo, author="Panel de Control de Acceso",
        pageCompression=1 if comprimir else 0)
    documento.build(contenido, onFirstPage=pie, onLaterPages=pie)
    return salida.getvalue()
