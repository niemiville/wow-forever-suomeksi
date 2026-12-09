# WoW ikuisesti suomeksi

This addon localizes the English (US) WoW Forever client into Finnish. The `finnish` branch contains the Finnish addon.

- `Data/fiFI/` contains the live catalogs referenced by the TOC. Edit these directly and preserve reviewed translations.
- Follow the terminology and format around each entry. Preserve stable IDs, string keys, placeholders, game tokens, escape sequences, and markup. Verify source text and IDs before adding translations.
- Keep caches, batches, and review files outside the repository. Review and validate imports before merging.
- Follow [CONTRIBUTING.md](CONTRIBUTING.md) for reports and translation changes.
- Run `python tools/check-data.py` and relevant tests via `python -m unittest discover -s tests`. The validator treats errors as failures and reports potential inconsistencies separately.
- Keep updates to runtime code compatible with WoW's Lua environment. Verify both the Finnish translation and the English fallback when changing runtime behavior.
