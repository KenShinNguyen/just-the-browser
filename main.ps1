#Requires -Version 4.0

# Allow alternate base URL as first command-line argument, for testing and development
Param(
    [string]$BaseUrl,
    [ValidateSet('brave','chrome','chromium','edge','firefox','floorp')][string]$Browser,
    [ValidateSet('audit','dry-run','install','update','restore')][string]$Action = 'audit',
    [string]$PolicyFile
)

$DefaultUrl = "https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453"
if (-not $BaseUrl) { $BaseUrl = $DefaultUrl }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# BEGIN policy hashes
$PolicyHashes = @{
    'brave/install.reg' = '1e01190ee19f1ba7bd977657895ebfb09db84b55677b0a04a687bf669c0ffb4b'
    'brave/uninstall.reg' = 'fbb373bd4258dcd00ec1977e792cbf5600662d15a767872c95744644f9a6713f'
    'chrome/install.reg' = 'f095b19e9a420947c06aff9a0de1df43893f2d37b272094edec59dbaee5e08ba'
    'chrome/uninstall.reg' = '725a237de3c660af3d9f6f3ef4dcb5dff3ffa91680957312b74e019b2041e270'
    'chromium/install.reg' = 'a48db9c7b4f1b1803675793e4b8cd4a15ea3b19539df0be50f08984a0f1c1dbb'
    'chromium/uninstall.reg' = '37bb6c005b3e6999b401b0027301471be3c59a56584174322038adb57f9febac'
    'edge/install.reg' = '452d8425cf048c5fecb0da1fd21a72c7354e1caa1d657898d06e89b8e78ac5ea'
    'edge/uninstall.reg' = '59e3b715dd9a243cec7c34a3ff97bff6050ddeaaa04453441ce1cac90a049ea7'
    'firefox/install.reg' = 'c2d88c71977f98c509fe4ce4a4e9fdac9485afe784f87b77950c32f1135ed354'
    'firefox/uninstall.reg' = '3653ac7561c671bfb29535c716ac4b544528582d8539efca1d8696d4d02e907a'
}
# END policy hashes

# BEGIN registry settings
$Roots = [ordered]@{
    chrome = 'Google\Chrome'
    chromium = 'Chromium'
    edge = 'Microsoft\Edge'
    brave = 'BraveSoftware\Brave'
    firefox = 'Mozilla\Firefox'
    floorp = 'Mozilla\Floorp'
}
# Floorp accepts the Firefox policies, but reads them from its own key.
$Sources = @{floorp = 'firefox'}
$BackupPath = 'SOFTWARE\JustTheBrowser\Backups'
# END registry settings
$ErrorActionPreference = 'Stop'
$Hive = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')

function Read-Policy {
    param($Target, $File)
    $root = 'SOFTWARE\Policies\' + $Roots[$Target]
    $source = $Target
    if ($Sources[$Target]) { $source = $Sources[$Target] }
    $prefix = '[HKEY_LOCAL_MACHINE\SOFTWARE\Policies\' + $Roots[$source]
    $section = $null
    $seen = @{}
    foreach ($line in Get-Content -LiteralPath $File -Encoding UTF8) {
        if (!$line -or $line -eq 'Windows Registry Editor Version 5.00') { continue }
        if ($line -match ('^' + [regex]::Escape($prefix) + '((?:\\[\w.-]+)*)\]$')) {
            $section = $root + $Matches[1]
            continue
        }
        if (!$section -or $line -notmatch '^"([\w.-]+)"=(?:dword:([0-9a-f]{8})|"([^"\\]*)")$') {
            throw "Unexpected policy entry for $Target"
        }
        $name = $Matches[1]
        if ($seen["$section\$name"]) { throw "Duplicate entry for $name" }
        $seen["$section\$name"] = $true
        if ($Matches[2]) {
            $value = @{Kind='DWord'; Data=[Convert]::ToInt32($Matches[2], 16)}
        } else {
            $value = @{Kind='String'; Data=$Matches[3]}
        }
        [pscustomobject]@{Path=$section; Name=$name; Applied=$value; Original=$null}
    }
    if (!$seen.Count) { throw 'Empty policy file' }
}

function Get-Value {
    param($Path, $Name)
    $key = $Hive.OpenSubKey($Path)
    if (!$key) { return }
    try {
        $data = $key.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
        if ($null -ne $data) {
            $kind = $key.GetValueKind($Name).ToString()
            if ($kind -notin 'DWord','String') { throw "Unsupported registry type at $Path\$Name. Preserving it." }
            return @{Kind=$kind; Data=$data}
        }
    } finally { $key.Dispose() }
}

