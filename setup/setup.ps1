<#
Easy Setup for a GTA VI honor mod (No Honor or Honor Editor). setup.json beside this file names the mod.

What it does, in order:
  1. Finds your GTA VI runner (vodka.exe, larp.exe, GIMZZY, Darner, Foxhound, ReVIctory and the other runners
     VISE supports), wherever your launcher keeps it, or lets you pick its folder.
  2. Installs or updates VISE, the mod loader. It reads the newest release's SHA256SUMS.txt from
     github.com/letilav0/VISE, downloads that release's Windows runner bundle, checks its SHA-256 against the list
     and runs VISE's own installer for the folder (Install-VISE.cmd /install "<folder>").
  3. Copies the mod's script into the folder's scripts\ (the newest release of the mod when setup.json names its
     repository and that release is newer than this one).

It changes nothing outside the chosen runner folder and %TEMP%, and needs no administrator rights.

  Install <Mod>.cmd                          asks which runner, then installs (drop a folder on it to skip asking)
  Uninstall <Mod>.cmd                        removes the mod; VISE stays
  setup.ps1 -List                            lists the runners it finds
  setup.ps1 -DryRun                          shows what it would do and changes nothing
  setup.ps1 -ViseBundle "<zip>"              uses a VISE runner bundle you downloaded yourself
  setup.ps1 "<folder or exe>" -Yes           no questions (for launchers)
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Target = '',
    [string]$ViseBundle = '',
    [switch]$Uninstall,
    [switch]$List,
    [switch]$DryRun,
    [switch]$Yes
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Mod = Get-Content -LiteralPath (Join-Path $Here 'setup.json') -Raw | ConvertFrom-Json
$LogFile = Join-Path $Here 'setup.log'
$Work = Join-Path ([System.IO.Path]::GetTempPath()) 'gta6-honor-mods-setup'
$ViseLatest = 'https://github.com/letilav0/VISE/releases/latest/download/'

# The runners VISE supports, by their exe names (VISE's own installer uses the same list).
$RunnerExes = @('larp*.exe', 'scarlett*.exe', 'thanos*.exe', 'kittygasm*.exe', 'dilih*.exe', 'jaxe*.exe', 'vodka*.exe',
    'gimzzy*.exe', 'minixs*.exe', 'darner*.exe', 'victory*.exe', 'oceandrive*.exe', 'vesper.exe', 'revictory.exe',
    'foxhound.exe', 'ditto.exe', 'xmem.exe', 'xmem-win.exe', 'vice.exe')
# Folder names worth a deeper look: launchers keep their builds a few levels down.
$Hints = @('*larp*', '*vodka*', '*gimzzy*', '*ignition*', '*americas*', '*cnf*', '*launcher*', '*runner*', '*gta*',
    '*vise*', '*victory*', '*foxhound*', '*darner*', '*vesper*', '*minixs*', '*jaxe*', '*dilih*', '*ditto*', '*thanos*',
    '*kittygasm*', '*scarlett*', '*oceandrive*', '*xmem*', '*leonida*', '*vice*', '*mods*', 'builds', 'runners',
    'sources', 'versions', 'bin', 'games', 'modding', 'emulators')
# Folders that never hold a runner and take long to walk.
$Skip = @('Microsoft', 'Packages', 'Temp', 'Google', 'Mozilla', 'NVIDIA', 'NVIDIA Corporation', 'npm-cache', 'pip',
    'JetBrains', 'CrashDumps', 'D3DSCache', 'ConnectedDevicesPlatform', 'Comms', 'Windows', 'Program Files',
    'Program Files (x86)', 'ProgramData', '$Recycle.Bin', 'System Volume Information', 'node_modules', '.git')

function Write-Log([string]$Text) {
    try { [System.IO.File]::AppendAllText($LogFile, ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Text) + [Environment]::NewLine) } catch { }
}
function Say([string]$Text, [string]$Color = 'Gray') { Write-Host $Text -ForegroundColor $Color; Write-Log $Text }
function Step([string]$Text) { Write-Host ''; Say ('== ' + $Text) 'Cyan' }
function Good([string]$Text) { Say ('   OK  ' + $Text) 'Green' }
function Note([string]$Text) { Say ('   !   ' + $Text) 'Yellow' }
function Bad([string]$Text) { Say ('   X   ' + $Text) 'Red' }

