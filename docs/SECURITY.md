# Sikkerhetsrapport – VDeskLayout

**Versjon:** 2.2.0 · **Dato:** 2026-12-16 · **Utarbeidet med:** Claude (Opus 5.5)
**Omfang:** all kode i dette repoet (`Sources/`, `App/`, `scripts/`).

## 1. Sammendrag

VDeskLayout er en lokal menylinje-app som flytter andre programmers vinduer mellom virtuelle skrivebord. Den bruker **udokumenterte (private) macOS-API-er**. Den har **ingen telemetri**, og eneste nettverkstrafikk er en valgfri oppdateringssjekk mot GitHub (fra 2.2, kan slås av), krever **ingen endring av SIP eller oppstartssikkerhet**, og lagrer bare en liten JSON-fil med appnavn og skrivebordsnummer.

**Nytt i v2: Vindusminne (av som standard).** Når brukeren slår det på, leser appen hvilke dokumenter Word, Excel og PowerPoint har åpne (Apple Events, bare lesing) og hvor vinduene ligger (Tilgjengelighet). Dokumentnavn og -adresser lagres lokalt i `window-memory.json`. Dette er appens første lagring av dokumentinformasjon og de første faste tillatelsene, se §3 og §4.

Hovedrisikoen er **driftsmessig, ikke sikkerhetsmessig**: Apple kan endre de private API-ene i en macOS-oppdatering, og da slutter flyttingen å virke til appen er oppdatert.

| Område | Vurdering |
|---|---|
| Nettverk / dataeksport | Bare oppdateringssjekken (fra 2.2): ett anonymt HTTPS-kall i døgnet til `api.github.com/repos/cortado/VDeskLayout/releases/latest`. Ingen opplysninger om brukeren eller Macen sendes (User-Agent er bare «VDeskLayout»). Kan slås av i Innstillinger. Ingenting lastes ned eller installeres. Verifisert med kodesøk (§5). |
| Tillatelser | Ingen påkrevd for å flytte mellom skrivebord. Med Tilgjengelighet setter oppsett også størrelse og posisjon (kan slås av). Vindusminne (valgfritt, av som standard) krever Tilgjengelighet, Automatisering for Word/Excel/PowerPoint og Varsler. |
| SIP / MDM-samsvar | Upåvirket. Virker med SIP på og Full Security. |
| Lagrede data | Oppsett: bundle-ID, appnavn, skjerm-UUID og -navn, skrivebordsnummer, vindus-ID og vindusramme. Vindusminne (hvis på): dokumentnavn, fil-sti eller SharePoint/OneDrive-adresse, skrivebord og vindusramme for Office-dokumenter. Aldri dokumentinnhold. |
| Kjøring av kode | Starter bare apper via LaunchServices etter bundle-ID fra egne oppsett, og åpner husket dokumenter i Word/Excel/PowerPoint når brukeren trykker Gjenopprett. Apple Events: bare lesekommandoer til tre Office-apper. Ingen skall-kall. |
| Tredjepartskode | spacemove (MIT), tilpasset og gjennomlest. Ingen pakkeavhengigheter ved kjøring. |

## 2. Private API-er

Alle private kall ligger i én fil: `Sources/VDeskCore/SkyLight/SkyLightBridge.swift`. De slås opp ved kjøring (`dlsym`/`objc_getClass`). Mangler et symbol, returnerer funksjonen tomt/false i stedet for å krasje, og *Diagnostikk* viser hva som mangler.

| Symbol | Formål | Skriver/endrer? |
|---|---|---|
| `SLSMainConnectionID` | Tilkobling til WindowServer | Nei |
| `SLSCopyManagedDisplaySpaces` | Liste over skjermer og skrivebord | Nei (leser) |
| `SLSCopySpacesForWindows` | Hvilket skrivebord et vindu er på | Nei (leser) |
| `SLSGetActiveSpace` | Hvilket skrivebord som vises | Nei (leser) |
| `SLSBridgedMoveWindowsToManagedSpaceOperation` + `performWithWMBridgeDelegate` | **Flytter et vindu til et annet skrivebord** (macOS 26.4–27.2; blokkert av Apple fra 27.3) | Ja – vindusplassering |
| `CoreDockSendDragWindowMessage` (HIServices) | **Flytter et vindu fra 27.3:** ber Dock behandle vinduet som om det dras, slik at neste skrivebordsbytte tar det med. Tilstanden ryddes alltid etterpå (ellers slutter sveip på styreflaten å virke). | Ja – vindusplassering |
| `CGSGetSymbolicHotKeyValue` / `CGSIsSymbolicHotKeyEnabled` / `CGSSetSymbolicHotKeyEnabled` | Leser og slår midlertidig på «Gå til skrivebord N» (kun reserve-flytting). Settes tilbake etter bruk. | Ja – midlertidig, gjenopprettes |
| `_AXUIElementGetWindow` | Vindus-ID fra et tilgjengelighetselement | Nei |
| `_AXUIElementCreateWithRemoteToken` | Finner vinduer på andre skrivebord, som `kAXWindowsAttribute` utelater (samme teknikk som AltTab). Bare vindusminnet. | Nei (leser) |

