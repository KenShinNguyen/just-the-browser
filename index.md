---
layout: layout.njk
title: Just the Browser
permalink: "index.html"
---

Just the Browser helps you remove AI features, telemetry data reporting, sponsored content, product integrations, and other annoyances from desktop web browsers. The goal is to give you "just the browser" and nothing else, using hidden settings in web browsers intended for companies and other organizations.

This project includes configuration files for popular web browsers, documentation for installing and modifying them, and easy installation scripts. See [this fork](https://github.com/KenShinNguyen/just-the-browser) and [the upstream project](https://github.com/corbindavenport/just-the-browser).

<img alt="Just the Browser script on Windows and Mac" src="media/screen.png" />

## Get started

**Using Chromium or a Chromium fork?** Start with the [shared profile and offline audit](https://github.com/KenShinNguyen/just-the-browser/blob/main/chromium/README.md). Choose your browser's own target when available. Use `--shared` to leave out vendor features.

```sh
python3 jtb.py audit chromium
python3 jtb.py dry-run chrome --shared --preset no-ai
python3 jtb.py export chromium --preset privacy --out my-profile
```

Run these commands from a downloaded checkout with Python 3.9 or later. The audit and preview only read settings. Export creates files for review. Available presets include `minimal`, `privacy`, `no-ai`, `custom`, `full` and `strict`. The installers use `full`. [Compare the presets](https://github.com/KenShinNguyen/just-the-browser/blob/main/chromium/README.md) before choosing `strict`, which can break some websites.

**Already using Brave Origin?** You can usually skip the Brave profile. [Compare the settings](/brave/) before installing. You can configure other browsers separately.

**Before installing**, back up any existing browser policies. Directly importing a Windows registry file bypasses automatic backup. Use the PowerShell installer for reversible changes. Avoid running the installer on a managed device.

The installers verify downloaded policies against SHA-256 checksums embedded in the scripts. Review the scripts before running them. This check does not authenticate the scripts themselves.

- **Linux and Flatpak** — The script asks before saving an existing file with the `.jtb-backup` suffix. It records the installed and original checksums in `.jtb-state` so updates preserve the first backup. Removal checks both files before restoring. Keep these files together. Older untracked installations require manual review.
- **Windows** — Use `audit` or `dry-run` without elevation. Run `install`, `update` and `restore` as administrator. The script records previous values and types under `HKLM\SOFTWARE\JustTheBrowser\Backups`. Use `update` to move an existing installation to the current settings. It lists the changes first and keeps the values from before the first installation, so `restore` still brings those back. Both stop if a setting was changed by hand. If an update is interrupted, run it again or restore. Unsupported value types are preserved and installation stops.
- **Windows and macOS** — The installer leaves any Firefox `distribution/policies.json` in place. Check older files for conflicting settings.
- **Brave** — Press Enter at the confirmation prompt to skip the full profile.
- **Floorp** — Windows only. The script applies the Firefox settings to Floorp's own registry key. Check them at `about:policies` in Floorp.

The setup script can install the configuration files in a few clicks. You can also follow the manual guides for [Google Chrome](/chrome), [Microsoft Edge](/edge), [Firefox](/firefox), and [Brave](/brave). If you don't like running scripts with administrator/root access, or the script does not work, use the guides instead.

**Windows:** Search for "Windows PowerShell" in the Start Menu, right-click it, and select the "Run as administrator" option. Next, copy the below command, paste it into the window (`Ctrl+V`), and press the Enter/Return key:
```
& ([scriptblock]::Create((irm -UseBasicParsing "https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/main/main.ps1")))
```
If you are on older versions of Windows, you may need to run this command first:
```
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
```

**Mac and Linux:** Search for the Terminal in your applications list and open it. Next, copy the below command, paste it into the window (`Ctrl+V` or `Cmd+V`), and press the Enter/Return key:

```
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/main/main.sh)"
```

## Subscribe to updates

You can subscribe to the upstream RSS/Atom releases feed to know when there are important changes to the configuration files, documentation, and scripts:

```
https://github.com/corbindavenport/just-the-browser/releases.atom
```

This feed can be used with [Feedly](https://feedly.com/i/subscription/feed%2Fhttps%3A%2F%2Fgithub.com%2Fcorbindavenport%2Fjust-the-browser%2Freleases.atom), [Inoreader](https://www.inoreader.com/?add_feed=https://github.com/corbindavenport/just-the-browser/releases.atom), [The Old Reader](https://theoldreader.com/feeds/subscribe?url=https://github.com/corbindavenport/just-the-browser/releases.atom), [Feedbin](https://feedbin.me/?subscribe=https://github.com/corbindavenport/just-the-browser/releases.atom), or any other reader tool. You can also subscribe to new releases with your GitHub account by clicking the Watch button on [the repository](https://github.com/corbindavenport/just-the-browser), then selecting Custom > New releases.

## Questions and answers

Got a question? Check here first, and if you still need help, [create an issue on GitHub](https://github.com/corbindavenport/just-the-browser/issues) or [join the Discord](https://discord.com/invite/tqJDRsmQVn).

### Why is CompatTelRunner.exe constantly running?

There is [a bug in Windows](https://github.com/corbindavenport/just-the-browser/issues/58#issuecomment-6043949704) that causes a CPU loop when Just the Browser's uninstall shortcuts are present in the "Installed apps" section of the Windows settings. The current installation script and registry files do not include those shortcuts.

The current installers leave legacy shortcuts alone. Remove old entries manually only if present.

You can also delete the shortcuts with these commands in a PowerShell window with Administrator Privileges:

```powershell
Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserChrome"
Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserEdge"
Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserFirefox"
Remove-Item -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\JustTheBrowserBrave"
```

### What features or settings are changed?

Just the Browser aims to remove the following functionality from popular web browsers:

- **Most AI features**: Features that use generative AI models, either on-device or in the cloud, like Copilot in Microsoft Edge or tab group suggestions in Firefox. The main exception is [page translation in Firefox](https://support.mozilla.org/en-US/kb/website-translation). 
- **Shopping features:** Price tracking, coupon codes, [loan integrations](https://www.windowscentral.com/edge-integrating-buy-now-pay-later-predatory-and-disappointing), etc.
- **Sponsored or third-party content:** Suggested articles on the New Tab Page, sponsored site suggestions, etc.
- **Default browser reminders:** Pop-ups or other prompts that ask you to change the default web browser.
- **Crypto or "Web3" features:** Cryptocurrency wallets and related features.
- **Feature recommendations:** Pop-ups or other prompts asking you to try out features.
- **First-run experiences and data import prompts:** Browser welcome screens and their related prompts to import data automatically from other web browsers.
- **Telemetry:** Data collection by web browsers. Crash reporting is left enabled if the browser (such as Firefox) supports it as a separate option.
- **Startup boost:** Features that allow web browsers to start with the operating system without explicit permission.

The exact list of features modified for each browser can be found on the pages for [Google Chrome](/chrome), [Microsoft Edge](/edge), [Firefox](/firefox), and [Brave](/brave).

### Can I change or remove the settings?

Yes. The browser guides include steps for removing the configurations, and the automated script can also do it. The browser guides explain each setting, so you can add, remove, or modify the files before you install them.

### How do I know the settings are applied?

You can open `about:policies` in Firefox and Floorp or `chrome://policy` in Chrome, Edge, and Brave to see a list of active group policy settings.

### Which web browsers are supported?

Just the Browser has configuration files and setup scripts for Google Chrome, Microsoft Edge, Mozilla Firefox, and Brave. The Windows script also supports Floorp. Chromium builds on Linux are also supported. [Edge on Linux](https://github.com/corbindavenport/just-the-browser/issues/1) is not currently supported.

### Which operating systems are supported?

The setup script for Windows works in Windows 8.1, Windows 10, and Windows 11. The setup script for macOS and Linux works on any system with Bash and cURL installed, which includes all modern macOS releases and most Linux distributions.

If the setup script doesn't work on your system, try the manual installation methods.

### Does this also remove AI features from Google Search and other websites?

No. These changes only affect the browser software. You can try using the [&udm=14 workaround](https://udm14.com/) for Google Search, [Just the Links](https://www.eff.org/pages/just-links) from the EFF for Google and Bing, or [Stevo's AI Blocklist](https://github.com/Stevoisiak/Stevos-AI-Blocklist/) for hiding AI features on many websites.

### Can I install this on my phone or tablet?

Not yet. See the issues for [Android support](https://github.com/corbindavenport/just-the-browser/issues/4) and [iOS/iPadOS support](https://github.com/corbindavenport/just-the-browser/issues/5).

### Is this modifying the web browser?

No. Just the Browser uses [group policies](https://en.wikipedia.org/wiki/Group_Policy) that are fully supported by web browsers, usually intended for IT departments in companies or other large organizations. No applications or executable files are modified in any way.

### Do the settings stay applied?

Yes, as long as the web browsers continue to support the settings used in the configuration files. Web browsers occasionally add, remove, or replace the settings options, so if the custom configuration breaks, try installing the latest available version.

### Does this install ad blockers?

No. If you want one, try [uBlock Origin](https://github.com/gorhill/uBlock) or [uBlock Origin Lite](https://github.com/uBlockOrigin/uBOL-home).

### Does this disable DNS-over-HTTPS?

No. Browsers turn DNS-over-HTTPS off when they find any enterprise policy, so these profiles set it explicitly.

- **Chrome, Chromium, Edge and Brave** use `DnsOverHttpsMode=automatic`. The browser uses DNS-over-HTTPS when your DNS provider supports it, and otherwise falls back to regular DNS. The browser locks this setting while the profile is installed. A provider you chose earlier is still used, but with fallback to regular DNS. To require DNS-over-HTTPS, set `DnsOverHttpsMode` to `secure` and add `DnsOverHttpsTemplates` with your provider's address.
- **Firefox** turns DNS-over-HTTPS on with its default provider, usually Cloudflare, and falls back to regular DNS. This also applies in countries where Firefox leaves it off by default. You can change the provider or turn it off in `about:preferences#privacy`. A choice you already made there is kept.

Regular DNS queries in Chrome, Edge and Brave still use the operating system's DNS client.

### Does this disable DNS-over-TLS?

Google Chrome, Mozilla Firefox, and Microsoft Edge do not support DNS-over-TLS at all.

### Why does my browser say it's managed by an organization?

The group policy settings used by Just the Browser are intended for PCs managed by companies and other large organizations. Browsers like Microsoft Edge and Firefox will display a message like "Your browser is being managed by your organization" to explain why some settings are disabled.

### Why not just use an alternative web browser?

You can do that! However, switching to alternative web browsers like Vivaldi, SeaMonkey, Waterfox, or LibreWolf comes with plenty of friction. Moving your bookmarks, saved logins, and extensions can be a hassle in itself. They are also not always available on the same platforms, and they can lag behind mainstream browsers in security updates and engine upgrades. Just the Browser aims to make mainstream web browsers more tolerable, while still retaining their existing benefits.
