# Verifisering mot ekte apper

Resultater fra `vdesk move` på utviklerens Mac. Oppdateres når macOS eller appene oppdateres.

**Miljø:** macOS 27.2.1, Xcode 27.2, skjerm LS49C95xU (lokk lukket), 16 skrivebord, SIP på.

| Dato | App | Bundle-ID | Metode | Resultat | Merknad |
|---|---|---|---|---|---|
| 2026-11-25 | testwindow (eget hjelpeprogram) | – | bridged | ✅ flyttet til skrivebord 3 | ingen tillatelser trengs |
| 2026-11-25 | Finder | `com.apple.finder` | bridged | ✅ 3 vindu(er) til skrivebord 16 og tilbake | `scripts/verify-real-apps.sh` |
| 2026-11-25 | Safari | `com.apple.Safari` | bridged | ✅ 5 vindu(er) til skrivebord 16 og tilbake | `scripts/verify-real-apps.sh` |
| 2026-11-25 | Outlook | `com.microsoft.Outlook` | bridged | ✅ 2 vindu(er) til skrivebord 16 og tilbake | `scripts/verify-real-apps.sh` |
| 2026-11-25 | Teams | `com.microsoft.teams2` | bridged | ✅ 1 vindu(er) til skrivebord 16 og tilbake | `scripts/verify-real-apps.sh` |
| 2026-11-25 | Slack | `com.tinyspeck.slackmacgap` | bridged | ✅ 1 vindu(er) til skrivebord 16 og tilbake | `scripts/verify-real-apps.sh` |
| 2026-11-25 | PowerPoint | `com.microsoft.Powerpoint` | bridged | ✅ 2 vindu(er) til skrivebord 16 og tilbake | `scripts/verify-real-apps.sh` |
| 2026-11-25 | Finder (per vindu) | `com.apple.finder` | bridged | ✅ 3 vinduer fra skrivebord 16 tilbake til 6/7/6; «hele appen» samlet dem på 6 | `vdesk save --only` + `apply [--whole-app]` |

## Manuell sjekkliste (`TEST_CHECKLIST.md`) – 2026-11-26, bare MacBook (Built-in Retina Display, 16 skrivebord, automatisk omorganisering av)

Kontrollert med `scripts/restore-baseline.sh save` før og etter hver test (45 vinduer, sammenlignet på stabil Space-ID).

| # | Resultat | Merknad |
|---|---|---|
| 1 | ✅ | «Skjerm: Built-in Retina Display» (MacBook i stedet for pult) |
| 2 | ✅ | 21 apper, ekstra skrivebord vist for apper med vinduer flere steder |
| 3 | ✅ | Claude, Bilder, Forhåndsvisning (5 vinduer) og Telegram flyttet for hånd; alt tilbake nøyaktig; nytt Finder-vindu til hovedskrivebordet |
| 4 | ✅ | Per vindu etter «hele appen»: alle vinduer tilbake til hvert sitt skrivebord |
| 5 | ✅ | Finder, Safari, Kalender, Forhåndsvisning, PowerPoint samlet på hovedskrivebordet |
| 9 | ✅ | Klokke avsluttet, startet og lagt på skrivebord 4 |
| 10 | ✅ | Avbryt: ingenting flyttet |
| 13 | ✅ | Advarsel om Dock-tilordning for 6 apper; Telegram ble likevel liggende riktig |
| 15 | ✅ | Likt navn avvist, nytt navn, slett med bekreftelse, oppdater |
| 18 | ✅ | Alle symboler ok, bridged tilgjengelig |
| 6 | ✅ | 2026-11-30, 0.1.1: pult → koble fra (lagret «Macbook jobb») → koble til → «standard 49 jobb»: alle 49 vinduer nøyaktig tilbake (Klokke var avsluttet underveis) |
| 7 | ✅ | 2026-11-30, 0.1.1: møterom utvidet (MacBook + SAMSUNG, skrivebord 17 på projektor): alle 46 vinduer tilbake etter manuell flytting, også de 5 på projektoren |
| 8 | ✅ | 2026-11-30, 0.1.1: speilet: bekreftelse for annen skjerm vist, 41 vinduer på riktig skrivebord via nummer, de 5 fra skrivebord 17 listet som «Skrivebord 17 finnes ikke (det er 16)». Speilet skjerm vises som «SAMSUNG» |
| 11, 12, 14 | ⏳ | Dekket av enhetstester, ikke kjørt i appen |
| 16 | ⏳ | Krever Tilgjengelighet |
| 17 | ⏳ | Krever utlogging |

Funn: dialogene viste tomt standardikon. Rettet: app-ikon fra menylinjesymbolet (`scripts/make-icon.swift`).

## Funn
- Teams, Slack, VS Code, Claude, Evernote, Miro og Telegram har **usynlige hjelpevinduer** (f.eks. 500×500 og 800×600) som ligger først i vinduslisten og ikke hører til noe skrivebord. Øyeblikksbildet må bruke det fremste vinduet *som ligger på et skrivebord*, og flyttingen må hoppe over vinduer uten skrivebord.

- Chrome og Excel kjørte ikke under testen og er ikke verifisert ennå.
- Ingen tillatelser (Tilgjengelighet/Skjermopptak) var gitt. Bridged trenger dem ikke.

