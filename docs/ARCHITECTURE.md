# Arkitektur – VDeskLayout

## Oversikt

```
App/ (SwiftUI menylinje-app)          Sources/vdesk (CLI)
        │                                    │
        └──────────────┬─────────────────────┘
                       ▼
              VDeskCore (Swift-pakke)
  ┌──────────────┬───────────────┬────────────────┐
  │ Engine       │ Store         │ Model          │
  │ Snapshotter  │ LayoutStore   │ Layout, Desk-  │
  │ LayoutEngine │ (JSON + .bak) │ topResolver,   │
  │              │               │ LayoutGrouping,│
  │              │               │ LaunchPolicy   │
  ├──────────────┴───────────────┴────────────────┤
  │ Services (protokoller + systemimplementasjon)  │
  │ SpaceQuerying · WindowMoving · AppLaunching    │
  │ DockBindings · DiagnosticsReport               │
  ├────────────────────────────────────────────────┤
  │ SkyLightBridge – ALLE private kall             │
  └────────────────────────────────────────────────┘
```

All logikk ligger i `VDeskCore` bak protokoller (`SpaceQuerying`, `WindowMoving`, `AppLaunching`) og testes mot falske implementasjoner (`Tests/VDeskCoreTests/Fakes.swift`). Appen og CLI-et er tynne skall.

## Moduler

| Fil | Ansvar |
|---|---|
| `Model/Models.swift` | `DisplaySet`, `DesktopRef` (skjerm-UUID + nummer på skjermen + globalt nummer), `LayoutEntry` (app + hovedskrivebord + `windows: [WindowPlacement]`), `Layout`, `LayoutFile` (skjemaversjon 1). Interne Space-ID-er lagres aldri. |
| `Model/DesktopResolver.swift` | `DesktopRef` → levende skrivebord: samme skjerm og nummer, ellers globalt nummer, ellers ingenting. |
| `Model/LayoutGrouping.swift` | Menyrekkefølge: oppsett for gjeldende skjermsett først. |
| `Model/LaunchPolicy.swift` | Innstillingen «Apper som ikke kjører»: spør / alltid / aldri. |
| `Store/LayoutStore.swift` | `layouts.json`: atomisk skriving, forrige versjon i `.bak`, `.bak` ved korrupt fil, CRUD, navneregler. |
| `Engine/Snapshotter.swift` | Øyeblikksbilde: per app hovedskrivebord (fremste vindu på nøyaktig ett vanlig skrivebord) + plassering per vindu. Hopper over apper uten slike vinduer, med årsak. |
| `Update/UpdateCheck.swift` | `AppVersion` (sammenligning), `UpdateCheck.newerRelease` (GitHub «latest release», ignorerer utkast/forhåndsutgivelser, nil ved feil), `isDue` (maks én gang i døgnet). Appen: `UpdateController` viser menypunkt og status. |
| `Engine/MoveOrder.swift` | `MoveOrder.interleave`: fletter flyttingene for alle apper, så to på rad ikke har samme mål (Dock-ruten trenger ellers to bytt). `LayoutEngine.apply` kjører alle flyttinger for apper som kjører i én flettet runde, deretter rammer. |
| `Engine/FrameAssignment.swift` | Hvilket nåværende vindu som får hvilken lagret ramme: kjent ID → sin ramme; ett lagret og ett nåværende vindu → den rammen; ellers bare fremste vindu → hovedrammen. |
| `Engine/LayoutEngine.swift` | `plan` (hva flyttes, hva må startes, hva mangler skrivebord) og `apply` (start valgte apper, vent på vindu, flytt per vindu eller hele appen, sammendrag og Dock-advarsler). Appene behandles én om gangen. |
| `Services/SpaceQuerying.swift` | `SystemSpaceService`: skjermsett (speilede skjermer telles som én), skrivebord, apper, vinduer (lag 0, > 100×100, alle Spaces). |
| `Services/WindowMoving.swift` | `BridgedMover`: flytter med SkyLight og sjekker resultatet i opptil 1,5 s (blokkert fra macOS 27.3). `WindowMoving.finish()` kalles én gang etter alle flyttingene. |
| `Services/DockMover.swift` | `DockMover` (fra 2.1): `CoreDockSendDragWindowMessage(1, vindu)`, så snarveien «Bytt til skrivebord N», vent til vinduet er der, så `(2, vindu)`. Er målet skrivebordet som vises, byttes det først til vinduets skrivebord. `finish()` går tilbake til startskrivebordet. `DockDriving` gjør logikken testbar. `Movers.order`: fra 27.3 dock → drag, før det bridged → dock → drag. |
| `Services/DragMover.swift` | `DragMover` (reserve, musetriks), `ChainedMover`, `Movers.system(allowDrag:)`. |
| `Services/AppLaunching.swift` | `SystemAppLauncher` (NSWorkspace, uten aktivering), `DockBindings` (leser `app-bindings`). |
| `Diagnostics/Diagnostics.swift` | `DiagnosticsReport`: symboler, bridged, Tilgjengelighet, skjermer, skrivebord, snarveier. |
| `SkyLight/SkyLightBridge.swift` | Alle private kall, oppslag ved kjøring. Se `SECURITY.md` §2. |
| `Memory/MemoryModels.swift` | Vindusminne: `RememberedDocument` (navn, `fullName`, valgfri `DocumentPlacement`), `AppMemory` (`open`, `pending`, `notified`), `WindowMemoryFile`. |
| `Memory/DocumentMatcher.swift` | Vindustittel ↔ dokumentnavn (uten filendelse, tåler « [..]» og « - ..»). |
| `Memory/WindowMemory.swift` | Tilstandsmaskinen: lesing erstatter `open` (glemmeregel), avslutning flytter `open` til `pending` (husk-regel), sammenslåing, oppstart, gjenopprett/glem. Ren logikk. |
| `Memory/WindowMemoryStore.swift` | `window-memory.json` + `.bak`, `delete()`. |
| `Memory/OfficeReading.swift` | Protokoller `OfficeDocumentReading` og `OfficeWindowReading`, `OfficeReader.read` setter sammen én lesing. |
| `Memory/WindowRestorer.swift` | Åpner dokument (`DocumentOpening`), venter på vindu, flytter (bridged) og setter ramme (`FrameSetting`). |
| `Memory/SystemOfficeAdapters.swift` | Systemimplementasjoner: Apple Events-leser, AX-vindusleser med hurtigbuffer (`WindowScanPolicy`), `OfficePermissions`. |

