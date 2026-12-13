# Other Sim Racing Software

Supporting tools and plugins that aren't big enough for their own folder.

## rF2 Shared Memory Map Plugin

A game-side plugin (DLL) that copies rFactor 2 engine internals into shared memory buffers so external apps can read telemetry and scoring data. LMU is built on the rF2 engine, so overlays and spotters use it to get data out of LMU.

| Repo | Status | Used by |
|---|---|---|
| [TheIronWolfModding/rF2SharedMemoryMapPlugin](https://github.com/TheIronWolfModding/rF2SharedMemoryMapPlugin) | Original. Last release v3.7.15.1 (Mar 2023); appears inactive | TinyPedal (default for its RF2 API) |
| [TonyWhitley/rF2SharedMemoryMapPlugin](https://github.com/TonyWhitley/rF2SharedMemoryMapPlugin) | Current. GPL-3.0 | Crew Chief; TinyPedal via `memory_map_prefix` (v2.53.0+) (also lists SimHub, Second Monitor, others as clients) |

Notes:

- Crew Chief ships its own copy of the DLL and overwrites the installed one, so the Crew Chief–bundled version is effectively what's running.
- Plugin options are set in `CustomPluginVariables.json` in the game's `UserData/player/` folder.
- Use only one copy of the plugin. If TinyPedal or Crew Chief can't see data after a game or app update, check the DLL version first.
- **TinyPedal v2.53.0 (2026-11-06)** added a `memory_map_prefix` option to its RF2 API settings so it can read from the TonyWhitley build (`RF2.3.8.SharedMemoryMapPlugin.dll`, the one Crew Chief uses). Leave it blank if you're using the original `rFactor2SharedMemoryMapPlugin64.dll`.
- For LMU on Windows, TinyPedal's default "LMU" API reads LMU's own built-in shared memory and needs no plugin. The plugin and `memory_map_prefix` matter only if TinyPedal is set to its RF2 API (or on Linux).

| Item | Value |
|---|---|
| Installed plugin version | _fill in_ |
| Installed by | _fill in_ (Crew Chief / manual) |

## LMU Analyzer

[arminreiter/lmu-analyzer](https://github.com/arminreiter/lmu-analyzer) — race-result analysis for Le Mans Ultimate. **Status: worth evaluating.**

- Reads the XML result files LMU writes after sessions (not live telemetry/shared memory)
- Shows lap times, sector splits, tire wear, fuel use, pit stops, incidents, penalties, and results
- Compares lap times against community pace tiers
- Runs as a browser app/PWA (File System Access API to read the results folder; file-upload fallback for Firefox/Brave) or a Windows desktop build (Tauri) that reads the folder directly
- Data is cached locally in the browser's IndexedDB; no account
- TypeScript / React, MIT license, small project (~90 commits as of late 2026)

| Item | Value |
|---|---|
| Tried? | _fill in_ |
| Build used | _fill in_ (web / Tauri) |
| Verdict | _fill in_ |
