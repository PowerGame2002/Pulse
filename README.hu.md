<p align="right">
  <a href="README.md">🇬🇧 English</a> · <b>Magyar</b>
</p>

<p align="center">
  <img src="docs/logo.png" width="120" alt="Pulse">
</p>

<h1 align="center">Pulse</h1>

<p align="center">
  <b>Natív hardverfigyelő és ventilátor-vezérlés macOS-re.</b><br>
  Hőmérséklet, terhelés, fogyasztás, ventilátorok, akku és összeomlások egyetlen gyors SwiftUI alkalmazásban.
</p>

<p align="center">
  <a href="https://github.com/PowerGame2002/Pulse/releases/latest"><img src="https://img.shields.io/github/v/release/PowerGame2002/Pulse?label=let%C3%B6lt%C3%A9s&style=for-the-badge&color=2ea44f" alt="Letöltés"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-univerzális-blue" alt="Univerzális">
  <img src="https://img.shields.io/badge/Swift-6-orange?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/adatgyűjtés-nincs-lightgrey" alt="Nincs adatgyűjtés">
</p>

<p align="center">
  <img src="docs/overview.png" alt="Pulse áttekintés">
</p>

---

## ✨ Röviden

| | |
|---|---|
| 🌡️ **Minden érzékelő** | CPU-magok, GPU, memória, SSD, akku, csuklótámasz és még sok más, élőben, min / max / átlag értékkel |
| 🌀 **Ventilátor-vezérlés** | Csendes, Kiegyensúlyozott, Teljes erő vagy saját görbe, ventilátoronként, túlmelegedés-védelemmel |
| 🗺️ **Hőtérkép** | Felülnézetből rajzolt Mac, ott izzik, ahol meleg van |
| 📊 **Menüsor-csempék** | CPU hőfok, CPU terhelés, RAM és ventilátor egy pillantással |
| 🧯 **Crash-figyelő** | Fekete doboz: megmutatja, mi történt egy lefagyás vagy kényszerített kikapcsolás előtt |
| 🔋 **Akku-egészség** | Megmaradt kapacitás, kopás, ciklusszám és egyértelmű vélemény |
| 🔄 **Magától frissül** | Naponta egyszer megnézi, egy kattintásra letölti és újraindul |

## 🌀 Ventilátor-vezérlés

<img src="docs/fans.png" width="440" align="right" alt="Ventilátor-vezérlés">

A Mac csak akkor pörgeti fel a ventilátorokat, amikor már forró. A Pulse hamarabb közbe tud lépni:

- **Profilok**: Rendszer, Csendes, Kiegyensúlyozott, Teljes erő vagy Egyéni, és ha
  szeretnéd, automatikusan vált töltő és akku között.
- **Ventilátoronként**: rábízhatod a Macre, követheti a processzor és a videókártya
  hőfokát egy általad beállított görbén, vagy megadhatsz fix fordulatszámot.
- **Kíméli a hardvert**: a fordulatszám fokozatosan változik, nem ugrik.
- **Túlmelegedés-védelem**: 98 °C felett minden általa vezérelt ventilátort teljes
  fordulatra kapcsol, amíg a gép vissza nem hűl 90 °C alá.
- **Bármikor visszavonható**: egy kattintás, és minden ventilátor visszakerül a Machez;
  a segéd leállása ugyanezt teszi.

A vezérlés választható, Intel Macen működik. Egyszer telepít egy kis segédprogramot a
jelszavaddal; a puszta figyeléshez erre soha nincs szükség.

<br clear="right">

## 📸 Képernyőképek

| Hőtérkép | Szenzorok a nagy grafikonnal |
|:---:|:---:|
| <img src="docs/heatmap.png" alt="Hőtérkép"> | <img src="docs/sensors.png" alt="Szenzorok"> |

<p align="center">
  <img src="docs/menubar.png" width="460" alt="Menüsor"><br>
  <sub>Menüsor: felirat, érték és szint-csík</sub>
</p>

## ⬇️ Telepítés

