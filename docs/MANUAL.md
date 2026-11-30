# VDeskLayout – brukermanual

VDeskLayout husker hvilket virtuelt skrivebord appene og vinduene dine ligger på, og legger dem tilbake når du ber om det. Det er laget for deg som bytter mellom pult, møterom og bare MacBook og er lei av at alt havner på skrivebord 1.

Appen gjør **ingenting av seg selv**. Den flytter bare når du velger et oppsett i menyen.

---

## 1. Installasjon

**Du trenger:** macOS 27 eller nyere, Xcode 27.2, XcodeGen (`brew install xcodegen`).

```sh
git clone https://github.com/cortado/VDeskLayout.git
cd VDeskLayout
xcodegen generate --spec App/project.yml --project App
xcodebuild -project App/VDeskLayout.xcodeproj -scheme VDeskLayout -configuration Release -derivedDataPath .build/xcode build
cp -R .build/xcode/Build/Products/Release/VDeskLayout.app /Applications/
open /Applications/VDeskLayout.app
```

**Signering (anbefalt hvis du vil bruke reserve-flyttingen):** Uten egen signatur glemmer macOS tillatelsen Tilgjengelighet hver gang appen bygges på nytt. Slik får du en stabil signatur med gratis Apple-ID:
1. Xcode → Settings → Accounts → legg til Apple-ID-en din. Du får da et «Personal Team».
2. Finn team-ID-en (10 tegn) i samme vindu.
3. Lag filen `App/Local.xcconfig`:
   ```
   DEVELOPMENT_TEAM = DINTEAMID
   CODE_SIGN_IDENTITY = Apple Development
   CODE_SIGN_STYLE = Automatic
   ```
4. Generer og bygg på nytt.

Uten `Local.xcconfig` signeres appen ad hoc. Ad hoc-signaturer utløper ikke. Se også §8 om hvor lenge en Personal Team-signatur varer.

## 2. Første start

- Ikonet (tre rektangler) kommer i menylinjen. Appen har ingen Dock-ikon.
- **Ingen tillatelser trengs** for vanlig bruk.
- *Valgfritt:* gi **Tilgjengelighet** (Systeminnstillinger → Personvern og sikkerhet → Tilgjengelighet → VDeskLayout) hvis du vil at reserve-flyttingen skal virke. Den brukes bare når vanlig flytting feiler.
- **Tips:** fjern macOS' egen tilordning av apper til skrivebord (høyreklikk appen i Dock → Valg → Tilordne til → **Ingen**). Ellers kan macOS flytte appene tilbake og «kjempe» mot VDeskLayout. Appen sier fra når den ser slike tilordninger.

## 3. Menyen

```
Skjerm: LS49C95xU
✓ Pult – kundearbeid          ← oppsett lagret på denne skjermen
    Pult – admin
─────────────
    Møterom  (annen skjerm)   ← lagret på et annet skjermoppsett
─────────────
Lagre nåværende som nytt …
Oppdater «Pult – kundearbeid»
Administrer oppsett …
Diagnostikk …
Innstillinger …
Avslutt VDeskLayout
```
✓ viser oppsettet du har brukt eller lagret på skjermene som er koblet til nå. Når du kobler til eller fra en skjerm, forsvinner haken, og menyen viser «Ingen oppsett i bruk» til du velger et oppsett. Grunnen er at macOS selv flytter vinduer når skjermene endres. Det samme gjelder **Oppdater «…»**, så du ikke overskriver et oppsett med vinduer fra en annen skjerm.

Appen bytter aldri oppsett av seg selv når du kobler til en skjerm. Du velger alltid selv.

## 4. Lagre et oppsett

1. Legg appene og vinduene på skrivebordene du vil ha dem.
2. Meny → **Lagre nåværende som nytt …** og gi oppsettet et navn, f.eks. «Pult – kundearbeid».
3. Du får se hva som ble lagret, og hvilke apper som ble hoppet over (minimerte, fullskjerm eller på alle skrivebord).

Lag gjerne flere oppsett for ulike situasjoner: pult, møterom (utvidet eller speilet), bare MacBook.

**Oppdater:** **Oppdater «X»** overskriver oppsettet du brukte sist med hvordan ting ligger nå.

## 5. Bruke et oppsett

