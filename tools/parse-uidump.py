"""Extract missing interface strings collected with /wis dump (WISDB.uiDump).

Write a TSV worklist to an explicit path outside this repository. Review the
worklist before translating, then use merge-translation.py ui to add translations.
"""
import argparse, io, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import datalua


def unescape(s):
    return s.replace('\\"', '"').replace("\\\\", "\\")

def read_lines(path):
    with io.open(path, encoding="utf-8") as fh:
        return fh.read().splitlines()

def ui_paths(repo):
    return (f"{repo}/Data/fiFI/Ui.lua", f"{repo}/Data/fiFI/GlobalStrings.lua")

def finnish_values(repo):
    """Literal Finnish interface values from the loaded catalogs."""
    translated = set()
    for path in ui_paths(repo):
        for table in datalua.DataFile.read(path).tables.values():
            for _key, value in table.items():
                if isinstance(value, str):
                    translated.add(value)
    return translated

def extract(path, repo, manual_skips):
    translated = finnish_values(repo)
    lines = read_lines(path)
    start = next(i for i, l in enumerate(lines) if '"uiDump"' in l)
    rows, seen = [], set()
    for line in lines[start + 1:]:
        if line.strip() in ("},", "}"):
            break
        m = re.match(r'^\[(.*)\] = "(.*)",$', line.strip())
        if not m:
            continue
        key_raw, area = m.group(1), unescape(m.group(2))
        if len(key_raw) >= 2 and key_raw[0] == '"' and key_raw[-1] == '"':
            key = unescape(key_raw[1:-1])
        else:
            continue
        if key in seen or area == "GameTooltip":
            continue
        seen.add(key)
        if re.search(r"\|[THA]", key):
            continue
        plain = re.sub(r"\|(?:c[0-9a-fA-F]{8}|r|cn[A-Z_]+)", "", key)
        if not re.search(r"[A-Za-z]{2}", plain):
            continue
        if key in translated or key in manual_skips:
            continue
        rows.append((key, area))
    rows.sort()
    return rows

def main():
    ap = argparse.ArgumentParser(description="Extract untranslated interface text from WISDB.uiDump")
    ap.add_argument("wpsdb", help="path to wow-ikuisesti-suomeksi.lua in SavedVariables")
    ap.add_argument("-o", "--out", required=True, help="destination for the English TSV")
    ap.add_argument("--repo", default=None, help="repository root containing Data/fiFI (defaults to the current source checkout)")
    ap.add_argument("--skip", default="", help="comma-separated strings to skip")
    ap.add_argument("--force", action="store_true", help="overwrite an existing output file")
    args = ap.parse_args()
    repo = args.repo or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out = args.out
    if os.path.exists(out) and not args.force:
        sys.exit(f"Error: {out} already exists (use --force to overwrite)")
    skips = {"Chaddy Stabby"}
    if args.skip:
        for extra in args.skip.split(","):
            skips.add(extra.strip())
    print(f"Reading {args.wpsdb} against {repo}/Data/fiFI")
    rows = extract(args.wpsdb, repo, skips)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with io.open(out, "w", encoding="utf-8", newline="") as fh:
        fh.write("id\tarea\ten\n")
        for i, (key, area) in enumerate(rows, start=1):
            text = key.replace("\t", "\\t").replace("\n", "\\n")
            fh.write("%03d\t%s\t%s\n" % (i, area, text))
    print(f"Extracted rows: {len(rows)} -> {out}")

if __name__ == "__main__":
    main()
