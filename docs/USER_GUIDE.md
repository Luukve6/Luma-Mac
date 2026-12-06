# MacShift — Gebruikershandleiding

## Eerste start

1. Open **MacShift** (Programma's of Spotlight). Het instellingenvenster opent op **Permissions**.
2. Klik **Grant Access…** → Systeeminstellingen → Privacy en beveiliging → **Toegankelijkheid** → zet **MacShift** aan.
3. Binnen een seconde verdwijnt de waarschuwing en starten de tweaks. Herstarten is niet nodig.

> Bij een ad-hoc ondertekende build ziet macOS elke nieuwe build als een nieuwe app. Staat MacShift al in de lijst maar werkt het niet na een update: verwijder MacShift met **–** uit de lijst en voeg het opnieuw toe.

## Instellingen

| Categorie | Instelling | Standaard |
|---|---|---|
| General | Launch at login, Show menu bar icon, Pause all tweaks, Reset Settings, Quit | uit / aan / uit |
| Dock | Click active app to minimize · When clicked (minimize active window / hide app) · Restore minimized window on click | aan · minimize · aan |
| Windows | Windows-style maximize · Restore original size on second click · Animate resizing · Option-click for native fullscreen | aan · aan · aan · aan |
| App Switcher | Restore minimized windows on ⌘⇥ · Only when no visible windows remain | aan · aan |
| Permissions | Status van Toegankelijkheid + snelkoppelingen | — |
| About | Versie, Apple Silicon-status, licenties, lokale diagnostiek | — |

Alle instellingen worden direct opgeslagen (`~/Library/Preferences/nl.macshift.app.plist`).

## Gedrag

**Dock**
- Inactieve app aanklikken → macOS activeert hem zoals altijd.
- Actieve app aanklikken → het *actieve venster* minimaliseert (Genie). Andere vensters blijven staan.
- Nogmaals klikken → het laatst geminimaliseerde venster komt terug.
- ⌘-klik, ⌥-klik, ⌃-klik, rechtsklik, lang indrukken en slepen doen exact wat macOS altijd doet.

**⌘⇥**
- De originele appwisselaar blijft volledig intact (⌘⇧⇥ en Q in de wisselaar werken gewoon).
- Wissel je naar een app waarvan alle vensters geminimaliseerd zijn, dan komt het laatst geminimaliseerde venster terug met focus.
- Een venster dat je net via het Dock hebt geminimaliseerd, wordt niet meteen weer geopend.

**Groene knop**
- Klik → venster groeit met een korte animatie tot het scherm tussen menubalk en Dock gevuld is (zelfde Space, geen fullscreen). De animatie kan uit via Windows → Animate resizing en wordt overgeslagen bij "Verminder beweging".
- Nogmaals klikken → oorspronkelijke positie en grootte.
- ⌥-klik → originele macOS-fullscreen.
- Met de muis boven de groene knop blijven → het native tegelmenu verschijnt zoals altijd.
- Vensters die niet van grootte kunnen veranderen houden hun normale gedrag.

## Menubalkicoon verborgen?

MacShift blijft gewoon draaien. Open MacShift opnieuw via Programma's of Spotlight: het instellingenvenster verschijnt altijd. Daar kun je het icoon terugzetten of MacShift afsluiten.

## Verwijderen

1. Instellingen → General → **Quit MacShift**.
2. Verwijder `/Applications/MacShift.app`.
3. Verwijder MacShift uit Systeeminstellingen → Toegankelijkheid en Inloggen.
4. Optioneel: `defaults delete nl.macshift.app`.

## Probleemoplossing

- **Niets gebeurt**: controleer Permissions. Staat Toegankelijkheid aan maar werkt het niet → verwijder en voeg MacShift opnieuw toe (zie boven).
- **Logboek bekijken** (alleen lokaal, niet standaard opgeslagen):
  `log stream --level debug --predicate 'subsystem == "nl.macshift.app"'`
- **About → Diagnostics** toont welke tweaks draaien en het geheugengebruik.
