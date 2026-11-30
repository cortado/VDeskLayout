# Sikkerhetsrapport – VDeskLayout

**Versjon:** 0.1.1 · **Dato:** 2026-11-30 · **Utarbeidet med:** Claude (Opus 5.5)
**Omfang:** all kode i dette repoet (`Sources/`, `App/`, `scripts/`).

## 1. Sammendrag

VDeskLayout er en lokal menylinje-app som flytter andre programmers vinduer mellom virtuelle skrivebord. Den bruker **udokumenterte (private) macOS-API-er**. Den har **ingen nettverkstrafikk og ingen telemetri**, krever **ingen endring av SIP eller oppstartssikkerhet**, og lagrer bare en liten JSON-fil med appnavn og skrivebordsnummer.

Hovedrisikoen er **driftsmessig, ikke sikkerhetsmessig**: Apple kan endre de private API-ene i en macOS-oppdatering, og da slutter flyttingen å virke til appen er oppdatert.

| Område | Vurdering |
|---|---|
| Nettverk / dataeksport | Ingen. Verifisert med kodesøk (§5). |
| Tillatelser | Ingen påkrevd. Tilgjengelighet er valgfri (kun reserve-flytting). |
| SIP / MDM-samsvar | Upåvirket. Virker med SIP på og Full Security. |
| Lagrede data | Bundle-ID, appnavn, skjerm-UUID og -navn, skrivebordsnummer og vindus-ID. Ingen vindustitler eller innhold. |
| Kjøring av kode | Starter bare apper via LaunchServices etter bundle-ID fra egne oppsett. Ingen skall-kall. |
| Tredjepartskode | spacemove (MIT), tilpasset og gjennomlest. Ingen pakkeavhengigheter ved kjøring. |

## 2. Private API-er

Alle private kall ligger i én fil: `Sources/VDeskCore/SkyLight/SkyLightBridge.swift`. De slås opp ved kjøring (`dlsym`/`objc_getClass`). Mangler et symbol, returnerer funksjonen tomt/false i stedet for å krasje, og *Diagnostikk* viser hva som mangler.

| Symbol | Formål | Skriver/endrer? |
|---|---|---|
| `SLSMainConnectionID` | Tilkobling til WindowServer | Nei |
| `SLSCopyManagedDisplaySpaces` | Liste over skjermer og skrivebord | Nei (leser) |
| `SLSCopySpacesForWindows` | Hvilket skrivebord et vindu er på | Nei (leser) |
| `SLSGetActiveSpace` | Hvilket skrivebord som vises | Nei (leser) |
| `SLSBridgedMoveWindowsToManagedSpaceOperation` + `performWithWMBridgeDelegate` | **Flytter et vindu til et annet skrivebord** (macOS 26.4+) | Ja – vindusplassering |
| `CGSGetSymbolicHotKeyValue` / `CGSIsSymbolicHotKeyEnabled` / `CGSSetSymbolicHotKeyEnabled` | Leser og slår midlertidig på «Gå til skrivebord N» (kun reserve-flytting). Settes tilbake etter bruk. | Ja – midlertidig, gjenopprettes |
| `_AXUIElementGetWindow` | Vindus-ID fra et tilgjengelighetselement | Nei |

**Ikke brukt:** `SLSMoveWindowsToManagedSpace` og yabais «compat»-vei (blokkert av Apple siden macOS 14.5), kodeinjeksjon i Dock (krever SIP av), kjerneutvidelser.

## 3. Tillatelser

- **Ingen tillatelse kreves for hovedfunksjonen.** Bridged-flytting, lesing av skrivebord og vinduslister virker uten Tilgjengelighet og Skjermopptak (verifisert 2026-11-25, se `docs/VERIFICATION.md`).
- **Tilgjengelighet (valgfri):** brukes bare av reserve-flyttingen (`DragMover`), som simulerer mus og tastatur for å dra et vindu. Kan slås av under Innstillinger. Uten tillatelsen feiler reserven med en tydelig melding.
- **Skjermopptak:** brukes ikke. Appen leser ikke vindustitler.
- **App Sandbox er av.** Det er nødvendig for private API-er og for å starte andre apper. Appen er ikke ment for App Store.

## 4. Data som lagres

