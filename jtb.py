#!/usr/bin/env python3
"""Offline browser policy compiler and read-only auditor. Requires Python 3.9+."""
import argparse
import copy
import json
import plistlib
import re
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CATALOG = json.loads((ROOT / "policies/catalog.json").read_text(encoding="utf-8"))
PROFILES = json.loads((ROOT / "policies/profiles.json").read_text(encoding="utf-8"))
REGISTRY = {
    "chromium": "Chromium", "chrome": r"Google\Chrome", "edge": r"Microsoft\Edge",
    "brave": r"BraveSoftware\Brave", "firefox": r"Mozilla\Firefox",
}
LINUX = {
    "chromium": ["/etc/chromium/policies/managed", "/etc/chromium-browser/policies/managed"],
    "chrome": ["/etc/opt/chrome/policies/managed"],
    "brave": ["/etc/brave/policies/managed"],
    "firefox": ["/etc/firefox/policies/policies.json"],
}
MODES = ("full", "strict", "minimal", "privacy", "no-ai", "custom")
# Browsers turn DNS-over-HTTPS off when any policy is present, unless one of these is set.
DNS_KEYS = ("DnsOverHttpsMode", "DNSOverHTTPS")


def included(browser, preset, group, key, keys):
    if preset == "custom":
        return key in keys
    if preset == "strict":
        return True
    if preset == "full":
        # Network prediction is opt-in. Preserve existing vendor defaults.
        return group != "strict" and (key != "NetworkPredictionOptions" or browser == "chromium")
    return group in (preset, "dns")


def select(browser, preset, keys=(), shared=False):
    layers = []
    if browser != "firefox":
        layers.append("common")
        if browser != "edge":
            layers.append("non-edge")
    if not shared:
        layers.append(browser)
    if shared and browser == "firefox":
        raise ValueError("Firefox does not use Chromium policies")
    if (preset == "custom") != bool(keys):
        raise ValueError("Use --key one or more times only with --preset custom")
    result = {}
    for layer in layers:
        for group, values in CATALOG[layer].items():
            for key, value in values.items():
                if included(browser, preset, group, key, keys):
                    if key in result:
                        raise ValueError("Duplicate setting: " + key)
                    result[key] = value
    unknown = set(keys).difference(result)
    if unknown or not result:
        raise ValueError("No matching policies or unknown keys: " + ", ".join(sorted(unknown)))
    return result


def flatten(data, prefix=""):
    if isinstance(data, list):
        data = dict(enumerate(data, 1))
    if isinstance(data, dict):
        for key, value in data.items():
            yield from flatten(value, prefix + str(key) + "\\")
    else:
        yield prefix[:-1], data


def reg_file(values, subkey, remove=False):
    if not re.fullmatch(r"[A-Za-z0-9_. -]+(?:\\[A-Za-z0-9_. -]+)*", subkey):
        raise ValueError("Expected a registry subkey relative to SOFTWARE\\Policies")
    sections = {}
    for name, value in flatten(values):
        section, _, key = name.rpartition("\\")
        if not re.fullmatch(r"[\w\\.-]+", name):
            raise ValueError("Invalid registry value name")
        encoded = json.dumps(value) if isinstance(value, str) else f"dword:{int(value):08x}"
        sections.setdefault(section, []).append(f'"{key}"=' + ("-" if remove else encoded))
    lines = ["Windows Registry Editor Version 5.00"]
    for section, entries in sections.items():
        root = "HKEY_LOCAL_MACHINE\\SOFTWARE\\Policies\\" + subkey
        if section:
            root += "\\" + section
        lines.extend(["", "[" + root + "]", *entries])
    return ("\n".join(lines) + "\n").encode()


def mobile(browser, values, bundle=None):
    if browser == "chromium":
        domain = bundle or "org.chromium.Chromium"
        if not re.fullmatch(r"[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)+", domain):
            raise ValueError("Invalid bundle identifier")
        label = (domain if bundle else "Chromium") + " settings"
        identifier = "org.justthebrowser." + domain
        def metadata(kind, suffix):
            name = identifier + suffix
            return dict(PayloadDisplayName=label, PayloadIdentifier=name,
                        PayloadType=kind, PayloadVersion=1,
                        PayloadUUID=str(uuid.uuid5(uuid.NAMESPACE_DNS, name)).upper())
        profile = metadata("Configuration", "")
        profile.update(PayloadScope="User", PayloadContent=[metadata(domain, ".policies")])
    else:
        profile = copy.deepcopy(PROFILES[browser])
    for payload in profile["PayloadContent"]:
        if browser == "firefox":
            payload["EnterprisePoliciesEnabled"] = True
        payload.update(values)
    return profile


def artifacts(browser, values, registry=None, bundle=None):
    key = registry or REGISTRY[browser]
    files = {"install.reg": reg_file(values, key), "uninstall.reg": reg_file(values, key, True),
             browser + ".mobileconfig": plistlib.dumps(mobile(browser, values, bundle), sort_keys=False)}
    if browser != "edge":
        firefox = browser == "firefox"
        data = {"policies": values} if firefox else values
        files["policies.json" if firefox else "managed_policies.json"] = (
            json.dumps(data, indent=2) + "\n").encode()
    return files


def generate(check):
    stale = []
    for browser in REGISTRY:
        values = select(browser, "full")
        files = artifacts(browser, values)
        # Settings from earlier profiles must stay removable for people who imported them.
        retired = dict.fromkeys(CATALOG["retired"].get(browser, ()), 0)
        files["uninstall.reg"] = reg_file({**values, **retired}, REGISTRY[browser], True)
        for name, data in files.items():
            path = ROOT / browser / name
            if check:
                if not path.exists() or path.read_bytes() != data:
                    stale.append(str(path.relative_to(ROOT)))
            else:
                path.parent.mkdir(exist_ok=True)
                path.write_bytes(data)
    if stale:
        raise ValueError("Regenerate stale files: " + ", ".join(stale))