function Set-Value {
    param($Path, $Name, $Value)
    if ($null -eq $Value) {
        $key = $Hive.OpenSubKey($Path, $true)
        if (!$key) { return }
        try { $key.DeleteValue($Name, $false) } finally { $key.Dispose() }
    } else {
        $key = $Hive.CreateSubKey($Path)
        try { $key.SetValue($Name, $Value.Data, $Value.Kind) } finally { $key.Dispose() }
    }
}

function Test-EqualValue {
    param($First, $Second)
    if ($null -eq $First -or $null -eq $Second) {
        return ($null -eq $First -and $null -eq $Second)
    }
    return ($First.Kind -eq $Second.Kind -and $First.Data -ceq $Second.Data)
}

# An interrupted update leaves values from either profile. "Previous" lists the older ones.
function Test-OwnedValue {
    param($Row, $Current)
    if ((Test-EqualValue $Current $Row.Applied) -or (Test-EqualValue $Current $Row.Original)) { return $true }
    foreach ($value in $Row.Previous) {
        if ($value -and (Test-EqualValue $Current $value)) { return $true }
    }
    return $false
}

function Read-Backup {
    param($Target)
    $snapshot = Get-Value $BackupPath $Target
    if (!$snapshot) { throw "No installer backup for $Target. Untracked settings were preserved." }
    $records = @((ConvertFrom-Json -InputObject $snapshot.Data))
    if (!$records.Count) { throw 'Empty backup' }
    $root = 'SOFTWARE\Policies\' + $Roots[$Target]
    foreach ($row in $records) {
        if ($row.Path -notmatch ('^' + [regex]::Escape($root) + '(\\[\w.-]+)*$')) {
            throw 'Unexpected backup path'
        }
    }
    return $records
}

function Save-Backup {
    param($Target, $Records)
    $snapshot = ConvertTo-Json -InputObject @($Records) -Depth 6 -Compress
    Set-Value $BackupPath $Target @{Kind='String'; Data=$snapshot}
}

function Assert-Unchanged {
    param($Records)
    foreach ($row in $Records) {
        if (!(Test-OwnedValue $row (Get-Value $row.Path $row.Name))) {
            throw "Changed since install: $($row.Name). Review it before restoring or updating. Backup retained."
        }
    }
}

function Restore-Policy {
    param($Target)
    $records = @(Read-Backup $Target)
    # Validate the complete snapshot before restoring any value.
    Assert-Unchanged $records
    foreach ($row in $records) {
        Set-Value $row.Path $row.Name $row.Original
    }
    Set-Value $BackupPath $Target $null
    Write-Host "Restored $Target policy values."
}

# Switch to another profile, but keep the values from before the first installation.
function Update-Policy {
    param($Target, $Wanted)
    $known = @{}
    $stale = $false
    foreach ($row in Read-Backup $Target) {
        $known["$($row.Path)\$($row.Name)"] = $row
        if ($row.Previous) { $stale = $true }
    }
    $records = @(foreach ($row in $Wanted) {
        $id = "$($row.Path)\$($row.Name)"
        $old = $known[$id]
        if ($old) {
            $known.Remove($id)
            $row.Original = $old.Original
            $previous = @(@($old.Applied) + @($old.Previous) | Where-Object { $_ })
            if (!(Test-EqualValue $old.Applied $row.Applied)) { $stale = $true }
        } else {
            $row.Original = Get-Value $row.Path $row.Name
            $previous = @()
            $stale = $true
        }
        [pscustomobject]@{Path=$row.Path; Name=$row.Name; Applied=$row.Applied; Original=$row.Original; Previous=$previous}
    })
    # Settings that the new profile no longer has go back to their original values.
    $retired = @(foreach ($old in $known.Values) {
        $previous = @(@($old.Applied) + @($old.Previous) | Where-Object { $_ })
        [pscustomobject]@{Path=$old.Path; Name=$old.Name; Applied=$old.Original; Original=$old.Original; Previous=$previous}
    })
    $all = $records + $retired
    Assert-Unchanged $all
    $changes = @(foreach ($row in $all) {
        $current = Get-Value $row.Path $row.Name
        if (Test-EqualValue $current $row.Applied) { continue }
        if ($null -eq $row.Applied) { $status = 'REMOVE' }
        elseif ($null -eq $current) { $status = 'ADD' }
        else { $status = 'CHANGE' }
        $line = "$status $($row.Path)\$($row.Name)"
        if ($row.Applied) { $line += " -> $($row.Applied.Data)" }
        Write-Host $line
        $row
    })
    if (!$changes.Count -and !$stale -and !$retired.Count) {
        Write-Host "$Target is already up to date."
        return
    }
    if ($changes.Count -and (Read-Host "Apply these changes to ${Target}? [y/N]") -notin 'y','yes') { return }
    # Record old and new values before the first write, so an interrupted update can be
    # repeated or restored. Forget the old ones when every value is in place.
    Save-Backup $Target $all
    foreach ($row in $changes) {
        Set-Value $row.Path $row.Name $row.Applied
    }
    Save-Backup $Target @($records | Select-Object Path, Name, Applied, Original)
    Write-Host "Updated $Target. Restart your browser."
}