function Test-Like([string]$Name, [string[]]$Patterns) {
    foreach ($p in $Patterns) { if ($Name -like $p) { return $true } }
    return $false
}

function New-Web {
    $w = New-Object System.Net.WebClient
    $w.Headers.Add('User-Agent', 'gta6-honor-mods-setup')
    return $w
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

# ---------------------------------------------------------------------------
# Runners

function Get-RunnerExes([string]$Dir) {
    $names = New-Object System.Collections.Generic.List[string]
    try {
        foreach ($f in [System.IO.Directory]::EnumerateFiles($Dir, '*.exe')) {
            $n = [System.IO.Path]::GetFileName($f)
            if (Test-Like $n $RunnerExes) { $names.Add($n) }
        }
    } catch { }
    return $names.ToArray()
}

# The runner folder for a folder or an exe: the folder itself, or its bin\ (GIMZZY, CNF-Larp).
function Resolve-Runner([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    try { $p = [System.IO.Path]::GetFullPath($Path.Trim().Trim('"')) } catch { return $null }
    if ([System.IO.File]::Exists($p)) { $p = [System.IO.Path]::GetDirectoryName($p) }
    if (-not [System.IO.Directory]::Exists($p)) { return $null }
    foreach ($d in @($p, (Join-Path $p 'bin'), (Join-Path $p 'larp\bin'), (Join-Path $p 'vodka\bin'))) {
        if ([System.IO.Directory]::Exists($d) -and @(Get-RunnerExes $d).Count -gt 0) { return $d.TrimEnd('\') }
    }
    return $null
}

function Get-ViseVersion([string]$Dir) {
    if (-not [System.IO.File]::Exists((Join-Path $Dir 'vise_core.dll'))) { return '' }
    try { return [string](Get-Content -LiteralPath (Join-Path $Dir 'vise-bundle.json') -Raw | ConvertFrom-Json).version } catch { return '?' }
}

function Find-Runners {
    $found = New-Object System.Collections.ArrayList
    $seen = @{}
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $add = {
        param([string]$Path, [string]$Where)
        $dir = Resolve-Runner $Path
        if ($null -eq $dir) { return }
        $key = $dir.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { return }
        $seen[$key] = $true
        [void]$found.Add([pscustomobject]@{
                Dir    = $dir
                Exes   = (@(Get-RunnerExes $dir) -join ', ')
                Where  = $Where
                Vise   = (Get-ViseVersion $dir)
                HasMod = [System.IO.File]::Exists((Join-Path $dir ('scripts\' + $Mod.file)))
            })
    }
    # Every folder under $Root down to $Depth levels, and down to $Deep under folders whose names hint at a runner.
    $walk = {
        param([string]$Root, [int]$Depth, [int]$Deep, [string]$Where, [int]$UntilMs)
        if ([string]::IsNullOrWhiteSpace($Root) -or -not [System.IO.Directory]::Exists($Root)) { return }
        $queue = New-Object System.Collections.Queue
        $queue.Enqueue(@($Root, 0, $false))
        while ($queue.Count -gt 0 -and $clock.ElapsedMilliseconds -lt $UntilMs) {
            $item = $queue.Dequeue()
            $dir = [string]$item[0]
            $level = [int]$item[1]
            $hinted = [bool]$item[2]
            if (@(Get-RunnerExes $dir).Count -gt 0) { & $add $dir $Where }
            $limit = if ($hinted) { $Deep } else { $Depth }
            if ($level -ge $limit) { continue }
            $subs = @()
            try { $subs = [System.IO.Directory]::GetDirectories($dir) } catch { continue }
            foreach ($s in $subs) {
                $name = [System.IO.Path]::GetFileName($s)
                if ($name.StartsWith('.') -or (Test-Like $name $Skip)) { continue }
                $queue.Enqueue(@($s, ($level + 1), ($hinted -or (Test-Like $name $Hints))))
            }
        }
    }

    # 1. A runner running now.
    foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
        if (-not (Test-Like ($p.ProcessName + '.exe') $RunnerExes)) { continue }
        try { & $add ([System.IO.Path]::GetDirectoryName($p.MainModule.FileName)) 'running now' } catch { }
    }
    # 2. Runners a launcher's settings name.
    $vodkaCfg = Join-Path $env:APPDATA 'app.skuza.vodka\launcher-config.json'
    if ([System.IO.File]::Exists($vodkaCfg)) {
        try { & $add ([string](Get-Content -LiteralPath $vodkaCfg -Raw | ConvertFrom-Json).paths.larpExe) 'VODKA launcher' } catch { }
    }
    $americasCfg = Join-Path $env:LOCALAPPDATA 'AmericasLauncher\config.json'
    if ([System.IO.File]::Exists($americasCfg)) {
        try {
            $custom = [string](Get-Content -LiteralPath $americasCfg -Raw | ConvertFrom-Json).CustomRunnersDir
            & $walk (Join-Path $custom 'sources') 2 2 'AmericasLauncher' 3000
        } catch { }
    }
    # 3. Launchers' own folders under AppData, then your Desktop, Downloads and Documents.
    & $walk $env:LOCALAPPDATA 1 4 'AppData' 5000
    & $walk $env:APPDATA 1 4 'AppData' 6000
    foreach ($root in @([Environment]::GetFolderPath('Desktop'), (Join-Path $env:USERPROFILE 'Downloads'), [Environment]::GetFolderPath('MyDocuments'))) {
        & $walk $root 2 4 'your folders' 8000
    }
    # 4. Folders on your drives whose names hint at a runner (C:\Games\..., D:\GTA6\...).
    foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
        if ($drive.DriveType -ne [System.IO.DriveType]::Fixed -or -not $drive.IsReady) { continue }
        & $walk $drive.RootDirectory.FullName 0 4 ('drive ' + $drive.Name.TrimEnd('\')) 11000
        $subs = @()
        try { $subs = [System.IO.Directory]::GetDirectories($drive.RootDirectory.FullName) } catch { }
        foreach ($s in $subs) {
            $name = [System.IO.Path]::GetFileName($s)
            if ((Test-Like $name $Hints) -and -not (Test-Like $name $Skip)) { & $walk $s 4 4 ('drive ' + $drive.Name.TrimEnd('\')) 11000 }
        }
    }
    Write-Log ('searched for {0} ms, found {1}' -f $clock.ElapsedMilliseconds, $found.Count)
    return $found.ToArray()
}

function Read-RunnerFolder {
    while ($true) {
        $picked = $null
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $owner = New-Object System.Windows.Forms.Form
            $owner.TopMost = $true
            $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
            $dialog.Description = 'Pick the folder your runner is in (vodka.exe, larp.exe, ...)'
            $dialog.ShowNewFolderButton = $false
            if ($dialog.ShowDialog($owner) -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
            $picked = $dialog.SelectedPath
        } catch {
            $picked = Read-Host '   Paste the folder your runner is in (empty to stop)'
            if ([string]::IsNullOrWhiteSpace($picked)) { return $null }
        }
        $dir = Resolve-Runner $picked
        if ($dir) { return $dir }
        Note ("No runner (vodka.exe, larp.exe, ...) in $picked. Pick the folder its exe is in.")
    }
}

function Select-Runners($Runners, [string]$Verb) {
    if ($Target) {
        $dir = Resolve-Runner $Target
        if (-not $dir) { Bad ("No GTA VI runner (vodka.exe, larp.exe, ...) in $Target"); return @() }
        return @($dir)
    }
    if ($Runners.Count -eq 0) {
        Note 'No runner found on its own. Pick its folder.'
        if ($Yes) { return @() }
        $dir = Read-RunnerFolder
        if ($dir) { return @($dir) }
        return @()
    }
    if ($Yes) { return @($Runners[0].Dir) }
    Write-Host ''
    for ($i = 0; $i -lt $Runners.Count; $i++) {
        $r = $Runners[$i]
        $extra = @()
        if ($r.Vise) { $extra += ('VISE ' + $r.Vise) }
        if ($r.HasMod) { $extra += ($Mod.name + ' installed') }
        $tail = if ($extra.Count -gt 0) { '; ' + ($extra -join ', ') } else { '' }
        Write-Host ('   [{0}] {1}' -f ($i + 1), $r.Dir) -ForegroundColor White
        Write-Host ('       {0}, found in {1}{2}' -f $r.Exes, $r.Where, $tail) -ForegroundColor DarkGray
    }
    if ($Runners.Count -gt 1) { Write-Host '   [A] All of them' -ForegroundColor White }
    Write-Host '   [B] Another folder' -ForegroundColor White
    Write-Host '   [Q] Stop' -ForegroundColor White
    while ($true) {
        $answer = (Read-Host ('   ' + $Verb + ' which one')).Trim()
        if ($answer -match '^[qQ]$') { return @() }
        if ($answer -match '^[aA]$' -and $Runners.Count -gt 1) { return @($Runners | ForEach-Object { $_.Dir }) }
        if ($answer -match '^[bB]$') {
            $dir = Read-RunnerFolder
            if ($dir) { return @($dir) }
            continue
        }
        if ($answer -eq '' -and $Runners.Count -eq 1) { return @($Runners[0].Dir) }
        $n = 0
        if ([int]::TryParse($answer, [ref]$n) -and $n -ge 1 -and $n -le $Runners.Count) { return @($Runners[$n - 1].Dir) }
    }
}

function Wait-Closed([string]$Dir) {
    while ($true) {
        $busy = @()
        foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
            if (-not (Test-Like ($p.ProcessName + '.exe') $RunnerExes)) { continue }
            $file = $null
            try { $file = $p.MainModule.FileName } catch { continue }
            if ($file -and $file.StartsWith($Dir + '\', [System.StringComparison]::OrdinalIgnoreCase)) { $busy += $p.ProcessName }
        }
        if ($busy.Count -eq 0) { return $true }
        Note ('The game runs from this folder now (' + ($busy -join ', ') + '). Close it first.')
        if ($Yes) { return $false }
        $answer = Read-Host '   Press Enter once it is closed, or Q to skip this folder'
        if ($answer -match '^[qQ]') { return $false }
    }
}

# ---------------------------------------------------------------------------
# VISE

$script:ViseRelease = $null
$script:ViseInstaller = $null
$script:ViseBundleVersion = ''

function Get-ViseRelease {
    if ($script:ViseRelease) { return $script:ViseRelease }
    $sums = (New-Web).DownloadString($ViseLatest + 'SHA256SUMS.txt')
    foreach ($line in ($sums -split "`r?`n")) {
        if ($line -match '^\s*([0-9a-fA-F]{64})\s+\*?(VISE-Runner-Bundle-(\d+(?:\.\d+)+)-windows-x64\.zip)\s*$') {
            $script:ViseRelease = [pscustomobject]@{ Version = $Matches[3]; File = $Matches[2]; Sha256 = $Matches[1].ToLowerInvariant() }
            return $script:ViseRelease
        }
    }
    throw "VISE's newest SHA256SUMS.txt names no Windows runner bundle."
}

# Install-VISE.cmd of the bundle to install: downloaded (or given), checked and unpacked once.
function Get-ViseInstaller {
    if ($script:ViseInstaller) { return $script:ViseInstaller }
    $release = $null
    try { $release = Get-ViseRelease } catch {
        if (-not $ViseBundle) { throw ("Could not reach VISE's releases on GitHub: " + $_.Exception.Message) }
        Note ("Could not read VISE's checksums (" + $_.Exception.Message + '): the bundle you gave is not checked.')
    }
    [void][System.IO.Directory]::CreateDirectory($Work)
    if ($ViseBundle) {
        $zip = (Resolve-Path -LiteralPath $ViseBundle).Path
        Good ('Using the VISE bundle you gave: ' + $zip)
        if ($release -and [System.IO.Path]::GetFileName($zip) -ne $release.File) {
            Note ('It is not the newest VISE (' + $release.File + '), so its checksum is not checked.')
            $release = $null
        }
    } else {
        $zip = Join-Path $Work $release.File
        if (-not [System.IO.File]::Exists($zip) -or (Get-Sha256 $zip) -ne $release.Sha256) {
            Say ('   Downloading VISE ' + $release.Version + ' from github.com/letilav0/VISE ...')
            (New-Web).DownloadFile($ViseLatest + $release.File, $zip)
        }
    }
    if ($release) {
        $hash = Get-Sha256 $zip
        if ($hash -ne $release.Sha256) {
            Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
            throw ('The VISE download does not match the SHA-256 VISE published (' + $hash + '). Nothing was installed; run the setup again.')
        }
        Good ('SHA-256 matches VISE''s SHA256SUMS.txt (' + $release.File + ')')
    }
    $out = Join-Path $Work ([System.IO.Path]::GetFileNameWithoutExtension($zip))
    if ([System.IO.Directory]::Exists($out)) { Remove-Item -LiteralPath $out -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $out -Force
    $installer = Get-ChildItem -LiteralPath $out -Recurse -Filter 'Install-VISE.cmd' | Select-Object -First 1
    if (-not $installer) { throw 'The VISE bundle has no Install-VISE.cmd.' }
    $script:ViseInstaller = $installer.FullName
    try { $script:ViseBundleVersion = [string](Get-Content -LiteralPath (Join-Path $installer.DirectoryName 'vise-bundle.json') -Raw | ConvertFrom-Json).version } catch { $script:ViseBundleVersion = '?' }
    return $script:ViseInstaller
}

function Install-Vise([string]$Dir) {
    $have = Get-ViseVersion $Dir
    if (-not $ViseBundle -and $have) {
        $release = Get-ViseRelease
        if ($have -eq $release.Version) { Good ('VISE ' + $have + ' is installed and up to date.'); return $true }
    }
    $installer = Get-ViseInstaller
    if ($DryRun) { Say ('   (dry run) would run: "' + $installer + '" /install "' + $Dir + '"'); return $true }
    if ($have) { Say ('   Updating VISE ' + $have + ' to ' + $script:ViseBundleVersion + ' with its installer ...') }
    else { Say ('   Installing VISE ' + $script:ViseBundleVersion + ' with its installer ...') }
    & $installer '/install' $Dir
    $code = $LASTEXITCODE
    Write-Log ('Install-VISE.cmd exit code ' + $code)
    switch ($code) {
        0 { Good ('VISE ' + (Get-ViseVersion $Dir) + ' is installed in ' + $Dir); return $true }
        2 { Bad 'VISE''s installer is missing its DLLs: the download was incomplete. Run the setup again.' }
        3 { Bad 'VISE''s installer says the game still runs from this folder. Close it and run the setup again.' }
        default { Bad ('VISE''s installer stopped with code ' + $code + '.') }
    }
    return $false
}

# ---------------------------------------------------------------------------
# The mod

# The script to install: this setup's, or the newest release's when setup.json names the repository and it is newer.
function Get-ModScript {
    $bundled = Join-Path $Here ('scripts\' + $Mod.file)
    if ([string]::IsNullOrWhiteSpace([string]$Mod.repo)) { return $bundled }
    try {
        $base = 'https://github.com/' + $Mod.repo + '/releases/latest/download/'
        $sums = (New-Web).DownloadString($base + 'SHA256SUMS.txt')
        $pattern = '^\s*([0-9a-fA-F]{64})\s+\*?(' + [regex]::Escape([string]$Mod.zip) + '-(\d+(?:\.\d+)+)\.zip)\s*$'
        foreach ($line in ($sums -split "`r?`n")) {
            if ($line -notmatch $pattern) { continue }
            $sha = $Matches[1].ToLowerInvariant()
            $file = $Matches[2]
            $version = $Matches[3]
            if ([version]$version -le [version][string]$Mod.version) { Good ($Mod.name + ' ' + $Mod.version + ' is the newest.'); return $bundled }
            Say ('   Downloading ' + $Mod.name + ' ' + $version + ' ...')
            [void][System.IO.Directory]::CreateDirectory($Work)
            $zip = Join-Path $Work $file
            (New-Web).DownloadFile($base + $file, $zip)
            if ((Get-Sha256 $zip) -ne $sha) { throw ('the download does not match its SHA-256') }
            $out = Join-Path $Work ([System.IO.Path]::GetFileNameWithoutExtension($file))
            if ([System.IO.Directory]::Exists($out)) { Remove-Item -LiteralPath $out -Recurse -Force }
            Expand-Archive -LiteralPath $zip -DestinationPath $out -Force
            $newer = Join-Path $out ('scripts\' + $Mod.file)
            if (-not [System.IO.File]::Exists($newer)) { throw ($file + ' has no scripts\' + $Mod.file) }
            Good ($Mod.name + ' ' + $version + ' downloaded and checked')
            return $newer
        }
    } catch {
        # No release published yet (404): this setup's version is the one.
        if ($_.Exception.Message -notmatch '\(404\)') { Note ('Could not get a newer ' + $Mod.name + ' (' + $_.Exception.Message + '); installing ' + $Mod.version + '.') }
    }
    return $bundled
}

function Install-Mod([string]$Dir, [string]$Script) {
    $scripts = Join-Path $Dir 'scripts'
    $dest = Join-Path $scripts $Mod.file
    if ($DryRun) { Say ('   (dry run) would copy ' + $Script + ' to ' + $dest); return $true }
    [void][System.IO.Directory]::CreateDirectory($scripts)
    # A copy VISE's menu switched off (parked in .disabled\ or as .off) would stand beside this one.
    foreach ($parked in @((Join-Path $scripts ('.disabled\' + $Mod.file)), ($dest + '.off'))) {
        if ([System.IO.File]::Exists($parked)) { Remove-Item -LiteralPath $parked -Force }
    }
    Copy-Item -LiteralPath $Script -Destination $dest -Force
    Good ($Mod.name + ' is in ' + $dest)
    if (-not [System.IO.File]::Exists((Join-Path $scripts 'lib\menu_bridge.luau'))) {
        Note 'VISE''s menu library (scripts\lib\menu_bridge.luau) is missing here: the mod works, its menu does not.'
    }
    if ([System.IO.File]::Exists((Join-Path $scripts $Mod.other))) { Note $Mod.together }
    return $true
}

function Uninstall-Mod([string]$Dir) {
    $scripts = Join-Path $Dir 'scripts'
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($Mod.file)
    $removed = 0
    foreach ($file in @((Join-Path $scripts $Mod.file), (Join-Path $scripts ('.disabled\' + $Mod.file)),
            (Join-Path $scripts ($Mod.file + '.off')), (Join-Path $scripts ('.data\' + $stem + '.json')))) {
        if (-not [System.IO.File]::Exists($file)) { continue }
        if ($DryRun) { Say ('   (dry run) would remove ' + $file) } else { Remove-Item -LiteralPath $file -Force }
        $removed++
    }
    if ($removed -gt 0) { Good ($Mod.name + ' is removed from ' + $Dir) } else { Note ($Mod.name + ' was not installed in ' + $Dir) }
    Say '   VISE stays. To remove it too, run Install-VISE.cmd from its bundle and pick Uninstall.'
}

# ---------------------------------------------------------------------------

$exitCode = 0
try {
    Write-Log ('--- ' + $Mod.name + ' ' + $Mod.version + ' setup ' + ($(if ($Uninstall) { 'uninstall' } elseif ($List) { 'list' } else { 'install' })) + $(if ($DryRun) { ' (dry run)' } else { '' }))
    Write-Host ''
    Write-Host ('  ' + $Mod.name + ' ' + $Mod.version + ' - Easy Setup') -ForegroundColor Magenta
    Write-Host ('  ' + $Mod.tagline) -ForegroundColor DarkGray

    $runners = @()
    if (-not $Target -or $List) {
        Step 'Looking for your GTA VI runner'
        $runners = @(Find-Runners)
        if ($runners.Count -gt 0) { Good ('Found ' + $runners.Count + ' runner folder(s).') }
    }
    if ($List) {
        foreach ($r in $runners) { Say ('   ' + $r.Dir + '  [' + $r.Exes + '; ' + $r.Where + $(if ($r.Vise) { '; VISE ' + $r.Vise } else { '' }) + $(if ($r.HasMod) { '; ' + $Mod.name + ' installed' } else { '' }) + ']') }
        exit 0
    }
    if ($Uninstall) {
        $runners = @($runners | Where-Object { $_.HasMod })
        $dirs = @(Select-Runners $runners 'Remove it from')
        if ($dirs.Count -eq 0) { Note 'Nothing chosen: nothing was changed.'; exit 1 }
        foreach ($d in $dirs) { Step ('Removing ' + $Mod.name + ' from ' + $d); Uninstall-Mod $d }
        exit 0
    }

    $dirs = @(Select-Runners $runners 'Install into')
    if ($dirs.Count -eq 0) { Note 'Nothing chosen: nothing was changed.'; exit 1 }
    $script = Get-ModScript
    foreach ($d in $dirs) {
        Step ('Installing into ' + $d)
        if (-not (Wait-Closed $d)) { Note 'Skipped: the game runs from this folder.'; $exitCode = 3; continue }
        if (-not (Install-Vise $d)) { $exitCode = 2; continue }
        if (-not (Install-Mod $d $script)) { $exitCode = 1; continue }
    }
    if ($exitCode -eq 0) {
        Step 'Done'
        Say ('   Start the game. A notice says ' + $Mod.name + ' is on; F4 > Extensions & Custom Menus > ' + $Mod.name + ' has its switches.') 'White'
    }
} catch {
    Bad $_.Exception.Message
    Write-Log $_.ScriptStackTrace
    $exitCode = 1
}
exit $exitCode
