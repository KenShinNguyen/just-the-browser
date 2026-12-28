# Parse the complete script, then run only the installer functions with local fixtures.
$ErrorActionPreference = 'Stop'
$source = Get-Content -LiteralPath ./main.ps1 -Raw
$script = [scriptblock]::Create($source)
$scriptBlockType = [System.Management.Automation.Language.FunctionDefinitionAst]
foreach ($func in $script.Ast.FindAll({ param($n) $n -is $scriptBlockType }, $false)) {
    . ([scriptblock]::Create($func.Extent.Text))
}
$hashes = [regex]::Match($source, '(?s)# BEGIN policy hashes(.*?)# END policy hashes')
. ([scriptblock]::Create($hashes.Groups[1].Value))
$DefaultUrl = $BaseUrl = 'fixtures'
$script:answer = ''
$script:corrupt = $false
$script:imports = 0
$script:downloads = 0
$script:files = @()
function Show-Header {}
function Read-Host { return $script:answer }
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing)
    $script:downloads++
    $script:files += $OutFile
    if ($script:corrupt) { Set-Content $OutFile 'truncated'; return }
    Copy-Item -LiteralPath $Uri.Substring(9) -Destination $OutFile
}
function Start-Process {
    param($FilePath, $ArgumentList, $WindowStyle, [switch]$Wait, [switch]$PassThru)
    $file = $ArgumentList[1].Trim('"')
    if ($ArgumentList[0] -ne 'import' -or !(Test-Path -LiteralPath $file)) { throw 'Bad import' }
    $script:imports++
    return @{ ExitCode = 0 }
}
Invoke-BrowserPolicy brave install
Invoke-BrowserPolicy firefox uninstall
if ($script:downloads) { throw 'Cancellation should not download files' }
$script:answer = 'yes'
foreach ($browser in 'brave', 'chrome', 'edge', 'firefox') {
    Invoke-BrowserPolicy $browser install
    Invoke-BrowserPolicy $browser uninstall
}
if ($script:imports -ne 8) { throw 'Expected all eight imports' }
$script:corrupt = $true
Invoke-BrowserPolicy brave install
if ($script:imports -ne 8 -or $script:downloads -ne 9) { throw 'Checksum check failed' }
foreach ($file in $script:files) {
    if ((Test-Path $file) -or (Test-Path "$file.reg")) { throw 'Temporary file leaked' }
}
Write-Host 'PowerShell checks passed'
