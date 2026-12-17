#!/usr/bin/env python
"""Sync the two ModFond input tabs of the source GSheet with SFŽP open data.

    ./fetch_mf.sh
    python sync_modfond.py --dry-run
    python sync_modfond.py

Reads `sfzp_aktivni_IS.CHP.csv` (from fetch_mf.sh: HEAT and I+ calls of the
Modernisation Fund) and, via the Sheets API (same service account as
update_gsheet.py):

1. "Vstup: ModFond otevřená data": updates the data columns (A-F: applicant,
   IČO, municipality, amount, paid out, call + application number) of
   existing rows in place, matched by the application number, and appends a
   row (with the usual H/I formulas) for each new application. The decision
   date (G) is only filled in for new rows: for existing ones the sheet keeps
   the date of the latest decision, the open data the original one.
2. "Vstup: ModFond projekty": appends a row for each application not listed
   yet, filling in what the open data has (call, decision date, programme,
   application number, applicant, original amount) plus the usual formulas.
   Existing rows are left alone: their current amount and paid-out sum are
   formulas over tab 1, so they stay up to date anyway.

What the open data lacks has to be filled in by hand in the new "projekty"
rows: "Číslo", "Název akce", "Název stručně", "Kraj" (from the yearly PDFs at
https://sfzp.gov.cz/dotace-a-pujcky/modernizacni-fond/schvalene-projekty/,
which are scans), the ETS1/"Zahrnuto" flags, "Kategorie" and "Zdroj". Linking
a project to a CHP system (`mf_application_ids` in the main tab) stays manual
too. Rows whose application is no longer in the open data are reported, never
deleted.

New rows are inserted right below the last row, inheriting its formatting.
Formulas are written in the sheet's locale (Czech, `;` separators).
"""
import argparse
import datetime as dt
import os
import sys

import gspread
import pandas as pd

from serialize import read_sfzp_csv

SPREADSHEET_ID = "1l7xMSDAxTTECF9JDzXAMPVOGy7_vZao12-MpD7_ZBuQ"
OPEN_DATA_SHEET = "Vstup: ModFond otevřená data"
PROJECTS_SHEET = "Vstup: ModFond projekty"
DATA_START_ROW = 4  # Rows 1-3 hold the source note and headers in both tabs.
CSV_FILE = "sfzp_aktivni_IS.CHP.csv"
# Older calls are written with an en dash ("ModF – HEAT č. 2/2021").
CALL_PATTERN = r"^ModF [-–] (?:HEAT|I\+) "

SHEETS_EPOCH = dt.date(1899, 12, 30)


def date_serial(value: str) -> int:
    """'14.10.2026' -> Sheets date serial number."""
    return (dt.datetime.strptime(value.strip(), "%d.%m.%Y").date() - SHEETS_EPOCH).days


def number(value: float) -> int | float:
    value = float(value)
    return int(value) if value.is_integer() else round(value, 2)


def load_open_data(path: str) -> pd.DataFrame:
    df = read_sfzp_csv(path)
    df.columns = ["applicant", "ico", "municipality", "amount", "paid", "purpose", "date", "loan"]
    df = df[df["purpose"].str.contains(CALL_PATTERN, regex=True)].copy()
    df["id"] = df["purpose"].str[-10:]
    df["call"] = df["purpose"].str.rsplit(" - ", n=1).str[0]
    if df["id"].duplicated().any():
        raise ValueError(f"Duplicate application numbers in {path}: {df.loc[df['id'].duplicated(), 'id'].tolist()}")
    return df.sort_values("amount", ascending=False).set_index("id")


def open_data_row(rec: pd.Series) -> list:
    """Columns A-G of the open data tab, as the sheet stores them."""
    return [
        rec["applicant"],
        "" if pd.isna(rec["ico"]) else int(rec["ico"]),
        rec["municipality"],
        number(rec["amount"]),
        number(rec["paid"]) if rec["paid"] else "",  # 0 is kept empty in the sheet
        rec["purpose"],
        date_serial(rec["date"]),
    ]


def same(a, b) -> bool:
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return abs(a - b) < 0.5
    return str(a).strip() == str(b).strip()


def append_rows(ws: gspread.Worksheet, first: int, rows: list[list]) -> None:
    """Insert `rows` starting at row `first` (1-indexed), inheriting the
    formatting and validation of the row above. (gspread's insert_rows can't
    be used: it refuses sheet names with a colon.)"""
    ws.spreadsheet.batch_update({"requests": [{"insertDimension": {
        "range": {"sheetId": ws.id, "dimension": "ROWS", "startIndex": first - 1, "endIndex": first - 1 + len(rows)},
        "inheritFromBefore": True,
    }}]})
    ws.update(values=rows, range_name=f"A{first}", value_input_option="USER_ENTERED")