1. Töltsd le a **`Pulse-<verzió>.zip`** fájlt a [legújabb kiadásból](https://github.com/PowerGame2002/Pulse/releases/latest), és csomagold ki.
2. Húzd a **Pulse.app**-ot az **Alkalmazások** mappába.
3. Nyisd meg. A Pulse-nak nincs fizetős Apple fejlesztői aláírása, ezért a macOS egyszer rákérdez:

   | macOS 14 | macOS 15 és újabb |
   |---|---|
   | Jobb klikk a Pulse.app-on → **Megnyitás** → **Megnyitás** | Nyisd meg egyszer, zárd be a figyelmeztetést, majd **Rendszerbeállítások → Adatvédelem és biztonság → Megnyitás mindenképp** |

   <sub>Vagy a Terminálban: <code>xattr -dr com.apple.quarantine /Applications/Pulse.app</code></sub>

Utána a Pulse magát frissíti (Beállítások → Névjegy, ott kézzel is kereshetsz).

## 🧩 Minden funkció

<details>
<summary><b>Áttekintés, szenzorok, grafikonok</b></summary>

- **Áttekintő kártyák**: CPU, minden GPU, memória, belső SSD, rendszerkötet, akku,
  ventilátorok és hálózat, hőfok-csempével, fő értékkel és folyamatosan rajzoló
  grafikonnal. Egy kártyára kattintva nagy grafikon nyílik, kiválaszthatod az értékét.
- **Szenzorlista**: eszköz → típus → érzékelő, Érték / Min / Max / Átlag oszlopokkal,
  skála-csíkkal és előzmény-grafikonnal. Egy sor fölé víve egy kattintással kedvenc vagy
  menüsor; a sorra kattintva 5 perces nagy grafikon nyílik (Esc bezárja). A magonkénti
  hőfok és a szálankénti terhelés az összesítő sor alá csukható. A típus-gombok szűrnek
  (⌥-kattintás: csak az a típus).
- **Kedvencek** (dupla kattintás egy soron) és **rejtett érzékelők** (jobb klikk).
</details>

<details>
<summary><b>Eszközök</b></summary>

- **Pillanatkép** (⌘S): a látható lista PNG-ként a `~/Pictures/Pulse` mappába, a vágólapra is.
- **CSV napló** (⌘L): minden érzékelő a `~/Documents/Pulse/Logs` mappába, Excel-barát formában.
- **Crash-figyelő**: tízperces felvétel a fő értékekről, 3 másodpercenként mentve.
  Kernelpánik vagy kényszerített kikapcsolás után megmutatja az utolsó és a csúcsértékeket
  és a valószínű okokat.
- **Programok**: mi használja most a processzort és a memóriát.
</details>

<details>
<summary><b>Beállítások</b></summary>

- Magyar és angol nyelv, a rendszer nyelve szerint.
- °C / °F, állítható „meleg” és „forró” határ, indítás bejelentkezéskor, futás a menüsorban.
- Kíméli a processzort: a grafikonok egyetlen közös 15 fps-es órajelről mozognak, és csak ha látszanak.
</details>

<details>
<summary><b>Érzékelő-források</b></summary>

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
ventilátor-lapon telepíthetsz és ugyanott el is távolíthatsz) ír az SMC-be, és leálláskor
minden ventilátort visszaad a rendszernek.
</details>

<details>
<summary><b>Fordítás forrásból</b></summary>

Xcode 16+ (Swift 6) kell, macOS 14 vagy újabb rendszeren.

```bash
swift test                      # egységtesztek
tools/build-app.sh 0.8.0        # → build/Pulse.app (univerzális, ad-hoc aláírt)
tools/release.sh 0.8.1          # fordítás, zip és GitHub-kiadás
build/Pulse.app/Contents/MacOS/Pulse --dump   # minden érzékelő kiírása egyszer
```

```
Sources/CPulseSystem   C híd: SMC kliens, IOHID eseményrendszer
Sources/PulseCore      érzékelők, mintavétel, tár, formázás, CSV, crash-figyelő, ventilátor-logika
Sources/PulseFanHelper a ventilátorokat vezérlő root segéd
Sources/Pulse          SwiftUI app: nézetek, beállítások, menüsor, pillanatkép, frissítő
Tests/PulseCoreTests   egységtesztek (Swift Testing)
tools/                 app-csomag, ikonrajzolás, kiadás
```
</details>