**Ikke brukt:** `SLSMoveWindowsToManagedSpace` og yabais «compat»-vei (blokkert av Apple siden macOS 14.5), kodeinjeksjon i Dock (krever SIP av), kjerneutvidelser.

## 3. Tillatelser

- **Ingen tillatelse kreves for hovedfunksjonen.** Bridged-flytting, lesing av skrivebord og vinduslister virker uten Tilgjengelighet og Skjermopptak (verifisert 2026-11-25, se `docs/VERIFICATION.md`).
- **Tilgjengelighet (valgfri):** brukes bare av reserve-flyttingen (`DragMover`), som simulerer mus og tastatur for å dra et vindu. Kan slås av under Innstillinger. Uten tillatelsen feiler reserven med en tydelig melding.
- **Vindusminne (valgfritt, av som standard):**
  - **Tilgjengelighet:** leser tittel, posisjon og størrelse på Office-vinduer, og setter posisjon og størrelse ved gjenoppretting.
  - **Automatisering:** gis én gang per Office-app. Appen sender bare `get {name, full name} of every document|workbook|presentation` til `com.microsoft.Word`, `com.microsoft.Excel` og `com.microsoft.Powerpoint`, bare når appen kjører, med 5 s tidsgrense. Ingen kommandoer som endrer noe.
  - **Varsler:** «X ble avsluttet. Gjenopprett n dokumenter?»
  - Appen ber om tillatelse bare når brukeren slår funksjonen på eller trykker «Gi tillatelse til Automatisering …». Bakgrunnslesing og oppstart sjekker bare i stillhet.
  - Ingenting åpnes, flyttes eller endres uten at brukeren trykker Gjenopprett.
- **Tilgjengelighet i oppsett (fra 2.0):** Når tillatelsen er gitt og «Sett størrelse og posisjon» er på, settes `AXSize`/`AXPosition` på vinduene til apper i oppsettet, og bare på samme skjermsett som ved lagring. Appen ber aldri om tillatelsen når et oppsett brukes; uten den flyttes vinduene bare mellom skrivebord, som før.
- **Skjermopptak:** brukes ikke. Vindustitler leses bare for Office-vinduer, via Tilgjengelighet, når vindusminnet er på.
- **App Sandbox er av.** Det er nødvendig for private API-er og for å starte andre apper. Appen er ikke ment for App Store.

## 4. Data som lagres

`~/Library/Application Support/VDeskLayout/layouts.json` (+ `layouts.json.bak`):
- navn på oppsett og tidspunkt
- skjermsett: skjerm-UUID og skjermnavn (f.eks. «LS49C95xU»)
- per app: bundle-ID (f.eks. `com.microsoft.Outlook`), appnavn og skrivebord
- per vindu: macOS vindus-ID (et tall som bare gjelder til appen startes på nytt), skrivebord og ramme (posisjon og størrelse i skjermpunkter)

Innstillinger ligger i `~/Library/Preferences/no.cortado.VDeskLayout.plist`.

`~/Library/Application Support/VDeskLayout/window-memory.json` (+ `.bak`), **bare når vindusminnet er på**:
- per Office-dokument: navn (f.eks. `Roadmap.xlsx`), fil-sti eller SharePoint/OneDrive-adresse, skrivebord, vindusramme, skjermsett og når det sist ble sett
- **Personvern:** adressene kan inneholde andres navn (personlige OneDrive-mapper heter etter eieren), prosjekt- og mappenavn. Filen forlater aldri maskinen.
- Når vindusminnet slås av, slettes filen, backupen og eventuelle `.corrupt`-kopier.

**Lagres ikke:** dokumentinnhold, skjerminnhold, brukernavn, e-post eller passord.

## 5. Nettverk og prosesskall – verifisering

```
$ grep -rnE "URLSession|NWConnection|import Network|CFNetwork|URLRequest" Sources App
Sources/VDeskCore/Update/UpdateCheck.swift  (URLRequest + URLSession: oppdateringssjekken, eneste treff)
$ grep -rnE "Process\(|/bin/sh|popen" Sources App
(ingen treff)
```
Treff på `system(` i samme søk er `Movers.system(...)` og `.font(.system(...))`, ikke `system(3)`.

**Oppdateringssjekken (fra 2.2):** `UpdateCheck.fetchLatest` gjør én GET med en flyktig `URLSession` (ingen informasjonskapsler eller hurtigbuffer) og 10 s tidsavbrudd. Svaret leses bare for `tag_name`, `html_url`, `draft` og `prerelease`. Utkast og forhåndsutgivelser ignoreres. Lenken åpnes bare når brukeren klikker. GitHub ser IP-adressen, slik alle nettkall gjør.

