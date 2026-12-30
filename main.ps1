#Requires -Version 4.0

# Allow alternate base URL as first command-line argument, for testing and development
Param(
    [string]$BaseUrl,
    [ValidateSet('brave','chrome','chromium','edge','firefox')][string]$Browser,
    [ValidateSet('audit','dry-run','install','restore')][string]$Action = 'audit',
    [string]$PolicyFile
)

$DefaultUrl = "https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/e246955ef1195e0b12004f1cb4bffa55950821f5"
if (-not $BaseUrl) { $BaseUrl = $DefaultUrl }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# BEGIN policy hashes
$PolicyHashes = @{
    'brave/install.reg' = '4e0eb0dc0cf6ba74738b10cf9a7142b8da174580a73a62f7953330fe04034111'
    'brave/uninstall.reg' = 'e80d24ec2f76859bfbfe99b7efc4ba4f31e51f5cd6054c77615d9fadc8dc0b13'
    'chrome/install.reg' = 'b261fc57b8f56580b181b15fff4c55845e13b383c9b9bafad30b6256bfb3eb9e'
    'chrome/uninstall.reg' = 'bc33efd1a16d1f6f8c4ff729ed57b04fb5d69d78e8c56562f22861bba6ec4be3'
    'chromium/install.reg' = 'a48db9c7b4f1b1803675793e4b8cd4a15ea3b19539df0be50f08984a0f1c1dbb'
    'chromium/uninstall.reg' = '37bb6c005b3e6999b401b0027301471be3c59a56584174322038adb57f9febac'
    'edge/install.reg' = '9d2bc789c0dbfd2ea76654cf1f7a152488c548f5d6489b393d387282575ae12a'
    'edge/uninstall.reg' = '282aaa041f9a17b902f602f30bc858eff949cb7160c87e3aaf76eec7e776d010'
    'firefox/install.reg' = '15795d213ee0351fa96c294f3f1af28ccedd0df95a1378bf7fea102c2fa8b034'
    'firefox/uninstall.reg' = 'b8ecbcf0333455467c8f70404dc85cedca473514445d899a798a20d656b24b61'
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
