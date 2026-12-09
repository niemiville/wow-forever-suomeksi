#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Restore omitted empty trailing fields in a translated quest TSV.

Usage: python tools/fix-empty-columns.py reference.tsv translation.tsv
Both files must contain the same IDs in order. A field is restored only if
its English counterpart is empty. The translation file is updated in place.
"""
import sys


def load(path, label):
    try:
        with open(path, encoding="utf-8", newline="") as fh:
            raw = fh.read()
    except OSError as exc:
        print(f"ERROR: cannot read {label} {path}: {exc}")
        sys.exit(2)
    if "\r" in raw:
        print(f"ERROR: {label} {path} contains CR characters (use LF line endings)")
        sys.exit(2)
    lines = raw.split("\n")
    rows = []
    for idx, ln in enumerate(lines, 1):
        if not ln.strip():
            if idx == len(lines) and ln == "":
                continue
            print(f"ERROR: {label} line {idx}: unexpected blank line in TSV")
            sys.exit(2)
        cells = ln.split("\t")
        if idx == 1 and cells[0] == "id":
            continue  # Optional header
        rows.append((idx, cells))
    return rows


def main():
    if len(sys.argv) != 3:
        print("usage: fix-empty-columns.py <english-reference-tsv> <translation-tsv>", file=sys.stderr)
        return 2
    ref_rows = load(sys.argv[1], "reference")
    ut_rows = load(sys.argv[2], "output")

    if len(ref_rows) != len(ut_rows):
        print(f"ERROR: the reference has {len(ref_rows)} rows but the translation has {len(ut_rows)} "
              "(include the full batch in the translation)")
        return 1

    fixed = 0
    for (ri, rcells), (_, ucells) in zip(ref_rows, ut_rows):
        if rcells[0] != ucells[0]:
            print(f"ERROR: reference ID {rcells[0]} differs from translation ID {ucells[0]}")
            return 1
        if len(rcells) != 6:
            print(f"ERROR: reference row {rcells[0]} has {len(rcells)} columns (expected 6)")
            return 1
        if len(ucells) == 6:
            continue
        if len(ucells) > 6:
            print(f"ERROR: translation row {ucells[0]} has too many columns ({len(ucells)})")
            return 1
        missing = list(range(len(ucells), 6))
        if all(rcells[j] == "" for j in missing):
            ucells.extend([""] * len(missing))
            fixed += 1
            print(f"row {ucells[0]}: restored {len(missing)} empty trailing fields")
        else:
            print(f"ERROR: row {ucells[0]} is missing fields {missing} that contain English text. "
                  "Redo this row before importing.")
            return 1

    with open(sys.argv[2], "w", encoding="utf-8", newline="") as fh:
        fh.write("\n".join("\t".join(cells) for _, cells in ut_rows) + "\n")
    print(f"RESULT: OK - restored empty trailing fields in {fixed} rows. "
          "Run the validator again.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
