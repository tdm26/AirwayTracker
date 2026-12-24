#!/usr/bin/env python3
"""Builds the app's offline aircraft database.

Run from the repository folder, every few months or when new planes are missing:

    python3 tools/build_aircraft_database.py

It downloads:
  - tar1090-db, the Mictronics aircraft database (Open Data Commons Attribution)
  - the Mictronics list of ICAO aircraft types (Open Data Commons Attribution)
  - Virtual Radar Server's airline list (CC0)
and writes Airwaytracker/Resources/AircraftDatabase.bin.

Only turbine aircraft (jets, turboprops, turbine helicopters) and military
aircraft are kept, which leaves out light aircraft and gliders and keeps the
file small. The reader is Airwaytracker/Services/AircraftDatabase.swift.

File layout (little endian):
  "AWDB1\\n"
  uint32 header length, then the header as JSON:
      {"built", "count", "types": [[code, name]...], "owners": [...], "airlines": {ICAO: name}}
  then one column after another, `count` rows each, sorted by hex:
      hex uint24 | type uint16 | owner uint16 | year uint8 (0 = unknown, else 1900 + n)
      | registration 8 bytes ASCII, zero padded
"""
import collections
import csv
import datetime
import gzip
import io
import json
import pathlib
import re
import struct
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "Airwaytracker" / "Resources" / "AircraftDatabase.bin"
RAW = "https://raw.githubusercontent.com"
AIRCRAFT_URL = f"{RAW}/wiedehopf/tar1090-db/csv/aircraft.csv.gz"
TYPES_URL = f"{RAW}/Mictronics/aircraft-database/main/icao_aircraft_types.zip"
AIRLINES_URL = f"{RAW}/vradarserver/standing-data/main/airlines/schema-01/airlines.csv"

# The registered owner of a leased airliner is often a bank, which says
# nothing useful about who flies it.
NOT_AN_OPERATOR = re.compile(
    r"\b(TRUST|TRUSTEE|BANK|LEASING|LEASE|LESSOR|FINANCE|FINANCIAL|CAPITAL|HOLDINGS?|AVIATION CAPITAL|SALE REPORTED)\b"
)
KEEP_UPPER = {"LLC", "INC", "USA", "US", "UK", "NASA", "FAA", "UPS", "DHL", "KLM", "LOT", "TAP", "SAS", "II", "III", "LTD", "LP"}


def download(url: str) -> bytes:
    with urllib.request.urlopen(url, timeout=120) as response:
        return response.read()


def tidy_owner(raw: str) -> str:
    text = " ".join(raw.split())
    if not text or NOT_AN_OPERATOR.search(text.upper()):
        return ""
    if text.isupper():
        text = " ".join(
            word if word.strip(".,") in KEEP_UPPER else word.capitalize() for word in text.split(" ")
        )
    return text[:48]


def main() -> None:
    with zipfile.ZipFile(io.BytesIO(download(TYPES_URL))) as archive:
        type_info = json.loads(archive.read("icao_aircraft_types.json"))

    airlines = {}
    for row in csv.DictReader(io.StringIO(download(AIRLINES_URL).decode("utf-8-sig"))):
        if len(row["ICAO"]) == 3 and row["Name"]:
            airlines[row["ICAO"]] = row["Name"]

    kept = {}
    for line in gzip.decompress(download(AIRCRAFT_URL)).decode("utf-8", "replace").splitlines():
        fields = line.split(";")
        if len(fields) < 7:
            continue
        hex_code, reg, code, flags, name, year, owner = fields[:7]
        reg = reg.strip().upper()
        if not re.fullmatch(r"[0-9A-Fa-f]{6}", hex_code) or not reg or not code or len(reg) > 8 or not reg.isascii():
            continue
        turbine = type_info.get(code, {}).get("desc", "")[-1:] in ("J", "T")
        if not turbine and flags[:1] != "1":
            continue
        number = int(year) if year.isdigit() and 1930 <= int(year) <= 2100 else 1900
        kept[int(hex_code, 16)] = (reg, code, name.strip(), number - 1900, tidy_owner(owner))

    names = collections.defaultdict(collections.Counter)
    for _, code, name, _, _ in kept.values():
        if name:
            names[code][name] += 1
    types = sorted({row[1] for row in kept.values()})
    type_index = {code: i for i, code in enumerate(types)}

    # Owners with a single aircraft are mostly private people; leave them out.
    owner_counts = collections.Counter(row[4] for row in kept.values() if row[4])
    owners = [""] + sorted(o for o, n in owner_counts.items() if n >= 3)
    owner_index = {owner: i for i, owner in enumerate(owners)}
    assert len(owners) < 65536 and len(types) < 65536

    header = json.dumps(
        {
            "built": datetime.date.today().isoformat(),
            "count": len(kept),
            "types": [[c, names[c].most_common(1)[0][0] if names[c] else c] for c in types],
            "owners": owners,
            "airlines": airlines,
        },
        ensure_ascii=False,
        separators=(",", ":"),
    ).encode()

    rows = sorted(kept.items())
    with OUT.open("wb") as out:
        out.write(b"AWDB1\n" + struct.pack("<I", len(header)) + header)
        out.write(b"".join(struct.pack("<I", h)[:3] for h, _ in rows))
        out.write(b"".join(struct.pack("<H", type_index[r[1]]) for _, r in rows))
        out.write(b"".join(struct.pack("<H", owner_index.get(r[4], 0)) for _, r in rows))
        out.write(bytes(r[3] for _, r in rows))
        out.write(b"".join(r[0].encode().ljust(8, b"\0") for _, r in rows))
    print(f"{len(rows)} aircraft, {len(types)} types, {len(owners)} owners, {len(airlines)} airlines")
    print(f"{OUT.relative_to(ROOT)}: {OUT.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
