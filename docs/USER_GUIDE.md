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
| Windows | Windows-style maximize · Click again when maximized (full screen / restore / niets) · Animate resizing · Option-click | aan · full screen · aan · aan |
| Switcher | Window switcher with previews · Shortcut (⌘⇥ / ⌥⇥) · Show window previews · Include minimized windows · Include apps without windows | uit · ⌘⇥ · aan · aan · aan |
| Switcher | Restore minimized windows on ⌘⇥ · Only when no visible windows remain (niet actief als de vensterwisselaar ⌘⇥ vervangt) | aan · aan |
| Notch Mirror | Enable Notch Mirror · Show camera icon in menu bar · Mirror the image · Size · Animation speed · Shortcut | aan · aan · aan · 320 × 240 · 1.0× · geen |
| Notch Island | Spotify in the notch · Album art · AirPods animation · Unlock animation | aan · aan · aan · aan |
| Permissions | Toegankelijkheid (verplicht) en Schermopname (optioneel, alleen voor voorvertoningen) | — |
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
- Heeft de app helemaal geen venster (bijv. WhatsApp na het sluiten), dan vraagt MacShift de app een venster te openen, net als een klik in het Dock. Finder is uitgezonderd.
- Een venster dat je net via het Dock hebt geminimaliseerd, wordt niet meteen weer geopend.

**Vensterwisselaar (optioneel, Switcher → Window switcher with previews)**
- Houd ⌘ ingedrukt en druk op Tab → een raster met alle vensters op deze Space, plus (optioneel) geminimaliseerde vensters, verborgen apps en apps zonder venster.
- Loslaten → je gaat naar precies dat *venster*. Snel ⌘⇥ tikken → terug naar het vorige venster, zonder dat het raster verschijnt.
- Tab / ⇧Tab / pijltjes / ` = verplaatsen · Esc = annuleren · Q = app stoppen · W = venster sluiten · H = app verbergen (alleen met ⌘/⌥ ingedrukt) · klikken = wisselen · rood ✕ (verschijnt als de muis erop staat) = venster sluiten.
- Voorvertoningen vragen de permissie Schermopname. Zonder die permissie zie je iconen en titels. Na het geven van de permissie moet je MacShift opnieuw openen.
- Kies ⌥⇥ als snelkoppeling als je de originele ⌘⇥ wilt houden.

**Groene knop**
- Klik → venster groeit met een korte animatie tot het scherm tussen menubalk en Dock gevuld is (zelfde Space, geen fullscreen). De animatie kan uit via Windows → Animate resizing en wordt overgeslagen bij "Verminder beweging".
- Nogmaals klikken op een gemaximaliseerd venster → echte volledig scherm (eigen Space, zonder menubalk en Dock). Verlaat je volledig scherm, dan staat het venster weer gemaximaliseerd.
- ⌥-klik op een gemaximaliseerd venster → oorspronkelijke positie en grootte.
- ⌥-klik op een normaal venster → direct volledig scherm.
- Met de muis boven de groene knop blijven → het native tegelmenu verschijnt zoals altijd.
- Vensters die niet van grootte kunnen veranderen houden hun normale gedrag.

**Notch Mirror**
- Klik op het camera-icoon in de menubalk → de notch groeit uit tot een zwart eiland met een live spiegelbeeld van de FaceTime-camera.
- Spatie → foto. Hij komt als JPEG in je map Afbeeldingen (`~/Pictures`), met een flits en de melding "Photo saved to Pictures".
- Sluiten: nogmaals op het icoon klikken, ergens anders klikken of Esc. Het eiland krimpt terug in de notch en de camera gaat uit (het groene lampje ook).
- De eerste keer vraagt macOS toestemming voor de camera. Geweigerd? Zet hem aan via Notch Mirror → Camera Privacy Settings…
- Optioneel een eigen sneltoets: Notch Mirror → Record Shortcut, druk een toets met ⌘, ⌥ of ⌃. ⌫ verwijdert de sneltoets.
- Samen met Alcove: dicht heeft Notch Mirror geen venster en reageert het niet op de muis bij de notch. Open probeert het eiland boven Alcove te liggen (hoogste vensterniveau), maar Alcove tekent toch eroverheen als het zelf iets toont: daar kan een app zonder private API's niet bij.
- Klep dicht (alleen externe schermen) → het eiland opent onder de bovenrand van het hoofdscherm.

**Notch Island**
- Er blijft altijd een zwarte notch bovenin staan, ook op Macs en schermen zonder echte notch (uit te zetten met "Always show the notch"). Muis erop terwijl een nummer gepauzeerd is → de speler.
- Spotify speelt → hoes links en golfbalkjes rechts naast de notch. Muis erop (of klikken) → de volledige speler (voortgang, shuffle, vorige, play/pauze, volgende, audio-uitgang). Klik op het apparaat-icoon → het eiland wordt hoger met een volumebalk zo lang als de voortgangsbalk (wit tijdens het veranderen). Shuffle werkt via Spotify's eigen menu en heeft Toegankelijkheid nodig. Nieuw nummer → de hoes draait om; pauze → de hoes krimpt en wordt grijs. Muis eraf of ergens anders klikken → weer klein.
- Gepauzeerd → na 5 seconden verdwijnt het eiland.
- AirPods verbinden → het eiland springt uit met je AirPods en het batterijniveau.
- Mac ontgrendelen → een slotje gaat open in de notch.
- De eerste keer vraagt macOS of MacShift Spotify mag bedienen (Automatisering) en om Bluetooth.
- Werkt alleen met Spotify, en niet op het vergrendelscherm (dat kan alleen met private API's).
- Sluit Alcove af: dat tekent in een eigen laag boven alles, waardoor twee eilanden over elkaar heen vallen.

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
