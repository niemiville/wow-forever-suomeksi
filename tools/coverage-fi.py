#!/usr/bin/env python3
"""Compare the active Finnish catalog with local English source inventories."""

import argparse
import json
from pathlib import Path

from datalua import DataFile

ROOT = Path(__file__).resolve().parents[1]


def catalog_rows(directory):
    for path in directory.glob("*.json"):
        if not path.stem.isdecimal():
            continue
        data = json.loads(path.read_bytes())
        yield int(path.stem), data.get("locales", {}).get("enUS", {})


def lua_table(file, name):
    # read_text normalizes the line endings of older Windows checkouts.
    return DataFile.parse(file.read_text(encoding="utf-8"), str(file)).tables[name]


def output(label, available, covered):
    done, total = len(available & covered), len(available)
    if not total:
        raise ValueError(f"No source records for {label}")
    print(f"{label}\t{done}\t{total}\t{total - done}\t{100 * done / total:.2f}%", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("catalogs", type=Path, help="Forever Rosetta Stone catalogs folder")
    catalogs = parser.parse_args().catalogs
    for folder in ("quests", "spells", "items", "npcs"):
        if not (catalogs / folder).is_dir():
            parser.error(f"Catalog category missing: {catalogs / folder}")

    finnish = ROOT / "Data" / "fiFI"
    groups = (
        ("quests", "Quest", "quest", (("Quest titles", "title", "t"), ("Quest descriptions", "description", "d"))),
        ("spells", "Spell", "spell", (("Spell names", "name", "n"), ("Spell descriptions", "description", "d"))),
        ("items", "Item", "item", (("Item names", "name", "n"),)),
        ("npcs", "Npc", "npc", (("NPC names", "name", None),)),
    )
    print("Category\tCovered\tSource\tRemaining\tCoverage")
    for category, file, table, fields in groups:
        english = dict(catalog_rows(catalogs / category))
        translated = dict(lua_table(finnish / f"{file}.lua", table).items())
        for label, field, target in fields:
            ids = {key for key, values in english.items() if values.get(field)}
            covered = {key for key, value in translated.items() if value.get(target)} if target else set(translated)
            output(label, ids, covered)
    for label, file, table in (("UI strings", "Ui", "ui"), ("GlobalStrings", "GlobalStrings", "ui_globals")):
        print(f"Finnish {label} in total: {len(lua_table(finnish / f'{file}.lua', table))}")


if __name__ == "__main__":
    main()
