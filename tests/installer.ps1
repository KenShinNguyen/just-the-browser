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
function Read-Host($Prompt) {
    if ($Prompt -notmatch "\b($($Roots.Keys -join '|'))\b") { throw "Prompt does not name the browser: $Prompt" }
    return $script:answer
}
function Get-Fixture($Target) {
    if ($Target -eq 'floorp') { return 'firefox/install.reg' }
    return "$Target/install.reg"
}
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
        $first = @(Read-Policy $target (Get-Fixture $target))[0]
        if (!"$($first.Path)\".StartsWith("$key\")) { throw "$target writes to $($first.Path)" }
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
        foreach ($row in Read-Policy $target (Get-Fixture $target)) {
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
        foreach ($row in @(Read-Policy $target (Get-Fixture $target)) | Select-Object -Skip 1) {
            if (Get-Value $row.Path $row.Name) { throw 'Unrestored value' }
        }
    }

    # Update an older profile: one setting is new, one has another value, one is gone.
    $root = 'SOFTWARE\Policies\' + $Roots['chrome']
    $source = @(Get-Content ./chrome/install.reg)
    $names = @($source | Where-Object { $_ -like '"*' } | ForEach-Object { $_.Split('"')[1] })
    $added, $changed, $kept = $names[0..2]
    $older = Join-Path ([IO.Path]::GetTempPath()) "jtb-$([guid]::NewGuid()).reg"
    @($source | Where-Object { $_ -notlike "`"$added`"=*" } | ForEach-Object {
        if ($_ -like "`"$changed`"=*") { "`"$changed`"=`"older`"" } else { $_ }
    }) + '"RetiredNew"=dword:00000001' + '"RetiredOld"=dword:00000001' | Set-Content $older -Encoding ASCII
    $original = @{Kind='DWord'; Data=7}
    $wanted = @{}
    foreach ($row in Read-Policy chrome ./chrome/install.reg) { $wanted[$row.Name] = $row.Applied }
    $wanted['RetiredOld'] = $original
    function Assert-Values($Expected, $Step) {
        foreach ($name in $names + 'RetiredNew' + 'RetiredOld') {
            if (!(Test-EqualValue $Expected[$name] (Get-Value $root $name))) { throw "Wrong value for $name after $Step" }
        }
    }
    try { Invoke-BrowserPolicy chrome update; throw 'Updated without a backup' }
    catch { if ($_.Exception.Message -notlike 'No installer backup*') { throw } }
    Set-Value $root $added $null
    foreach ($name in $changed, $kept, 'RetiredOld') { Set-Value $root $name $original }
    $before = @{$changed=$original; $kept=$original; RetiredOld=$original}

    # Stop after every possible number of writes, then repeat the update or restore.
    $setValue = ${function:Set-Value}
    $script:writes = -1
    function Set-Value($Path, $Name, $Value) {
        if ($script:writes -eq 0) { throw 'Interrupted' }
        $script:writes--
        & $setValue $Path $Name $Value
    }
    $total = 0
    while ($true) {
        $done = $false
        foreach ($next in 'update','restore') {
            Invoke-BrowserPolicy chrome install $older 6>$null
            $script:writes = $total
            try { Invoke-BrowserPolicy chrome update 6>$null; $done = $true }
            catch { if ($_.Exception.Message -ne 'Interrupted') { throw } }
            $script:writes = -1
            if ($next -eq 'update') {
                Invoke-BrowserPolicy chrome update 6>$null
                Assert-Values $wanted "update stopped at $total"
                if ((Get-Value $BackupPath chrome).Data -match 'Previous|Retired') { throw 'Unfinished backup record' }
                $script:writes = 0
                Invoke-BrowserPolicy chrome update 6>$null
                $script:writes = -1
            }
            Invoke-BrowserPolicy chrome restore 6>$null
            Assert-Values $before "$next and restore, stopped at $total"
        }
        if ($done) { break }
        $total++
    }
    if ($total -lt 5) { throw 'Too few interruptions tested' }
    Write-Host "$total interrupted updates repaired and restored"

    # Refuse to overwrite a manual change, and change nothing after a refusal or cancellation.
    Invoke-BrowserPolicy chrome install $older 6>$null
    $script:writes = 0
    $script:answer = 'no'
    Invoke-BrowserPolicy chrome update
    $script:writes = -1
    Set-Value $root 'RetiredNew' @{Kind='DWord'; Data=5}
    $script:writes = 0
    $script:answer = 'yes'
    try { Invoke-BrowserPolicy chrome update; throw 'Overwrote a manual change' }
    catch { if ($_.Exception.Message -notlike 'Changed since install: RetiredNew*') { throw } }
    $script:writes = -1
    Remove-Item -LiteralPath $older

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
