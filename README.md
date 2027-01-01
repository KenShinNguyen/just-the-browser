# Just the Browser

Just the Browser helps you remove AI features, telemetry data reporting, sponsored content, product integrations, and other annoyances from desktop web browsers. The goal is to give you "just the browser" and nothing else, using hidden settings in web browsers intended for companies and other organizations.

This project includes configuration files for popular web browsers, documentation for installing and modifying them, and easy installation scripts.

![Screenshot of setup utility on Windows and macOS](media/screen.png)

## Install script

**Using Chromium or a Chromium fork?** Start with the [shared profile and offline audit](chromium/README.md). Choose your browser's own target when available. Use `--shared` to leave out vendor features.

```sh
python3 jtb.py audit chromium
python3 jtb.py dry-run chrome --shared --preset no-ai
python3 jtb.py export chromium --preset privacy --out my-profile
```

Run these commands from a downloaded checkout with Python 3.9 or later. The audit and preview only read settings. Export creates files for review. Available presets include `minimal`, `privacy`, `no-ai`, `custom`, `full` and `strict`. The installers use `full`. [Compare the presets](chromium/README.md) before choosing `strict`, which can break some websites.

**Already using Brave Origin?** You can usually skip the Brave profile. [Compare the settings](brave/README.md) before installing. You can configure other browsers separately.

**Before installing**, back up any existing browser policies. Directly importing a Windows registry file bypasses automatic backup. Use the PowerShell installer for reversible changes. Avoid running the installer on a managed device.

The installers verify downloaded policies against SHA-256 checksums embedded in the scripts. Review the scripts before running them. This check does not authenticate the scripts themselves.

- **Linux and Flatpak** — The script asks before saving an existing file with the `.jtb-backup` suffix. It records the installed and original checksums in `.jtb-state` so updates preserve the first backup. Removal checks both files before restoring. Keep these files together. For Chromium browsers they are in the `policies` folder, one level above `managed`, because the browser reads every file inside `managed`. The next update or removal moves files left there by earlier releases. If an installation or removal is interrupted, run it again. The script finishes or undoes the earlier change, and stops if the files were edited since. Older untracked installations can require manual review.
- **Windows** — Use `audit` or `dry-run` without elevation. Run `install`, `update` and `restore` as administrator. The script records previous values and types under `HKLM\SOFTWARE\JustTheBrowser\Backups`. Use `update` to move an existing installation to the current settings. It lists the changes first and keeps the values from before the first installation, so `restore` still brings those back. Both stop if a setting was changed by hand. If an update is interrupted, run it again or restore. Unsupported value types are preserved and installation stops.
- **Windows and macOS** — The installer leaves any Firefox `distribution/policies.json` in place. Check older files for conflicting settings.
- **Brave** — Press Enter at the confirmation prompt to skip the full profile.
- **Floorp** — Windows only. The script applies the Firefox settings to Floorp's own registry key. Check them at `about:policies` in Floorp.

The setup script can install the configuration files in a few clicks. You can also follow the manual guides for [Google Chrome](chrome/README.md), [Microsoft Edge](edge/README.md), [Firefox](firefox/README.md), and [Brave](brave/README.md). If you don't like running scripts with administrator/root access, or the script does not work, use the guides instead.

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


## Documentation and config files

See the [Google Chrome](chrome/README.md), [Microsoft Edge](edge/README.md), [Mozilla Firefox](firefox/README.md), and [Brave](brave/README.md) documentation pages for manual installation instructions, and explanations for each setting. The browser directories also contain the configuration files, which are either JSON files, [Windows Registry .reg](https://en.wikipedia.org/wiki/Windows_Registry#.REG_files) files for Windows, or [Profile Manager .mobileconfig](https://support.apple.com/guide/profile-manager/distribute-profiles-manually-pmdbd71ebc9/mac) files for macOS.

## Maintaining this fork

Run these checks from the repository root. The installer tests use temporary files, a disposable HKCU subtree on Windows, and simulated browser actions.

```sh
npm test
python3 jtb.py generate --check
python3 -m unittest discover -s tests
python3 tests/platforms.py
bash tests/installer.sh  # Linux
bash tests/recovery.sh   # Linux
pwsh -NoProfile -File tests/installer.ps1
```

CI also runs `tests/browser.cjs`, which loads each preset in a real Chrome and Brave on Linux, and in a real Edge on Windows. It fails if the browser rejects a setting or turns DNS-over-HTTPS off. The Edge check installs, updates and restores real policies with `main.ps1`, so only run `tests/edge.ps1` on a disposable machine. `tests/floorp.ps1` installs the latest Floorp on Windows and checks that it applies the Firefox settings.

Use `npm start` to preview the website.

The installer scripts and manual downloads use a fixed configuration commit from this fork. Edit policy values in `policies/catalog.json` and macOS metadata in `policies/profiles.json`. Run `python3 jtb.py generate`, commit the generated files, run `npm run refresh:hashes`, then update the raw configuration URLs in both installers and the browser guides to that commit. Keep that commit reachable when merging. The quick-start commands use the scripts on `main`.

The [upstream workflow](.github/workflows/upstream.yml) checks corbindavenport/main every Monday at 04:17 UTC and supports manual runs. The run fails and lists the commits in its summary when upstream has changes that are not merged here. It never changes the repository. Port the changes into the catalog, rerun generation, and merge upstream with a merge commit. A squash merge would keep the check failing.

## Website

This repository also includes the static site generator for [justthebrowser.com](https://justthebrowser.com/), built with [Eleventy](https://www.11ty.dev/) and [Simple.css](https://simplecss.org/). The icons are from [Bootstrap Icons](https://icons.getbootstrap.com/).

With Node.js and NPM installed, you can test the site like this:

```shell
npm ci --ignore-scripts
npm start
```

The build copies Simple.css from its npm package, so visitors do not contact a CDN. The `eleventy_build.yml` GitHub Action checks that the site builds. This fork does not publish it.

## Subscribe to updates

You can subscribe to the upstream RSS/Atom releases feed to know when the configuration files, documentation, and scripts are updated:

```
https://github.com/corbindavenport/just-the-browser/releases.atom
```

This feed can be used with [Feedly](https://feedly.com/i/subscription/feed%2Fhttps%3A%2F%2Fgithub.com%2Fcorbindavenport%2Fjust-the-browser%2Freleases.atom), [Inoreader](https://www.inoreader.com/?add_feed=https://github.com/corbindavenport/just-the-browser/releases.atom), [The Old Reader](https://theoldreader.com/feeds/subscribe?url=https://github.com/corbindavenport/just-the-browser/releases.atom), [Feedbin](https://feedbin.me/?subscribe=https://github.com/corbindavenport/just-the-browser/releases.atom), or any other reader tool. You can also subscribe to new releases with your GitHub account by clicking the Watch button at the top of the page, then selecting Custom > New releases.