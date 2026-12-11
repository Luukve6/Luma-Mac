# Luma Tools — Gebruikershandleiding

*Your Mac, refined.* Luma Tools heette tot versie 1.6.6 Luma; instellingen en permissies blijven behouden.

## Eerste start

1. Open **Luma** (Programma's of Spotlight). Het instellingenvenster opent op **Permissions**.
2. Klik **Grant Access…** → Systeeminstellingen → Privacy en beveiliging → **Toegankelijkheid** → zet **Luma** aan.
3. Binnen een seconde verdwijnt de waarschuwing en starten de tweaks. Herstarten is niet nodig.

> Bij een ad-hoc ondertekende build ziet macOS elke nieuwe build als een nieuwe app. Staat Luma al in de lijst maar werkt het niet na een update: verwijder Luma met **–** uit de lijst en voeg het opnieuw toe.

## Instellingen

| Categorie | Instelling | Standaard |
|---|---|---|
| General | Launch at login, Show menu bar icon, Pause all tweaks, Reset Settings, Quit | uit / aan / uit |
| Dock | Click active app to minimize · When clicked (minimize active window / hide app) · Restore minimized window on click | aan · minimize · aan |
| Windows | Windows-style maximize · Click again when maximized (full screen / restore / niets) · Animate resizing · Option-click | aan · full screen · aan · aan |
| Switcher | Window switcher with previews · Shortcut (⌘⇥ / ⌥⇥) · Show window previews · Include minimized windows · Include apps without windows | uit · ⌘⇥ · aan · aan · aan |
| Switcher | Restore minimized windows on ⌘⇥ · Only when no visible windows remain (niet actief als de vensterwisselaar ⌘⇥ vervangt) | aan · aan |
| Notch | Appearance (maten) · Selfie (maten) · Animations (snelheden, vertragingen, HUD-duur) · Behavior (hover, media, HUD's, vergrendelscherm, opstarten) · Sounds · Reset per categorie / Reset All | zie de schuifregelaars |
| Selfie | Enable Selfie · Show camera icon in menu bar · Mirror the image · Shortcut | aan · aan · aan · geen |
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
- Heeft de app helemaal geen venster (bijv. WhatsApp na het sluiten), dan vraagt Luma de app een venster te openen, net als een klik in het Dock. Finder is uitgezonderd.
- Een venster dat je net via het Dock hebt geminimaliseerd, wordt niet meteen weer geopend.

**Vensterwisselaar (optioneel, Switcher → Window switcher with previews)**
- Houd ⌘ ingedrukt en druk op Tab → een raster met alle vensters op deze Space, plus (optioneel) geminimaliseerde vensters, verborgen apps en apps zonder venster.
- Loslaten → je gaat naar precies dat *venster*. Snel ⌘⇥ tikken → terug naar het vorige venster, zonder dat het raster verschijnt.
- Tab / ⇧Tab / pijltjes / ` = verplaatsen · Esc = annuleren · Q = app stoppen · W = venster sluiten · H = app verbergen (alleen met ⌘/⌥ ingedrukt) · klikken = wisselen · rood ✕ (verschijnt als de muis erop staat) = venster sluiten.
- Voorvertoningen vragen de permissie Schermopname. Zonder die permissie zie je iconen en titels. Na het geven van de permissie moet je Luma opnieuw openen.
- Kies ⌥⇥ als snelkoppeling als je de originele ⌘⇥ wilt houden.

**Groene knop**
- Klik → venster groeit met een korte animatie tot het scherm tussen menubalk en Dock gevuld is (zelfde Space, geen fullscreen). De animatie kan uit via Windows → Animate resizing en wordt overgeslagen bij "Verminder beweging".
- Nogmaals klikken op een gemaximaliseerd venster → echte volledig scherm (eigen Space, zonder menubalk en Dock). Verlaat je volledig scherm, dan staat het venster weer gemaximaliseerd.
- ⌥-klik op een gemaximaliseerd venster → oorspronkelijke positie en grootte.
- ⌥-klik op een normaal venster → direct volledig scherm.
- Met de muis boven de groene knop blijven → het native tegelmenu verschijnt zoals altijd.
- Vensters die niet van grootte kunnen veranderen houden hun normale gedrag.

**Notch**
- Er blijft altijd een zwarte notch bovenin staan, ook op Macs en schermen zonder echte notch ("Always show the notch").
- Spotify of Apple Music speelt → hoes en golfbalkjes naast de notch. Weinig ruimte in de menubalk → smaller, alleen golfbalkjes, of een strookje onder de menubalk.
- Muis erop (of klikken) → de speler: voortgang (sleepbaar), shuffle, vorige, play/pauze, volgende, herhalen, audio-uitgang. Knoppen die een speler niet kan, verdwijnen. Klik op de uitgang → volumebalk.
- Volumetoetsen → speaker en balk in de notch in plaats van het systeemvenster; ⌥⇧ = fijne stappen. Uitgangen zonder volumeregeling houden het systeemgedrag.
- Helderheidstoetsen → zon en balk, alleen voor het ingebouwde scherm (klep dicht → systeemgedrag).
- Vergrendelen → een gesloten slot in de notch (ook op het vergrendelscherm), ontgrendelen → het slot gaat open, daarna muziek of rust. Nooit op het inlogvenster na een herstart.
- AirPods verbinden → AirPods met batterij. Stroom aansluiten → batterijring.
- Alles is instelbaar onder Instellingen → Notch, met live effect en reset per categorie.
- Sluit Alcove af: twee notch-apps vallen over elkaar heen.

**Selfie**
- Klik op het camera-icoon in de menubalk → de notch wordt een live spiegel van je camera (ingebouwd, extern of Continuity).
- Spatie → foto in `~/Pictures`, met flits, geluid en de melding "Photo saved to Pictures".
- Sluiten: nogmaals op het icoon, ergens anders klikken of Esc. De camera gaat uit (ook bij vergrendelen).
- Geen camera, geen toestemming of camera bezet → een korte melding in de notch.
- Optioneel een eigen sneltoets: Selfie → Record Shortcut.

## Menubalkicoon verborgen?

Luma blijft gewoon draaien. Open Luma opnieuw via Programma's of Spotlight: het instellingenvenster verschijnt altijd. Daar kun je het icoon terugzetten of Luma afsluiten.

## Verwijderen

1. Instellingen → General → **Quit Luma**.
2. Verwijder `/Applications/Luma.app`.
3. Verwijder Luma uit Systeeminstellingen → Toegankelijkheid en Inloggen.
4. Optioneel: `defaults delete nl.macshift.app`.

## Probleemoplossing

- **Niets gebeurt**: controleer Permissions. Staat Toegankelijkheid aan maar werkt het niet → verwijder en voeg Luma opnieuw toe (zie boven).
- **Logboek bekijken** (alleen lokaal, niet standaard opgeslagen):
  `log stream --level debug --predicate 'subsystem == "nl.macshift.app"'`
- **About → Diagnostics** toont welke tweaks draaien en het geheugengebruik.
