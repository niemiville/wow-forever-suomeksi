#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Validate translated quest, NPC, game object, and page-text TSV batches.

The validator checks row counts, IDs, field layout, and game markup. The input
file and translated file must preserve the same row order and placeholders.
Identical translations and incomplete records can produce review warnings.
Use --data-dir to point at a custom catalog with personal-name exceptions.
"""
import os
import re
import sys
from collections import Counter

# The marker records personal names that intentionally remain unchanged.
PERSONNAMN_RE = re.compile(r"^\s*--\s*wps:personnamn\s+(.+?)\s*$")
DEFAULT_DATA_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Data", "fiFI")


def load_personal_names(data_dir):
    names = set()
    for filename in ("Npc.lua", "Glossary.lua"):
        path = os.path.join(data_dir, filename)
        if os.path.isfile(path):
            with open(path, encoding="utf-8") as fh:
                for line in fh:
                    if match := PERSONNAMN_RE.match(line):
                        names.add(match.group(1))
    return names


PERSONAL_NAMES = set()

KIND = {
    "quests": {"in_cols": 2, "out_cols": 6, "in_header": "id\ttext"},
    "npcs": {"in_cols": 3, "out_cols": 2, "in_header": "id\tname\ttitle"},
    "gameobjects": {"in_cols": 3, "out_cols": 2, "in_header": "id\tname\ttitle"},
    "pagetext": {"in_cols": 2, "out_cols": 2, "in_header": "id\ttext"},
}
FIELDS = ("title", "objectives", "description", "progress", "reward")

# Try specific tokens before generic ones so $BThe and $2oa are parsed correctly.
TOKEN_RE = re.compile(
    r"\$\{[^}\n]*\}"                          # damage formulas: ${$m2$*$<frostdamage>}
    r"|\$[Gg][^;\s]*;"                        # gender variants: $Gmale:female;
    r"|\$[0-9]+[A-Za-z]+"                     # starts with digits: $2oa
    r"|\$\?[A-Za-z0-9]*(?:\[[^\]\n]*\])+;?"   # $?a14748[...][...]
    r"|\$[0-9A-Za-z/]+;[0-9A-Za-z;]*"         # semicolon template: $/10;s2
    r"|\$[BbNnCcRr]"                          # classic quest tokens
    r"|\$[A-Za-z]+[0-9]*"                     # spell templates: $s1 $d $t1
    r"|\|H[^|\s]*\|h"                         # link start: |Hplayer:%s|h
    r"|\|c[0-9A-Fa-f]{8}"                     # color start
    r"|\|r"                                   # color end
    r"|\|h"                                   # link separator/end
    r"|#\d*/\d*"                              # objective counter: #/#
    r"|%[0-9]*\$?[sdf]"                       # printf: %s %d %1$s
)


def load_rows(path, label, errors):
    """Read the line number, fields, and source text of each nonblank TSV row."""
    try:
        with open(path, encoding="utf-8", newline="") as fh:
            raw = fh.read()
    except OSError as exc:
        print(f"ERROR: cannot read {label} {path}: {exc}")
        sys.exit(2)
    lines = raw.split("\n")
    rows = []
    for idx, ln in enumerate(lines, 1):
        if ln.endswith("\r"):
            ln = ln[:-1]
            errors.append(f"{label} line {idx}: CR character (use LF line endings)")
        if not ln.strip():
            if idx == len(lines) and ln == "":
                continue  # Allow the final newline.
            errors.append(f"{label} line {idx}: unexpected blank line in TSV")
            continue
        rows.append((idx, ln.split("\t"), ln))
    return rows


def strip_header(rows, spec, label, errors, warnings, is_source):
    """Remove the optional header and check its format."""
    if not rows or rows[0][1][0] != "id":
        return rows
    got = "\t".join(rows[0][1]).rstrip()
    want = spec["in_header"]
    if got != want:
        msg = f"{label} header {got!r} (expected {want!r})"
        if is_source:
            errors.append(msg)
        else:
            warnings.append(msg)
    return rows[1:]
def check_ids(src_ids, dst_ids, errors):
    """Check that both files have the same IDs in order, without duplicates."""

    def dup_ids(ids):
        where, dups = set(), []
        for i, rid in enumerate(ids, 1):
            if rid in where:
                dups.append(rid)
            else:
                where.add(rid)
        return dups

    for ids, label in ((src_ids, "source"), (dst_ids, "output")):
        for rid in ids:
            if not rid.isdigit():
                errors.append(f"{label}: non-numeric ID {rid!r}")
        for rid in dict.fromkeys(dup_ids(ids)):
            errors.append(f"{label}: ID {rid} appears more than once")

    scount, dcount = Counter(src_ids), Counter(dst_ids)
    missing = [rid for rid in dict.fromkeys(src_ids) if scount[rid] > dcount.get(rid, 0)]
    unexpected = [rid for rid in dict.fromkeys(dst_ids) if dcount[rid] > scount.get(rid, 0)]
    if missing:
        text = ", ".join(missing[:20]) + (f" (+{len(missing) - 20} more)" if len(missing) > 20 else "")
        errors.append(f"Missing from output ({len(missing)}): {text}")
    if unexpected:
        text = ", ".join(unexpected[:20]) + (f" (+{len(unexpected) - 20} more)" if len(unexpected) > 20 else "")
        errors.append(f"Unknown IDs in output ({len(unexpected)}): {text}")
    if not missing and not unexpected and src_ids != dst_ids:
        for i, (a, b) in enumerate(zip(src_ids, dst_ids), 1):
            if a != b:
                errors.append(f"ID order differs at row {i}: source has {a}, output has {b}")
                break


def token_diff(src_text, dst_text):
    """Return counters for missing and extra placeholders."""
    want = Counter(TOKEN_RE.findall(src_text))
    got = Counter(TOKEN_RE.findall(dst_text))
    return want - got, got - want


def fmt_counted(counter):
    return ", ".join(f"{name} x{n}" for name, n in sorted(counter.items()))


def check_quest_row(src_text, dst_cells, sid, errors, warnings):
    """Check empty fields, edge whitespace, and placeholders in a quest row."""
    vals = dst_cells[1:7]
    if not any(v.strip() for v in vals):
        errors.append(f"id {sid}: the entire row is empty")
        return
    if not vals[0].strip():
        warnings.append(f"id {sid}: the title is empty (review this partial source row)")
    for name, val in zip(FIELDS, vals):
        if val != val.strip():
            warnings.append(f"id {sid}: edge whitespace in {name}")
    filled = [v for v in vals if v.strip()]
    if len(filled) == 1 and filled[0].strip() == src_text.strip():
        warnings.append(f"id {sid}: unchanged English text (review fallback)")
    lost, added = token_diff(src_text, "\n".join(vals))
    if lost:
        errors.append(f"id {sid}: missing placeholders: {fmt_counted(lost)}")
    if added:
        errors.append(f"id {sid}: added placeholders: {fmt_counted(added)}")


def check_npc_row(src_cells, dst_cells, sid, errors, warnings):
    """Validate the translated NPC name. The source role column is for reference."""
    out_name = dst_cells[1]
    if not out_name.strip():
        errors.append(f"id {sid}: empty name")
        return
    if out_name != out_name.strip():
        warnings.append(f"id {sid}: edge whitespace in the name")
    src_name = src_cells[1] if len(src_cells) > 1 else ""
    if out_name.strip() == src_name.strip() and src_name.strip() not in PERSONAL_NAMES:
        warnings.append(f"id {sid}: the name is unchanged (review descriptive names;"
                        f" use -- wps:personnamn in Npc.lua to allow personal names)")
    lost, added = token_diff(src_name, out_name)
    if lost:
        errors.append(f"id {sid}: missing placeholders: {fmt_counted(lost)}")
    if added:
        errors.append(f"id {sid}: added placeholders: {fmt_counted(added)}")


def check_gameobject_row(src_cells, dst_cells, sid, errors, warnings):
    """Game object output is its translated display name only."""
    src_name = src_cells[1]
    out_name = dst_cells[1]
    if not out_name.strip():
        errors.append(f"id {sid}: empty name")
        return
    if out_name != out_name.strip():
        warnings.append(f"id {sid}: edge whitespace in the name")
    if out_name.strip() == src_name.strip():
        warnings.append(f"id {sid}: the name is unchanged (review whether the object name needs translation)")
    lost, added = token_diff(src_name, out_name)
    if lost:
        errors.append(f"id {sid}: missing placeholders: {fmt_counted(lost)}")
    if added:
        errors.append(f"id {sid}: added placeholders: {fmt_counted(added)}")


def check_pagetext_row(src_text, out_text, sid, errors, warnings):
    """Validate complete page text without quest-style segmentation."""
    if not out_text.strip():
        errors.append(f"id {sid}: empty text")
        return
    if out_text != out_text.strip():
        warnings.append(f"id {sid}: edge whitespace in the text")
    if out_text.strip() == src_text.strip():
        warnings.append(f"id {sid}: unchanged English text")
    lost, added = token_diff(src_text, out_text)
    if lost:
        errors.append(f"id {sid}: missing placeholders: {fmt_counted(lost)}")
    if added:
        errors.append(f"id {sid}: added placeholders: {fmt_counted(added)}")


def main():
    args = sys.argv[1:]
    data_dir = DEFAULT_DATA_DIR
    if len(args) == 5 and args[3] == "--data-dir":
        data_dir = args[4]
        args = args[:3]
    if len(args) != 3:
        print("usage: validate-batch.py <in-tsv> <ut-tsv> quests|npcs|gameobjects|pagetext [--data-dir DIR]",
              file=sys.stderr)
        return 2
    inp, outp, kind = args
    PERSONAL_NAMES.clear()
    PERSONAL_NAMES.update(load_personal_names(data_dir))
    if kind not in KIND:
        print(f"unknown category {kind!r}: use quests, npcs, gameobjects, or pagetext", file=sys.stderr)
        return 2
    spec = KIND[kind]

    errors, warnings = [], []
    src_rows = load_rows(inp, "source", errors)
    dst_rows = load_rows(outp, "output", errors)
    src_rows = strip_header(src_rows, spec, "source", errors, warnings, is_source=True)
    dst_rows = strip_header(dst_rows, spec, "output", errors, warnings, is_source=False)

    for rows, label, want_n in ((src_rows, "source", spec["in_cols"]),
                                (dst_rows, "output", spec["out_cols"])):
        for idx, parts, ln in rows:
            if len(parts) != want_n:
                errors.append(f"{label} line {idx}: {len(parts)} columns (expected {want_n}): {ln[:80]!r}")

    src_ids = [parts[0] for _, parts, _ in src_rows]
    dst_ids = [parts[0] for _, parts, _ in dst_rows]
    check_ids(src_ids, dst_ids, errors)

    pairs = 0
    for (_, sparts, _), (_, dparts, _) in zip(src_rows, dst_rows):
        if len(sparts) != spec["in_cols"] or len(dparts) != spec["out_cols"]:
            continue
        if sparts[0] != dparts[0]:
            continue  # The ID mismatch is already reported.
        pairs += 1
        sid = sparts[0]
        if kind == "quests":
            check_quest_row(sparts[1], dparts, sid, errors, warnings)
        elif kind == "npcs":
            check_npc_row(sparts, dparts, sid, errors, warnings)
        elif kind == "gameobjects":
            check_gameobject_row(sparts, dparts, sid, errors, warnings)
        else:
            check_pagetext_row(sparts[1], dparts[1], sid, errors, warnings)

    print(f"source: {len(src_rows)} rows   output: {len(dst_rows)} rows   compared: {pairs}")
    for msg in errors:
        print(f"ERROR: {msg}")
    for msg in warnings:
        print(f"WARNING: {msg}")
    if errors:
        print(f"RESULT: {len(errors)} errors and {len(warnings)} warnings")
    else:
        print(f"RESULT: OK ({len(warnings)} warnings)")
    print("Review the Finnish text before importing this batch.")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())