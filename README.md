<img src="docs/icon.png" width="128" alt="">

# LockIn for Mac

Block distracting sites and apps until a timer ends. There is no stop button.

| Set a session | Deep work, running | Focus plans |
|---|---|---|
| ![Setting the length of a session on a dial](docs/session.png) | ![A running Deep work session with the time left](docs/deep-work.png) | ![Three planned sessions](docs/plans.png) |

## Why another blocker

Many blockers only stop *new* connections, so a YouTube tab that was already open can keep working after a reload. LockIn answers the Mac's DNS lookups itself during a session, cuts the browsers' open connections, and reloads the tabs you had open on blocked sites.

## What it does

- **Two modes.** *Block distractions* opens everything except your list. *Deep work* opens nothing except your list.
- **1 minute to 1 day**, and you can extend a running session up to 30 days.
- **Only gets stricter.** During a session you can add sites, apps and time. You can't remove them.
- **Private blocks.** Block a site for good without it ever appearing in your list.
- **Adult sites** are filtered during sessions by Cloudflare's family DNS plus a built-in list of about 132,000 domains. Google, Bing and Brave Search are kept in strict mode, and DuckDuckGo is closed because its strict mode can't be enforced.
- **Apps.** Pick apps to keep closed.
- **No Shorts.** YouTube Shorts are closed in Chrome, Brave and Safari all the time, so long videos stay usable while Shorts don't.
- **Breaks.** Work for 25 minutes, then the screen goes black with a dim countdown. Nothing to watch, so you rest. Set the lengths, allow or forbid skipping, and let breaks wait while you are on a call.
- **Focus plans.** Sessions that start by themselves, weekly or on one day.
- **Wi-Fi login pages.** If the network needs a sign-in, LockIn lets the page through while your blocked sites stay blocked.
- **Works with Claude** through a built-in MCP server.

## Install

You need macOS 14 or later and Xcode or its command line tools (`xcode-select --install`).

```sh
git clone https://github.com/Dr-Kunal/lockin-mac.git
cd lockin-mac
./build.sh
sudo ./install.sh
open /Applications/LockIn.app
```

It asks for your password because blocking runs as a system service. The first time a session starts, macOS asks whether LockIn may control your browser. Allow it, so LockIn can reload blocked tabs.

LockIn opens at login and stays in the menu bar. You can turn that off in its menu.

### Always-on guardrails (optional)

These stay on with or without a timer:

```sh
sudo python3 tools/guardrails.py hosts   # filter-dodging sites and the safety list, blocked in every app
python3 tools/guardrails.py profile      # browser lock: approve it in System Settings > General > Device Management
```

The browser lock keeps Chrome to the extensions it already has, with no private windows and SafeSearch on. Brave becomes a small browser for YouTube, Google and the one work site that needs the bundled VPN extension. Run `hosts` again now and then for the newest list.

### Setting up another Mac the same way

1. Install LockIn (above), open it, and allow it to control your browsers when asked.
2. `sudo python3 tools/guardrails.py hosts`
3. Install the browsers you use first (Chrome with its extensions, Brave), then run `python3 tools/guardrails.py profile`, approve it in System Settings > General > Device Management, and quit and reopen both browsers.
4. Safari: System Settings > Screen Time > Content & Privacy > App Store, Media, Web & Games > Access to Web Content > Limit Adult Websites.
5. In LockIn, set your Focus and Challenge lists, then start the Challenge.

## Before your first session

- **You can't stop a session early.** Start with a few minutes.
- Save your work. Browser connections drop for a moment when a session starts.
- Firefox, Edge, Arc, Opera, Vivaldi and some other browsers are closed during a session. Chrome, Brave and Safari stay open.
- VPNs, and sites that only resolve on your company's own DNS, may not work during a session.
- Check the Deep work list first. You can't add to it while a session runs.

## Use it with Claude

```sh
claude mcp add --scope user lockin -- /Applications/LockIn.app/Contents/MacOS/lockin-mcp
```

Then ask things like "plan my focus blocks for today" or "lock me in for 50 minutes".

| Tool | What it does |
|---|---|
| `status` | Time left, lists and plans |
| `start_session` | Starts a session. Over 4 hours, you confirm in the app |
| `extend_session` | Adds time, up to 4 hours left |
| `block_sites` | Adds sites to the blocked list |
| `add_plan` | Adds a weekly or one-day plan. Over 4 hours, you switch it on in the app |

There is no tool to stop, shorten or unblock anything. Plans live in the app, so they start even when Claude is closed.

## Limits

- No filter catches everything. New adult sites appear every day, the built-in list is a snapshot, and ordinary sites can carry adult content too.
- LockIn is a commitment tool for your own Mac. It is not parental control software or a security product.
- It is new. The blocking has been tested on one Mac with macOS 15.

## Uninstall

When no session is running: `sudo ./uninstall.sh`

## How it is built

Swift, with no dependencies. `Core` holds the shared rules, `Daemon` the system service, `App` the SwiftUI app and `MCP` the server for Claude. `./build.sh` also runs the checks in `Tests`.

## Licence and credits

[GPL-3.0](LICENSE). The built-in list in `Data/extra.txt` is merged from [hagezi/dns-blocklists](https://github.com/hagezi/dns-blocklists) (GPL-3.0), [oisd](https://github.com/sjhgvr/oisd) (GPL-3.0), [StevenBlack/hosts](https://github.com/StevenBlack/hosts) (MIT) and [blocklistproject/Lists](https://github.com/blocklistproject/Lists) (Unlicense). Inspired by [SelfControl](https://github.com/SelfControlApp/selfcontrol).

## Android (early)

`android/` holds LockIn for Android phones (Android 12 or newer). It blocks Instagram, TikTok, Reels and YouTube Shorts all the time, and adds a Focus timer (1 minute to 1 day, extendable) that blocks chosen apps and sites, turns the screen grey and silences notifications while calls still ring. A home-screen widget starts it.

Build with `cd android && ./gradlew assembleRelease`, then install `app/build/outputs/apk/release/app-release.apk`. Turn LockIn on under Settings > Accessibility. Apps needed for money and work (for now Slice) are never blocked, even if tapped by mistake: see `neverBlock` in `Store.kt`.
