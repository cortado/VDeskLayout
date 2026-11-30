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
| `Engine/LayoutEngine.swift` | `plan` (hva flyttes, hva må startes, hva mangler skrivebord) og `apply` (start valgte apper, vent på vindu, flytt per vindu eller hele appen, sammendrag og Dock-advarsler). Appene behandles én om gangen. |
| `Services/SpaceQuerying.swift` | `SystemSpaceService`: skjermsett (speilede skjermer telles som én), skrivebord, apper, vinduer (lag 0, > 100×100, alle Spaces). |
| `Services/WindowMoving.swift` | `BridgedMover`: flytter med SkyLight og sjekker resultatet i opptil 1,5 s. |
| `Services/DragMover.swift` | `DragMover` (reserve, musetriks), `ChainedMover`, `Movers.system(allowDrag:)`. |
| `Services/AppLaunching.swift` | `SystemAppLauncher` (NSWorkspace, uten aktivering), `DockBindings` (leser `app-bindings`). |
| `Diagnostics/Diagnostics.swift` | `DiagnosticsReport`: symboler, bridged, Tilgjengelighet, skjermer, skrivebord, snarveier. |
| `SkyLight/SkyLightBridge.swift` | Alle private kall, oppslag ved kjøring. Se `SECURITY.md` §2. |

## Flyt

**Lagre:** `Snapshotter.snapshot` → `LayoutStore.add`.
1. For hver vanlig app hentes vinduene til alle prosessene med samme bundle-ID, forfra og bakover.
2. Vinduer uten skrivebord (skjulte hjelpevinduer i Electron og Teams, minimerte vinduer) og vinduer på alle skrivebord ignoreres.
3. Det fremste gjenværende vinduet bestemmer appens **hovedskrivebord**. Alle gjenværende vinduer lagres med vindus-ID.

**Bruke:** `LayoutEngine.plan` → (`LaunchPolicy` / bekreftelsesdialog) → `LayoutEngine.apply` → `LayoutStore.markApplied` → sammendrag.
- Per vindu: kjent vindus-ID → sitt skrivebord; ukjent → hovedskrivebordet. Hele appen: alt → hovedskrivebordet.
- Et vindu som allerede ligger riktig, flyttes ikke.
- Apper som ikke er i oppsettet, røres aldri.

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
| `vdesk move <bundleID> <N> [--method bridged\|drag\|auto]` | Flytt alle vinduene i en app |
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