## Flyt

**Lagre:** `Snapshotter.snapshot` → `LayoutStore.add`.
1. For hver vanlig app hentes vinduene til alle prosessene med samme bundle-ID, forfra og bakover.
2. Vinduer uten skrivebord (skjulte hjelpevinduer i Electron og Teams, minimerte vinduer) og vinduer på alle skrivebord ignoreres.
3. Det fremste gjenværende vinduet bestemmer appens **hovedskrivebord**. Alle gjenværende vinduer lagres med vindus-ID.

**Bruke:** `LayoutEngine.plan` → (`LaunchPolicy` / bekreftelsesdialog) → `LayoutEngine.apply` → `LayoutStore.markApplied` → sammendrag.
- Per vindu: kjent vindus-ID → sitt skrivebord; ukjent → hovedskrivebordet. Hele appen: alt → hovedskrivebordet.
- Et vindu som allerede ligger riktig, flyttes ikke.
- Apper som ikke er i oppsettet, røres aldri.
- Rammer (fra 2.0): etter flyttingen setter `LayoutEngine` lagrede rammer med `FrameSetting` (`AXFrameSetter`) når oppsettet er lagret på samme skjermsett og appen har gitt en setter (innstilling på + Tilgjengelighet). `ApplySummary.framedCount`/`frameNote` forteller resultatet.

**Vindusminne (appen: `WindowMemoryController`):**
- Hvert 30. s og ved aktivering av en Office-app: `OfficeReader.read` (utenfor hovedtråden) → `WindowMemory.applyReading` → lagre ved endring.
- `didTerminateApplication` → `appTerminated` → `pending`. `didLaunchApplication` med `pending` → varsel (én gang).
- Gjenopprett (varselknapp eller meny) → `WindowRestorer.restore` → `clearPending` → sammendrag.
- Vindussøket (element-ID 0..<3000 via remote token) kjøres bare når `WindowScanPolicy` sier det: ny prosess, flere vinduer, tomt resultat eldre enn 60 s, eller cache eldre enn 10 min. Ellers spørres bare kjente elementer.

## Private API-er og feil

Bridged-flytting (`SLSBridgedMoveWindowsToManagedSpaceOperation`) er asynkron. `BridgedMover` regner flyttingen som utført først når `SLSCopySpacesForWindows` viser målet. Hvis Apple fjerner klassen, blir `bridgedMoveAvailable` false, og Diagnostikk viser **MANGLER**. Da brukes reserve-flyttingen (hvis den er på og Tilgjengelighet er gitt), ellers meldes feilen per app i sammendraget.

## Bygging og testing

```sh
scripts/test.sh                                   # alle enhetstester (Swift Testing)
swift build                                       # VDeskCore, vdesk, testwindow
xcodegen generate --spec App/project.yml --project App
xcodebuild -project App/VDeskLayout.xcodeproj -scheme VDeskLayout -configuration Release -derivedDataPath .build/xcode build
```
`App/VDeskLayout.xcodeproj` genereres og er ikke i git. `scripts/test.sh` legger til stien til Swift Testing-pluginen hvis bare kommandolinjeverktøyene er installert.

**Signering:** `App/Signing.xcconfig` (ad hoc) + valgfri `App/Local.xcconfig` (gitignorert) med `DEVELOPMENT_TEAM`.

## `vdesk` (CLI)

| Kommando | Formål |
|---|---|
| `vdesk doctor` | Samme som Diagnostikk |
| `vdesk snapshot` | Hvilket skrivebord hver app er på nå |
| `vdesk windows <bundleID>` | `<vindus-ID> <skrivebord>` per vindu |
| `vdesk move <bundleID> <N> [--method bridged\|dock\|drag\|auto]` | Flytt alle vinduene i en app |
| `vdesk move --window <id> <N>` | Flytt ett vindu |
| `vdesk save <navn> [--only <bundleID>]` | Lagre oppsett (eventuelt bare én app) |
| `vdesk apply <navn> [--launch-all] [--whole-app]` | Bruk oppsett |
| `vdesk delete <navn>` | Slett oppsett |

`scripts/verify-real-apps.sh <testskrivebord> <bundleID>...` flytter apper til et testskrivebord og tilbake, og sjekker at de havnet der de var. Bruk det etter macOS-oppdateringer.

## Kjente begrensninger

- Vindus-ID-er gjelder bare til appen eller Macen startes på nytt. Etter det går alle vinduene i appen til hovedskrivebordet. (Gjenkjenning etter tittel er en mulig v2, men krever Skjermopptak.)
- Skrivebord opprettes ikke automatisk.
- Fullskjerm-vinduer og vinduer på alle skrivebord flyttes ikke.
- Dock-tilordninger kan flytte apper tilbake. Appen advarer, men endrer dem ikke.
- Musetrikset er ikke verifisert på ekte vinduer ennå (se `VERIFICATION.md`).
- Avhenger av private API-er. Re-verifiser etter hver macOS-oppdatering.
