# Endringslogg

Alle merkbare endringer i VDeskLayout. Hver versjon sier **hva** som er endret og **hvorfor**.

## 2.2.0 – 2026-12-16

### Nytt: varsel om nye versjoner
- **Hva:** Appen spør GitHub én gang i døgnet om det finnes en nyere versjon. Finnes det, står det **«Ny versjon tilgjengelig: X …»** øverst i menyen, og den lenker til nedlastingssiden. Innstillinger → Om har en bryter for sjekken, en knapp for å sjekke nå, og når det sist ble sjekket.
- **Hvorfor:** De som hadde installert appen, fikk ikke vite om nye versjoner, som 2.1.0 med retting for macOS 27.3.
- **Personvern:** Ett anonymt kall til GitHub, uten opplysninger om deg eller Macen. Ingenting lastes ned eller installeres av seg selv. Sjekken kan slås av.

## 2.1.0 – 2026-12-16

### Endret: ny måte å flytte vinduer mellom skrivebord (Dock-ruten)
- **Hva:** Vinduer flyttes nå ved at Dock får beskjed om å «bære» vinduet, og deretter brukes snarveien for målskrivebordet. Etter alle flyttingene settes du tilbake på skrivebordet du startet på.
- **Hvorfor:** macOS 27.3 blokkerte den private funksjonen appen brukte før (`SLSBridgedMoveWindowsToManagedSpaceOperation`). WindowManager avviser den nå fra alle andre apper («Rejecting bridged window management operation»). Etter oppdateringen feilet nesten alle flyttinger, og vinduene ble liggende på samme skrivebord. Andre verktøy (yabai, Hammerspoon, Dinky) er rammet på samme måte.
- **Merk:**
  - Skjermen bytter nå synlig skrivebord mens et oppsett brukes. Det tar omtrent 0,3–0,5 sekunder per vindu.
  - Skrivebord uten snarvei (nr. 17 og høyere) kan ikke nås på denne måten. Da prøves reserve-flyttingen.
  - På macOS eldre enn 27.3 brukes den gamle, stille flyttingen fortsatt først.
- Dock-ruten bygger også på en udokumentert funksjon (`CoreDockSendDragWindowMessage`) og kan bli stengt i en senere macOS-versjon.

- **Etter flyttingene** settes hver skjerm tilbake til skrivebordet den viste da du startet. Startet du i en app i fullskjerm, hentes den appen fram igjen.
- **Mellom skjermer:** Dock-ruten flytter ikke vinduer fra én skjerm til en annen. Da brukes reserve-flyttingen.
- **Ett av gangen:** Et oppsett og en gjenoppretting fra vindusminnet kan ikke kjøre samtidig, fordi begge bytter skrivebord.

- **Færre skrivebordsbytt:** Flyttingene for alle apper i et oppsett flettes, så to flyttinger på rad ikke går til samme skrivebord. En flytting *til* skrivebordet som vises, krever nemlig to bytt i stedet for ett.
- **Innstillinger** viser om macOS-innstillingen «Reduser bevegelse» er på, med knapp til riktig side i Systeminnstillinger. Med den på toner skrivebordsbyttene over i stedet for å skli, og det ser roligere ut. Appen kan ikke slå den på selv, fordi macOS ikke tillater det.

### Rettet: vindusminnet flytter dokumenter igjen
- **Hva:** Gjenoppretting av Office-dokumenter bruker samme nye flyttemåte.
- **Hvorfor:** Den brukte bare den blokkerte funksjonen, og havnet derfor på feil skrivebord på macOS 27.3.

### Diagnostikk
- **Hva:** Diagnostikk viser om bridged-flytting er blokkert, om Dock-flytting er tilgjengelig, og hvilken rekkefølge som brukes.
- **Hvorfor:** Gjør det lettere å se hva som virker etter en macOS-oppdatering.

## 2.0.1 – 2026-12-11
- **Hva:** «Om VDeskLayout» i menyen og en «Om»-seksjon i Innstillinger, med versjon og lenke til GitHub.
- **Hvorfor:** Det var ikke mulig å se hvilken versjon som var installert.

## 2.0.0 – 2026-12-11
- **Hva:** Oppsett husker også størrelse og posisjon på vinduene (krever Tilgjengelighet og samme skjermer).
- **Hvorfor:** Apper som Claude og Copilot kom tilbake på riktig skrivebord, men med feil størrelse.
- **Hva:** Vindusminne for Word, Excel og PowerPoint (beta, av som standard).
- **Hvorfor:** Åpne dokumenter og vinduer ble borte etter oppdateringer, krasj og omstart.

## 0.1.1 – 2026-11-30
- Første offentlige versjon: lagre og bruke oppsett for apper og vinduer på virtuelle skrivebord.
