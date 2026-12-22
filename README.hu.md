<p align="right">
  <a href="README.md">🇬🇧 English</a> · <b>Magyar</b>
</p>

<p align="center">
  <img src="docs/logo.png" width="128" alt="Pulse">
</p>

<h1 align="center">Pulse</h1>

Kifejezetten macOS-re készült hardverfigyelő. Natív SwiftUI, Apple silicon és Intel,
driverek és adatgyűjtés nélkül. A figyeléshez nem kell rendszergazdai jog; csak a
választható ventilátor-vezérlés telepít egy kis segédprogramot a jelszavaddal.

<p align="center">
  <img src="docs/overview.png" alt="Áttekintés">
</p>

## Letöltés

1. Töltsd le a `Pulse-<verzió>.zip` fájlt a [legújabb kiadásból](https://github.com/PowerGame2002/Pulse/releases/latest),
   és csomagold ki.
2. Húzd a `Pulse.app`-ot az **Alkalmazások** mappába.
3. A Pulse ingyenes és nyílt forrású, de nincs fizetős Apple fejlesztői aláírása, ezért az
   első indítás előtt a macOS egyszer rákérdez:
   - macOS 14: jobb klikk a `Pulse.app`-on → **Megnyitás** → **Megnyitás**.
   - macOS 15 és újabb: nyisd meg egyszer, zárd be a figyelmeztetést, majd
     **Rendszerbeállítások → Adatvédelem és biztonság**, és ott a Pulse mellett **Megnyitás mindenképp**.
   - Vagy a Terminálban: `xattr -dr com.apple.quarantine /Applications/Pulse.app`

Utána a Pulse magát frissíti: naponta egyszer megnézi, van-e új kiadás (Beállítások → Névjegy,
ott kézzel is kereshetsz, vagy kikapcsolhatod), letölti és újraindul.

## Képernyőképek

| Hőtérkép | Szenzorok a nagy grafikonnal |
|---|---|
| <img src="docs/heatmap.png" alt="Hőtérkép"> | <img src="docs/sensors.png" alt="Szenzorok a nagy grafikonnal"> |

<p align="center">
  <img src="docs/menubar.png" width="420" alt="Menüsor-csempék"><br>
  <sub>Menüsor-csempék</sub>
</p>

## Funkciók

- **Áttekintő kártyák**: CPU, minden GPU, memória, belső SSD, rendszerkötet, akku,
  ventilátorok és hálózat, mindegyiken hőfok-csempe, a fő érték és egy folyamatosan
  rajzolódó élő grafikon. Minden szám a saját érzékelőjét követi, így egyenként
  váltanak, nem egyszerre; a ventilátorok fordulatszáma élőben frissül.
  Egy kártyára kattintva nagy grafikon nyílik, és kiválaszthatod, melyik értéket mutassa.
- **Hőtérkép**: felülnézetből rajzolt MacBook, minden hőmérséklet-érzékelő helyén a
  hőfok szerint színezett folt, a ventilátorok élő fordulatszáma és a 3 legmelegebb pont.
- **Szenzorlista**: eszköz → típus → érzékelő, Érték / Min / Max / Átlag oszlopokkal,
  skála-csíkkal és előzmény-grafikonnal. Ha az egeret egy sor fölé viszed, egy
  kattintással kedvencnek jelölheted vagy a menüsorba teheted; a sorra kattintva
  folyamatosan rajzoló, 5 perces nagy grafikon nyílik (Esc bezárja).
  A magonkénti hőfok és a szálankénti terhelés az összesítő sor alá csukható.
  A típus-gombok szűrnek (⌥-kattintás: csak az a típus), a keresés bármely névre szűr.
- **Ventilátor-vezérlés** (Intel Mac): ventilátoronként rábízhatod a rendszerre,
  vezérelheti a Pulse a CPU hőfoka alapján, vagy beállíthatsz fix fordulatszámot.
  A fordulatszám fokozatosan változik a csapágyak kímélése érdekében, 98 °C felett
  pedig túlmelegedés-védelem lép közbe.
- **Ventilátorprofilok**: Csendes, Kiegyensúlyozott, Teljes, Rendszer vagy Egyéni;
  ha szeretnéd, automatikusan vált töltő és akku között.
- **Menüsor**: feliratos, színes csempék (CPU hőfok, CPU terhelés, RAM, ventilátor, vagy
  bármely hőfok-, terhelés-, fogyasztás- és ventilátor-érzékelő jobb klikk → Megjelenítés
  a menüsorban), lenyíló összefoglaló panellel és ventilátorprofil-gombokkal.
- **Kedvencek** (dupla kattintás egy soron) és **rejtett érzékelők** (jobb klikk).
- **Pillanatkép** (⌘S): a teljes látható lista PNG-ként a `~/Pictures/Pulse` mappába,
  a vágólapra is.
- **CSV napló** (⌘L): minden érzékelő a `~/Documents/Pulse/Logs` mappába, Excel-barát formában.
- **Crash-figyelő**: tízperces „fekete doboz” a fő értékekről, 3 másodpercenként lemezre
  mentve. Kernelpánik vagy kényszerített kikapcsolás után megmutatja az utolsó és a
  csúcsértékeket és a valószínű okokat; az alkalmazás-összeomlások és pánikok a macOS
  DiagnosticReports naplóiból jönnek.
- **Akku-egészség**: megmaradt kapacitás, kopás, ciklusszám és egyértelmű vélemény.
- **Kíméli a processzort**: a grafikonok Core Animationnel, egyetlen közös 15 fps-es
  órajelről mozognak, és csak akkor, ha az ablak látszik.
- **Magyar és angol** nyelv a rendszer nyelve szerint; °C / °F; állítható „meleg” és
  „forró” határ; indítás bejelentkezéskor.

## Érzékelő-források

| | Intel Mac | Apple silicon |
|---|---|---|
| Hőmérsékletek | SMC (magonként, lapka, GPU, SSD, memória, akku, csuklótámasz, …) | IOHID érzékelők (P/E klaszterek, SoC, GPU, NAND, akku) |
| Ventilátorok | SMC, névvel és a tartomány %-ában | SMC |
| Fogyasztás, feszültség, áram | SMC (tokozás, tápágak, adapter bemenet, rendszer összesen) | SMC, ahol elérhető |
| CPU terhelés | Mach `host_processor_info`, szálanként | ugyanaz, P/E magok jelölve |
| GPU | IOAccelerator teljesítmény-statisztika | ugyanaz |
| Memória | `host_statistics64`, a Tevékenységfigyelő képlete szerint | ugyanaz |
| Tárhely | IOBlockStorageDriver statisztika, kötet-kapacitás | ugyanaz |
| Akku | AppleSmartBattery | ugyanaz |
| Hálózat | routing socket 64 bites számlálók | ugyanaz |

A figyelés csak olvas. Egyedül a ventilátor-vezérlő segéd (egy root LaunchDaemon, amit a
ventilátor-lapon telepíthetsz és ugyanott el is távolíthatsz) ír ventilátor-célértéket az
SMC-be; leálláskor minden ventilátort visszaad a rendszernek.

## Fordítás

Xcode 16+ (Swift 6) kell, macOS 14 vagy újabb rendszeren.

```bash
swift test                      # egységtesztek
tools/build-app.sh 0.8.0        # → build/Pulse.app (univerzális, ad-hoc aláírt)
build/Pulse.app/Contents/MacOS/Pulse --dump   # minden érzékelő kiírása egyszer
```

Az alkalmazás ad-hoc aláírt, nem notarizált: az első indításhoz jobb klikk → Megnyitás kell.

## Felépítés

```
Sources/CPulseSystem   C híd: SMC user client, IOHID eseményrendszer
Sources/PulseCore      érzékelő-szolgáltatók, mintavevő, tároló, formázás, CSV, crash-figyelő, ventilátor-logika
Sources/PulseFanHelper root segéd, ami a ventilátorokat vezérli
Sources/Pulse          SwiftUI alkalmazás: nézetek, beállítások, menüsor, pillanatkép
Tests/PulseCoreTests   egységtesztek (Swift Testing)
tools/                 app-csomag fordítás, ikonrajzolás, kiadás (tools/release.sh)
```
