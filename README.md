# VDeskLayout

macOS-menylinjeapp som lagrer **hvilket virtuelt skrivebord (Space) hver app og hvert vindu ligger på**, i navngitte oppsett, og legger dem tilbake når du velger et oppsett. Laget for å bytte mellom pult (ekstern skjerm), møterom og bare MacBook uten å rydde vinduer for hånd.

- Manuelt: appen flytter ingenting av seg selv.
- Flytter andre programmers vinduer **uten SIP-endringer og uten tillatelser** (privat SkyLight-API, macOS 26.4+).
- Starter apper som mangler (etter bekreftelse) og legger dem på riktig skrivebord.
- **Nytt i 2.2:** appen sier fra i menyen når det finnes en ny versjon.
- **Nytt i 2.1:** virker igjen på macOS 27.3, der Apple blokkerte den gamle flyttemåten. Se [CHANGELOG.md](CHANGELOG.md).
- **Nytt i v2:** oppsett husker også **størrelse og posisjon** på vinduene (krever Tilgjengelighet, samme skjermer som ved lagring).
- **Nytt i v2:** valgfritt *vindusminne* for Word, Excel og PowerPoint. Husker åpne dokumenter og hvor vinduene lå, og gjenoppretter dem med ett klikk etter at appen er avsluttet (oppdatering, krasj). Krever Tilgjengelighet og Automatisering, og er av som standard.

## Installer (ferdig app)

**Krever:** macOS 27 eller nyere på Apple Silicon.

1. Last ned `VDeskLayout-<versjon>.zip` under [Releases](../../releases), og pakk den ut.
2. Flytt **VDeskLayout** til **Programmer**, og åpne den.
3. macOS sier at appen ikke kan åpnes, fordi den ikke er signert av Apple. Trykk **Ferdig**.
4. Gå til **Systeminnstillinger → Personvern og sikkerhet**, bla ned og trykk **Åpne likevel** ved VDeskLayout. Bekreft med passordet ditt.
5. Ikonet kommer i menylinjen. Les [brukermanualen](docs/MANUAL.md).

Viktig før du starter:
- Slå **av** «Ordne Spaces automatisk basert på nyligste bruk» (Systeminnstillinger → Skrivebord og Dock → Mission Control). Ellers bytter skrivebordene rekkefølge, og oppsettene treffer feil.
- Appen bruker udokumenterte macOS-funksjoner. Den kan slutte å virke etter en macOS-oppdatering. Se [sikkerhetsrapporten](docs/SECURITY.md).
- På jobb-Mac: spør IT før du tar den i bruk.
- Feil og forslag: opprett en sak under **Issues**. Ta med teksten fra **Diagnostikk …**.

## Bygg selv

**Krever:** macOS 27+, Apple Silicon, Xcode 27.2, XcodeGen.

```sh
scripts/test.sh                                          # tester
scripts/package-release.sh                               # zip til Releases (dist/)
xcodegen generate --spec App/project.yml --project App   # Xcode-prosjekt
xcodebuild -project App/VDeskLayout.xcodeproj -scheme VDeskLayout -configuration Release -derivedDataPath .build/xcode build
```

## Dokumentasjon
- [Brukermanual](docs/MANUAL.md)
- [Arkitektur](docs/ARCHITECTURE.md)
- [Sikkerhetsrapport](docs/SECURITY.md)
- Lisens: [MIT](LICENSE)
- [Verifisering mot ekte apper](docs/VERIFICATION.md) · [Testsjekkliste](docs/TEST_CHECKLIST.md)

## Kreditering
Flyttingen bygger på [spacemove](https://github.com/leeovery/spacemove) av Lee Overy (MIT). Se [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).

⚠️ Bruker udokumenterte macOS-API-er. Kjør `vdesk doctor` og `scripts/verify-real-apps.sh` etter macOS-oppdateringer.
