---
layout: layout.njk
title: Mozilla Firefox configuration
permalink: "firefox/index.html"
---

Firefox features can be configured using Group Policy templates on Windows, Intune on Windows, configuration profiles on macOS, or with a custom `policies.json` file. This project uses the JSON file method on Linux, Windows Registry settings on Windows, and a Profile Manager file on macOS.

You can check which policies are applied in Firefox by navigating to the `about:policies` page.

### Windows installation

1. Open the [registry file for installation](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/firefox/install.reg) and save it (`Ctrl+S`) anywhere on your computer.
2. In the File Explorer, right-click the file and select Open with > Registry Editor.
3. Follow the prompts to install the registry keys to the Windows Registry.
4. Restart Firefox.

To remove the custom configuration, follow the same steps with the [registry file for uninstallation](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/firefox/uninstall.reg). This removes the policy values named in the installation file, including any that have since been changed. It leaves unrelated values and subkeys in place. Export existing policies before installing if you need to restore earlier values.

If the custom settings are still active, you may have used the JSON file method for installation. Find your Firefox installation directory, such as `C:\Program Files\Mozilla Firefox`, and check if it contains a "distribution" directory. If you find `policies.json`, check who created it. Back it up and move it out of that directory only if you recognize it as your old installation.

### Windows installation for Floorp

