# Breakable Environment for BeamNG.Earth (Standalone v1.0.1)

Standalone extraction of the native-physics destructible world originally built for
Test Drive Unlimited: Earth (https://github.com/BigPete0307/Test-Drive-Unlimited---Earth---A-Beam.NG-Earth-Plug-In).

Pairs especially well with TDU Earth's Bash Bar / Ram Bar Foundry (15 front & 9 rear ram bars,
including dedicated Breaker / Anti-Environment demolition bars) for plowing through heavy
timber, poles, shelters, and dense forests without wrecking your radiator.

(Full TDU Earth already includes this exact breakable environment engine built-in. If both
mods are active at once, this standalone mod automatically yields cleanly with no conflict.)

## What It Breaks
- Native JBeam Breakable Trees (4 mass tiers, smooth onPreRender sync, stumps/branches/splinters,
  dense-forest anti-phasing).
- Power poles, streetlights, traffic lights, fences, bus shelters (glass & metal debris),
  street furniture, and fire hydrants (animated water geysers).
- Automatically disables in BeamMP multiplayer and auto-yields to TDU Earth.

## Installation
1. Copy Breakable-Environment-for-BeamNG-Earth-1.0.0.zip into:
   %LOCALAPPDATA%\BeamNG\BeamNG.drive\current\mods\
2. Launch BeamNG.Earth (Singleplayer Freeroam) and ensure the mod is Active in Mods Manager.

## Controls & UI App
- UI App: Esc -> UI Apps -> Edit -> Add App -> search "Breakable Environment"
- Keybinds: Options -> Controls -> search "Breakable Environment"
- GE Console: earthBreakable.status() / toggleTrees() / toggleProps()
- Settings persist to settings/earth_breakable.json
