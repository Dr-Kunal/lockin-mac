#!/usr/bin/env python3
"""Guardrails that stay on all the time, with or without a LockIn timer.

    sudo python3 tools/guardrails.py hosts    # block filter-dodging and safety-list sites in every app
    python3 tools/guardrails.py profile       # write the browser lock, then approve it in System Settings

`hosts` can be run again at any time to pick up the newest list.
"""
import glob, json, os, plistlib, re, subprocess, sys, urllib.request, uuid

HERE = os.path.dirname(os.path.abspath(__file__))
BEGIN, END = "# BEGIN LOCKIN-ALWAYS", "# END LOCKIN-ALWAYS"
DODGE_LIST = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/doh-vpn-proxy-bypass-onlydomains.txt"
WORK_VPN = "veepn"   # lives only in Brave, which can open just YouTube, Google and CNIPS
# Never blocked: work sites, what macOS and the browsers need, and the sites Brave keeps open.
KEEP = """github.com githubusercontent.com githubassets.com stackoverflow.com claude.ai claude.com anthropic.com
claudeusercontent.com atlassian.net atlassian.com atl-paas.net todoist.com doist.com google.com gstatic.com
googleapis.com googleusercontent.com gmail.com youtube.com ytimg.com googlevideo.com ggpht.com microsoft.com
microsoftonline.com office.com office.net office365.com sharepoint.com sharepointonline.com live.com live.net
msauth.net msftauth.net azureedge.net intuit.com intuitcdn.net apple.com icloud.com icloud-content.com
mzstatic.com cdn-apple.com cloudflare.com jsdelivr.net docker.com docker.io npmjs.org visualstudio.com
vscode-cdn.net github.io sstatic.net ca.gov amazonaws.com cloudfront.net akamaized.net fastly.net""".split()
DOMAIN = re.compile(r"\A([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]\Z")


def kept(d):
    return WORK_VPN in d or any(d == k or d.endswith("." + k) or k.endswith("." + d) for k in KEEP)


def domains(text):
    for line in text.splitlines():
        d = line.split("#")[0].strip().lower()
        if d.startswith(("0.0.0.0 ", "127.0.0.1 ")):
            d = d.split()[1]
        if DOMAIN.match(d) and not kept(d):
            yield d


def hosts():
    if os.geteuid() != 0:
        sys.exit("run with sudo")
    with urllib.request.urlopen(DODGE_LIST, timeout=60) as r:
        dodge = r.read().decode()
    safety = open(os.path.join(HERE, "..", "Data", "extra.txt")).read()
    dodge += "\n" + open(os.path.join(HERE, "..", "Data", "dodge-extra.txt")).read()
    names = set(domains(dodge)) | set(domains(safety))
    names = sorted(names | {"www." + d for d in names if d.count(".") == 1})   # hosts has no wildcards
    if len(names) < 10000:
        sys.exit("the lists look incomplete, nothing changed")
    old = open("/etc/hosts").read()
    out, inside = [], False
    for l in old.split("\n"):
        if l == BEGIN: inside = True; continue
        if l == END: inside = False; continue
        if not inside: out.append(l)
    base = "\n".join(out).rstrip("\n") + "\n"
    block = [BEGIN] + [f"0.0.0.0 {d}\n:: {d}" for d in names] + [END]
    tmp = "/etc/hosts.lockin"
    open(tmp, "w").write(base + "\n".join(block) + "\n")
    os.chmod(tmp, 0o644)
    os.replace(tmp, "/private/etc/hosts")
    subprocess.run(["dscacheutil", "-flushcache"]); subprocess.run(["killall", "-HUP", "mDNSResponder"])
    print(f"always-on block updated: {len(names)} sites")


def installed_extensions():
    """Extensions in every Chrome profile, minus VPN and proxy ones."""
    ids = set()
    for m in glob.glob(os.path.expanduser("~/Library/Application Support/Google/Chrome/*/Extensions/*/*/manifest.json")):
        ext = m.split("/")[-3]
        try: name = json.load(open(m)).get("name", "")
        except Exception: continue
        if name.startswith("__MSG_"):
            for f in glob.glob(os.path.join(os.path.dirname(m), "_locales", "en*", "messages.json")):
                msgs = {k.lower(): v.get("message", "") for k, v in json.load(open(f)).items()}
                name = msgs.get(name[6:-2].lower(), name); break
        if not re.search(r"vpn|proxy|unblock|tor\b", name, re.I):
            ids.add(ext)
    return sorted(ids)


def profile():
    common = {"IncognitoModeAvailability": 1, "DnsOverHttpsMode": "off", "ForceGoogleSafeSearch": True,
              "BrowserGuestModeEnabled": False}
    blur = "pbcoegikffnadpahojjhgdladmmddeji"   # HaramBlur: blurs explicit images and videos on any site, proxies too
    chrome = dict(common, ExtensionInstallBlocklist=["*"], ExtensionInstallAllowlist=installed_extensions() + [blur],
                  ExtensionInstallForcelist=[blur + ";https://clients2.google.com/service/update2/crx"],
                  ProxySettings={"ProxyMode": "system"})
    vpn = "majdfhpaihoncoakbjgbdhglocklcgno"   # VeePN, for the food program site
    brave = dict(common, TorDisabled=True, BraveVPNDisabled=True, URLBlocklist=["*"],
                 URLAllowlist=["youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com", "ytimg.com",
                               "ggpht.com", "google.com", "google.co.in", "gstatic.com", "googleapis.com",
                               "googleusercontent.com", "gmail.com", "cde.ca.gov", "chrome-extension://*", "brave://*"],
                 ExtensionInstallBlocklist=["*"], ExtensionInstallAllowlist=[vpn],
                 ExtensionInstallForcelist=[vpn + ";https://clients2.google.com/service/update2/crx"])

    def payload(domain, settings):
        return {"PayloadType": "com.apple.ManagedClient.preferences", "PayloadVersion": 1,
                "PayloadIdentifier": "app.lockin.browsers." + domain, "PayloadUUID": str(uuid.uuid4()).upper(),
                "PayloadDisplayName": domain, "PayloadEnabled": True,
                "PayloadContent": {domain: {"Forced": [{"mcx_preference_settings": settings}]}}}
    prof = {"PayloadType": "Configuration", "PayloadVersion": 1, "PayloadIdentifier": "app.lockin.browsers",
            "PayloadUUID": str(uuid.uuid4()).upper(), "PayloadDisplayName": "LockIn browser lock",
            "PayloadDescription": "Browser guardrails set up for LockIn.", "PayloadScope": "System",
            "PayloadContent": [payload("com.google.Chrome", chrome), payload("com.brave.Browser", brave)]}
    path = os.path.expanduser("~/Documents/LockIn/LockIn-browser-lock.mobileconfig")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    plistlib.dump(prof, open(path, "wb"))
    subprocess.run(["open", path])
    print(f"wrote {path}: install it in System Settings > General > Device Management, then restart Chrome and Brave")


if __name__ == "__main__":
    {"hosts": hosts, "profile": profile}.get(sys.argv[1] if len(sys.argv) > 1 else "", lambda: sys.exit(__doc__))()