[Floorp](https://floorp.app/) is based on Firefox and supports the same policies, but reads them from `HKLM\SOFTWARE\Policies\Mozilla\Floorp`. The registry files above only change Firefox. Use the [setup script](https://github.com/KenShinNguyen/just-the-browser#install-script) and choose `floorp` instead. To remove the settings, choose `restore`. Floorp already turns off telemetry and studies by default.

### macOS installation

The macOS configuration file applies to all versions of Firefox. This includes Firefox stable, Firefox ESR, Firefox Beta, Firefox Developer Edition, and Firefox Nightly.

1. Open the [configuration file](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/firefox/firefox.mobileconfig) and save it (`Command+S`) anywhere on your computer.
2. In the Finder, open the configuration file you downloaded. You should see a prompt that the profile is ready for review.
3. Open the System Settings application (Apple menu > System Settings) and navigate to General > Device Management. If you are on macOS 12 Monterey or an older version, the application is called System Preferences, and you need to open the Profiles section.
4. Double-click on the 'Mozilla Firefox settings' configuration, then click the Install button and follow the prompts.

To remove the custom configuration, open the Device Management settings (or Profiles pane) again, select the 'Mozilla Firefox settings' configuration, and then click the remove (-) button.

Older installations may use `/Applications/Firefox.app/Contents/Resources/distribution/policies.json`. Inspect it first. Back it up and move it out of the distribution directory only if you recognize it as your old installation. Restart Firefox and check `about:policies` again.

### Before changing Linux policies

If you used the script, use its removal option to restore any `.jtb-backup` file. For manual setup, back up existing files before copying and only delete files you installed yourself.

### Linux installation for Firefox Flatpak

Follow these instructions if you are using the [Firefox Flatpak package](https://flathub.org/en/apps/org.mozilla.firefox).

1. Open the [configuration file](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/firefox/policies.json) and save it (`Ctrl+S`) anywhere on your computer. Make sure the file is called "policies.json" (without the quotes).
2. Open a new Terminal window in the directory where the file is located. For example, if it's in your Downloads folder, open a Terminal and run `cd ~/Downloads` to switch to the Downloads directory.
3. Find your Flatpak architecture and save it as a variable:
```shell
FLATPAK_ARCH=$(flatpak --default-arch)
```
4. Create the managed policies directory:
```shell
mkdir -p "$HOME/.local/share/flatpak/extension/org.mozilla.firefox.systemconfig/$FLATPAK_ARCH/stable/policies"
```
5. Copy the configuration file to the directory:
```shell
cp ./policies.json "$HOME/.local/share/flatpak/extension/org.mozilla.firefox.systemconfig/$FLATPAK_ARCH/stable/policies/"
```
6. Restart the browser.

To remove the custom configuration, delete the `policies.json` file from the managed policies directory and restart the browser. You can do that with these commands:

```shell
FLATPAK_ARCH=$(flatpak --default-arch)
rm "$HOME/.local/share/flatpak/extension/org.mozilla.firefox.systemconfig/$FLATPAK_ARCH/stable/policies/policies.json"
```

### Linux installation for system package

1. Open the [configuration file](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/firefox/policies.json) and save it (`Ctrl+S`) anywhere on your computer. Make sure the file is called "policies.json" (without the quotes).
2. Open a new Terminal window in the directory where the file is located. For example, if it's in your Downloads folder, open a Terminal and run `cd ~/Downloads` to switch to the Downloads directory.
3. Create the Firefox policies directory with this command:
```shell
sudo mkdir -p /etc/firefox/policies/
```
4. Copy the file to the new folder:
```shell
sudo cp ./policies.json /etc/firefox/policies/
```
5. Restart Firefox.

To remove the custom configuration, delete the `policies.json` file from the distribution folder and restart Firefox. You can do that with this command:
```shell
sudo rm /etc/firefox/policies/policies.json
```

### Browser settings

These are the policy settings in the Just the Browser configuration files for Firefox.

Firefox 149 and later uses the `AIControls` setting to configure generative AI features, replacing the `GenerativeAI` setting introduced in Firefox 144 and Firefox ESR 140.4. Both settings are included in Just the Browser's configuration to maintain backwards compatibility.

| Feature | Information |
| ------- | ----------- |
| DisableFirefoxStudies | Prevents Firefox from enrolling in [Studies](https://support.mozilla.org/en-US/kb/shield), which may involve additional analytics reporting. |
| DisableTelemetry | Prevents the upload of telemetry data. As of Firefox 83 and Firefox ESR 78.5, local storage of telemetry data is disabled as well. |
| DontCheckDefaultBrowser | Prevents popup warnings about Firefox not being the default browser. |
| FirefoxHome | Turns off stories, sponsored stories, sponsored top sites, and the weather on the Firefox Home page. |
| AIControls | Turns off most AI controls, including SmartTabGroups, LinkPreviewKeyPoints, SidebarChatbot, and the SmartWindow. PDFAltText and Translations are left enabled. Any of these settings can be enabled again from the `about:preferences#ai` settings. |
| GenerativeAI | The previous version of the AIControls setting for Firefox versions 144-148. |
| SearchEngines | Removes Perplexity AI as a default search engine. |
| IPProtectionAvailable | The built-in Firefox VPN is [normally blocked](https://support.mozilla.org/en-US/kb/built-in-vpn?as=u&utm_source=inproduct#:~:text=Enterprise%20note) when enterprise policies are active. This setting allows it to function again. |
| FirefoxSuggest | Turns off sponsored suggestions in the address bar, and stops Firefox from asking Mozilla for online suggestions as you type. Suggestions from your search engine still work. |
| UserMessaging | Hides the "More from Mozilla" page in the settings. |
| VisualSearchEnabled | Hides the 'Search Image with Google Lens' menu when right-clicking on an image. The menu option is already hidden by default when Google is not the default search engine. |
| DNSOverHTTPS | Turns on [DNS-over-HTTPS](https://github.com/KenShinNguyen/just-the-browser/blob/main/index.md#does-this-disable-dns-over-https) with fallback to regular DNS. Firefox [turns it off](https://wiki.mozilla.org/Security/DNS_Over_HTTPS/Heuristics) when other policies are present without this one. It uses the default provider, usually Cloudflare. You can change or disable it in `about:preferences#privacy`. |

The `strict` preset adds these settings. They are not part of the default profile because they can break websites or remove useful features. See the [preset guide](https://github.com/KenShinNguyen/just-the-browser/blob/main/chromium/README.md).

| Feature | Information |
| ------- | ----------- |
| EnableTrackingProtection | Sets Enhanced Tracking Protection to Strict and locks the category. Requires Firefox 142 or Firefox ESR 140.2. |
| HttpsOnlyMode | Turns on HTTPS-Only Mode. Firefox warns before opening sites without HTTPS. You can still turn it off in the settings. |
| SearchSuggestEnabled | Turns off search suggestions, so Firefox does not send what you type before you search. |

### Documentation

- [Firefox administrator reference](https://firefox-admin-docs.mozilla.org/reference/policies/)
- [Block generative AI features with Firefox AI controls](https://support.mozilla.org/en-US/kb/firefox-ai-controls)
- [Customize Firefox using policies.json](https://support.mozilla.org/en-US/kb/customizing-firefox-using-policiesjson)
- [Firefox policies list (deprecated)](https://mozilla.github.io/policy-templates/)