def read_file(path, browser):
    if path.suffix in (".mobileconfig", ".plist"):
        data = plistlib.loads(path.read_bytes())
        if "PayloadContent" in data:
            for payload in data["PayloadContent"]:
                yield path.name + "/" + payload["PayloadType"], payload
            return
    else:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
        if not isinstance(data, dict):
            raise ValueError(f"{path} must contain an object")
        if browser == "firefox":
            data = data.get("policies", data)
        # Chromium's policy page exports an object per policy.
        elif "policyValues" in data:
            data = data["policyValues"]["chrome"]["policies"]
            data = {name: item["value"] for name, item in data.items() if "value" in item}
    yield str(path), data


def current(browser, expected, args):
    if args.current:
        paths = args.current
        for path in paths:
            if not path.exists():
                raise ValueError(f"Missing audit input: {path}")
    elif sys.platform == "win32":
        import winreg
        for label, hive in (("HKLM", winreg.HKEY_LOCAL_MACHINE), ("HKCU", winreg.HKEY_CURRENT_USER)):
            actual = {}
            for name, value in flatten(expected):
                section, _, key = name.rpartition("\\")
                location = "SOFTWARE\\Policies\\" + (args.registry or REGISTRY[browser])
                if section:
                    location += "\\" + section
                try:
                    with winreg.OpenKey(hive, location, 0, winreg.KEY_READ | winreg.KEY_WOW64_64KEY) as node:
                        raw, kind = winreg.QueryValueEx(node, key)
                except FileNotFoundError:
                    continue
                if type(value) is bool and kind == winreg.REG_DWORD and raw in (0, 1):
                    raw = bool(raw)
                if kind != (winreg.REG_SZ if isinstance(value, str) else winreg.REG_DWORD):
                    raw = "<different registry type>"
                actual[name] = raw
            yield label, actual
        return
    elif sys.platform == "darwin":
        domains = mobile(browser, {}, args.bundle)["PayloadContent"]
        folders = [Path("/Library/Managed Preferences"),
                   Path("/Library/Managed Preferences") / Path.home().name,
                   Path.home() / "Library/Managed Preferences"]
        paths = [d / (p["PayloadType"] + ".plist") for p in domains for d in folders]
    else:
        if browser not in LINUX:
            raise ValueError("Provide --current with a policy export for this platform")
        paths = [Path(p) for p in LINUX[browser]]
    for path in paths:
        if path.is_dir():
            for child in sorted(path.glob("*.json")):
                yield from read_file(child, browser)
        elif path.is_file():
            yield from read_file(path, browser)


def report(expected, sources, dry_run):
    snapshots = [(label, dict(flatten(data))) for label, data in sources]
    if not snapshots:
        print("No local policy source found. Browser support and cloud policies are unknown.")
    changed = 0
    for name, wanted in flatten(expected):
        found = [(label, data[name]) for label, data in snapshots if name in data]
        if not found:
            status = "ADD" if dry_run else "MISSING"
        elif any(type(v) is not type(wanted) or v != wanted for _, v in found):
            status = "CHANGE" if dry_run else "CONFLICT"
        else:
            status = "KEEP" if dry_run else "MATCH"
        changed += status not in ("KEEP", "MATCH")
        origins = ", ".join(f"{label}={json.dumps(v)}" for label, v in found)
        print(f"{status:9} {name} -> {json.dumps(wanted)}  {origins}".rstrip())
    print(f"{changed} difference(s). No files or policies changed.")
    return changed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    gen = actions.add_parser("generate", help="maintainer: rebuild all default files")
    gen.add_argument("--check", action="store_true")
    for action in ("audit", "dry-run", "export"):
        cmd = actions.add_parser(action)
        cmd.add_argument("browser", choices=REGISTRY)
        cmd.add_argument("--preset", choices=MODES, default="full")
        cmd.add_argument("--shared", action="store_true", help="exclude vendor policies")
        cmd.add_argument("--key", action="append", default=[], help="custom top-level key, repeatable")
        cmd.add_argument("--registry", help="Chromium fork subkey under SOFTWARE\\Policies")
        cmd.add_argument("--bundle", help="Chromium fork macOS bundle ID")
        if action == "export":
            cmd.add_argument("--out", required=True, type=Path, help="new output directory")
        else:
            cmd.add_argument("--current", type=Path, action="append", help="JSON, folder, plist or profile")
            cmd.add_argument("--strict", action="store_true", help="exit 1 on differences")
    args = parser.parse_args()
    if args.action == "generate":
        generate(args.check)
        return 0
    if (args.registry or args.bundle) and args.browser != "chromium":
        parser.error("Use the chromium target for custom identifiers")
    values = select(args.browser, args.preset, args.key, args.shared)
    if not set(DNS_KEYS).intersection(values):
        name = DNS_KEYS[args.browser == "firefox"]
        print(f"Note: any policy can turn off DNS-over-HTTPS. Add --key {name} to keep it.", file=sys.stderr)
    if args.action == "export":
        files = artifacts(args.browser, values, args.registry, args.bundle)
        args.out.mkdir(parents=True, exist_ok=False)
        for name, data in files.items():
            (args.out / name).write_bytes(data)
        print(f"Exported {len(files)} files to {args.out}. No browser changes.")
        return 0
    differences = report(values, current(args.browser, values, args), args.action == "dry-run")
    return int(args.strict and differences > 0)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, TypeError, plistlib.InvalidFileException) as exc:
        sys.exit(f"Policy error: {exc}")
