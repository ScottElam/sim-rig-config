# Windows Scripts & Configuration

PowerShell scripts and notes for OS hardening, service trimming, and performance tuning.

This readme is deprecated, see readme in parent directory.

## Get-SoftwareInventory.ps1

Writes a full software inventory to `inventory/<computername>/software.csv` and appends any adds, removals or version changes to `changes.md`. See [`inventory/README.md`](../../inventory/README.md).

```powershell
.\Get-SoftwareInventory.ps1               # run now (no admin needed)
.\Get-SoftwareInventory.ps1 -Register     # scheduled task: every logon, 5 min delay, as you
.\Get-SoftwareInventory.ps1 -Unregister   # remove the task
```

- Portable apps (TinyPedal etc.) are listed in `$PortableApps` at the top of the script. Add any app that doesn't show up under "Programs" in Windows Settings.
- Runs at logon, not shutdown. A Group Policy shutdown script runs as SYSTEM after you've logged off, so it can't see per-user installs (Discord, GitHub Desktop, Coach Dave Delta, Store apps). Windows also limits how long shutdown scripts can run. If you'd rather run it on the way out, use a **logoff** script (gpedit: User Configuration → Windows Settings → Scripts → Logoff; needs Windows 11 Pro), which runs as you.
- It doesn't commit. Review and commit `inventory/` yourself so it's signed.

## Registry Based Scripts

Still wary of these. Nvidia info needs investigation. Power plan needs work. Would be great to change Nvia power, and iCue profile.

4	4-PrivacySecurity	Invoke-PrivacySecurity.ps1	Registry-based privacy and security hardening
5	5-Performance	Invoke-Performance.ps1	Power plan and system performance tweaks
