# Breakable Environment for BeamNG.Earth

A standalone native-physics destructible world mod for **BeamNG.Earth** — turning trees, utility poles, streetlights, traffic signals, fences, bus shelters, street furniture, and fire hydrants into smashable, physics-driven objects with zero external dependencies.

> **Originally built for [Test Drive Unlimited: Earth](https://github.com/BigPete0307/Test-Drive-Unlimited---Earth---A-Beam.NG-Earth-Plug-In)**
>
> This breakable environment engine was originally created for **TDU Earth** (a full career, workshop, and freeroam expansion for BeamNG.Earth) and has been isolated here as a standalone mod for anyone who wants destructible environments on their own.
>
> **Why they complement each other:** Hitting heavy timber, concrete utility poles, or roadside shelters in a stock car will crumple your bumper and radiator fast. **TDU Earth** pairs directly with this destruction system via its **Bash Bar / Ram Bar Foundry** — featuring **15 front ram bars** (including dedicated **Breaker / Anti-Environment** timber-clearing and demolition bars) and **9 rear ram bars** that shield your frame and radiator while letting you plow straight through dense forests and city props.
>
> *Note: Full **TDU Earth** already includes this exact breakable environment engine built-in. If you happen to have both mods enabled at once, this standalone mod automatically detects TDU Earth and yields cleanly so they never conflict.*

---

## Features

- **Native JBeam Breakable Trees (4 Mass Tiers):**
  - Light saplings, medium trees, heavy oaks/pines (5,200 kg trunk inertia), and giant redwoods/palms.
  - Smooth `onPreRender`-synced native BeamNG tree meshes (no low-FPS jank or size/texture popping).
  - Species-aware mass and root-shear resistance, dense-forest anti-phasing (no phasing through neighboring trunks), jagged stumps, falling canopy branches, and flying wood splinters/chips.
- **Destructible Street & City Props:**
  - **Power & utility poles** (wood and concrete; massive high-voltage lattice pylons stay rooted).
  - **Traffic lights, streetlights & rail crossing masts.**
  - **Yard & chain-link fences** (highway guardrails and jersey barriers stay solid).
  - **Bus stops / shelters** with shattering glass shards and flying metal frame debris.
  - **Fire hydrants** that burst into animated pressurized **water geysers**.
  - **Street & park furniture** (benches, bins, bollards, postboxes, picnic tables, bike stands).
- **Safe Multiplayer & Co-Existence:**
  - Automatically disables itself in **BeamMP multiplayer** (restoring standard collisions cleanly).
  - Automatically yields if **TDU Earth** is loaded.

---

## Installation

1. Download **`Breakable-Environment-for-BeamNG-Earth-1.0.1.zip`** from the **[Latest Release](https://github.com/BigPete0307/Breakable-Environment-for-BeamNG-Earth/releases/latest)**.
2. Drop the ZIP file directly into your BeamNG mods folder (do not extract it):
   ```text
   %LOCALAPPDATA%\BeamNG\BeamNG.drive\current\mods\
   ```
3. Launch **BeamNG.Earth** in **Singleplayer Freeroam** and confirm the mod is **Active** under **Repository -> Mods Manager**.
4. Drive into trees, poles, fences, bus shelters, or fire hydrants!

---

## Controls, UI App & Console Commands

- **Optional UI App:** Press `Esc` -> **UI Apps** -> **Edit** -> **Add App** -> search **`Breakable Environment`** to toggle Trees or Poles/Props on the fly and view live status.
- **Keybinds:** Bind `Breakable Environment: Toggle Trees` or `Toggle Poles, Lights, Fences & Hydrants` under **Options -> Controls**.
- **GE Lua Console (`~`):**
  - `earthBreakable.status()` — prints current state and active counters
  - `earthBreakable.toggleTrees()` — toggle breakable trees on/off
  - `earthBreakable.toggleProps()` — toggle breakable poles, lights, fences, shelters & hydrants on/off
- Settings persist automatically to `settings/earth_breakable.json`.

---

## Want Ram Bars, Career Mode & Upgrades?

Check out the full companion mod this engine came from:
**[Test Drive Unlimited: Earth (A BeamNG.Earth Plug-In)](https://github.com/BigPete0307/Test-Drive-Unlimited---Earth---A-Beam.NG-Earth-Plug-In)** — includes the Bash Bar / Ram Bar Foundry (front & rear armor/ramming/demolition kits), Workshop Build Studio (Street / Overland / Grand Tour upgrades), career progression, dealerships, and much more.

---

## Packaging from Source

If you modify files inside `mod_src/`, run:
```bash
python pack.py
```
to rebuild `Breakable-Environment-for-BeamNG-Earth-1.0.0.zip`.