## 6. Trusselmodell

| Trussel | Vurdering | Tiltak |
|---|---|---|
| Noen endrer `layouts.json` for å få appen til å starte et annet program | Krever skrivetilgang til brukerens hjemmemappe, som allerede gir full kontroll. Appen starter bare `.app`-pakker som LaunchServices finner for bundle-ID-en, og gjennom bekreftelsesdialogen (standardinnstilling). | Bekreftelse før oppstart er standard. Ingen vilkårlige stier eller argumenter. |
| Ødelagt `layouts.json` (f.eks. håndredigert med skrivefeil) | Filen flyttes til `layouts.json.corrupt-<tid>` og overskrives aldri. Oppsettene leses fra `.bak`, og brukeren får beskjed om hvor filen ligger. | Testet (`corruptFileIsSetAsideAndReported`, `loadFallsBackToBackup`). |
| Appen flytter vinduer brukeren ikke ba om | Appen gjør ingenting automatisk. Den rører bare apper som står i valgt oppsett. | Testet (`applyNeverTouchesAppsOutsideLayout`). |
| Dock-ruten (fra 2.1) bytter skrivebord synlig og kan etterlate Dock i «drar vindu»-tilstand | Tilstanden ryddes på alle veier ut av en flytting; skjermen settes tilbake til startskrivebordet etter oppsettet. Snarveier som er av, slås på et øyeblikk og av igjen. | Ingen innstilling; reserve-flytting kan slås av. |
| Reserve-flyttingen tar over mus og tastatur | Synlig, kortvarig, og bare når bridged feiler. Henter målvinduet fram og avbryter hvis et annet vindu eller en kontroll (fane, knapp, felt) ligger under gripepunktet, så andre apper aldri dras med. Skjermen settes tilbake på alle veier ut. | Innstilling «Reserve-flytting med musetriks». |
| Noen endrer `window-memory.json` for å få appen til å åpne en annen fil | Krever skrivetilgang til hjemmemappen. Dokumentet åpnes bare i Word/Excel/PowerPoint (aldri i andre apper), og bare når brukeren trykker Gjenopprett. Office viser sine vanlige advarsler (makroer, beskyttet visning). | Åpning via LaunchServices med fast app, ingen kjøring av kode. |
| Vindusminnet avslører hvilke dokumenter brukeren jobber med | Filen er lokal og bare lesbar for brukeren. | Av som standard; slettes når funksjonen slås av. |
| Apple endrer private API-er | Flytting slutter å virke. Appen krasjer ikke. | Oppslag ved kjøring + Diagnostikk. Re-verifiser etter hver macOS-oppdatering (`scripts/verify-real-apps.sh`). |

## 7. Signering og distribusjon

- Bygges lokalt med Xcode. Standard er ad hoc-signatur. Med `App/Local.xcconfig` brukes en gratis Personal Team-signatur (Apple Development). `scripts/install-local.sh` bygger og installerer en slik versjon lokalt, så tillatelsene overlever nye bygg. Den skal ikke deles: sertifikatet inneholder utviklerens Apple-ID.
- Ad hoc-signerte versjoner mister Tilgjengelighet og Automatisering ved hver ny versjon. Det er forventet; gi tillatelsene på nytt.
- Ferdigbygde versjoner deles som **usignert zip** under GitHub Releases (ad hoc-signatur, ikke notarisert). macOS blokkerer derfor første åpning, og brukeren må velge «Åpne likevel» i Personvern og sikkerhet. Kontroller SHA-256-summen i release-teksten før du åpner appen.
- Developer ID og notarisering er ikke tatt i bruk ennå.
- Hardened runtime er av (ikke nødvendig uten notarisering).

## 8. Avhengigheter

- **Ved kjøring:** bare Apples systemrammeverk (AppKit, SwiftUI, CoreGraphics, ApplicationServices, ServiceManagement, UserNotifications) og SkyLight (privat).
- **Ved bygging:** Xcode 27.2, XcodeGen 2.48 (genererer Xcode-prosjektet), Swift Testing.
- **Tredjepartskode:** spacemove (MIT, © 2026 Lee Overy). Tilpasset i `SkyLightBridge.swift`, `DragMover.swift` og `testwindow`. Lisens i `THIRD_PARTY_LICENSES`. Koden ble lest gjennom før bruk: ingen nettverk, bare en lokal loggfil, som ikke er tatt med.

## 9. Kjente begrensninger og anbefalinger

1. Kjør `vdesk doctor` og `scripts/verify-real-apps.sh` etter hver macOS-oppdatering.
2. På jobb-Macer som styres av MDM (f.eks. Intune, Jamf): avklar med IT før bruk (private API-er, usignert app, ev. Tilgjengelighet).
3. Vurder å fjerne Dock-tilordninger («Tilordne til skrivebord») for apper i oppsettene, så macOS ikke kjemper mot appen.
