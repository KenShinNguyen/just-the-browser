---
layout: layout.njk
title: Shared Chromium policy guide
permalink: "chromium/index.html"
---

## Shared Chromium policies

Choose `chromium` for upstream Chromium, or as a starting point for any desktop fork that supports Chromium enterprise policies. For Chrome, Edge or Brave use `chrome`, `edge` or `brave` with `--shared` to keep the browser's own destination and omit vendor settings. Firefox has its own catalog. The Chromium target contains no Brave, Google service or Microsoft service controls.

Different browsers can ignore a policy or use a different location. Confirm which settings the browser accepts on its policy page after restarting, usually `chrome://policy`, `edge://policy` or `brave://policy`. Look for unknown, ignored or overridden entries. A matching file alone does not establish browser support.

| Preset | Shared behavior |
| --- | --- |
| `minimal` | Suppress the default browser check with `DefaultBrowserSettingEnabled`. Vendor profiles can also hide promotions and extra features. |
| `privacy` | Set [NetworkPredictionOptions](https://chromium.googlesource.com/chromium/src/+/main/components/policy/resources/templates/policy_definitions/Miscellaneous/NetworkPredictionOptions.yaml) to 2 to disable network prediction. This can slow page loads. Turn off usage reports, URL-keyed data collection, surveys and domain reliability reports, except on Edge, which uses `DiagnosticData=0`. |
| `no-ai` | Restrict local model downloads and DevTools AI where supported. Edge skips the Chromium DevTools setting. Vendor profiles include their own AI controls. |
| `custom` | Select one or more top-level policy names with repeated `--key`. A nested Firefox policy includes its entire group. |
| `full` | Default profile with everything except `strict`, including `BuiltInDnsClientEnabled=false`. Network prediction is part of `full` only for Chromium. Other targets can add it via privacy, strict or custom. |
| `strict` | Everything in `full` and `privacy`. Also block third-party cookies and turn off search suggestions and online spell check, limit WebRTC to the public interface, use Strict tracking protection in Edge and Firefox, and require HTTPS with a warning page in Chrome, Brave and Firefox. This can break some websites. |

Browsers turn DNS-over-HTTPS off when any policy is present. Every preset except `custom` therefore sets `DnsOverHttpsMode=automatic`, or `DNSOverHTTPS` in Firefox. With `custom`, add that key yourself. The tool prints a reminder when it is missing.

### Read-only audit and preview

Use Python 3.9+ in a checkout of the [fork](https://github.com/KenShinNguyen/just-the-browser). No third-party packages are needed.

```sh
python3 jtb.py audit chromium
python3 jtb.py audit brave --shared --preset privacy
python3 jtb.py dry-run chrome --preset no-ai
python3 jtb.py audit chromium --current browser-policies.json --strict
python3 jtb.py dry-run chromium --current /path/to/managed --preset custom --key DefaultBrowserSettingEnabled
```

Audit reports matching, missing or conflicting values. Dry-run previews additions and changes for selected keys. It does not simulate whole-file replacement, platform precedence, cloud policy delivery or browser behavior. Any disagreement across sources is reported. Use `--strict` for a nonzero exit status on differences.

The tool reads HKLM and HKCU on Windows, managed preferences on macOS, or known managed policy locations on Linux. For Flatpak, Edge on Linux or nonstandard locations, use `--current` with a managed JSON file, a directory of JSON files, a plist, a mobileconfig or a Chromium policy export. Repeat for multiple sources. Only the listed keys are compared. The Windows PowerShell menu separately supports auditing the machine registry.

### Export and apply

```sh
python3 jtb.py export chromium --preset minimal --out selected
python3 jtb.py export chrome --preset strict --out chrome-strict
python3 jtb.py export edge --shared --preset no-ai --out edge-ai
python3 jtb.py export brave --preset custom --key BraveNewsDisabled --key BraveAIChatEnabled --out brave-selected
```

Each export creates a new folder and refuses to overwrite one. Review the files first. Use the same target for export and installation.

- **Windows** — Preview with `.\main.ps1 -Browser chromium -Action dry-run -PolicyFile .\selected\install.reg`. In an elevated PowerShell window, change `dry-run` to `install` to back up and apply, or to `update` if you already installed another profile. Restore with `.\main.ps1 -Browser chromium -Action restore`. Manual .reg imports bypass the backup. The standalone uninstall file deletes the listed values even if they previously existed.
- **Linux** — Run `bash main.sh --install chromium selected/managed_policies.json`. For Chromium Flatpak use `chromium-flatpak`. For Firefox use `firefox` or `firefox-flatpak` with `policies.json`. Run `bash main.sh` and choose Remove settings to restore. Chromium system packages use both distribution paths under [the managed policy directories](https://www.chromium.org/administrators/linux-quick-start/). Each file is replaced as a whole. Backups and confirmations are per file.
- **macOS** — Open `selected/chromium.mobileconfig` and review the profile in System Settings → General → Device Management. To undo it, remove the profile there. A matching profile identifier can replace an earlier version. Keep a copy before installing.

### Other Chromium forks

Check the vendor's documentation for the actual destination. For example, replace the placeholders below with the documented registry subkey under `HKLM\SOFTWARE\Policies` and macOS bundle ID.

```sh
python3 jtb.py export chromium --preset no-ai --registry 'Vendor\Browser' --bundle 'com.vendor.browser' --out fork-ai
```

For Linux the JSON is portable. Use the fork's documented managed folder. On Windows and macOS, only use the exported files after confirming the identifiers. The built-in installer restricts writes to known destinations. For an unknown Windows destination, export a Registry backup first. Do not apply a Chromium profile to browsers that lack enterprise policy support.
