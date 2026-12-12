#!/usr/bin/env python3
"""
Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen
Original game by Al Lowe (Sierra On-Line)

keysheet.py: the key sheet (KEYS.md) as a PDF to print (KEYS.pdf).

TL;DR:
    python3 tools/keysheet.py            (from Engine: ../KEYS.md -> ../KEYS.pdf)
    python3 tools/keysheet.py IN.md OUT.pdf

It reads only the little Markdown KEYS.md uses: # and ## headings,
paragraphs, **bold**, `code` and tables. Edit KEYS.md, then run this again.
Needs pip install reportlab. Python 3.8+.
"""
import re
import sys
from pathlib import Path

from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.platypus import KeepTogether, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

HERE = Path(__file__).resolve().parent
INK = colors.HexColor("#202020")
HEAD = colors.HexColor("#5B2C83")       # Larry's leisure suit is white; the heading's a lounge purple
STRIPE = colors.HexColor("#F2ECF7")

BODY = ParagraphStyle("body", fontName="Helvetica", fontSize=9, leading=11.5, textColor=INK, spaceAfter=5)
CELL = ParagraphStyle("cell", parent=BODY, fontSize=8.5, leading=10.5, spaceAfter=0)
CELL_HEAD = ParagraphStyle("cellhead", parent=CELL, fontName="Helvetica-Bold", textColor=colors.white)
H1 = ParagraphStyle("h1", fontName="Helvetica-Bold", fontSize=17, leading=21, textColor=HEAD, spaceAfter=8)
H2 = ParagraphStyle("h2", fontName="Helvetica-Bold", fontSize=12, leading=15, textColor=HEAD,
                    spaceBefore=8, spaceAfter=4)


def inline(text):
    """**bold** and `code` as reportlab's mark-up"""
    text = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    return re.sub(r"`(.+?)`", r'<font name="Courier">\1</font>', text)


def table(rows, width):
    head, body = rows[0], rows[2:]                  # (rows[1] is the |---| line)
    data = [[Paragraph(inline(c), CELL_HEAD) for c in head]]
    data += [[Paragraph(inline(c), CELL) for c in r] for r in body]
    n = len(head)
    first = 0.34 if n == 3 else 0.26 if n == 4 else 0.4
    cols = [width * first] + [width * (1 - first) / (n - 1)] * (n - 1)
    t = Table(data, colWidths=cols, repeatRows=1)
    style = [("BACKGROUND", (0, 0), (-1, 0), HEAD),
             ("VALIGN", (0, 0), (-1, -1), "TOP"),
             ("LINEBELOW", (0, 0), (-1, -1), 0.25, colors.HexColor("#C8B8D8")),
             ("TOPPADDING", (0, 0), (-1, -1), 2), ("BOTTOMPADDING", (0, 0), (-1, -1), 2)]
    style += [("BACKGROUND", (0, i), (-1, i), STRIPE) for i in range(2, len(data), 2)]
    t.setStyle(TableStyle(style))
    return t


def build(md, out):
    doc = SimpleDocTemplate(str(out), pagesize=A4, leftMargin=16 * mm, rightMargin=16 * mm,
                            topMargin=12 * mm, bottomMargin=12 * mm,
                            title="Leisure Suit Larry 1 on the Spectrum Next: the keys")
    width = doc.width
    story, section, para, rows = [], [], [], []        # (a ## section is kept on one page)

    def end_block():
        nonlocal para, rows
        if para:
            section.append(Paragraph(inline(" ".join(para)), BODY))
            para = []
        if rows:
            section.extend([table(rows, width), Spacer(1, 6)])
            rows = []

    def end_section():
        nonlocal section
        end_block()
        if section:
            story.append(KeepTogether(section))
            section = []

    for line in md.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if s.startswith("|"):
            if para:
                end_block()
            rows.append([c.strip() for c in s.strip("|").split("|")])
            continue
        if rows or not s:
            end_block()
        if not s:
            continue
        if s.startswith("## "):
            end_section()
            section.append(Paragraph(inline(s[3:]), H2))
        elif s.startswith("# "):
            end_section()
            story.append(Paragraph(inline(s[2:]), H1))
        else:
            para.append(s)
    end_section()
    doc.build(story)


def main():
    md = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parent.parent / "KEYS.md"
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else md.with_suffix(".pdf")
    build(md, out)
    print("wrote", out)


if __name__ == "__main__":
    main()
