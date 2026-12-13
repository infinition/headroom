<div align="center">

<img src=".github/headroom.png" alt="Headroom" width="160">

# Headroom

**Lightweight native macOS menu bar monitor for Apple Silicon unified memory, top RAM processes, one-click Game Mode app suspension, thermal state, and on-the-fly GPU VRAM ceiling control.**

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![CI](https://github.com/infinition/Headroom/actions/workflows/ci.yml/badge.svg)](https://github.com/infinition/Headroom/actions/workflows/ci.yml)
[![Release](https://github.com/infinition/Headroom/releases/latest)](https://github.com/infinition/Headroom/releases)

[English](#english) | [Français](#francais)

</div>

---

<a name="english"></a>

## English

Running local LLMs (`ollama`, `llama.cpp`, `mlx`, LM Studio) or memory-heavy games on Apple Silicon requires knowing how much unified memory is actually available, freeing RAM cleanly in one click, and keeping overhead minimal.

Headroom is a focused Swift and AppKit menu bar utility that shows real unified memory headroom at a glance, lists the highest-RAM processes on demand with one-click cleanup, provides a custom one-click Game Mode that gracefully closes pinned apps and restores only the ones it closed, reflects thermal load, and adjusts `iogpu.wired_limit_mb` temporarily during LLM testing.

<div align="center">
<img src="docs/screenshots/popover_overview.png" alt="Headroom memory overview and top processes" width="320">
&nbsp;&nbsp;
<img src="docs/screenshots/popover_gamemode.png" alt="Headroom Game Mode pinned apps" width="320">
</div>

<p align="center"><i>Unified memory breakdown with top processes and quick Game Mode pins (left), plus one-click Game Mode with searchable full app list (right).</i></p>

### Features

- **Configurable menu bar indicator**: choose Gauge + Text, Text Only, or Gauge Only, displaying Available Headroom (`10.4 GB`), Used / Total (`13.6/24 GB`), or Used Percentage (`57%`) with tabular digits that never jitter.
- **Activity Monitor accuracy**: reads Mach `host_statistics64` directly (`App + Wired + Compressed`) along with kernel memory pressure (`kern.memorystatus_vm_pressure_level`), swap usage, and live Apple Silicon GPU memory via `IOAccelerator` when the popover is open.
- **Top RAM processes with one-click cleanup**: clicking the menu bar indicator lists the top processes sorted by physical memory footprint (`proc_pid_rusage`), with app icons, quick checkboxes to pin apps for Game Mode, automatic tagging for local LLM runners (`ollama`, `llama-server`, `mlx`, `python`, LM Studio, etc.), and one-click termination (graceful `terminate()` / `SIGTERM`, Option-click for force quit). Confirmation can be toggled on or off, while critical system processes (`WindowServer`, `launchd`, `Finder`, `root` processes) remain protected.
- **One-click Game Mode (Suspend & Selective Restore)**: check any running or installed application (`/Applications` and `~/Applications`) from the searchable Game Mode list or directly from Top Processes. Turning **Game Mode ON** gracefully quits (`NSRunningApplication.terminate()`) only the pinned apps that are currently running and reports reclaimed RAM. Turning **Game Mode OFF** relaunches strictly the apps that were closed by that session (never opening apps that were already closed). Session state persists across app restarts and requires zero background polling or system permissions.
- **Event-driven thermal color tint**: tints the menu bar gauge or status dot using macOS native `ProcessInfo.thermalState` notifications with zero polling overhead.
- **Optional Apple Silicon SoC temperature (°C)**: opt-in `IOHIDEventSystemClient` die sensor reader (`M1` through `M5+`) that filters die sensors (`tdie`, `SOC MTR`, `GPU MTR`), ignores calibration diodes (`tcal`), and tears down its IOKit handle completely when disabled.
- **Temporary GPU VRAM ceiling (`iogpu.wired_limit_mb`)**: view Metal's recommended working set ceiling and adjust `iogpu.wired_limit_mb` on the fly with safe presets (`Default`, `75%`, `85%`, `90%`) or a 256 MB step slider. Always reserves a safety floor for macOS stability, uses the native macOS administrator authorization prompt (no background root daemon), and resets automatically on reboot.
- **Native integration**: Launch at Login (`SMAppService`), bilingual English and French interface (`locales/en.json`, `locales/fr.json`), and live self-footprint telemetry inside Settings.

### Resource Efficiency

| Mechanism | Behavior |
| :--- | :--- |
| **Pure AppKit menu bar** | Rendered directly with CoreGraphics in `NSStatusItem` without SwiftUI layout overhead on background ticks. |
| **Zero background process or app scanning** | `proc_listallpids`, `proc_pid_rusage`, and Game Mode app discovery run strictly while the popover is open; lists are released on close. |
| **Lazy popover teardown** | The SwiftUI `NSHostingController` is released when the popover closes so resting RAM stays minimal. |
| **Idle-only VM syscall** | When closed, each tick runs only `host_statistics64` and kernel pressure checks, skipping `IOAccelerator` registry reads. |
| **Coalesced timer** | Single `DispatchSourceTimer` (configurable 1s to 5s) with 25% leeway for macOS timer coalescing and App Nap. |
| **Sleep and lock pause** | Automatically pauses sampling when displays sleep, the Mac sleeps, or the screen is locked. |
| **Opt-in temperature sensors** | Native `thermalState` is event-driven (zero polling); IOHID die sensors open only when explicitly enabled. |

<div align="center">
<img src="docs/screenshots/popover_vram.png" alt="Headroom VRAM limit control" width="320">
&nbsp;&nbsp;
<img src="docs/screenshots/popover_settings.png" alt="Headroom settings" width="320">
</div>

<p align="center"><i>Temporary GPU wired limit adjustment for local LLM tests (left) and menu bar, thermal, and language preferences (right).</i></p>

### Installation (macOS 14+)

1. Download the latest `Headroom-x.y.z-macos-arm64.dmg` (or `.zip`) from the [Releases](https://github.com/infinition/Headroom/releases) page.
2. Drag `Headroom.app` into `/Applications`.
3. Because open-source release builds are ad-hoc signed without a paid Apple Developer certificate, clear the macOS quarantine attribute once in Terminal:
   ```bash
   xattr -cr /Applications/Headroom.app
   ```
4. Launch `Headroom.app`. No Accessibility or Screen Recording permissions are required. Administrator approval is requested only if you apply a custom VRAM limit via `sysctl`.

### Build from source

Requires macOS 14+ and Xcode Command Line Tools (`swift` 6+).

```bash
git clone https://github.com/infinition/Headroom.git
cd Headroom
swift test
./scripts/build_app.sh --install
open /Applications/Headroom.app
```

To package a distributable `.dmg`, `.zip`, and SHA-256 checksums:

```bash
./scripts/build_app.sh --dmg
```

### Architecture

- `Sources/HeadroomCore/Models`: unified memory snapshots, process entries, Game Mode session records, thermal state models, and persisted settings.
- `Sources/HeadroomCore/Services`: `MemorySampler` (`host_statistics64`, Metal, `IOAccelerator`, swap), `ThermalSampler` (`thermalState` + opt-in IOHID M1-M5+ die sensors), `ProcessMonitor` (`proc_pid_rusage` + system process guard), `GameModeService` (on-demand app discovery, graceful suspend, selective restore), and `VRAMLimitService` (`iogpu.wired_limit_mb` calculator and elevated `sysctl` runner).
- `Sources/HeadroomCore/Engine`: `PowerStateMonitor` (display sleep, system sleep, screen lock, thermal notifications) and `AppCoordinator`.
- `Sources/HeadroomCore/UI`: pure AppKit `StatusBarController` / `StatusBarIndicatorView` and lazy SwiftUI `PopoverRootView`.
- `Sources/HeadroomCore/Localization` & `locales/`: externalized `en.json` and `fr.json` tables with unit-tested key and placeholder parity.

### Legal Notice

Headroom is an independent open-source project licensed under the [MIT License](LICENSE). It is not affiliated with, endorsed by, or sponsored by Apple Inc. macOS, Apple Silicon, and Metal are trademarks of Apple Inc.

---

<a name="francais"></a>

## Français

Pour faire tourner des LLM locaux (`ollama`, `llama.cpp`, `mlx`, LM Studio) ou des jeux gourmands sur Apple Silicon, il faut savoir d'un coup d'oeil quelle marge de mémoire unifiée est réellement libre, libérer de la RAM proprement en un clic et éviter de perdre 100 Mo dans un utilitaire surchargé.

Headroom est un utilitaire macOS natif en Swift et AppKit qui affiche la RAM unifiée disponible dans la barre des menus, liste à la demande les processus les plus gourmands avec arrêt en un clic, propose un Mode Jeu personnalisable qui ferme proprement vos apps épinglées puis ne relance que celles fermées, indique la charge thermique et ajuste temporairement `iogpu.wired_limit_mb` pour vos tests LLM.

### Fonctionnalités

- **Indicateur configurable dans la barre des menus** : Jauge + Texte, Texte seul ou Jauge seule, avec affichage de la mémoire disponible (`10,4 Go`), du ratio Utilisée / Total (`13,6/24 Go`) ou du pourcentage (`57%`), en chiffres tabulaires sans sautillement.
- **Mesure alignée sur le Moniteur d'activité** : lecture directe via `host_statistics64` (`Apps + Résidente + Compressée`), pression mémoire noyau (`kern.memorystatus_vm_pressure_level`), swap et mémoire GPU active via `IOAccelerator` à l'ouverture du panneau.
- **Top processus RAM et libération en un clic** : un clic affiche les processus triés par empreinte physique réelle (`proc_pid_rusage`) avec leur icône, une case rapide pour épingler une app au Mode Jeu, un badge `LLM` sur les moteurs d'inférence locaux (`ollama`, `llama-server`, `mlx`, `python`, LM Studio, etc.) et un bouton d'arrêt (`terminate()` / `SIGTERM`, Option+clic pour forcer). La confirmation est activable ou désactivable, et les processus système critiques (`WindowServer`, `launchd`, `Finder`, processus `root`) restent protégés.
- **Mode Jeu en un clic (fermeture propre et relance sélective)** : cochez n'importe quelle application active ou installée (`/Applications` et `~/Applications`) depuis la liste filtrable de l'onglet Jeu ou directement depuis la liste des processus gourmands. Activer le **Mode Jeu (ON)** ferme proprement (`NSRunningApplication.terminate()`) uniquement les apps épinglées actuellement ouvertes et affiche la RAM récupérée. Désactiver le **Mode Jeu (OFF)** relance uniquement les apps réellement fermées pendant la session (sans ouvrir celles qui étaient déjà éteintes). L'état de session est mémorisé, sans aucun polling ni permission système.
- **Couleur thermique événementielle** : teinte discrète de la jauge ou du point d'état via `ProcessInfo.thermalState` de macOS, sans aucun polling.
- **Température SoC exacte (°C) en option** : lecture optionnelle des capteurs IOHID sur Apple Silicon (`M1` à `M5+`), filtrée sur les sondes die (`tdie`, `SOC MTR`, `GPU MTR`) en ignorant les diodes de calibration (`tcal`), avec libération complète du client IOKit dès que l'option est désactivée.
- **Réglage à la volée de la limite VRAM (`iogpu.wired_limit_mb`)** : affichage du plafond Metal et ajustement temporaire par préréglages (`Défaut`, `75%`, `85%`, `90%`) ou curseur par pas de 256 Mo, avec réserve de sécurité obligatoire pour macOS, validation administrateur native macOS (aucun daemon root en arrière-plan) et réinitialisation automatique au redémarrage.
- **Intégration native** : lancement au démarrage (`SMAppService`), interface complète en français et en anglais (`locales/fr.json`, `locales/en.json`), et affichage de l'empreinte mémoire réelle de Headroom dans les Réglages.

### Sobriété et efficacité

| Mécanisme | Comportement |
| :--- | :--- |
| **Barre des menus AppKit pur** | Dessin CoreGraphics direct dans `NSStatusItem`, sans surcharge SwiftUI au repos. |
| **Zéro scan processus ou apps au repos** | `proc_listallpids`, `proc_pid_rusage` et la liste des apps du Mode Jeu ne tournent que lorsque le panneau est ouvert, puis sont libérés à la fermeture. |
| **Libération du panneau à la fermeture** | Le contrôleur SwiftUI est libéré dès la fermeture du popover pour minimiser la RAM occupée. |
| **Appel noyau minimal au repos** | Panneau fermé, seul `host_statistics64` et la pression mémoire sont lus, sans parcours `IOAccelerator`. |
| **Timer coalescé** | Un seul `DispatchSourceTimer` (1 s à 5 s) avec 25 % de tolérance compatible App Nap. |
| **Pause sur veille et verrouillage** | Mise en pause automatique quand l'écran s'éteint, que le Mac passe en veille ou est verrouillé. |
| **Capteurs température à la demande** | `thermalState` natif sans polling ; capteurs IOHID ouverts uniquement si l'option °C est activée. |

### Installation (macOS 14+)

1. Téléchargez `Headroom-x.y.z-macos-arm64.dmg` (ou `.zip`) depuis la page [Releases](https://github.com/infinition/Headroom/releases).
2. Glissez `Headroom.app` dans `/Applications`.
3. L'application open source étant signée en ad-hoc sans certificat Apple Developer payant, retirez l'attribut de quarantaine macOS une seule fois dans le Terminal :
   ```bash
   xattr -cr /Applications/Headroom.app
   ```
4. Lancez `Headroom.app`. Aucune autorisation Accessibilité ou Enregistrement d'écran n'est demandée. L'autorisation administrateur macOS n'est demandée que lors d'une modification de la limite VRAM via `sysctl`.

### Compiler depuis les sources

```bash
git clone https://github.com/infinition/Headroom.git
cd Headroom
swift test
./scripts/build_app.sh --install
open /Applications/Headroom.app
```

### Mention légale

Headroom est un projet open source indépendant sous [licence MIT](LICENSE). Il n'est ni affilié, ni approuvé, ni sponsorisé par Apple Inc. macOS, Apple Silicon et Metal sont des marques déposées d'Apple Inc.
