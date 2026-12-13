# Get-SoftwareInventory.ps1
#Requires -Version 5.1
<#
.SYNOPSIS
    Collects a full software inventory of this PC into a git-friendly CSV and
    appends a changelog entry whenever something was added, removed or updated.

.DESCRIPTION
    Sources collected:
      Program        - Uninstall registry keys: HKLM 64-bit, HKLM 32-bit (WOW6432Node),
                       HKCU 64-bit and HKCU 32-bit (per-user installs: Discord, GitHub Desktop...)
      Store app      - MSIX/Appx packages for the current user (frameworks optional)
      Portable       - Apps with no installer, listed in $PortableApps below (TinyPedal...)
      Steam game     - Every appmanifest_*.acf in every Steam library; Version = Steam build id
      Driver         - Signed PnP drivers from non-Microsoft providers (Fanatec, NVIDIA, AMD...)
      System         - Windows edition/build, BIOS version, GPU driver, PowerShell

    Output (default: <repo>\inventory\<COMPUTERNAME>\):
      software.csv   - Full inventory, sorted, no timestamps -- so `git diff` shows only real changes
      changes.md     - Appended only when the inventory differs from the previous run

    Paths under the user profile are written as %USERPROFILE%, %LOCALAPPDATA% etc.
    No serial numbers, product keys or account data are collected.

    Runs fine without admin rights. Run it as the user who uses the PC (not SYSTEM),
    otherwise per-user installs (HKCU, Store apps) are missed.

.PARAMETER OutputDir
    Where software.csv and changes.md are written.

.PARAMETER IncludeAppxFrameworks
    Also list Store framework packages (VCLibs, .NET Native, WindowsAppRuntime...).
    Off by default: they update constantly and flood changes.md.

.PARAMETER Register
    Create a scheduled task that runs this script at logon (after a delay) as the current user.

.PARAMETER Unregister
    Remove that scheduled task.

.EXAMPLE
    .\Get-SoftwareInventory.ps1
    .\Get-SoftwareInventory.ps1 -IncludeAppxFrameworks
    .\Get-SoftwareInventory.ps1 -Register
    .\Get-SoftwareInventory.ps1 -Unregister
#>
[CmdletBinding(DefaultParameterSetName = 'Run')]
param(
    [Parameter(ParameterSetName = 'Run')]
    [string]$OutputDir = (Join-Path $PSScriptRoot "..\..\inventory\$($env:COMPUTERNAME.ToLower())"),

    [Parameter(ParameterSetName = 'Run')]
    [switch]$IncludeAppxFrameworks,

    [Parameter(ParameterSetName = 'Register')]
    [switch]$Register,

    [Parameter(ParameterSetName = 'Unregister')]
    [switch]$Unregister
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'

# ---------------------------------------------------------------------------
# CONFIGURATION
# ---------------------------------------------------------------------------

# Apps that don't register an uninstaller. Version comes from the exe's file
# version; if the exe has none, the exe's modified date is used instead.
$PortableApps = @(
    @{ Name = 'TinyPedal';        Path = 'D:\TinyPedal\TinyPedal.exe' },
    @{ Name = 'CrewChief';        Path = 'D:\CrewChiefV4\CrewChiefV4.exe' },
    @{ Name = 'Coach Dave Delta'; Path = "$env:LOCALAPPDATA\CoachDaveDelta\Coach Dave Delta.exe" },
    @{ Name = 'OBS Studio';       Path = 'D:\obs\obs-studio\bin\64bit\obs64.exe' }
)

# Scheduled task settings (used by -Register)
$TaskName       = 'SimRig Software Inventory'
$TaskLogonDelay = 'PT5M'   # ISO 8601 duration: wait 5 minutes after logon

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------

$LogDir  = Join-Path $PSScriptRoot 'logs'
$LogFile = Join-Path $LogDir "$(Get-Date -Format 'yyyy-MM-dd_HH-mm-ss')_SoftwareInventory.log"
if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }

