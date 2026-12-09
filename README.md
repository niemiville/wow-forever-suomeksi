# WoW Forever suomeksi

[Suomeksi](#suomeksi) · [English](#english)

## Suomeksi

**WoW Forever suomeksi** on WoW Forever -lisäosa, joka näyttää tuetut pelitekstit suomeksi englanninkielisessä pelissä.

### Mitä on suomennettu?

Lisäosa kääntää tehtäviä ja niiden seurantaa, NPC-hahmojen nimiä ja vuorosanoja, esineitä, loitsuja, kartan paikannimiä, järjestelmäviestejä ja käyttöliittymää. Kattavuus vaihtelee pelin eri osissa. Puuttuvan käännöksen kohdalla näkyy pelin alkuperäinen teksti.

Käännöstyössä on käytetty tekoälyä apuna.

### Asennus

1. Aseta pelin kieleksi **English (US)**.
2. Lataa ZIP-paketti [GitHubin julkaisuista](https://github.com/niemiville/wow-forever-suomeksi/releases).
3. Pura paketin kansio `wow-forever-suomeksi` hakemistoon `World of Warcraft/_forever_/Interface/AddOns/`. Tarkista, että kansiossa on suoraan `wow-forever-suomeksi.toc`.
4. Käynnistä peli tai kirjoita pelin chattiin `/reload`. Ota lisäosa käyttöön lisäosavalikossa tarvittaessa.

Jos julkaisupakettia ei vielä ole, voit asentaa lähdekoodin [finnish-haarasta](https://github.com/niemiville/wow-forever-suomeksi/tree/finnish). Nimeä purettu lähdekoodikansio `wow-forever-suomeksi` ja sijoita se samaan hakemistoon.

### Käyttö

Käännökset näkyvät oletuksena, kun lisäosa on käytössä. Avaa asetukset kirjoittamalla chattiin `/wis`. Oletuksena **Alt** näyttää työkaluvihjeen alkuperäisen tekstin näppäimen ollessa pohjassa. Voit vaihtaa näppäimen asetuksista tai komennolla `/wis näppäin alt|ctrl|shift|off`. Komento `/wis status` näyttää käytössä olevat käännösryhmät.

### Auta parantamaan suomennosta

Ilmoita puuttuvasta tai virheellisestä käännöksestä [GitHubissa](https://github.com/niemiville/wow-forever-suomeksi/issues). Kerro missä teksti näkyi ja liitä tarvittaessa kuvakaappaus. Voit tallentaa raportin pelissä komennolla `/wis palaute <kuvaus>`. Lisäosan asetustiedosto päivittyy, kun kirjaudut ulos tai ajat komennon `/reload`. Katso lisätiedot [osallistumisohjeesta](CONTRIBUTING.md).

### Tunnetut rajoitukset

- Pelimaailman suoraan piirtämiä NPC-nimiä ja rooleja voi jäädä englanniksi. Työkaluvihjeet ja lisäosan käytettävissä olevat nimipalkit käsitellään erikseen.
- Huutokaupan hauissa käytetään englanninkielisiä esinenimiä.
- Suomennos saattaa leikkautua pienissä käyttöliittymän kohdissa.

## English

**WoW Forever suomeksi** is an addon that displays supported WoW Forever game text in Finnish on the English (US) client.

### What is translated?

The addon covers quests and the objective tracker, NPC names and dialogue, items, spells, map labels, system messages, and the user interface. Coverage varies by game feature. Text without a translation is displayed in English.

AI was used to assist with the Finnish translations.

### Installation

1. Set the game language to **English (US)**.
2. Download the ZIP from [GitHub Releases](https://github.com/niemiville/wow-forever-suomeksi/releases).
3. Extract the `wow-forever-suomeksi` folder into `World of Warcraft/_forever_/Interface/AddOns/`. The `wow-forever-suomeksi.toc` file should sit directly inside the addon folder.
4. Start the game or type `/reload` in chat. Enable the addon in the AddOns menu if needed.

If a release package is unavailable, download the source for the [finnish branch](https://github.com/niemiville/wow-forever-suomeksi/tree/finnish), rename the extracted folder to `wow-forever-suomeksi`, and place it in the same AddOns directory.

### Usage

Translations are enabled by default when the addon is active. Type `/wis` to open its settings. Hold **Alt** to see the original tooltip text. The modifier is configurable in settings or with `/wis näppäin alt|ctrl|shift|off`. Run `/wis status` to see which translation categories are enabled.

### Contributing

Report translation issues and missing text on [GitHub](https://github.com/niemiville/wow-forever-suomeksi/issues). Include where you saw the text and a screenshot if possible. In game, use `/wis palaute <description>` to record a report. See the [contribution guide](CONTRIBUTING.md) for reporting and editing translations.

### Known limitations

- Overhead NPC names and roles drawn directly by the game can remain in English. Tooltips and nameplates exposed to the addon are handled separately.
- Auction House searches use English item names.
- Finnish text can be clipped in smaller interface elements.

## Tekijät ja lähteet · Credits and sources

- **Ninsew** — original addon, [Världen av Krigskraft](https://www.curseforge.com/wow/addons/varlden-av-krigskraft).
- **Croes1** — upstream addon, [WoW på Svenska](https://github.com/Croes1/wow-pa-svenska).
- **Ville Niemi** — Finnish fork and localization.
- Game data and source text — [wago.tools](https://wago.tools), [CMaNGOS Classic DB](https://github.com/cmangos/classic-db), and [Forever Rosetta Stone](https://github.com/rphlmr/forever-rosetta-stone).

## Lisenssi · License

Lisäosan koodi ja tähän projektiin tehdyt suomennokset käyttävät samaa [GPL-3.0-or-later-lisenssiä](LICENSE) kuin Croes1:n WoW på Svenska. World of Warcraft ja siihen liittyvä pelisisältö kuuluvat Blizzard Entertainmentille. Tämä on epävirallinen faniprojekti.

The addon code and Finnish translations contributed to this project use [GPL-3.0-or-later](LICENSE), the same license as Croes1's WoW på Svenska. World of Warcraft and related game content belong to Blizzard Entertainment. This is an unofficial fan project and is unaffiliated with Blizzard Entertainment.
