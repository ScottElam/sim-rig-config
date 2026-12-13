# Software Inventory

One folder per PC, written by [`windows/scripts/Get-SoftwareInventory.ps1`](../windows/scripts/Get-SoftwareInventory.ps1).

| File | Contents |
|---|---|
| `<computername>/software.csv` | Full inventory: installed programs (HKLM + HKCU), Store apps, portable apps, Steam games (build ids), non-Microsoft drivers, OS/BIOS/GPU driver. Sorted, no timestamps, so `git diff` shows only real changes. |
| `<computername>/changes.md` | Changelog. A dated entry is appended only when something was added, removed or updated. |

Commit after a run to keep the history (`git log -p inventory/`).

## Manual snapshot — kapu-game-5400, 2026-12-13

Recorded by hand before the script existed. `software.csv` supersedes this once the script has run.

| Software | Version |
|---|---|
| Coach Dave Delta | 6.5.0 |
| Crew Chief | 4.19.6.2 |
| TinyPedal | 2.54.0 |
| Discord | stable 693686 (95e50e2), Host 1.0.9273 x64 (101316) |
| OBS Studio | 33.0.3 |
| iCUE | 5.54.46 |
| 1Password | 8.12.48.0 |
| 7-Zip | 26.04 |
| CapFrameX | 1.9.2.4 |
| MQTT | 2.1.2 |
| Elgato (Stream Deck) | 7.6.1.23033 |
| Fanatec | 1.7.2.3 |
| Git | 2.55.0.5 |
| GitHub Desktop | 3.6.10 |
| MSI Afterburner | 4.6.6 |
| NVIDIA App | 11.0.9.585 |
| NVIDIA driver | 621.24 |
| RivaTuner Statistics Server | 7.3.7 |
| Notepad++ | 8.9.9.1 |
| Steam | 2.10.91.91 |
| Windows 11 64-bit | 10.0.26200 |
