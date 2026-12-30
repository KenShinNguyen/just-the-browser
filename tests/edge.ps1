# Installs, checks and restores every preset in a real Edge. This changes real policy keys,
# so it only runs on a disposable CI machine.
$ErrorActionPreference = 'Stop'
if (!$env:CI) { throw 'Only run this on a disposable CI machine' }
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
$key = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
$before = (Get-Item $key -ErrorAction SilentlyContinue).Property -join ','
function global:Read-Host { return 'yes' }
$failed = $false
foreach ($preset in 'full','strict','minimal','privacy','no-ai') {
    $out = Join-Path $env:RUNNER_TEMP "edge-$preset"
    python jtb.py export edge --preset $preset --out $out
    if ($LASTEXITCODE) { throw "Could not export $preset" }
    # Edge has no Linux profile, so write the expected values separately.
    python -c "import json, jtb, sys; json.dump(jtb.select('edge', sys.argv[1]), open(sys.argv[2], 'w'))" $preset "$out\expected.json"
    if ($LASTEXITCODE) { throw "Could not list $preset" }
    ./main.ps1 -Browser edge -Action install -PolicyFile "$out\install.reg"
    node tests/browser.cjs $edge "$out\expected.json"
    if ($LASTEXITCODE) { $failed = $true }
    ./main.ps1 -Browser edge -Action restore
    $after = (Get-Item $key -ErrorAction SilentlyContinue).Property -join ','
    if ($after -ne $before) { throw "Restore left settings behind: $after" }
}
if ($failed) { throw 'Edge rejected at least one preset' }
