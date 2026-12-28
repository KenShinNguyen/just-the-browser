#Requires -RunAsAdministrator
#Requires -Version 4.0

# Allow alternate base URL as first command-line argument, for testing and development
Param(
    [string]$BaseUrl = "https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/950e4dd84fcac594fea2cfcf00fff4df60a66d8d"
)

# GitHub requires TLS v1.2, but it's not enabled by default in PowerShell v5.0 and older releases
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12

# Remove Uninstall shortcuts in Windows Installed Apps (Add or Remove Programs) list if present
# A Windows bug was causing performance issues: https://github.com/corbindavenport/just-the-browser/issues/58#issuecomment-6043949704
if (Test-Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserChrome") {
    Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserChrome"
}
if (Test-Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserEdge") {
    Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserEdge"
}
if (Test-Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserFirefox") {
    Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserFirefox"
}
if (Test-Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserBrave") {
    Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserBrave"
}

$OS = Get-CimInstance Win32_OperatingSystem
$MicrosoftEdgeInstallRegistry = "$BaseUrl/edge/install.reg"
$MicrosoftEdgeUninstallRegistry = "$BaseUrl/edge/uninstall.reg"
$GoogleChromeInstallRegistry = "$BaseUrl/chrome/install.reg"
$GoogleChromeUninstallRegistry = "$BaseUrl/chrome/uninstall.reg"
$FirefoxInstallRegistry = "$BaseUrl/firefox/install.reg"
$FirefoxUninstallRegistry = "$BaseUrl/firefox/uninstall.reg"
$BraveInstallRegistry = "$BaseUrl/brave/install.reg"
$BraveUninstallRegistry = "$BaseUrl/brave/uninstall.reg"

# Render initial interface for all pages
function Show-Header {
    Clear-Host
    Write-Host "`nJust the Browser ($($OS.Caption) Build $($OS.BuildNumber))`n========`n"
}

# Remove Firefox JSON file if it exists, so it does not conflict with registry entries
# Previous versions of Just the Browser used the JSON method
function Uninstall-FirefoxJSON {
    Param(
        [Parameter(Position = 0, Mandatory = $true)]
        [String]$InstallPath
    )
    if (Test-Path "$InstallPath\distribution\policies.json") {
        Write-Host "Previous Firefox policies.json file found, deleting..."
        Remove-Item -Path "$InstallPath\distribution\policies.json" -Force
    }
}

# Install Google Chrome settings
function Install-Chrome {
    Show-Header
    Write-Host "Downloading registry file, please wait..."
    # Download file
    try {
        Invoke-WebRequest $GoogleChromeInstallRegistry -OutFile "$env:LocalAppData\chrome.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $ChromeInstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\chrome.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($ChromeInstall.ExitCode -eq 0) {
        Read-Host -Prompt "Updated Google Chrome settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Install failed! Press Enter/Return to continue" | Out-Null
    }
}

# Remove Google Chrome settings
function Uninstall-Chrome {
    Show-Header
    Write-Host "Downloading registry file, please wait..."
    # Download file
    try {
        Invoke-WebRequest $GoogleChromeUninstallRegistry -OutFile "$env:LocalAppData\chrome.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $ChromeUninstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\chrome.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($ChromeUninstall.ExitCode -eq 0) {
        Read-Host -Prompt "Removed Google Chrome settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Remove failed! Press Enter/Return to continue" | Out-Null
    }
}

# Install Microsoft Edge settings
function Install-Edge {
    Show-Header
    Write-Host "Downloading registry file, please wait..."
    # Download file
    try {
        Invoke-WebRequest $MicrosoftEdgeInstallRegistry -OutFile "$env:LocalAppData\edge.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $EdgeInstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\edge.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($EdgeInstall.ExitCode -eq 0) {
        Read-Host -Prompt "Updated Microsoft Edge settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Install failed! Press Enter/Return to continue" | Out-Null
    }
}