- Musetrikset (`--method drag`) er ikke verifisert: krever Tilgjengelighet for Terminal. Uten tillatelse gir det `failed("Mangler Tilgjengelighet")` som forventet. Testes i appen (oppgave 7).

## Vindusminne (v2-beta) – 2026-12-10

**Test med throwaway-apper før bygging** (Word 2 vinduer på skrivebord 11, Excel 2 på 9, PowerPoint startvindu på 10; aktivt skrivebord 15):

| Spørsmål | Resultat |
|---|---|
| `kAXWindowsAttribute` for vinduer på andre skrivebord | 0 vinduer |
| `_AXUIElementCreateWithRemoteToken` (element-ID 0–3000) | alle 5 vinduer, med tittel, ramme og vindus-ID |
| `AXDocument` for Office | tom for alle; kan ikke brukes |
| Apple Events `get {name, full name} of every document/workbook` | ✅ fulle SharePoint/OneDrive-adresser |
| `AXPosition` på vindu på annet skrivebord | ✅ flyttet og satt tilbake; vinduet ble på sitt skrivebord, aktivt skrivebord uendret |
| `open -a "Microsoft Excel" <https-URL>` | ✅ åpnet i Excel (ikke nettleser) på ~1 s, liten standardramme |

**Manuell sjekkliste med v2-beta (Apple Development-signert lokal installasjon):**

| # | Resultat | Merknad |
|---|---|---|
| 19 | ✅ | Excel ⌘Q med v0.4 og v0.5 på skrivebord 6 → startet igjen → Gjenopprett fra varselet. Begge tilbake med nøyaktig samme ramme (2065×1296 @ 0,30 og 2075×1351 @ 3006,30). Varselet ble vist som banner og oversett; endret til varselstil som blir stående. |
| 25 | ✅ (foreløpig) | 0,38 s CPU de første minuttene etter oppstart inkl. vindussøk; 1,4 s på 10 min inkl. gjenoppretting (~0,2 %). |
| 20 | ✅ | Ett dokument lukket med ⌘W, ventet, ⌘Q: bare det andre ble tilbudt og gjenopprettet. |
| 21 | ✅ | 2026-12-11: omstart av Mac (uten «åpne vinduer igjen»): Word og Excel gjenopprettet fra menyen. |
| 22 | ✅ | Sett på møterom (MacBook + PN-E559), gjenopprettet ved pult (LS49C95xU): riktig skrivebord, størrelse ikke satt (1512×899 beholdt). |
| 24 | ✅ | Ingen tillatelsesdialog ved oppstart etter reinstallasjon og omstart. |
| 23 | ⏳ | |

**Funn under testen:** Et vindussøk gjort før Tilgjengelighet var gitt, ble hurtigbufret som tomt for alltid, så ingen dokumenter fikk plassering. Rettet med `WindowScanPolicy` (testet).

## Størrelse og posisjon i oppsett (2026-12-11)

- **Test 26 bestått:** «49 jobb m/dev» på pulten: 22 apper flyttet, 0 feilet, «27 vinduer fikk størrelse og posisjon». Claude og Copilot fikk tilbake lagret størrelse.
- **Test 27 bestått:** samme oppsett på annen skjerm: alle 22 flyttet, «Størrelse ikke satt: annen skjerm».
- **Test 28 bestått:** innstillingen av gir «Størrelse ikke satt: slått av i Innstillinger».
- **Test 23 bestått:** vindusminne av → window-memory.json og .bak slettet, oppsett urørt. Hele sjekklisten 19–28 er nå bestått.

## macOS 27.3: bridged blokkert, Dock-ruten (2026-12-16)

- Etter oppdatering til macOS 27.3 (26C62) feilet 16 av 18 flyttinger i «49 jobb m/dev». Systemloggen viste 38 linjer «Rejecting bridged window management operation SLSBridgedMoveWindowsToManagedSpaceOperation from (2954) VDeskLayout» fra WindowManager.
- Prøve (eget testprogram): Notater-vindu skrivebord 1 → 2 på 401 ms og 2 → 1 på 351 ms med `CoreDockSendDragWindowMessage` + Ctrl+tall. SIP på, snarveier av (slått på et øyeblikk).
- `vdesk move com.apple.Notes 2` / `1` med `DockMover`: begge `moved(dock)`, og skjermen gikk tilbake til startskrivebordet. Hele kommandoen tok 0,7 s.
- Tester: 139 grønne.
- Gjennomgang (uavhengig): bekymring for vindu på et skjult tredje skrivebord avkreftet på maskinen. Notater lå på 3, du på 1, flyttet til 2: `moved(dock)`.
- Rettet etter gjennomgangen:
  - hver skjerm settes tilbake, fokusert skjerm sist
  - start fra fullskjerm henter fram appen igjen
  - «målet vises allerede» sjekkes per skjerm
  - flytting mellom skjermer feiler raskt og går til reserve
  - oppsett og gjenoppretting kan ikke kjøre samtidig
  - avbrudd stopper ventesløyfen
- 143 tester grønne.
- **Rune 2026-12-16, «49 jobb m/dev» på pulten med 2.1.0:** 17 flyttet, 0 feilet, 1 hoppet over (Copilot minimert). 16 vinduer fikk størrelse og posisjon. Han var tilbake på startskrivebordet, og sveip på styreflaten virket etterpå. Før rettingen samme dag: 2 flyttet, 16 feilet.
