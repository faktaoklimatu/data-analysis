#!/usr/bin/env python
"""Read the yearly SFŽP lists of approved Modernisation Fund projects.

    python sfzp_pdf.py 7250100059 7250100054          # look up applications
    python sfzp_pdf.py --pdf ModF_Projekty_2026.pdf 7250100059

SFŽP publishes one PDF per calendar year at
https://sfzp.gov.cz/dotace-a-pujcky/modernizacni-fond/schvalene-projekty/
("Přehled schválených projektů z Modernizačního fondu za rok YYYY"), listing
every project with a Minister's decision (RM) in that year: Číslo, Výzva,
RM vydáno, Program, Číslo RM, Žadatel, Název akce, Kraj, Dotace (Kč). The
open data (sfzp_aktivni_IS.csv) lacks the project name and region, so
sync_modfond.py takes them from here.

Despite looking like scans, the PDFs have a real text layer and a ruled table
on every page, which pdfplumber reads. Any other column set raises PdfFormatError rather than being guessed at.
"""
import argparse
import datetime as dt
import io
import re
import sys
import urllib.parse

import pdfplumber
import requests

LIST_URL = "https://sfzp.gov.cz/dotace-a-pujcky/modernizacni-fond/schvalene-projekty/"
HEADER = ["Číslo", "Výzva", "RM vydáno", "Program", "Číslo RM", "Žadatel", "Název akce", "Kraj", "Dotace (Kč)"]
# Older PDFs (2025) label the application number column "Reg. číslo".
ALIASES = {"Reg. číslo": "Číslo RM"}
KEYS = ["number", "call", "decision_date", "program", "id", "applicant", "name", "region", "amount"]


class PdfFormatError(ValueError):
    pass


def read_table(page, table) -> list[list]:
    """Cell texts of a ruled table. A row cut off at the bottom of a page has no
    bottom border, so pdfplumber finds only its first cell; the others are read
    by cropping the header's column ranges."""
    cells = table.extract()
    columns = [(c[0], c[2]) for c in table.rows[0].cells if c]
    for row, values in zip(table.rows, cells):
        for j, cell in enumerate(row.cells):
            if cell is None and j < len(columns):
                values[j] = page.crop((columns[j][0], row.bbox[1], columns[j][1], row.bbox[3])).extract_text()
    return cells


def extract_rows(data: bytes) -> list[dict]:
    """All table rows of an SFŽP "Přehled schválených projektů" PDF."""
    rows = []
    with pdfplumber.open(io.BytesIO(data)) as pdf:
        for page_no, page in enumerate(pdf.pages, start=1):
            for found in page.find_tables():
                table = read_table(page, found)
                # Every page repeats the header; a page without the table (cover, notes) has none.
                if not table or "Číslo" not in (table[0][0] or ""):
                    continue
                # (some PDFs have a stray empty column after the last one)
                header = [ALIASES.get(c, c) for c in table[0]]
                if header[: len(HEADER)] != HEADER or any(header[len(HEADER):]):
                    raise PdfFormatError(f"page {page_no}: unexpected table header {table[0]}")
                for cells in table[1:]:
                    if not any(cells):  # blank filler row at the end of a page
                        continue
                    rec: dict = dict(zip(KEYS, (" ".join((c or "").split()) for c in cells[: len(HEADER)])))
                    if not re.fullmatch(r"\d{10}", rec["id"]):
                        raise PdfFormatError(f"page {page_no}: can't read the application number in row {cells}")
                    rec["number"] = int(rec["number"])
                    # Loan programmes list no subsidy amount: 0.
                    rec["amount"] = float(rec["amount"].replace(" ", "").replace("\xa0", "").replace(",", ".") or 0)
                    rec["decision_date"] = dt.datetime.strptime(rec["decision_date"], "%d.%m.%Y").date()
                    rows.append(rec)
    if not rows:
        raise PdfFormatError("no table rows found (a scanned PDF, or the layout changed?)")
    return rows


def pdf_urls(html: str) -> dict[int, str]:
    """Year -> PDF URL, from the list page."""
    out = {}
    for year, href in re.findall(r"za rok (\d{4}).*?href=\"([^\"]+\.pdf)\"", html, re.S | re.I):
        out.setdefault(int(year), urllib.parse.urljoin(LIST_URL, urllib.parse.quote(href, safe="/:%?=&")))
    return out


def fetch(url: str) -> bytes:
    r = requests.get(url, timeout=60, headers={"User-Agent": "faktaoklimatu-dashboard-teplaren"})
    r.raise_for_status()
    return r.content


def lookup(app_ids: list[str], years: list[int] | None = None, pdfs: list[str] | None = None) -> tuple[dict[str, list[dict]], list[str]]:
    """Find applications in the yearly PDFs. Returns ({id: [rows]}, sources),
    where sources are the PDFs (URLs or paths) actually read. An application
    can appear more than once (e.g. after a changed decision)."""
    if pdfs:
        sources = [(p, open(p, "rb").read()) for p in pdfs]
    else:
        urls = pdf_urls(fetch(LIST_URL).decode("utf-8", "replace"))
        if not urls:
            raise PdfFormatError(f"no yearly PDFs found on {LIST_URL}")
        wanted = sorted(set(years)) if years else [max(urls)]
        sources = [(urls[y], fetch(urls[y])) for y in wanted if y in urls]
    found: dict[str, list[dict]] = {i: [] for i in app_ids}
    for src, data in sources:
        for rec in extract_rows(data):
            if rec["id"] in found:
                found[rec["id"]].append({**rec, "source": src})
    return found, [s for s, _ in sources]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("ids", nargs="*", help="Application numbers (Číslo RM) to look up; all rows if omitted with --pdf")
    parser.add_argument("--pdf", action="append", help="Read this local PDF instead of downloading (repeatable)")
    parser.add_argument("--year", type=int, action="append", help="Year(s) of the PDFs to download (default: latest)")
    args = parser.parse_args()
    if not args.ids:
        if not args.pdf:
            parser.error("give application numbers, or --pdf to dump a whole file")
        for p in args.pdf:
            for rec in extract_rows(open(p, "rb").read()):
                print("\t".join(str(rec[k]) for k in KEYS))
        return 0
    found, sources = lookup(args.ids, args.year, args.pdf)
    print("Read:", ", ".join(sources), file=sys.stderr)
    for app_id, recs in found.items():
        if not recs:
            print(f"{app_id}\tnot found")
        for rec in recs:
            print("\t".join(str(rec[k]) for k in KEYS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