Velg oppsettet i menyen.
- Apper som kjører, flyttes med en gang. Skjermen bytter normalt ikke skrivebord. Unntaket er når reserve-flyttingen (musetrikset) må brukes: da ser du skjermen bytte kort, før den går tilbake.
- **Apper som ikke kjører:** med standardinnstillingen får du en liste der alle er krysset av. Fjern krysset for dem du ikke vil starte, og trykk **Start og flytt**. **Avbryt** gjør ingenting.
- Til slutt får du et sammendrag, f.eks. «14 flyttet, 2 startet, 1 feilet», med detaljer per app.

Apper som ikke er med i oppsettet, røres aldri.

**Per vindu:** Hvert vindu legges tilbake på skrivebordet det lå på. Det virker så lenge appen ikke har vært lukket siden du lagret. Etter at appen eller Macen er startet på nytt, kjenner VDeskLayout ikke igjen vinduene lenger, og alle vinduene i appen går til appens **hovedskrivebord** (der det fremste vinduet lå). Tips: oppdater oppsettet etter en omstart.

**Annen skjerm:** Velger du et oppsett merket «(annen skjerm)», spør appen først om du vil bruke det likevel. For hvert vindu leter VDeskLayout først etter samme skjerm og samme plass på den skjermen (f.eks. «skjerm 2, skrivebord 3»). Er den skjermen ikke koblet til, brukes skrivebordet med samme nummer i Mission Control (talt over alle skjermer). Finnes heller ikke det (f.eks. skrivebord 12 når du bare har 6), hoppes vinduet eller appen over og vises i sammendraget.

**Hoppet over:** Apper som kjører, men bare har minimerte eller skjulte vinduer, vises som «hoppet over» i sammendraget, ikke som flyttet.

## 6. Administrer oppsett

Meny → **Administrer oppsett …**: velg et oppsett til venstre for å se innholdet (app → skrivebord). Der kan du **Gi nytt navn**, **Slett** (med bekreftelse) og **Bruk**.

## 7. Innstillinger

| Innstilling | Valg | Standard |
|---|---|---|
| Vindusplassering | **Per vindu** (hvert vindu tilbake til sitt skrivebord) / **Hele appen samlet** (alle vinduene i en app på hovedskrivebordet) | Per vindu |
| Apper som ikke kjører | Spør hver gang / Start alltid / Start aldri | Spør hver gang |
| Reserve-flytting med musetriks | På / av. Brukes bare når vanlig flytting feiler, krever Tilgjengelighet, og tar kort over mus og skjerm. | På |
| Start ved innlogging | På / av | Av |

## 8. Feilsøking

| Problem | Løsning |
|---|---|
| Sammendraget sier «Bridged-flytting finnes ikke» eller alt feiler | Åpne **Diagnostikk**. Står det **MANGLER** ved bridged-flytting, har en macOS-oppdatering endret noe. Appen må oppdateres. Slå på reserve-flytting og Tilgjengelighet i mellomtiden. |
| «Mangler Tilgjengelighet» | Gi VDeskLayout Tilgjengelighet (Diagnostikk → **Åpne Tilgjengelighet …**), eller slå av reserve-flytting. |
| «Snarvei for skrivebord N mangler» | Reserve-flyttingen trenger snarveien «Gå til skrivebord N» (Systeminnstillinger → Tastatur → Tastatursnarveier → Mission Control). Appen slår den på midlertidig hvis den finnes, men den må være definert. |
| En app hopper tilbake etter flytting | Den er sannsynligvis tilordnet et skrivebord i Dock. Fjern tilordningen (se §2). |
| «Skrivebord N finnes ikke (det er M)» | Lag flere skrivebord i Mission Control, eller lagre et eget oppsett for denne skjermen. |
| «Fant ikke vindu etter oppstart» | Appen brukte mer enn 20 s på å vise et vindu. Bruk oppsettet en gang til når appen har startet. |
| Oppsettene er borte eller ødelagte | Filen ligger i `~/Library/Application Support/VDeskLayout/`. Forrige versjon ligger i `layouts.json.bak`. Kan ikke `layouts.json` leses, flyttes den til `layouts.json.corrupt-<tid>`, og du får beskjed. |
| Tillatelsen Tilgjengelighet forsvinner etter ny bygging | Sett opp `App/Local.xcconfig` (se §1). |

**Signatur:** Om en Personal Team-signatur (Apple Development) utløper for macOS-apper uten tillatelsesprofil, er ikke verifisert ennå. Grensen på 7 dager gjelder iOS. Hvis appen slutter å starte, bygger du den på nytt fra Xcode. Ad hoc-signaturer utløper ikke.