function Invoke-BrowserPolicy {
    param($Target, $Operation, $LocalFile)
    if ($Operation -eq 'restore') {
        if ((Read-Host "Restore previous $Target settings? [y/N]") -in 'y','yes') {
            Restore-Policy $Target
        }
        return
    }
    if ($Operation -eq 'install') {
        if (Get-Value $BackupPath $Target) {
            throw "An original backup exists for $Target. Use update instead."
        }
        if ($Target -eq 'brave') { Write-Host 'Brave Origin already covers most Brave features.' }
        if ((Read-Host "Back up and apply $Target settings? [y/N]") -notin 'y','yes') { return }
    }
    if ($Operation -eq 'update' -and !(Get-Value $BackupPath $Target)) {
        throw "No installer backup for $Target. Use install first."
    }

    $temp = $null
    try {
        if (!$LocalFile) {
            $source = $Target
            if ($Sources[$Target]) { $source = $Sources[$Target] }
            $path = "$source/install.reg"
            $temp = [IO.Path]::GetTempFileName()
            Invoke-WebRequest -Uri "$BaseUrl/$path" -OutFile $temp -UseBasicParsing -ErrorAction Stop
            if ($BaseUrl -ceq $DefaultUrl -and (Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne $PolicyHashes[$path]) {
                throw "Checksum mismatch for $path"
            }
            $LocalFile = $temp
        }
        $records = @(Read-Policy $Target $LocalFile)
        if ($Operation -eq 'update') {
            Update-Policy $Target $records
            return
        }
        foreach ($row in $records) {
            $row.Original = Get-Value $row.Path $row.Name
            if (Test-EqualValue $row.Original $row.Applied) { $status = 'MATCH' }
            elseif ($null -eq $row.Original) { $status = 'MISSING' }
            else { $status = 'CONFLICT' }
            if ($Operation -eq 'dry-run') {
                $status = @{MATCH='KEEP'; MISSING='ADD'; CONFLICT='CHANGE'}[$status]
            }
            Write-Host "$status $($row.Path)\$($row.Name) -> $($row.Applied.Data)"
        }
        if ($Operation -ne 'install') { return }
        # Save before the first write. A partial installation can be restored offline.
        Save-Backup $Target $records
        foreach ($row in $records) {
            Set-Value $row.Path $row.Name $row.Applied
        }
        Write-Host "Installed $Target. Restart your browser."
    } finally {
        if ($temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
    }
}

if ($BaseUrl -cne $DefaultUrl -and (Read-Host "Custom source $BaseUrl bypasses checksums. Trust it? [y/N]") -notin 'y','yes') { return }
if ($Browser) {
    Invoke-BrowserPolicy $Browser $Action $PolicyFile
    return
}
if ($PolicyFile -or $PSBoundParameters.ContainsKey('Action')) { throw 'Specify -Browser' }
$targets = @($Roots.Keys)
while ($true) {
    Write-Host 'Just the Browser | Audit and preview are read-only. Run as administrator to install, update or restore.'
    for ($i = 0; $i -lt $targets.Count; $i++) { Write-Host "[$($i+1)] $($targets[$i])" }
    $choice = Read-Host 'Choose a browser or press Enter to exit'
    if (!$choice) { break }
    $number = 0
    if (![int]::TryParse($choice, [ref]$number) -or $number -lt 1 -or $number -gt $targets.Count) { continue }
    $operation = Read-Host 'audit (default), dry-run, install, update, restore'
    if (!$operation) { $operation = 'audit' }
    if ($operation -notin 'audit','dry-run','install','update','restore') { continue }
    try { Invoke-BrowserPolicy $targets[$number-1] $operation }
    catch { Write-Warning $_.Exception.Message }
}
