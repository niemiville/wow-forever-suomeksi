#!/usr/bin/env python3
"""Poimi QuestieDB:n Forever-datasta alueen kääntämättömät rivit TSV-tiedostoon."""

import argparse
import csv
from pathlib import Path
import re
import sys

import datalua


FI_DATA = Path(__file__).resolve().parents[1] / "Data" / "fiFI"
RECORD = re.compile(r"^\[(\d+)\] = \{(.*)\},?$")
TOKEN = re.compile(r"""'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"|[{},]""")
SPAWN_ZONE = re.compile(r"\[(\d+)\]\s*=")


def fields(text):
    """Jaa QuestieDB:n tietue kenttiin lainaukset ja sisäkkäiset taulukot säilyttäen."""
    start = depth = 0
    values = []
    for token in TOKEN.finditer(text):
        value = token[0]
        if value == "{":
            depth += 1
        elif value == "}":
            depth -= 1
        elif value == "," and depth == 0:
            values.append(text[start:token.start()].strip())
            start = token.end()
    return values + [text[start:].strip()]


def records(directory, kind):
    filename = directory / f"forever{kind}DB.lua"
    with filename.open(encoding="utf-8-sig") as source:
        for line in source:
            match = RECORD.match(line.rstrip())
            if match:
                yield int(match[1]), fields(match[2])


def text_value(field):
    if field == "nil":
        return ""
    return re.sub(r"""\\(['"\\])""", r"\1", field[1:-1])


def number(field, default=0):
    return default if field == "nil" else int(field)


def ids(field):
    return {int(member) for member in re.findall(r"\d+", field)}


def table(path, name):
    return datalua.DataFile.read(path).table(name)


def select(args):
    bounds = range(args.min_level, args.max_level + 1)
    areas = set(args.area)
    local_npcs = set()
    eligible_npcs = set()
    if args.kind == "npcs":
        npc_file = args.data_dir / "Npc.lua"
        names = table(npc_file, "npc")
        titles = table(npc_file, "npc_titles")
    if args.kind in ("items", "npcs"):
        for npc_id, row in records(args.questiedb, "Npc"):
            if not areas.intersection(int(value) for value in SPAWN_ZONE.findall(row[6])):
                continue
            local_npcs.add(npc_id)
            low, high = map(number, row[3:5])
            if not (low <= args.max_level and high >= args.min_level):
                continue
            eligible_npcs.add(npc_id)
            if args.kind == "npcs":
                if npc_id not in names:
                    yield "npc", npc_id, f"{low}–{high}", "spawn", text_value(row[0])
                title = text_value(row[13]) if len(row) > 13 else ""
                if title and title not in titles:
                    yield "npc-title", npc_id, f"{low}–{high}", "spawn", title
    if args.kind == "quests":
        quests = table(args.data_dir / "Quest.lua", "quest")
        for quest_id, row in records(args.questiedb, "Quest"):
            if len(row) > 16 and number(row[16]) in areas and number(row[4]) in bounds:
                if quest_id not in quests:
                    yield "quest", quest_id, row[4], "zone", text_value(row[0])
    if args.kind == "items":
        items = table(args.data_dir / "Item.lua", "item")
        for item_id, row in records(args.questiedb, "Item"):
            if item_id in items or not row[0].startswith(("'", '"')):
                continue
            required = number(row[9])
            if required > args.max_level:
                continue
            drops = ids(row[1]) & eligible_npcs
            vendors = ids(row[13]) & local_npcs if len(row) > 13 else set()
            sources = [label for label, matches in (("drop", drops), ("vendor", vendors)) if matches]
            if sources:
                yield "item", item_id, required, "+".join(sources), text_value(row[0])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--questiedb", type=Path, required=True, help="QuestieDB:n data/Forever-kansio")
    parser.add_argument("--area", type=int, action="append", required=True,
                        help="AreaTable-alueen tunnus, esim. Mulgore 215. Valitse useita toistamalla.")
    parser.add_argument("--min-level", type=int, required=True)
    parser.add_argument("--max-level", type=int, required=True)
    parser.add_argument("--kind", choices=("items", "npcs", "quests"), required=True)
    parser.add_argument("--data-dir", type=Path, default=FI_DATA)
    parser.add_argument("--output", type=Path, required=True, help="Uusi TSV-tiedosto työkansioon")
    args = parser.parse_args()
    if not 1 <= args.min_level <= args.max_level:
        parser.error("Tasovälin pitää alkaa tasolta 1 tai korkeammalta ja olla nouseva.")
    try:
        # Valitse rivit ensin, jotta virheellinen lähde ei tuota vajaata työlistaa.
        rows = list(select(args))
        with args.output.open("x", encoding="utf-8", newline="") as output:
            writer = csv.writer(output, delimiter="\t", lineterminator="\n")
            writer.writerow(("kind", "id", "level", "source", "enUS"))
            writer.writerows(rows)
    except (OSError, ValueError, IndexError, datalua.DataError) as error:
        parser.exit(1, f"{error}\n")
    print(f"{len(rows)} puuttuvaa riviä: {args.output}", file=sys.stderr)


if __name__ == "__main__":
    main()

