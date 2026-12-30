---
layout: layout.njk
title: Brave Browser configuration
permalink: "brave/index.html"
---

### Do you need this with Brave Origin?

Usually you can skip this profile. [Brave Origin](https://brave.com/blog/brave-origin/) covers eight of the seventeen default settings below. The standalone app omits Leo, News, Rewards, Talk, Wallet, usage pings, P3A and Web Discovery. With the in-app upgrade, check the switches under Settings → Brave Origin.

The other nine policies target DNS, default browser prompts, local AI model downloads, DevTools AI and the data reporting inherited from Chromium. These are separate controls, and support varies by build. This profile targets regular Brave. If you need one setting, check the policy list in your browser and apply only that setting manually. Applying the entire profile can lock preferences across users.

You can check which policies are applied in Brave Browser by navigating to the `brave://policy/` page.

### Windows installation

1. Open the [registry file for installation](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/brave/install.reg) and save it (`Ctrl+S`) anywhere on your computer.
2. In the File Explorer, right-click the file and select Open with > Registry Editor.
3. Follow the prompts to install the registry keys to the Windows Registry.
4. Restart Brave.

To remove the custom configuration, follow the same steps with the [registry file for uninstallation](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/brave/uninstall.reg). This removes the policy values named in the installation file, including any that have since been changed. It leaves unrelated values and subkeys in place. Export existing policies before installing if you need to restore earlier values.

### macOS installation

1. Open the [configuration file](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/brave/brave.mobileconfig) and save it (`Command+S`) anywhere on your computer.
2. In the Finder, open the configuration file you downloaded. You should see a prompt that the profile is ready for review.
3. Open the System Settings application (Apple menu > System Settings) and navigate to General > Device Management. If you are on macOS 12 Monterey or an older version, the application is called System Preferences, and you need to open the Profiles section.
4. Double-click on the 'Brave Browser settings' configuration, then click the Install button and follow the prompts.

To remove the custom configuration, open the Device Management settings (or Profiles pane) again, select the 'Brave Browser settings' configuration, and then click the remove (-) button.

### Before changing Linux policies

If you used the script, use its removal option to restore any `.jtb-backup` file. For manual setup, back up existing files before copying and only delete files you installed yourself.

### Linux installation for system package

1. Open the [configuration file](https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453/brave/managed_policies.json) and save it (`Ctrl+S`) anywhere on your computer. Make sure the file is called "managed_policies.json" (without the quotes).
2. Open a new Terminal window in the directory where the file is located. For example, if it's in your Downloads folder, open a Terminal and run `cd ~/Downloads` to switch to the Downloads directory.
3. Back up any existing file with the same name before copying. Create the managed policies directory with this command:
```shell
sudo mkdir -p /etc/brave/policies/managed
```
4. Copy the file to the new folder with this command:
```shell
sudo cp ./managed_policies.json /etc/brave/policies/managed
```
5. Restart the browser.

To remove the custom configuration, delete the `managed_policies.json` file from the managed policies directory and restart the browser. You can do that with this command:
```shell
sudo rm /etc/brave/policies/managed/managed_policies.json
```

### Browser settings

These are the policy settings in the Just the Browser configuration file.

| Feature | Information |
| ------- | ----------- |
| GenAILocalFoundationalModelSettings | Prevents the local AI model from being downloaded. |
| BuiltInDnsClientEnabled | Forces Brave to use the host operating system's DNS client instead of the built-in DNS client. This has no effect when using DNS-over-HTTPS. |
| DefaultBrowserSettingEnabled | Prevents Brave from checking if it's the default browser and showing notifications about it. |
| DevToolsGenAiSettings | Turns off debugging in the Dev Tools powered by generative AI models. |
| BraveWalletDisabled | Disables Wallet, web3, and decentralized DNS settings and functionality. |
| BraveAIChatEnabled | Turns off the AI chat features. |
| BraveLocalAIEnabled | Hides local AI features such as semantic history search, and stops their models from being downloaded. |
| BraveNewsDisabled | Turns off suggested news articles from Brave. |
| BraveP3AEnabled | Controls whether the browser sends anonymous usage data to Brave. |
| BraveRewardsDisabled | Turns off the Brave Rewards program where users earn BAT tokens. |
| BraveStatsPingEnabled | A lightweight signal used to count active daily/monthly users. Disabling this stops the browser from announcing its presence to Brave's update servers. |
| BraveTalkDisabled | Disables prompts for [Brave Talk](https://support.brave.app/hc/en-us/articles/4409911973261-How-do-I-use-Brave-Talk) service. It can still be accessed from `talk.brave.com`. |
| BraveVPNDisabled | Turns off the paid Brave VPN feature and its prompts. |
| BraveWebDiscoveryEnabled | Prevents sending "some anonymous data about searches and web page visits made within the Brave Browser" [for Brave Search](https://support.brave.app/hc/en-us/articles/4409406835469-What-is-the-Web-Discovery-Project). |
| DnsOverHttpsMode | Keeps [DNS-over-HTTPS](https://github.com/KenShinNguyen/just-the-browser/blob/main/index.md#does-this-disable-dns-over-https) in automatic mode. Without this setting, Brave turns it off when any policy is installed. The browser locks this setting. |
| MetricsReportingEnabled | Turns off usage statistics and crash reports. |
| UrlKeyedAnonymizedDataCollectionEnabled | Stops Brave from sending the addresses of pages you visit to improve searches and browsing. |
| FeedbackSurveysEnabled | Turns off in-browser surveys. |
| DomainReliabilityAllowed | Stops Brave from sending connection reliability reports for Google sites. |

The `strict` preset adds these settings. They are not part of the default profile because they can break websites or remove useful features. See the [preset guide](https://github.com/KenShinNguyen/just-the-browser/blob/main/chromium/README.md).

| Feature | Information |
| ------- | ----------- |
| BlockThirdPartyCookies | Blocks third-party cookies. Some sign-in and embedded content can stop working. |
| SearchSuggestEnabled | Stops sending what you type in the address bar for search suggestions. |
| SpellCheckServiceEnabled | Turns off the online spell check. Local spell check still works. |
| WebRtcIPHandling | Limits WebRTC to the default public interface, so websites cannot see local IP addresses. This can affect some calls. |
| DefaultBraveHttpsUpgradeSetting | Requires HTTPS and shows a warning before opening sites without it. The browser locks this setting. |
| NetworkPredictionOptions | Turns off DNS prefetching, preconnection and page preloading. This can slow page loads. Also part of `privacy`. |

### Documentation

- [Brave Group Policy list](https://support.brave.app/hc/en-us/articles/360039248271-Group-Policy)
- [Chrome Enterprise policy list](https://chromeenterprise.google/policies/)
- [Chromium Documentation for Administrators](https://www.chromium.org/administrators/linux-quick-start/)