#!/usr/bin/env python3
"""Builds the app's record of how Bangor's flights usually run.

Run from the repository folder every few months:

    python3 tools/build_route_history.py

It downloads the last 12 published months of the US Bureau of Transportation
Statistics' "Marketing Carrier On-Time Performance" files (public domain,
about 35 MB a month) and writes Airwaytracker/Resources/RouteHistory.json. The
reader is Airwaytracker/Services/RouteHistory.swift. The files are published
about two months late, so this says what is usual, not what is happening today.
"""
import collections
import csv
import datetime
import io
import json
import pathlib
import statistics
import tempfile
import urllib.error
import urllib.request
import zipfile

URL = (
    "https://transtats.bts.gov/PREZIP/On_Time_Marketing_Carrier_On_Time_Performance"
    "_Beginning_January_2018_{year}_{month}.zip"
)
OUTPUT = pathlib.Path(__file__).resolve().parent.parent / "Airwaytracker/Resources/RouteHistory.json"
MONTHS = 12
# Fewer flights than this say little about what's usual.
FEWEST_ON_ROUTE = 20
FEWEST_ON_FLIGHT = 30


def bangor_rows(year, month):
    """That month's flights to or from BGR, or None if it isn't published."""
    with tempfile.TemporaryFile() as file:
        try:
            with urllib.request.urlopen(URL.format(year=year, month=month), timeout=300) as response:
                while chunk := response.read(1 << 20):
                    file.write(chunk)
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return None
            raise
        with zipfile.ZipFile(file) as archive:
            name = next(n for n in archive.namelist() if n.endswith(".csv"))
            with archive.open(name) as raw:
                reader = csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8", errors="replace"))
                return [row for row in reader if "BGR" in (row["Origin"], row["Dest"])]


def number(row, field):
    return float(row[field]) if row.get(field) else None


def median(rows, field):
    values = [v for v in (number(row, field) for row in rows) if v is not None]
    return round(statistics.median(values)) if values else None


def summary(rows, delay_field):
    """What's usual for these flights. "On time" is the government's own rule:
    less than 15 minutes late. Cancelled flights count against it."""
    delays = [number(row, delay_field) for row in rows]
    return {
        "flights": len(rows),
        "onTimePercent": round(100 * sum(d is not None and d < 15 for d in delays) / len(rows)),
        "cancelledPercent": round(100 * sum(number(row, "Cancelled") == 1 for row in rows) / len(rows)),
        "typicalDelay": median(rows, delay_field),
    }


def main():
    rows = []
    months = []
    year, month = datetime.date.today().year, datetime.date.today().month
    for _ in range(MONTHS + 6):
        month -= 1
        if month == 0:
            year, month = year - 1, 12
        found = bangor_rows(year, month)
        if found is None:
            if months:
                raise SystemExit(f"{year}-{month:02} is missing between published months")
            continue
        print(f"{year}-{month:02}: {len(found)} flights")
        rows += found
        months.append(f"{year}-{month:02}")
        if len(months) == MONTHS:
            break

    result = {"from": months[-1], "to": months[0], "arrivals": {}, "departures": {}}
    for direction, here, there, delay_field in (
        ("arrivals", "Dest", "Origin", "ArrDelay"),
        ("departures", "Origin", "Dest", "DepDelay"),
    ):
        routes = collections.defaultdict(list)
        flights = collections.defaultdict(list)
        for row in rows:
            if row[here] != "BGR":
                continue
            routes[row[there]].append(row)
            carrier = row["Marketing_Airline_Network"].strip() + row["Flight_Number_Marketing_Airline"].strip()
            flights[f"{carrier}-{row[there]}"].append(row)

        result[direction] = {
            "routes": {
                airport: summary(found, delay_field) | {
                    "airMinutes": median(found, "AirTime"),
                    "taxiOutMinutes": median(found, "TaxiOut"),
                    "taxiInMinutes": median(found, "TaxiIn"),
                }
                for airport, found in sorted(routes.items()) if len(found) >= FEWEST_ON_ROUTE
            },
            "flights": {
                key: summary(found, delay_field)
                for key, found in sorted(flights.items()) if len(found) >= FEWEST_ON_FLIGHT
            },
        }

    OUTPUT.write_text(json.dumps(result, indent=1) + "\n")
    print(f"{OUTPUT.name}: {OUTPUT.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
