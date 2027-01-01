#!/usr/bin/env python3
"""Import the active Hostile Golf roster into data/golfers.json.

Source of truth:
- ACTIVE PLAYERS: the 30-golfer roster, tiers, and abilities.
- FIGMA SHEET 1: club stats wherever a roster name overlaps.
- Master Sheet: club stats only for roster golfers missing from FIGMA SHEET 1.
  Pawn rows 78-83 are used for Joe, Jay, Scott, Zac, Traci, and Ryan because
  those rows match the pawn level band. Older duplicate Master rows are ignored.

Raw sheet values are preserved, including printed 0 dice counts. The rules
engine applies the universal minimum-of-1-die errata at roll time.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import openpyxl

ROOT = Path(__file__).resolve().parents[1]
WORKBOOK = ROOT / "data" / "source" / "player_cards.xlsx"
OUT = ROOT / "data" / "golfers.json"

# ACTIVE PLAYERS layout: tier headers on row 1, two sides of 3 golfers each.
ROSTER = [
    ("pawn", "Scott", "Closer"),
    ("pawn", "Joe", "Scrambler"),
    ("pawn", "Ryan", "Big Hitter"),
    ("pawn", "Traci", "Strategist"),
    ("pawn", "Zac", "Unconventional Stance"),
    ("pawn", "Jay", "Deadeye"),
    ("bronze", "Phil", "Scrambler"),
    ("bronze", "Paulina", "Unconventional Stance"),
    ("bronze", "Aaron", "Deadeye"),
    ("bronze", "Chris", "Strategist"),
    ("bronze", "Cindi", "Closer"),
    ("bronze", "Peter", "Big Hitter"),
    ("silver", "Colton", "Unconventional Stance"),
    ("silver", "Jess", "Scrambler"),
    ("silver", "Sara", "Big Hitter"),
    ("silver", "Megan", "Strategist"),
    ("silver", "Ed", "Deadeye"),
    ("silver", "Diane", "Closer"),
    ("gold", "Jackson", "Deadeye"),
    ("gold", "Pendry", "Unconventional Stance"),
    ("gold", "Lewis", "Strategist"),
    ("gold", "Brett", "Big Hitter"),
    ("gold", "Dave", "Scrambler"),
    ("gold", "Paul", "Closer"),
    ("emerald", "Alex", "Big Hitter"),
    ("emerald", "Smit", "Scrambler"),
    ("emerald", "Simone", "Closer"),
    ("emerald", "Lindsey", "Deadeye"),
    ("emerald", "Patty", "Unconventional Stance"),
    ("emerald", "Pat Sr.", "Strategist"),
]

ABILITY_IDS = {
    "Big Hitter": "big_hitter",
    "Scrambler": "scrambler",
    "Closer": "closer",
    "Strategist": "strategist",
    "Unconventional Stance": "unconventional_stance",
    "Deadeye": "deadeye",
}

ABILITY_TEXT = {
    "big_hitter": "You may hit your driver and wood any distance, but you must add 1 SCATTER die for each space targeted beyond your RANGE.",
    "scrambler": "Roll any number of fewer TREE dice. For each die avoided, roll 3 additional SCATTER dice. A triggered TREE roll still uses at least 1 TREE die.",
    "closer": "Add 3 to each 3-Putt roll.",
    "strategist": "You may tee off from any playable surface within 1 space of the tee, treating it as a tee surface.",
    "unconventional_stance": "You may increase a HOOK by up to 3 spaces, but you must add 1 SCATTER die for each additional space.",
    "deadeye": "Once per shot after rolling 3 or more APPROACH dice, you may reroll any number of APPROACH dice.",
}

CLUBS = [
    ("driver", "d"),
    ("wood", "w"),
    ("long_iron", "l"),
    ("short_iron", "s"),
    ("wedge", "e"),
]

# FIGMA / Master columns, 1-indexed, matching the sheet headers.
STAR_COLS = {
    "driver": (7, 8, 9, 10),
    "wood": (11, 12, 13, 14),
    "long_iron": (15, 16, 17, 18),
    "short_iron": (19, 20, 21, 22),
    "wedge": (23, 24, 25, 26),
}
STAT_COLS = {
    "driver": {"range": 27, "smooth": 28, "rough": 29, "sand": 30, "hook": 31, "slice": 32, "tree": 33, "approach": 34},
    "wood": {"range": 35, "smooth": 36, "rough": 37, "sand": 38, "hook": 39, "slice": 40, "tree": 41, "approach": 42},
    "long_iron": {"range": 43, "smooth": 44, "rough": 45, "sand": 46, "hook": 47, "slice": 48, "tree": 49, "approach": 50},
    "short_iron": {"range": 51, "smooth": 52, "rough": 53, "sand": 54, "hook": 55, "slice": 56, "tree": 57, "approach": 58},
    "wedge": {"range": 59, "smooth": 60, "rough": 61, "sand": 62, "hook": 63, "slice": 64, "tree": 65, "approach": 66},
}

# Pawn golfers whose current stats live on the trailing Master Sheet block.
PAWN_MASTER_ROWS = {
    "Joe": 78,
    "Jay": 79,
    "Scott": 80,
    "Zac": 81,
    "Traci": 82,
    "Ryan": 83,
}


def star_count(value) -> int:
    if value is None:
        return 0
    if isinstance(value, (int, float)):
        return int(value)
    return str(value).count("★")


def parse_span(value):
    if value is None or value == "-" or value == "":
        return None
    if isinstance(value, (int, float)):
        n = int(value)
        return [n, n]
    text = str(value).strip()
    match = re.fullmatch(r"(\d+)\s*-\s*(\d+)", text)
    if match:
        return [int(match.group(1)), int(match.group(2))]
    if re.fullmatch(r"\d+", text):
        n = int(text)
        return [n, n]
    raise ValueError(f"Unparseable span: {value!r}")


def parse_int(value):
    if value is None or value == "-" or value == "":
        return None
    return int(float(value))


def slug(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")


def find_row(ws, name: str):
    target = name.strip().lower()
    for row in range(2, ws.max_row + 1):
        value = ws.cell(row, 1).value
        if value is not None and str(value).strip().lower() == target:
            return row
    return None


def read_golfer(ws, row: int, name: str, tier: str, ability_name: str, source: str) -> dict:
    clubs = {}
    for club, _prefix in CLUBS:
        stars = STAR_COLS[club]
        stats = STAT_COLS[club]
        clubs[club] = {
            "range": parse_int(ws.cell(row, stats["range"]).value),
            "scatter": {
                "smooth": parse_int(ws.cell(row, stats["smooth"]).value),
                "rough": parse_int(ws.cell(row, stats["rough"]).value),
                "sand": parse_int(ws.cell(row, stats["sand"]).value),
            },
            "hook": parse_span(ws.cell(row, stats["hook"]).value),
            "slice": parse_span(ws.cell(row, stats["slice"]).value),
            "tree": parse_int(ws.cell(row, stats["tree"]).value),
            "approach": parse_int(ws.cell(row, stats["approach"]).value),
            "stars": {
                "power": star_count(ws.cell(row, stars[0]).value),
                "accuracy": star_count(ws.cell(row, stars[1]).value),
                "shaping": star_count(ws.cell(row, stars[2]).value),
                "approach": star_count(ws.cell(row, stars[3]).value),
            },
        }
    ability_id = ABILITY_IDS[ability_name]
    level = int(float(ws.cell(row, 6).value))
    star_total = sum(
        clubs[club]["stars"][skill]
        for club, _ in CLUBS
        for skill in ("power", "accuracy", "shaping", "approach")
    )
    return {
        "id": slug(name),
        "name": name,
        "tier": tier,
        "level": level,
        "star_total": star_total,
        "ability": ability_id,
        "ability_name": ability_name,
        "ability_text": ABILITY_TEXT[ability_id],
        "clubs": clubs,
        "source_sheet": source,
        "source_row": row,
    }


def verify_active_sheet(ws) -> None:
    found = []
    for row in range(4, 7):
        for col in range(1, 21, 2):
            name = ws.cell(row, col).value
            ability = ws.cell(row, col + 1).value
            if name:
                found.append((str(name).strip(), str(ability).strip()))
    expected = [(name, ability) for _tier, name, ability in ROSTER]
    if sorted(found) != sorted(expected):
        raise SystemExit(f"ACTIVE PLAYERS roster mismatch.\nfound={found}\nexpected={expected}")


def main() -> None:
    wb = openpyxl.load_workbook(WORKBOOK, data_only=True)
    active = wb["ACTIVE PLAYERS"]
    figma = wb["FIGMA SHEET 1"]
    master = wb["Master Sheet"]
    verify_active_sheet(active)

    golfers = []
    for tier, name, ability in ROSTER:
        figma_row = find_row(figma, name)
        if figma_row is not None:
            golfers.append(read_golfer(figma, figma_row, name, tier, ability, "FIGMA SHEET 1"))
            continue
        if name in PAWN_MASTER_ROWS:
            row = PAWN_MASTER_ROWS[name]
            master_name = str(master.cell(row, 1).value).strip()
            if master_name != name:
                raise SystemExit(f"Expected pawn {name} on Master row {row}, found {master_name}")
            golfers.append(read_golfer(master, row, name, tier, ability, "Master Sheet"))
            continue
        master_row = find_row(master, name)
        if master_row is None:
            raise SystemExit(f"No stats found for active golfer {name}")
        golfers.append(read_golfer(master, master_row, name, tier, ability, "Master Sheet"))

    if len(golfers) != 30:
        raise SystemExit(f"Expected 30 golfers, got {len(golfers)}")

    payload = {
        "source": "data/source/player_cards.xlsx",
        "notes": [
            "Roster, tiers, and abilities come from ACTIVE PLAYERS.",
            "Club stats come from FIGMA SHEET 1 when the golfer is present there.",
            "Smit and the six pawn golfers are absent from FIGMA SHEET 1, so their club stats come from Master Sheet.",
            "Pawn stats use Master Sheet rows 78-83, whose levels match the pawn band.",
            "Printed 0 dice values are kept; the engine rolls at least 1 die when a roll is triggered.",
            "Strategist text uses the FIGMA / Phil ruling of within 1 space of the tee.",
        ],
        "golfers": golfers,
    }
    OUT.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {len(golfers)} golfers to {OUT}")


if __name__ == "__main__":
    main()
