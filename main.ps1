#Requires -RunAsAdministrator
#Requires -Version 4.0

# Allow alternate base URL as first command-line argument, for testing and development
Param([string]$BaseUrl)

$DefaultUrl = "https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/950e4dd84fcac594fea2cfcf00fff4df60a66d8d"
if (-not $BaseUrl) { $BaseUrl = $DefaultUrl }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# BEGIN policy hashes
$PolicyHashes = @{
    'brave/install.reg' = '6612172f93fa241069c8a182e9220fd376026a91df97d460e04d47b33df16d09'
    'brave/uninstall.reg' = 'd37b5486f6d7f84ca28c8bbdcc30f1abefcac9549b5a24bb37f4c4558b9b3f35'
    'chrome/install.reg' = 'd25b3106b0fd53fe9e674bcadba61c9a4fed6dd5654bba58477a62a03546d720'
    'chrome/uninstall.reg' = 'f214d7eac9df96f5d32c976dd46827613944195d836ee8aefe77b302d71f560b'
    'edge/install.reg' = '96749b919882267e6f5afdc5230f9d833e9db423eddea0153e101bb11cf141dc'
    'edge/uninstall.reg' = '6d342020fcb81c182c638f9c436ab81ec61c449232291706799d86441f609b49'
    'firefox/install.reg' = '940f60a65338505dd018a74c12f8bc500e1844b7d99c738df64aadd249fc5032'
    'firefox/uninstall.reg' = '5515dadc647dcbfd6c33914ecf1da8521ab250dcca6c12e53f653cdda3d1ba5c'
}
# END policy hashes

$OS = Get-CimInstance Win32_OperatingSystem
# Render initial interface for all pages
function Show-Header {
    Clear-Host
    Write-Host "`nJust the Browser ($($OS.Caption) Build $($OS.BuildNumber))`n========`n"
}