`~/Library/Application Support/VDeskLayout/layouts.json` (+ `layouts.json.bak`):
- navn på oppsett og tidspunkt
- skjermsett: skjerm-UUID og skjermnavn (f.eks. «LS49C95xU»)
- per app: bundle-ID (f.eks. `com.microsoft.Outlook`), appnavn og skrivebord
- per vindu: macOS vindus-ID (et tall som bare gjelder til appen startes på nytt) og skrivebord

Innstillinger ligger i `~/Library/Preferences/no.cortado.VDeskLayout.plist`.

**Lagres ikke:** vindustitler, dokumentnavn, skjerminnhold, brukernavn eller e-post.

## 5. Nettverk og prosesskall – verifisering

```
$ grep -rnE "URLSession|NWConnection|import Network|CFNetwork|URLRequest" Sources App
(ingen treff)
$ grep -rnE "Process\(|/bin/sh|popen" Sources App
(ingen treff)
```
Treff på `system(` i samme søk er `Movers.system(...)` og `.font(.system(...))`, ikke `system(3)`.

## 6. Trusselmodell

| Trussel | Vurdering | Tiltak |
|---|---|---|
| Noen endrer `layouts.json` for å få appen til å starte et annet program | Krever skrivetilgang til brukerens hjemmemappe, som allerede gir full kontroll. Appen starter bare `.app`-pakker som LaunchServices finner for bundle-ID-en, og gjennom bekreftelsesdialogen (standardinnstilling). | Bekreftelse før oppstart er standard. Ingen vilkårlige stier eller argumenter. |
| Ødelagt `layouts.json` (f.eks. håndredigert med skrivefeil) | Filen flyttes til `layouts.json.corrupt-<tid>` og overskrives aldri. Oppsettene leses fra `.bak`, og brukeren får beskjed om hvor filen ligger. | Testet (`corruptFileIsSetAsideAndReported`, `loadFallsBackToBackup`). |
| Appen flytter vinduer brukeren ikke ba om | Appen gjør ingenting automatisk. Den rører bare apper som står i valgt oppsett. | Testet (`applyNeverTouchesAppsOutsideLayout`). |
| Reserve-flyttingen tar over mus og tastatur | Synlig, kortvarig, og bare når bridged feiler. Henter målvinduet fram og avbryter hvis et annet vindu eller en kontroll (fane, knapp, felt) ligger under gripepunktet, så andre apper aldri dras med. Skjermen settes tilbake på alle veier ut. | Innstilling «Reserve-flytting med musetriks». |
| Apple endrer private API-er | Flytting slutter å virke. Appen krasjer ikke. | Oppslag ved kjøring + Diagnostikk. Re-verifiser etter hver macOS-oppdatering (`scripts/verify-real-apps.sh`). |

## 7. Signering og distribusjon

- Bygges lokalt med Xcode. Standard er ad hoc-signatur. Med `App/Local.xcconfig` brukes en gratis Personal Team-signatur (Apple Development).
- Ferdigbygde versjoner deles som **usignert zip** under GitHub Releases (ad hoc-signatur, ikke notarisert). macOS blokkerer derfor første åpning, og brukeren må velge «Åpne likevel» i Personvern og sikkerhet. Kontroller SHA-256-summen i release-teksten før du åpner appen.
- Developer ID og notarisering er ikke tatt i bruk ennå.
- Hardened runtime er av (ikke nødvendig uten notarisering).

## 8. Avhengigheter

- **Ved kjøring:** bare Apples systemrammeverk (AppKit, SwiftUI, CoreGraphics, ApplicationServices, ServiceManagement) og SkyLight (privat).
- **Ved bygging:** Xcode 27.2, XcodeGen 2.48 (genererer Xcode-prosjektet), Swift Testing.
- **Tredjepartskode:** spacemove (MIT, © 2026 Lee Overy). Tilpasset i `SkyLightBridge.swift`, `DragMover.swift` og `testwindow`. Lisens i `THIRD_PARTY_LICENSES`. Koden ble lest gjennom før bruk: ingen nettverk, bare en lokal loggfil, som ikke er tatt med.

## 9. Kjente begrensninger og anbefalinger

1. Kjør `vdesk doctor` og `scripts/verify-real-apps.sh` etter hver macOS-oppdatering.
2. På jobb-Macer som styres av MDM (f.eks. Intune, Jamf): avklar med IT før bruk (private API-er, usignert app, ev. Tilgjengelighet).
3. Vurder å fjerne Dock-tilordninger («Tilordne til skrivebord») for apper i oppsettene, så macOS ikke kjemper mot appen.
