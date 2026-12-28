# On Windows use an isolated, disposable HKCU subtree, never real policy keys.
$ErrorActionPreference = 'Stop'
$source = Get-Content -LiteralPath ./main.ps1 -Raw
$script = [scriptblock]::Create($source)
$functionType = [System.Management.Automation.Language.FunctionDefinitionAst]
foreach ($func in $script.Ast.FindAll({param($n) $n -is $functionType}, $false)) {
    . ([scriptblock]::Create($func.Extent.Text))
}
foreach ($block in 'policy hashes', 'registry settings') {
    $code = [regex]::Match($source, "(?s)# BEGIN $block(.*?)# END $block")
    . ([scriptblock]::Create($code.Groups[1].Value))
}
$DefaultUrl = $BaseUrl = 'fixtures'
$script:answer = ''
$script:corrupt = $false
$script:downloads = 0
$script:files = @()
function Read-Host { return $script:answer }
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing)
    $script:downloads++
    $script:files += $OutFile
    if ($script:corrupt) { Set-Content $OutFile 'truncated'; return }
    Copy-Item -LiteralPath $Uri.Substring(9) -Destination $OutFile
}

if ($env:OS -eq 'Windows_NT') {
    $testKey = 'Software\JTBTests-' + [guid]::NewGuid().ToString()
    $Hive = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($testKey)
} else {
    $values = @{}
    function Get-Value($Path, $Name) { return $values["$Path\$Name"] }
    function Set-Value($Path, $Name, $Value) { $values["$Path\$Name"] = $Value }
}
try {
    Invoke-BrowserPolicy brave install
    if ($script:downloads) { throw 'Cancellation should not download files' }
    $script:answer = 'yes'
    foreach ($target in $Roots.Keys) {
        $key = 'SOFTWARE\Policies\' + $Roots[$target]
        $first = @(Read-Policy $target "$target/install.reg")[0]
        $old = @{Kind='String'; Data='original'}
        Set-Value $key 'Unrelated' $old
        Set-Value $first.Path $first.Name $old
        foreach ($mode in 'audit','dry-run') {
            Invoke-BrowserPolicy $target $mode
            if ((Get-Value $BackupPath $target) -or !(Test-EqualValue $old (Get-Value $first.Path $first.Name))) {
                throw 'Read-only operation changed registry'
            }
        }
        Invoke-BrowserPolicy $target install
        foreach ($row in Read-Policy $target "$target/install.reg") {
            if (!(Test-EqualValue $row.Applied (Get-Value $row.Path $row.Name))) { throw "Missing $($row.Name)" }
        }
        Set-Value $first.Path $first.Name @{Kind='String'; Data='modified'}
        try { Restore-Policy $target; throw 'Expected restore refusal' }
        catch { if ($_.Exception.Message -notlike 'Changed since install*') { throw } }
        Set-Value $first.Path $first.Name $first.Applied
        Invoke-BrowserPolicy $target restore
        if (Get-Value $BackupPath $target) { throw 'Backup leaked' }
        if (!(Test-EqualValue $old (Get-Value $key 'Unrelated'))) { throw 'Unrelated data changed' }
        if (!(Test-EqualValue $old (Get-Value $first.Path $first.Name))) { throw 'Original missing' }
        foreach ($row in @(Read-Policy $target "$target/install.reg") | Select-Object -Skip 1) {
            if (Get-Value $row.Path $row.Name) { throw 'Unrestored value' }
        }
    }
    $script:corrupt = $true
    try { Invoke-BrowserPolicy brave install; throw 'Accepted corrupt data' }
    catch { if ($_.Exception.Message -notlike 'Checksum mismatch*') { throw } }
    foreach ($file in $script:files) {
        if (Test-Path $file) { throw 'Temporary file leaked' }
    }
    Write-Host 'PowerShell checks passed'
} finally {
    if ($env:OS -eq 'Windows_NT') {
        $Hive.Dispose()
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($testKey)
    }
}