function Invoke-BrowserPolicy {
    Param(
        [ValidateSet('brave', 'chrome', 'edge', 'firefox')][string]$Browser,
        [ValidateSet('install', 'uninstall')][string]$Action
    )
    Show-Header
    if ($Action -eq 'uninstall') {
        Write-Host "The listed $Browser policy values will be removed even if you have changed them."
        if ((Read-Host "Remove these settings? [y/N]") -notin @('y', 'yes')) { return }
    } elseif ($Browser -eq 'brave') {
        Write-Host "Brave Origin covers most of these settings. This profile also changes DNS and default browser policies."
        if ((Read-Host "Apply the full Brave policy set? [y/N]") -notin @('y', 'yes')) { return }
    }

    $path = "$Browser/$Action.reg"
    $file = $null
    try {
        $file = [IO.Path]::GetTempFileName()
        Invoke-WebRequest -Uri "$BaseUrl/$path" -OutFile $file -UseBasicParsing -ErrorAction Stop
        if ($BaseUrl -ceq $DefaultUrl) {
            $digest = (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash
            if ($digest -ne $PolicyHashes[$path]) { throw "Checksum mismatch for $path." }
        }
        # Windows reg.exe expects a .reg extension.
        Move-Item -LiteralPath $file -Destination "$file.reg" -ErrorAction Stop
        $file = "$file.reg"
        $process = Start-Process -FilePath "$env:SystemRoot\System32\reg.exe" -ArgumentList @('import', ('"{0}"' -f $file)) -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop
        if ($process.ExitCode -ne 0) { throw "reg.exe reported exit code $($process.ExitCode). Check your active policies." }
        Write-Host "Completed $Browser policy $Action. Restart your browser."
        if ($Browser -eq 'firefox') {
            Write-Host "Any existing Firefox distribution\policies.json was preserved. Review it if settings conflict."
        }
    } catch {
        Write-Warning "Could not complete $Browser policy $Action. $_"
    } finally {
        if ($file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
    }
    Read-Host "Press Enter/Return to continue" | Out-Null
}

# Main menu selection
function Show-Menu {
    # Create list for menu options
    $options = New-Object System.Collections.Generic.List[psobject]
    # Google Chrome without settings applied
    $options.Add(@{
            Label  = "Google Chrome: Update settings"
            Action = { Invoke-BrowserPolicy 'chrome' 'install' }
        })
    # Google Chrome with settings applied
    if (Test-Path "HKLM:\SOFTWARE\Policies\Google\Chrome") {
        $GoogleChromeCheck = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Google\Chrome" -ErrorAction SilentlyContinue).AIModeSettings
        if ($null -ne $GoogleChromeCheck) {
            $options.Add(@{
                    Label  = "Google Chrome: Remove settings"
                    Action = { Invoke-BrowserPolicy 'chrome' 'uninstall' }
                })
        }
    }
    # Microsoft Edge without settings applied
    $options.Add(@{
            Label  = "Microsoft Edge: Update settings"
            Action = { Invoke-BrowserPolicy 'edge' 'install' }
        })
    # Microsoft Edge with settings applied
    if (Test-Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge") {
        $MicrosoftEdgeCheck = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -ErrorAction SilentlyContinue).HideFirstRunExperience
        if ($null -ne $MicrosoftEdgeCheck) {
            $options.Add(@{
                    Label  = "Microsoft Edge: Remove settings"
                    Action = { Invoke-BrowserPolicy 'edge' 'uninstall' }
                })
        }
    }
    # Brave without settings applied
    $options.Add(@{
            Label  = "Brave: Update settings"
            Action = { Invoke-BrowserPolicy 'brave' 'install' }
        })
    # Brave with settings applied
    if (Test-Path "HKLM:\SOFTWARE\Policies\BraveSoftware\Brave") {
        $BraveCheck = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\BraveSoftware\Brave" -ErrorAction SilentlyContinue).BraveAIChatEnabled
        if ($null -ne $BraveCheck) {
            $options.Add(@{
                    Label  = "Brave: Remove settings"
                    Action = { Invoke-BrowserPolicy 'brave' 'uninstall' }
                })
        }
    }
    # Value-level removal can leave an empty FirefoxHome key behind.
    $FirefoxHome = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Mozilla\Firefox\FirefoxHome" -ErrorAction SilentlyContinue
    $HasFirefoxPolicies = $null -ne $FirefoxHome.SponsoredStories
    if ((Test-Path "HKLM:\SOFTWARE\Mozilla\Mozilla Firefox") -or $HasFirefoxPolicies) {
        $options.Add(@{
            Label = "Mozilla Firefox: Update settings"
            Action = { Invoke-BrowserPolicy 'firefox' 'install' }
        })
        if ($HasFirefoxPolicies) {
            $options.Add(@{
                Label = "Mozilla Firefox: Remove settings"
                Action = { Invoke-BrowserPolicy 'firefox' 'uninstall' }
            })
        }
    }
    # Exit option
    $options.Add(@{
            Label = "Exit"
            Action = $null
        })
    # Show main menu
    Show-Header
    Write-Host "Select an option by typing the number, then pressing Return/Enter on your keyboard to confirm.`n`nYou will need to restart your browser for changes to take effect.`n"
    for ($i = 0; $i -lt $options.Count; $i++) {
        Write-Host "[$($i + 1)] $($options[$i].Label)"
    }
    $selection = Read-Host "`n#"
    if ($null -eq $selection) { return $false }
    # Process menu selections
    $number = 0
    if ([int]::TryParse($selection, [ref]$number) -and $number -ge 1 -and $number -le $options.Count) {
        $index = $number - 1
        if ($index -eq $options.Count - 1) { return $false }
        & $options[$index].Action
    }
    return $true
}

if ($BaseUrl -cne $DefaultUrl -and (Read-Host "Custom source $BaseUrl bypasses release checksums. Trust it? [y/N]") -notin @("y", "yes")) {
    return
}
while (Show-Menu) { }