function Write-Log {
    param([string]$Level, [string]$Message, [System.ConsoleColor]$Color = 'Gray')
    Write-Host ("  [$Level]".PadRight(12) + $Message) -ForegroundColor $Color
    Add-Content -Path $LogFile -Value ("[{0}] [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message) -Encoding UTF8
}
function Write-Ok   { param([string]$m) Write-Log 'OK'    $m Green }
function Write-Info { param([string]$m) Write-Log 'INFO'  $m Cyan }
function Write-Warn { param([string]$m) Write-Log 'WARN'  $m Yellow }
function Write-Err  { param([string]$m) Write-Log 'ERROR' $m Red }

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# Safe property read (StrictMode throws on missing properties)
function Get-Prop {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

# Replace user-specific path prefixes so the CSV holds no personal paths
$PathTokens = @(
    @{ Value = $env:LOCALAPPDATA; Token = '%LOCALAPPDATA%' },
    @{ Value = $env:APPDATA;      Token = '%APPDATA%' },
    @{ Value = $env:USERPROFILE;  Token = '%USERPROFILE%' }
) | Where-Object { $_.Value }

function Protect-Path {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
    $t = $Text.Trim().Trim('"')
    foreach ($pt in $PathTokens) {
        $t = [regex]::Replace($t, [regex]::Escape($pt.Value), $pt.Token,
                              [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
    return $t
}

function New-InventoryRecord {
    param([string]$Category, [string]$Name, [string]$Version,
          [string]$Publisher = '', [string]$Source = '', [string]$Detail = '')
    [PSCustomObject]@{
        Category  = $Category
        Name      = ("$Name").Trim()
        Version   = ("$Version").Trim()
        Publisher = ("$Publisher").Trim()
        Source    = $Source
        Detail    = (Protect-Path $Detail)
    }
}

# ---------------------------------------------------------------------------
# Collectors
# ---------------------------------------------------------------------------

function Get-RegistryPrograms {
    $hives = @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall';             Source = 'HKLM 64-bit' },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Source = 'HKLM 32-bit' },
        @{ Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall';             Source = 'HKCU 64-bit' },
        @{ Path = 'HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Source = 'HKCU 32-bit' }
    )
    foreach ($h in $hives) {
        if (-not (Test-Path $h.Path)) { continue }
        foreach ($key in (Get-ChildItem $h.Path -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty $key.PSPath -ErrorAction SilentlyContinue
            $name = Get-Prop $p 'DisplayName'
            if ([string]::IsNullOrWhiteSpace($name)) { continue }

            $flags = @()
            if ((Get-Prop $p 'SystemComponent') -eq 1) { $flags += 'system component' }
            if (Get-Prop $p 'ParentKeyName')           { $flags += 'update/patch' }

            $detail = Get-Prop $p 'InstallLocation'
            if ($flags) { $detail = (@($detail) + "[$($flags -join ', ')]" | Where-Object { $_ }) -join ' ' }

            New-InventoryRecord -Category 'Program' -Name $name `
                -Version (Get-Prop $p 'DisplayVersion') -Publisher (Get-Prop $p 'Publisher') `
                -Source $h.Source -Detail $detail
        }
    }
}

function Get-StoreApps {
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { return }
    foreach ($pkg in (Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if ($pkg.IsFramework -and -not $IncludeAppxFrameworks) { continue }
        $publisher = if ($pkg.Publisher -match 'CN=([^,]+)') { $Matches[1] } else { $pkg.Publisher }
        $cat = if ($pkg.IsFramework) { 'Store framework' } else { 'Store app' }
        New-InventoryRecord -Category $cat -Name $pkg.Name -Version $pkg.Version `
            -Publisher $publisher -Source 'Appx (current user)' -Detail "$($pkg.Architecture)"
    }
}

function Get-PortableApps {
    foreach ($app in $PortableApps) {
        if (-not (Test-Path -LiteralPath $app.Path)) {
            Write-Warn "Portable app not found: $($app.Name) at $(Protect-Path $app.Path)"
            continue
        }
        $file = Get-Item -LiteralPath $app.Path
        $vi   = $file.VersionInfo
        $ver  = $vi.ProductVersion
        if ([string]::IsNullOrWhiteSpace($ver)) { $ver = $vi.FileVersion }
        if ([string]::IsNullOrWhiteSpace($ver)) { $ver = 'modified ' + $file.LastWriteTime.ToString('yyyy-MM-dd') }
        New-InventoryRecord -Category 'Portable' -Name $app.Name -Version $ver `
            -Publisher $vi.CompanyName -Source 'File version' -Detail $app.Path
    }
}

function Get-SteamGames {
    $steamPath = $null
    try { $steamPath = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath } catch { }
    if (-not $steamPath) {
        try { $steamPath = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction Stop).InstallPath } catch { }
    }
    if (-not $steamPath -or -not (Test-Path $steamPath)) { Write-Warn 'Steam not found -- skipping games'; return }
    $steamPath = $steamPath -replace '/', '\'

    # Library folders: Steam root plus every "path" entry in libraryfolders.vdf
    $libraries = @($steamPath)
    $vdf = Join-Path $steamPath 'steamapps\libraryfolders.vdf'
    if (Test-Path $vdf) {
        foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
            $libraries += ($m.Groups[1].Value -replace '\\\\', '\')
        }
    }

    foreach ($lib in ($libraries | Sort-Object -Unique)) {
        $apps = Join-Path $lib 'steamapps'
        if (-not (Test-Path $apps)) { continue }
        foreach ($acf in (Get-ChildItem $apps -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)) {
            $txt   = Get-Content $acf.FullName -Raw
            $name  = if ($txt -match '"name"\s+"([^"]+)"')    { $Matches[1] } else { $acf.BaseName }
            $build = if ($txt -match '"buildid"\s+"([^"]+)"') { "build $($Matches[1])" } else { '' }
            $appid = if ($txt -match '"appid"\s+"([^"]+)"')   { $Matches[1] } else { '' }
            New-InventoryRecord -Category 'Steam game' -Name $name -Version $build `
                -Publisher '' -Source "Steam appid $appid" -Detail $lib
        }
    }
}

function Get-ThirdPartyDrivers {
    $drivers = Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue |
        Where-Object { $_.DeviceName -and $_.DriverProviderName -and $_.DriverProviderName -ne 'Microsoft' }
    foreach ($d in $drivers) {
        $date = if ($d.DriverDate) { ([datetime]$d.DriverDate).ToString('yyyy-MM-dd') } else { '' }
        New-InventoryRecord -Category 'Driver' -Name $d.DeviceName -Version $d.DriverVersion `
            -Publisher $d.DriverProviderName -Source 'PnP signed driver' `
            -Detail (@($d.DeviceClass, $(if ($date) { "dated $date" })) -join ' ').Trim()
    }
}

function Get-SystemInfo {
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($os) {
        $build = "$(Get-Prop $cv 'CurrentBuild').$(Get-Prop $cv 'UBR')"
        New-InventoryRecord -Category 'System' -Name $os.Caption -Version "$(Get-Prop $cv 'DisplayVersion') (build $build)" `
            -Publisher 'Microsoft' -Source 'Win32_OperatingSystem' -Detail $os.OSArchitecture
    }

    $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
    $board = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
    if ($bios) {
        $date = if ($bios.ReleaseDate) { ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') } else { '' }
        $boardName = if ($board) { "$($board.Manufacturer) $($board.Product)" } else { '' }
        New-InventoryRecord -Category 'System' -Name 'BIOS' -Version $bios.SMBIOSBIOSVersion `
            -Publisher $bios.Manufacturer -Source 'Win32_BIOS' -Detail "$boardName released $date"
    }

    foreach ($gpu in (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)) {
        New-InventoryRecord -Category 'System' -Name "GPU driver: $($gpu.Name)" -Version $gpu.DriverVersion `
            -Publisher $gpu.AdapterCompatibility -Source 'Win32_VideoController (Windows driver version)'
    }

    # NVIDIA's own driver number (e.g. 621.24) differs from the Windows driver version
    $smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
    if ($smi) {
        $nv = (& $smi.Source --query-gpu=driver_version --format=csv,noheader 2>$null | Select-Object -First 1)
        if ($nv) {
            New-InventoryRecord -Category 'System' -Name 'NVIDIA driver' -Version $nv.Trim() `
                -Publisher 'NVIDIA' -Source 'nvidia-smi'
        }
    }

    New-InventoryRecord -Category 'System' -Name 'Windows PowerShell' -Version $PSVersionTable.PSVersion.ToString() `
        -Publisher 'Microsoft' -Source '$PSVersionTable'
    $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($pwsh) {
        New-InventoryRecord -Category 'System' -Name 'PowerShell 7' -Version $pwsh.Version.ToString() `
            -Publisher 'Microsoft' -Source 'pwsh.exe' -Detail $pwsh.Source
    }
}

# ---------------------------------------------------------------------------
# Change detection
# ---------------------------------------------------------------------------

function Get-RecordKey { param($r) "$($r.Category)|$($r.Name)|$($r.Source)|$($r.Detail)" }

function Compare-Inventory {
    param([object[]]$Old, [object[]]$New)
    $oldMap = @{}; foreach ($r in $Old) { $oldMap[(Get-RecordKey $r)] = $r }
    $newMap = @{}; foreach ($r in $New) { $newMap[(Get-RecordKey $r)] = $r }

    $added   = @($New | Where-Object { -not $oldMap.ContainsKey((Get-RecordKey $_)) })
    $removed = @($Old | Where-Object { -not $newMap.ContainsKey((Get-RecordKey $_)) })
    $updated = @($New | Where-Object {
        $k = Get-RecordKey $_
        $oldMap.ContainsKey($k) -and $oldMap[$k].Version -ne $_.Version
    } | ForEach-Object {
        [PSCustomObject]@{ Item = $_; OldVersion = $oldMap[(Get-RecordKey $_)].Version }
    })

    [PSCustomObject]@{ Added = $added; Removed = $removed; Updated = $updated }
}

# ---------------------------------------------------------------------------
# Scheduled task
# ---------------------------------------------------------------------------

function Register-InventoryTask {
    $user    = "$env:USERDOMAIN\$env:USERNAME"
    $psExe   = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $psExe)) { $psExe = (Get-Process -Id $PID).Path }
    $taskArgs = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $action  = New-ScheduledTaskAction -Execute $psExe -Argument $taskArgs -WorkingDirectory $PSScriptRoot
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $trigger.Delay = $TaskLogonDelay
    $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                    -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited

    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings `
        -Principal $principal -Description 'Writes software inventory to the sim-rig-config repo' -Force | Out-Null
    Write-Ok "Scheduled task '$TaskName' registered: runs at logon for $user after $TaskLogonDelay"
}

function Unregister-InventoryTask {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Ok "Scheduled task '$TaskName' removed"
    } else {
        Write-Info "Scheduled task '$TaskName' not found"
    }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

if ($Register)   { Register-InventoryTask;   exit 0 }
if ($Unregister) { Unregister-InventoryTask; exit 0 }

Write-Host "`n=== Software Inventory -- $env:COMPUTERNAME ===`n" -ForegroundColor White

$collectors = [ordered]@{
    'Installed programs' = { Get-RegistryPrograms }
    'Store apps'         = { Get-StoreApps }
    'Portable apps'      = { Get-PortableApps }
    'Steam games'        = { Get-SteamGames }
    'Drivers'            = { Get-ThirdPartyDrivers }
    'System'             = { Get-SystemInfo }
}

$all = New-Object System.Collections.Generic.List[object]
foreach ($name in $collectors.Keys) {
    try {
        $items = @(& $collectors[$name])
        foreach ($i in $items) { $all.Add($i) }
        Write-Ok ("{0,-20} {1,5} items" -f $name, $items.Count)
    } catch {
        Write-Err "$name failed: $_"
    }
}

# Dedupe and sort so the CSV is stable between runs
$inventory = @($all |
    Sort-Object Category, Name, Version, Source, Detail -Unique)

$OutputDir = [System.IO.Path]::GetFullPath($OutputDir)
if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
$csvPath     = Join-Path $OutputDir 'software.csv'
$changesPath = Join-Path $OutputDir 'changes.md'

$previous = @()
if (Test-Path $csvPath) { $previous = @(Import-Csv $csvPath) }

$inventory | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
Write-Info "Wrote $($inventory.Count) items to $csvPath"

if ($previous.Count -eq 0) {
    Write-Info 'No previous inventory -- baseline created'
    Add-Content -Path $changesPath -Encoding UTF8 -Value @(
        "## $(Get-Date -Format 'yyyy-MM-dd HH:mm') -- baseline", '',
        "Initial inventory: $($inventory.Count) items.", ''
    )
} else {
    $diff = Compare-Inventory -Old $previous -New $inventory
    $total = $diff.Added.Count + $diff.Removed.Count + $diff.Updated.Count
    if ($total -eq 0) {
        Write-Ok 'No changes since last run'
    } else {
        $lines = @("## $(Get-Date -Format 'yyyy-MM-dd HH:mm')", '')
        foreach ($u in ($diff.Updated | Sort-Object { $_.Item.Category }, { $_.Item.Name })) {
            $lines += "- Updated ($($u.Item.Category)): $($u.Item.Name) $($u.OldVersion) -> $($u.Item.Version)"
        }
        foreach ($a in ($diff.Added | Sort-Object Category, Name)) {
            $lines += "- Added ($($a.Category)): $($a.Name) $($a.Version)"
        }
        foreach ($r in ($diff.Removed | Sort-Object Category, Name)) {
            $lines += "- Removed ($($r.Category)): $($r.Name) $($r.Version)"
        }
        $lines += ''
        Add-Content -Path $changesPath -Value $lines -Encoding UTF8
        foreach ($l in $lines) { if ($l) { Write-Warn $l.TrimStart('- ') } }
        Write-Info "$total change(s) appended to $changesPath"
    }
}

Write-Info "Log saved to $LogFile"
exit 0
