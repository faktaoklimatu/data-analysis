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

Despite looking like scans, the PDFs (checked for 2026) have a real text
layer: a header image plus text in embedded CID fonts with ToUnicode maps.
This module parses that with the standard library only (zlib + regexes), no
PDF package needed. It handles exactly what these files use (FlateDecode
streams, Type0/Identity-H fonts, Tm/Tf/TJ/Tj operators); if SFŽP ever starts
publishing real scans or changes the generator, `extract_rows` raises
instead of returning garbage.
"""
import argparse
import datetime as dt
import re
import sys
import urllib.parse
import zlib

LIST_URL = "https://sfzp.gov.cz/dotace-a-pujcky/modernizacni-fond/schvalene-projekty/"
HEADER = ["Číslo", "Výzva", "RM vydáno", "Program", "Číslo RM", "Žadatel", "Název akce", "Kraj", "Dotace (Kč)"]
REGIONS = [
    "Hlavní město Praha", "Středočeský kraj", "Jihočeský kraj", "Plzeňský kraj", "Karlovarský kraj",
    "Ústecký kraj", "Liberecký kraj", "Královéhradecký kraj", "Pardubický kraj", "Kraj Vysočina",
    "Jihomoravský kraj", "Olomoucký kraj", "Zlínský kraj", "Moravskoslezský kraj",
]
KEYS = ["number", "call", "decision_date", "program", "id", "applicant", "name", "region", "amount"]


class PdfFormatError(ValueError):
    pass


# --- Minimal PDF reading -----------------------------------------------------

class _Pdf:
    def __init__(self, data: bytes):
        self.objs = {int(n): body for n, body in re.findall(rb"(\d+) 0 obj(.*?)endobj", data, re.S)}
        if not self.objs:
            raise PdfFormatError("no PDF objects found")

    def stream(self, n: int) -> bytes:
        head, _, rest = self.objs[n].partition(b"stream")
        rest = rest[2:] if rest[:2] == b"\r\n" else rest[1:]
        rest = rest[: rest.rfind(b"endstream")].rstrip(b"\r\n")
        if b"FlateDecode" in head:
            return zlib.decompressobj().decompress(rest)
        return rest

    def ref(self, body: bytes, key: bytes) -> int | None:
        m = re.search(rb"/" + key + rb"\s+(\d+) 0 R", body)
        return int(m.group(1)) if m else None

    def pages(self) -> list[int]:
        """Page object numbers in document order."""
        root = [b for b in self.objs.values() if re.search(rb"/Type\s*/Pages\b", b) and b"/Parent" not in b]
        if len(root) != 1:
            raise PdfFormatError("can't find the page tree root")

        def walk(body: bytes) -> list[int]:
            kids = re.search(rb"/Kids\s*\[(.*?)\]", body, re.S)
            out = []
            for k in re.findall(rb"(\d+) 0 R", kids.group(1)):
                kb = self.objs[int(k)]
                out += walk(kb) if re.search(rb"/Type\s*/Pages\b", kb) else [int(k)]
            return out

        return walk(root[0])


class _Font:
    def __init__(self, pdf: _Pdf, n: int):
        body = pdf.objs[n]
        if b"/Identity-H" not in body:
            raise PdfFormatError(f"font {n}: only Identity-H fonts are supported")
        tu = pdf.ref(body, b"ToUnicode")
        if tu is None:
            raise PdfFormatError(f"font {n} has no ToUnicode map (a scanned PDF?)")
        self.uni = self._cmap(pdf.stream(tu).decode("latin1"))
        self.widths = {}
        w = re.search(rb"/W\s+(\d+) 0 R", body)
        warr = pdf.objs[int(w.group(1))] if w else (re.search(rb"/W\s*(\[.*?\]\s*\])", body, re.S) or [b"", b""])[1]
        self._parse_widths(warr.decode("latin1"))
        dw = re.search(rb"/DW\s+(\d+)", body)
        self.default_width = int(dw.group(1)) if dw else 1000

    @staticmethod
    def _cmap(text: str) -> dict[int, str]:
        m = {}
        for blk in re.findall(r"beginbfchar(.*?)endbfchar", text, re.S):
            for a, b in re.findall(r"<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>", blk):
                m[int(a, 16)] = bytes.fromhex(b).decode("utf-16-be")
        for blk in re.findall(r"beginbfrange(.*?)endbfrange", text, re.S):
            for a, b, c in re.findall(r"<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>", blk):
                for i in range(int(a, 16), int(b, 16) + 1):
                    m[i] = chr(int(c, 16) + i - int(a, 16))
        return m

    def _parse_widths(self, text: str) -> None:
        tokens = re.findall(r"\[|\]|[\d.]+", text.strip()[1:-1] if text.strip().startswith("[") else text)
        i = 0
        while i < len(tokens):
            first = int(float(tokens[i]))
            if tokens[i + 1] == "[":
                j = i + 2
                cid = first
                while tokens[j] != "]":
                    self.widths[cid] = float(tokens[j])
                    cid += 1
                    j += 1
                i = j + 1
            else:
                last, w = int(float(tokens[i + 1])), float(tokens[i + 2])
                for cid in range(first, last + 1):
                    self.widths[cid] = w
                i += 3

    def decode(self, hexstr: str) -> list[tuple[str, float]]:
        """Hex string of 2-byte CIDs -> [(text, width in 1/1000 em)]."""
        out = []
        for i in range(0, len(hexstr) - 3, 4):
            cid = int(hexstr[i : i + 4], 16)
            out.append((self.uni.get(cid, "�"), self.widths.get(cid, self.default_width)))
        return out


def _text_items(pdf: _Pdf, page: int) -> list[tuple[float, float, float, str]]:
    """Text runs on a page as (y, x_start, x_end, text), in text space units.
    A TJ kerning gap wider than one em starts a new run (that's how the
    generator moves between table cells within one TJ)."""
    body = pdf.objs[page]
    res = pdf.ref(body, b"Resources")
    res_body = pdf.objs[res] if res is not None else body
    fonts = {}
    for name, n in re.findall(rb"/(\w+)\s+(\d+) 0 R", re.search(rb"/Font\s*<<(.*?)>>", res_body, re.S).group(1)):
        fonts[name.decode()] = _Font(pdf, int(n))
    contents = re.search(rb"/Contents\s*(\[.*?\]|\d+ 0 R)", body, re.S).group(1)
    cs = b"".join(pdf.stream(int(n)) for n in re.findall(rb"(\d+) 0 R", contents)).decode("latin1")

    items = []
    font, size, x, y = None, 0.0, 0.0, 0.0
    op = re.compile(r"/(\w+) ([-\d.]+) Tf|[-\d.]+ [-\d.]+ [-\d.]+ [-\d.]+ ([-\d.]+) ([-\d.]+) Tm|\[([^\]]*)\]\s*TJ|<([0-9A-Fa-f]*)>\s*Tj")
    for m in op.finditer(cs):
        if m.group(1):
            font, size = fonts[m.group(1)], float(m.group(2))
        elif m.group(3):
            x, y = float(m.group(3)), float(m.group(4))
        else:
            if font is None:
                raise PdfFormatError("text shown before a font was set")
            parts = m.group(5) if m.group(5) is not None else f"<{m.group(6)}>"
            run, start, cur = "", x, x
            for hexstr, kern in re.findall(r"<([0-9A-Fa-f]*)>|(-?[\d.]+)", parts):
                if hexstr:
                    for ch, w in font.decode(hexstr):
                        run += ch
                        cur += w / 1000 * size
                elif kern:
                    shift = -float(kern) / 1000 * size
                    if shift > size and run.strip():
                        items.append((y, start, cur, run.strip()))
                        run, start = "", cur + shift
                    elif not run:
                        start = cur + shift
                    cur += shift
            if run.strip():
                items.append((y, start, cur, run.strip()))
            x = cur
    return items


# --- Table reconstruction ----------------------------------------------------

def extract_rows(data: bytes) -> list[dict]:
    """All table rows of an SFŽP "Přehled schválených projektů" PDF."""
    pdf = _Pdf(data)
    rows = []
    for page_no, page in enumerate(pdf.pages(), start=1):
        items = _text_items(pdf, page)
        header = [it for it in items if it[3] in HEADER]
        hy = {round(it[0]) for it in header}
        if len(header) != len(HEADER) or len(hy) != 1:
            if any(it[3] == "Číslo" for it in items):
                raise PdfFormatError(f"page {page_no}: unexpected table header {[it[3] for it in header]}")
            continue  # a page without the table (cover, notes)
        header_y = header[0][0]
        header.sort(key=lambda it: it[1])
        if [it[3] for it in header] != HEADER:
            raise PdfFormatError(f"page {page_no}: unexpected column order {[it[3] for it in header]}")
        # Column boundaries: halfway between the header labels' centres.
        centres = [(it[1] + it[2]) / 2 for it in header]
        bounds = [(a + b) / 2 for a, b in zip(centres, centres[1:])]

        def column(it) -> int:
            c = (it[1] + it[2]) / 2
            return sum(c > b for b in bounds)

        body = [it for it in items if it[0] > header_y + 5]
        # Each row starts with its running number in the first column.
        anchors = sorted(it[0] for it in body if column(it) == 0 and re.fullmatch(r"\d+", it[3]))
        if not anchors:
            continue
        pitch = min((b - a for a, b in zip(anchors, anchors[1:])), default=32.0)
        for ay in anchors:
            cells = [[] for _ in HEADER]
            for it in body:
                if abs(it[0] - ay) < pitch / 2:
                    cells[column(it)].append(it)
            values = [" ".join(t[3] for t in sorted(c, key=lambda t: (round(t[0]), t[1]))) for c in cells]
            rec = dict(zip(KEYS, values))
            if not rec["region"]:
                # A long project name can run into the region column without a gap.
                for region in REGIONS:
                    if rec["name"].endswith(region):
                        rec["name"], rec["region"] = rec["name"][: -len(region)].strip(), region
            if not re.fullmatch(r"\d{10}", rec["id"]):
                raise PdfFormatError(f"page {page_no}: can't read the application number in row {values}")
            rec["number"] = int(rec["number"])
            rec["amount"] = float(rec["amount"].replace(" ", "").replace("\xa0", "").replace(",", "."))
            rec["decision_date"] = dt.datetime.strptime(rec["decision_date"], "%d.%m.%Y").date()
            rec["page"] = page_no
            rows.append(rec)
    if not rows:
        raise PdfFormatError("no table rows found (a scanned PDF, or the layout changed?)")
    return rows


# --- Fetching ----------------------------------------------------------------

def pdf_urls(html: str) -> dict[int, str]:
    """Year -> PDF URL, from the list page."""
    out = {}
    for block in re.findall(r"za rok (\d{4}).*?href=\"([^\"]+\.pdf)\"", html, re.S | re.I):
        year, href = int(block[0]), block[1]
        out.setdefault(year, urllib.parse.urljoin(LIST_URL, urllib.parse.quote(href, safe="/:%?=&")))
    return out


def fetch(url: str) -> bytes:
    import requests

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
