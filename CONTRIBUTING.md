# Contributing to Just the Browser

Do you want to help improve Just the Browser? Here's what you need to know.

### Configuration changes

**New configuration settings should be discussed in an issue on GitHub first.** Everyone's definition of bloatware and privacy is different, and Just the Browser aims more for sensible defaults rather than a fully locked-down experience. Pull requests or other requests to turn of Google Safe Browsing, search engine auto-complete suggestions, or other similar functionality will not be considered. 

If you are contributing updates to the browser configuration settings, your changes should be synchronized across the configuration files for all platforms. In the browser's directory (e.g. `chrome` or `firefox`):

1. Edit `policies/catalog.json`. Reserve the common layer for shared Chromium policies and keep vendor keys in their own section. When you remove a setting, add its name to `retired`, so `uninstall.reg` still removes it for people who already have it.
2. Run `python3 jtb.py generate` to produce registry files, managed JSON and macOS profiles. Keep profile identity metadata in `policies/profiles.json`.
3. Update the browser guide and test the relevant presets.

Follow the [fork maintenance steps](README.md#maintaining-this-fork) to update the pinned revision, refresh checksums and test the change.

### Working on the scripts

The Windows script is a **PowerShell v5.0** script, so it can run out of the box on Windows 8.1, Windows 10, and Windows 11.

If you are working on the script, please ensure you are not using PowerShell features or syntax from later versions, such as PowerShell 7/PowerShell Core.

The Linux and macOS script is a Bash script. The baseline testing environment is the **Bash v3.2** shell bundled with macOS.

### Testing with another branch or repository

You can run the scripts with a different base URL with a command-line argument. Here's how to do it on macOS/Linux:

```bash
./main.sh "https://raw.githubusercontent.com/corbindavenport/just-the-browser/newbranch"
```

Here's how to do it on Windows:

```powershell
./main.ps1 -BaseUrl "https://raw.githubusercontent.com/corbindavenport/just-the-browser/newbranch"
```

The alternative base URL bypasses the embedded checksums. Both installers require confirmation. Only use a trusted test source. The URL should **not** have an ending forward slash (/).