# Remove Microsoft Edge settings
function Uninstall-Edge {
    Show-Header
    Write-Host "Downloading registry file, please wait..."
    # Download file
    try {
        Invoke-WebRequest $MicrosoftEdgeUninstallRegistry -OutFile "$env:LocalAppData\edge.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $EdgeUninstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\edge.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($EdgeUninstall.ExitCode -eq 0) {
        Read-Host -Prompt "Removed Microsoft Edge settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Remove failed! Press Enter/Return to continue" | Out-Null
    }
}

# Install Brave settings
function Install-Brave {
    Show-Header
    Write-Host "Brave Origin already covers most of these settings. This also changes DNS and default browser policies."
    if ((Read-Host "Apply the full Brave policy set? [y/N]") -notin @("y", "yes")) {
        return
    }
    Write-Host "Downloading registry file, please wait..."
    # Download file
    try {
        Invoke-WebRequest $BraveInstallRegistry -OutFile "$env:LocalAppData\brave.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $BraveInstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\brave.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($BraveInstall.ExitCode -eq 0) {
        Read-Host -Prompt "Updated Brave settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Install failed! Press Enter/Return to continue" | Out-Null
    }
}

# Remove Brave settings
function Uninstall-Brave {
    Show-Header
    Write-Host "Downloading registry file, please wait..."
    # Download file
    try {
        Invoke-WebRequest $BraveUninstallRegistry -OutFile "$env:LocalAppData\brave.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $BraveUninstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\brave.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($BraveUninstall.ExitCode -eq 0) {
        Read-Host -Prompt "Removed Brave settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Remove failed! Press Enter/Return to continue" | Out-Null
    }
}

# Install Firefox settings
function Install-Firefox {
    Param(
        [Parameter(Position = 0)]
        [String]$InstallPath
    )
    Show-Header
    # Delete old JSON configuration if the Firefox registry path was found, and if the JSON file exists
    if ($InstallPath) {
        Uninstall-FirefoxJSON "$InstallPath"
    }
    # Download file
    Write-Host "Downloading registry file, please wait..."
    try {
        Invoke-WebRequest $FirefoxInstallRegistry -OutFile "$env:LocalAppData\firefox.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $FirefoxInstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\firefox.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($FirefoxInstall.ExitCode -eq 0) {
        Read-Host -Prompt "Updated Mozilla Firefox settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Install failed! Press Enter/Return to continue" | Out-Null
    }
}

