# Contributing to WoW ikuisesti suomeksi

## Reporting a translation issue

Open a [GitHub issue](https://github.com/niemiville/wow-ikuisesti-suomeksi/issues) with the original text, its location in the game, and your suggested correction if you have one. Screenshots are welcome.

To save an in-game report, open the relevant text or tooltip, type `/wis palaute <description>`, and log out or use `/reload`. The report is stored under `WISDB.reports` in `WTF/Account/<account>/SavedVariables/wow-ikuisesti-suomeksi.lua`. Share the relevant excerpt after removing any personal information. For intermittent tooltip issues, use `/wis tipdebug on` to collect a short log under `WISDB.tipLog` and turn it off with `/wis tipdebug off`.

To collect missing text, play on the `enUS` client, open the relevant quest or dialogue, and close the game so it can write its `Cache/WDB` files. For interface text, use `/wis dump` and extract the captured strings from SavedVariables with `tools/parse-uidump.py`. Review captures before sharing.

## Editing translations

The addon loads `Data/fiFI/`. Edit those Lua files directly. The translation tables are organized by content:

| Files | Content |
| --- | --- |
| `Quest.lua`, `Gossip.lua` | Quest titles and text, tracker lines, and dialogue |
| `Npc.lua`, `Item.lua`, `Spell.lua` | NPC names and roles, items, readable pages, spells, and their descriptions |
| `Zone.lua` | Place names |
| `Ui.lua`, `GlobalStrings.lua`, `Chat.lua` | Interface text, shared terminology, client text templates, and messages |

Match the register and terminology of nearby entries. Use idiomatic Finnish and preserve the original IDs, placeholders, line breaks, escaping, hyperlink markup, and color codes. Check existing translations with `python tools/check-data.py search "term"`. Keep temporary captures and translation batches outside the repository. Review generated translations before importing them.

Run `python tools/check-data.py` and the relevant tests before opening a pull request. The validator reports possible inconsistencies for review. Intentional variants can use the existing `-- wps:skillnad <reason>` marker.

Use `finnish` as the base when opening a pull request for Finnish localization changes.