def sync_open_data(ws: gspread.Worksheet, df: pd.DataFrame, dry_run: bool) -> list[str]:
    rows = ws.get(f"A{DATA_START_ROW}:H", value_render_option="UNFORMATTED_VALUE")
    labels = ["Žadatel", "IČO", "Obec", "Podpora", "Vyplaceno", "Účel", "Datum podpisu"]
    existing: dict[str, int] = {}
    updates = []
    for i, row in enumerate(rows, start=DATA_START_ROW):
        row = row + [""] * (8 - len(row))
        app_id = str(row[7]) or str(row[5])[-10:]
        if not app_id:
            continue
        existing[app_id] = i
        if app_id not in df.index:
            print(f"[{OPEN_DATA_SHEET}] row {i}: {app_id} is no longer in the open data (left as is)")
            continue
        # Leave the decision date (col G) of existing rows alone: the sheet holds
        # the date of the latest decision (as in "RM vydáno" in the projects
        # tab), while the open data gives the original one.
        for col, (old, new) in enumerate(zip(row[:6], open_data_row(df.loc[app_id]))):
            if not same(old, new):
                print(f"[{OPEN_DATA_SHEET}] row {i} ({app_id}): {labels[col]} {old!r} -> {new!r}")
                updates.append({"range": gspread.utils.rowcol_to_a1(i, col + 1), "values": [[new]]})

    new_ids = [app_id for app_id in df.index if app_id not in existing]
    first = DATA_START_ROW + len(rows)
    new_rows = []
    for n, app_id in enumerate(new_ids):
        r = first + n
        new_rows.append(
            open_data_row(df.loc[app_id])
            + [f"=right(F{r}; 10)", f"=countif('{PROJECTS_SHEET}'!E:E;H{r})"]
        )
        print(f"[{OPEN_DATA_SHEET}] new row {r}: {new_rows[-1][:7]}")

    if not dry_run:
        if updates:
            ws.batch_update(updates, value_input_option="RAW")
        if new_rows:
            append_rows(ws, first, new_rows)
    print(f"[{OPEN_DATA_SHEET}] {len(updates)} cell(s) updated, {len(new_rows)} row(s) added")
    return new_ids


def sync_projects(ws: gspread.Worksheet, df: pd.DataFrame, dry_run: bool) -> list[str]:
    rows = ws.get(f"E{DATA_START_ROW}:E", value_render_option="UNFORMATTED_VALUE")
    existing = {str(row[0]) for row in rows if row}
    first = DATA_START_ROW + len(rows)
    od = f"'{OPEN_DATA_SHEET}'"
    new_ids = [app_id for app_id in df.index if app_id not in existing]
    new_rows = []
    for n, app_id in enumerate(new_ids):
        r = first + n
        rec = df.loc[app_id]
        program = "I+" if " I+ " in rec["call"] else "HEAT"
        new_rows.append(
            [
                "",  # Číslo (row number in the SFŽP PDF)
                rec["call"],
                date_serial(rec["date"]),
                program,
                app_id,
                f"=right(B{r};6)",
                rec["applicant"].replace("‚", ","),
                "", "", "",  # ETS1?, Dodává teplo subjektu v ETS1?, Zahrnuto
                "", "", "",  # Název akce, Název stručně, Kraj
                number(rec["amount"]),
                f"=SUMIF({od}!H:H;E{r};{od}!D:D)",
                f"=(O{r}-N{r})/1000000",
                f"=(O{r}-N{r})/N{r}",
                f"=SUMIF({od}!H:H;E{r};{od}!E:E)",
                f"=R{r}/O{r}",
                0,
            ]
        )
        print(f"[{PROJECTS_SHEET}] new row {r}: {app_id} {rec['call']} {rec['applicant']} {number(rec['amount'])} Kč")

    if new_rows and not dry_run:
        append_rows(ws, first, new_rows)
    print(f"[{PROJECTS_SHEET}] {len(new_rows)} row(s) added")
    if new_rows:
        print(f"[{PROJECTS_SHEET}] fill in by hand for the new rows: Číslo, Název akce, Název stručně, Kraj, "
              "ETS1 flags, Zahrnuto, Kategorie, Zdroj")
    return new_ids


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--csv", default=CSV_FILE, help=f"SFŽP open data CSV from fetch_mf.sh (default: {CSV_FILE})")
    parser.add_argument("--dry-run", action="store_true", help="Print what would change without writing anything")
    parser.add_argument(
        "--credentials",
        default=os.environ.get("GOOGLE_APPLICATION_CREDENTIALS", "service_account.json"),
        help="Path to a Google service account JSON key (default: $GOOGLE_APPLICATION_CREDENTIALS or ./service_account.json)",
    )
    args = parser.parse_args()

    df = load_open_data(args.csv)
    sh = gspread.service_account(filename=args.credentials).open_by_key(SPREADSHEET_ID)
    sync_open_data(sh.worksheet(OPEN_DATA_SHEET), df, args.dry_run)
    sync_projects(sh.worksheet(PROJECTS_SHEET), df, args.dry_run)

    if args.dry_run:
        print("\nDry run only, nothing was written. Re-run without --dry-run to apply.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
