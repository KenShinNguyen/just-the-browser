"""Compare macOS payloads and Linux JSON against the Windows registry files."""
import json
import plistlib
from pathlib import Path

ROOTS = {
    "chromium": "Chromium",
    "brave": r"BraveSoftware\Brave",
    "chrome": r"Google\Chrome",
    "edge": r"Microsoft\Edge",
    "firefox": r"Mozilla\Firefox",
}


def flatten(value, prefix=""):
    if isinstance(value, list):
        value = dict(enumerate(value, start=1))
    if isinstance(value, dict):
        for key, child in value.items():
            yield from flatten(child, f"{prefix}\\{key}")
    else:
        yield prefix, value


def registry(folder, root):
    values = {}
    base = "HKEY_LOCAL_MACHINE\\SOFTWARE\\Policies\\" + root
    for line in (folder / "install.reg").read_text().splitlines():
        if line.startswith("[HKEY"):
            key = line[1:-1]
            assert key.lower() == base.lower() or key.lower().startswith(base.lower() + "\\")
            prefix = key[len(base):]
        elif line.startswith('"'):
            name, raw = line.split("=", 1)
            value = int(raw[6:], 16) if raw.startswith("dword:") else json.loads(raw)
            values[prefix + "\\" + json.loads(name)] = value
    return values


for browser, root in ROOTS.items():
    folder = Path(browser)
    win = registry(folder, root)
    profile = plistlib.loads((folder / f"{browser}.mobileconfig").read_bytes())
    payloads = profile["PayloadContent"]
    assert payloads and profile["PayloadType"] == "Configuration"
    for payload in [profile, *payloads]:
        assert type(payload["PayloadVersion"]) is int and payload["PayloadVersion"] == 1

    linux = None
    if browser != "edge":
        path = "policies.json" if browser == "firefox" else "managed_policies.json"
        linux = json.loads((folder / path).read_text())
        if browser == "firefox":
            linux = linux["policies"]

    for payload in payloads:
        mac = {k: v for k, v in payload.items() if not k.startswith("Payload")}
        if browser == "firefox":
            assert mac.pop("EnterprisePoliciesEnabled") is True
        if linux is not None:
            assert json.dumps(mac, sort_keys=True) == json.dumps(linux, sort_keys=True), browser
        assert dict(flatten(mac)) == win, payload["PayloadType"]
    print(f"{browser}: {len(win)} settings, {len(payloads)} macOS payload(s) verified")
