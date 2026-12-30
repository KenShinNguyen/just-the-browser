# Installs, checks and restores the settings in a real Floorp. This installs a browser and
# changes real policy keys, so it only runs on a disposable CI machine.
$ErrorActionPreference = 'Stop'
if (!$env:CI) { throw 'Only run this on a disposable CI machine' }
$ProgressPreference = 'SilentlyContinue'
$setup = Join-Path $env:RUNNER_TEMP 'floorp.exe'
Invoke-WebRequest -UseBasicParsing -OutFile $setup `
    -Uri 'https://github.com/Floorp-Projects/Floorp/releases/latest/download/floorp-windows-x86_64.installer.exe'
$signature = Get-AuthenticodeSignature $setup
if ($signature.Status -ne 'Valid') { throw "Floorp installer signature: $($signature.Status)" }
Start-Process $setup -ArgumentList '/S' -Wait
$browser = Get-ChildItem $env:ProgramFiles -Directory -Filter '*Floorp*' |
    Get-ChildItem -Filter 'floorp.exe' | Select-Object -First 1 -ExpandProperty FullName
if (!$browser) { throw 'Floorp was not installed' }

function global:Read-Host { return 'yes' }
function Assert-Active($Policies) {
    node tests/floorp.cjs $browser $Policies
    if ($LASTEXITCODE) { throw "Unexpected policies in Floorp, wanted $Policies" }
}
Assert-Active none
# The Firefox key must not affect Floorp, or a separate target would be pointless.
./main.ps1 -Browser firefox -Action install -PolicyFile firefox/install.reg
Assert-Active none
./main.ps1 -Browser firefox -Action restore
./main.ps1 -Browser floorp -Action install -PolicyFile firefox/install.reg
Assert-Active firefox/policies.json
./main.ps1 -Browser floorp -Action restore
Assert-Active none
