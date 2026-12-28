#Requires -Version 4.0

# Allow alternate base URL as first command-line argument, for testing and development
Param(
    [string]$BaseUrl,
    [ValidateSet('brave','chrome','chromium','edge','firefox')][string]$Browser,
    [ValidateSet('audit','dry-run','install','restore')][string]$Action = 'audit',
    [string]$PolicyFile
)

$DefaultUrl = "https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/da2666895a89e767bb50918edcfeea31c216f2cd"
if (-not $BaseUrl) { $BaseUrl = $DefaultUrl }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# BEGIN policy hashes
$PolicyHashes = @{
    'brave/install.reg' = '85939d5595d90f038e69bf8453717b15328e38512a3e18c8691c7f0bc1f4d1f1'
    'brave/uninstall.reg' = 'e0ed6e533014872ff5c1ba8338d18e43a34cb5a55e393c24fa52fb5441f70143'
    'chrome/install.reg' = 'e59a3989b4cd514e8d0bdd08068853dc7ff3a924384250089d0d180835e7900b'
    'chrome/uninstall.reg' = 'ee4064e279cfa065d81f1bfb55cd5237732d2afc8ae84f4ce8cfd606844a6dc8'
    'chromium/install.reg' = 'aa981c4b4f7cb2523104f490180a91dd6c4c0e735bfc8f860d4f93c843294bde'
    'chromium/uninstall.reg' = '4bbc384c239a3c8e020950fecbad9b6d1387ad76cc682f090457a586ab58e718'
    'edge/install.reg' = 'bae2aa12ed0956a85225b9c63104c9f75c11f2e2bb256e40d89140976e2f78da'
    'edge/uninstall.reg' = 'e9c1546b87dee9320f5cf2f28a4e00a4fccf3eeb445b11b076403d3d24aa4314'
    'firefox/install.reg' = '312fb6194cc3864673662cb73854184d81e20cd9f4ad01c6b3da8b36fe4c13e7'
    'firefox/uninstall.reg' = 'd1a881768b19c781ae3a810051b2b8c267088d2a63df020966c1402cc27da389'
}
# END policy hashes

# BEGIN registry settings
$Roots = [ordered]@{
    chrome = 'Google\Chrome'
    chromium = 'Chromium'
    edge = 'Microsoft\Edge'
    brave = 'BraveSoftware\Brave'
    firefox = 'Mozilla\Firefox'
}
$BackupPath = 'SOFTWARE\JustTheBrowser\Backups'
# END registry settings
$ErrorActionPreference = 'Stop'
$Hive = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')

function Read-Policy {
    param($Target, $File)
    $root = 'SOFTWARE\Policies\' + $Roots[$Target]
    $prefix = '[HKEY_LOCAL_MACHINE\' + $root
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

function Restore-Policy {
    param($Target)
    $snapshot = Get-Value $BackupPath $Target
    if (!$snapshot) { throw 'No installer backup. Untracked settings were preserved.' }
    $records = @((ConvertFrom-Json -InputObject $snapshot.Data))
    if (!$records.Count) { throw 'Empty backup' }
    # Validate the complete snapshot before restoring any value.
    foreach ($row in $records) {
        $root = 'SOFTWARE\Policies\' + $Roots[$Target]
        if ($row.Path -notmatch ('^' + [regex]::Escape($root) + '(\\[\w.-]+)*$')) {
            throw 'Unexpected backup path'
        }
        $current = Get-Value $row.Path $row.Name
        if (!(Test-EqualValue $current $row.Applied) -and !(Test-EqualValue $current $row.Original)) {
            throw "Changed since install: $($row.Name). Review it before restoring. Backup retained."
        }
    }
    foreach ($row in $records) {
        Set-Value $row.Path $row.Name $row.Original
    }
    Set-Value $BackupPath $Target $null
    Write-Host "Restored $Target policy values."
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
            throw "An original backup exists for $Target. Restore it before switching or updating profiles."
        }
        if ($Target -eq 'brave') { Write-Host 'Brave Origin already covers most Brave features.' }
        if ((Read-Host "Back up and apply $Target settings? [y/N]") -notin 'y','yes') { return }
    }

    $temp = $null
    try {
        if (!$LocalFile) {
            $path = "$Target/install.reg"
            $temp = [IO.Path]::GetTempFileName()
            Invoke-WebRequest -Uri "$BaseUrl/$path" -OutFile $temp -UseBasicParsing -ErrorAction Stop
            if ($BaseUrl -ceq $DefaultUrl -and (Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne $PolicyHashes[$path]) {
                throw "Checksum mismatch for $path"
            }
            $LocalFile = $temp
        }
        $records = @(Read-Policy $Target $LocalFile)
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
        $snapshot = ConvertTo-Json -InputObject $records -Depth 6 -Compress
        Set-Value $BackupPath $Target @{Kind='String'; Data=$snapshot}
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
    Write-Host 'Just the Browser | Audit and preview are read-only. Run as administrator to install or restore.'
    for ($i = 0; $i -lt $targets.Count; $i++) { Write-Host "[$($i+1)] $($targets[$i])" }
    $choice = Read-Host 'Choose a browser or press Enter to exit'
    if (!$choice) { break }
    $number = 0
    if (![int]::TryParse($choice, [ref]$number) -or $number -lt 1 -or $number -gt $targets.Count) { continue }
    $operation = Read-Host 'audit (default), dry-run, install, restore'
    if (!$operation) { $operation = 'audit' }
    if ($operation -notin 'audit','dry-run','install','restore') { continue }
    try { Invoke-BrowserPolicy $targets[$number-1] $operation }
    catch { Write-Warning $_.Exception.Message }
}
