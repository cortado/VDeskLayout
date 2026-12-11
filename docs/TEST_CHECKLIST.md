# Manuell testsjekkliste

Kjøres før en ny versjon tas i bruk, og etter hver macOS-oppdatering. Noter resultatene i `VERIFICATION.md`.
**Før hver test som bruker et oppsett:** kjør `vdesk windows <bundleID>` for appene som er med, så alt kan legges tilbake.

| # | Scenario | Forventet | OK? |
|---|---|---|---|
| 1 | Menyen åpnes på pulten | «Skjerm: LS49C95xU», oppsett for pulten øverst | |
| 2 | Lagre «Pult – test» | Dialog med app → skrivebord, hoppede apper med årsak | |
| 3 | Flytt 2–3 apper for hånd, bruk «Pult – test» | Appene tilbake, sammendrag «N flyttet …», skjermen bytter ikke skrivebord | |
| 4 | Per vindu: to Finder-vinduer på ulike skrivebord | Begge tilbake til hvert sitt skrivebord | |
| 5 | Innstilling «Hele appen samlet» + bruk | Alle Finder-vinduer på hovedskrivebordet | |
| 6 | Pult → koble fra → bare MacBook → bruk «Bare MacBook» | Appene på riktige skrivebord på MacBook-skjermen | |
| 7 | Møterom, utvidet skjerm: lagre og bruk «Møterom» | Apper på projektorens skrivebord havner der | |
| 8 | Møterom, speilet: bruk «Møterom (utvidet)» | Faller tilbake til skrivebordsnummer, det som ikke får plass listes | |
| 9 | Oppsett med Excel, Excel lukket | Avkrysningsliste, Excel startes og havner på riktig skrivebord | |
| 10 | «Avbryt» i avkrysningslisten | Ingenting flyttes | |
| 11 | App som ikke er installert (rediger bundle-ID i JSON) | «Kunne ikke starte appen», resten flyttes | |
| 12 | Færre skrivebord enn oppsettet | «Skrivebord N finnes ikke (det er M)» | |
| 13 | App tilordnet i Dock (f.eks. Slack) | Advarsel i sammendraget | |
| 14 | Ødelagt `layouts.json` (skriv søppel i filen) | Oppsettene leses fra `.bak` | |
| 15 | Gi nytt navn / slett / oppdater | Virker, slett krever bekreftelse, like navn avvises | |
| 16 | Reserve-flytting: gi Tilgjengelighet, `vdesk move <app> N --method drag` | Vinduet flyttes, skjermen går tilbake | |
| 17 | Start ved innlogging på → logg ut/inn | Appen starter | |
| 18 | Diagnostikk | Alle symboler «ok», bridged tilgjengelig | |
| 19 | Vindusminne på, Excel med 2 dokumenter → ⌘Q → start Excel → Gjenopprett | Varsel; begge tilbake på riktig skrivebord med samme ramme | |
| 20 | Lukk ett dokument (⌘W), vent 40 s, ⌘Q, start igjen | Bare det andre dokumentet tilbys | |
| 21 | Omstart av Mac med dokumenter åpne | Menyen viser «Gjenopprett …» | |
| 22 | Gjenopprett på et annet skjermsett | Riktig skrivebordsnummer, størrelse ikke satt, sammendraget sier det | |
| 23 | Slå av vindusminnet | `window-memory.json` (og `.bak`) er slettet | ✓ 2026-12-11 |
| 24 | Start VDeskLayout på nytt med vindusminnet på | Ingen tillatelsesdialog | |
| 25 | Word og Excel åpne, vindusminnet på i 10 min | VDeskLayout under 1 % CPU i snitt (Aktivitetsmonitor eller `ps`) | |
| 26 | Pult: oppdater «49 m/dev», gjør Claude og Copilot små, bruk oppsettet | Begge får lagret størrelse; sammendraget sier «N vinduer fikk størrelse og posisjon» | ✓ 2026-12-11 (27 vinduer) |
| 27 | Bruk et pult-oppsett på bare MacBook | Bare skrivebord; «Størrelse ikke satt: annen skjerm» | ✓ 2026-12-11 |
| 28 | Slå av «Sett størrelse og posisjon», bruk oppsett | Bare skrivebord; «Størrelse ikke satt: slått av i Innstillinger» | ✓ 2026-12-11 |