# Remove Firefox settings
function Uninstall-Firefox {
    Param(
        [Parameter(Position = 0)]
        [String]$InstallPath
    )
    Show-Header
    # Delete old JSON configuration if the Firefox registry path was found, and if the JSON file exists
    if ($InstallPath) {
        Uninstall-FirefoxJSON "$InstallPath"
    }
    # Download file
    try {
        Invoke-WebRequest $FirefoxUninstallRegistry -OutFile "$env:LocalAppData\firefox.reg"
    }
    catch {
        Read-Host -Prompt "Download failed! Press Enter/Return to continue" | Out-Null
        Return
    }
    # Install file
    $FirefoxUninstall = Start-Process "reg.exe" -ArgumentList "import `"$env:LocalAppData\firefox.reg`"" -WindowStyle Hidden -Wait -PassThru
    if ($FirefoxUninstall.ExitCode -eq 0) {
        Read-Host -Prompt "Removed Mozilla Firefox settings. Press Enter/Return to continue" | Out-Null
    }
    else {
        Read-Host -Prompt "Remove failed! Press Enter/Return to continue" | Out-Null
    }
}


# Main menu selection
function Show-Menu {
    # Create list for menu options
    $options = New-Object System.Collections.Generic.List[psobject]
    # Google Chrome without settings applied
    $options.Add(@{
            Label  = "Google Chrome: Update settings"
            Action = { Install-Chrome }
        })
    # Google Chrome with settings applied
    if (Test-Path "HKLM:\SOFTWARE\Policies\Google\Chrome") {
        $GoogleChromeCheck = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Google\Chrome" -ErrorAction SilentlyContinue).AIModeSettings
        if ($null -ne $GoogleChromeCheck) {
            $options.Add(@{
                    Label  = "Google Chrome: Remove settings"
                    Action = { Uninstall-Chrome }
                })
        }
    }
    # Microsoft Edge without settings applied
    $options.Add(@{
            Label  = "Microsoft Edge: Update settings"
            Action = { Install-Edge }
        })
    # Microsoft Edge with settings applied
    if (Test-Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge") {
        $MicrosoftEdgeCheck = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -ErrorAction SilentlyContinue).HideFirstRunExperience
        if ($null -ne $MicrosoftEdgeCheck) {
            $options.Add(@{
                    Label  = "Microsoft Edge: Remove settings"
                    Action = { Uninstall-Edge }
                })
        }
    }
    # Brave without settings applied
    $options.Add(@{
            Label  = "Brave: Update settings"
            Action = { Install-Brave }
        })
    # Brave with settings applied
    if (Test-Path "HKLM:\SOFTWARE\Policies\BraveSoftware\Brave") {
        $BraveCheck = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\BraveSoftware\Brave" -ErrorAction SilentlyContinue).BraveAIChatEnabled
        if ($null -ne $BraveCheck) {
            $options.Add(@{
                    Label  = "Brave: Remove settings"
                    Action = { Uninstall-Brave }
                })
        }
    }
    # Value-level removal can leave an empty FirefoxHome key behind.
    $FirefoxHome = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Mozilla\Firefox\FirefoxHome" -ErrorAction SilentlyContinue
    $HasFirefoxPolicies = $null -ne $FirefoxHome.SponsoredStories
    # Mozilla Firefox
    if (Test-Path "HKLM:\SOFTWARE\Mozilla\Mozilla Firefox") {
        # Find the current version installed, like: 147.0.1 (AArch64 en-US)
        $FirefoxVersion = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Mozilla\Mozilla Firefox" -ErrorAction SilentlyContinue).CurrentVersion
        # Find the registry values for the specified version
        if (Test-Path "HKLM:\SOFTWARE\Mozilla\Mozilla Firefox\$FirefoxVersion\Main") {
            # Finds the installation path, like: C:\Program Files\Mozilla Firefox
            $FirefoxPath = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Mozilla\Mozilla Firefox\$FirefoxVersion\Main" -ErrorAction SilentlyContinue)."Install Directory"
            # Firefox without settings alreay applied
            $options.Add(@{
                    Label  = "Mozilla Firefox: Update settings"
                    Action = { Install-Firefox "$FirefoxPath" }
                })
            # Firefox with settings already applied
            # This script previously used the JSON file for Firefox, so that must be checked in addition to the registry method
            if ((Test-Path "$FirefoxPath\distribution\policies.json") -or ($HasFirefoxPolicies)) {
                $options.Add(@{
                        Label  = "Mozilla Firefox: Remove settings"
                        Action = { Uninstall-Firefox "$FirefoxPath" }
                    })
            }
        }
        else {
            $options.Add(@{
                    Label  = "Mozilla Firefox: Update settings"
                    Action = { Install-Firefox }
                })
            if ($HasFirefoxPolicies) {
                $options.Add(@{
                        Label  = "Mozilla Firefox: Remove settings"
                        Action = { Uninstall-Firefox }
                    })
            }
        }
    }
    # Exit option
    $options.Add(@{
            Label = "Exit"
            Action = { Start-Process "https://justthebrowser.com/support/"; exit }
        })
    # Show main menu
    Show-Header
    Write-Host "Select an option by typing the number, then pressing Return/Enter on your keyboard to confirm.`n`nYou will need to restart your browser for changes to take effect.`n"
    for ($i = 0; $i -lt $options.Count; $i++) {
        Write-Host "[$($i + 1)] $($options[$i].Label)"
    }
    $selection = Read-Host "`n#"
    # Process menu selections
    $number = 0
    if ([int]::TryParse($selection, [ref]$number) -and $number -ge 1 -and $number -le $options.Count) {
        $index = $number - 1
        & $options[$index].Action
    }
}

while ($true) {
    Show-Menu
}
