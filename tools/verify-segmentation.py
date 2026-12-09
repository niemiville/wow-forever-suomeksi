#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Check whether segmented quest fields reconstruct the original English text.

Usage: python tools/verify-segmentation.py source.tsv segmented.tsv [review.tsv]
The source has two columns (ID and text). The segmented file has six columns
(ID, title, objectives, description, progress, reward). Empty titles and
fragmentary source rows are written to the review TSV.
"""
import re
import sys
import os
from collections import Counter

FIELDS = ("title", "objectives", "description", "progress", "reward")
REVIEW_HEADER = ("id", "orsak", "title", "objectives", "description",
                 "progress", "reward", "kalla")

# A leading lowercase letter, <, or game token indicates a fragment for review.
FRAGMENT_RE = re.compile(r"^[a-z<]|^\$[A-Za-z0-9]")


def load_rows(path, label, errors):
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
                continue
            errors.append(f"{label} line {idx}: unexpected blank line in TSV")
            continue
        rows.append((idx, ln.split("\t"), ln))
    return rows


def strip_header(rows):
    if rows and rows[0][1][0] == "id":
        return rows[1:]
    return rows


def esc(value):
    """Escape text for the human-readable review TSV."""
    return (value.replace("\\", "\\\\").replace("\t", "\\t")
                 .replace("\n", "\\n"))


def dup_ids(ids):
    where, dups = set(), []
    for rid in ids:
        if rid in where:
            dups.append(rid)
        else:
            where.add(rid)
    return dups
def main():
    if len(sys.argv) not in (3, 4):
        print("usage: verify-segmentation.py <source-tsv> <segmented-tsv> [review-tsv]",
              file=sys.stderr)
        return 2
    src_path, seg_path = sys.argv[1], sys.argv[2]
    if len(sys.argv) == 4:
        review_path = sys.argv[3]
    else:
        stem = os.path.splitext(os.path.basename(src_path))[0]
        review_path = os.path.join(os.path.dirname(src_path) or ".", "review",
                                   f"{stem}-en-review.tsv")

    errors, review_rows = [], []
    src_rows = strip_header(load_rows(src_path, "source", errors))
    seg_rows = strip_header(load_rows(seg_path, "segment", errors))

    for rows, label, want in ((src_rows, "source", 2), (seg_rows, "segment", 6)):
        for idx, parts, ln in rows:
            if len(parts) != want:
                errors.append(
                    f"{label} line {idx}: {len(parts)} columns (expected {want}): {ln[:80]!r}")
            elif not parts[0].isdigit():
                errors.append(f"{label} line {idx}: non-numeric ID {parts[0]!r}")

    src_ids = [parts[0] for _, parts, _ in src_rows if len(parts) >= 2]
    seg_ids = [parts[0] for _, parts, _ in seg_rows if len(parts) >= 2]
    for rid in dict.fromkeys(dup_ids(src_ids) + dup_ids(seg_ids)):
        errors.append(f"ID {rid} appears more than once")

    scount, gcount = Counter(src_ids), Counter(seg_ids)
    missing = [rid for rid in dict.fromkeys(src_ids) if scount[rid] > gcount.get(rid, 0)]
    unexpected = [rid for rid in dict.fromkeys(seg_ids) if gcount[rid] > scount.get(rid, 0)]
    if missing:
        errors.append(f"Missing from segmented output ({len(missing)}): {', '.join(missing[:20])}")
    if unexpected:
        errors.append(f"Unknown IDs ({len(unexpected)}): {', '.join(unexpected[:20])}")

    src_map = {parts[0]: parts[1] for _, parts, _ in src_rows if len(parts) == 2}
    segmented, routed = 0, 0
    for (_, sparts, _), (_, gparts, _) in zip(src_rows, seg_rows):
        if sparts[0] != gparts[0]:
            continue
        sid, body = sparts[0], sparts[1]
        fields = gparts[1:7]
        segmented += 1
        reasons = []
        if "".join(fields) != body.strip():
            errors.append(
                f"id {sid}: the fields do not reconstruct the source "
                f"(segments: {len(''.join(fields))} chars, trimmed source: {len(body.strip())} chars)")
            reasons.append("the fields do not reconstruct the source")
        elif not any(f.strip() for f in fields):
            errors.append(f"id {sid}: the entire row is empty")
            reasons.append("the entire row is empty")
        if not fields[0].strip():
            reasons.append("the title is empty (incomplete or fragmentary source row)")
        if FRAGMENT_RE.match((body.strip() or "") + "\n"):
            reasons.append("the source starts as a fragment (lowercase, <, or a game token)")
        if reasons:
            routed += 1
            review_rows.append((sid, "; ".join(reasons), fields, body))

    os.makedirs(os.path.dirname(review_path) or ".", exist_ok=True)
    if review_rows:
        with open(review_path, "w", encoding="utf-8") as fh:
            fh.write("\t".join(REVIEW_HEADER) + "\n")
            for sid, reasons, fields, body in review_rows:
                cells = [sid, reasons] + [esc(f) for f in fields] + [esc(body)]
                fh.write("\t".join(cells) + "\n")

    print(f"source: {len(src_rows)} rows   segments: {len(seg_rows)} rows   compared: {segmented}")
    for msg in errors:
        print(f"ERROR: {msg}")
    print(f"sent for review: {routed}"
          + (f" -> {review_path}" if review_rows else " (no review file needed)"))
    if errors:
        print(f"RESULT: {len(errors)} errors in the segmented output")
        return 1
    print("RESULT: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
