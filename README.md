<p align="center">
  <img src=".github/assets/app-icon.png" width="128" height="128" alt="RockieBrowserSwitch">
</p>

<h1 align="center">RockieBrowserSwitch</h1>

<p align="center"><em>A fork of <a href="https://github.com/nikuscs/browser-clutch">Browser Clutch</a> by its contributors.</em></p>

<p align="center">
  <strong>A browser picker for macOS that routes URLs to different browsers based on rules.</strong><br><br>
  Tired of all links opening in the wrong browser? RockieBrowserSwitch sits in your menu bar<br>
  and intercepts every URL click. Set rules by source app or domain pattern —<br>
  Slack links open in Chrome, GitHub in Firefox, everything else in your default browser.
</p>


<p align="center">
  <a href="../../releases/latest">
    <img src="https://img.shields.io/github/v/release/MikeChongCan/RockieBrowserSwitch?style=flat-square" alt="Release">
  </a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue?style=flat-square" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5-orange?style=flat-square" alt="Swift 5">
</p>

---

## Features

- **Source-based routing** — Route URLs based on which app opened them
- **Domain-based routing** — Match exact domains, wildcards, or patterns
- **Priority rules** — Control which rule wins when multiple match
- **Private/Incognito mode** — Open URLs in private browsing mode
- **New window option** — Force URLs to open in a new browser window
- **Auto browser discovery** — Finds every installed browser (Chrome channels, Edge, Brave, Firefox variants, Zen, and more); the list updates when apps are installed or removed
- **Profiles** — Rules can open a Chromium profile (`--profile-directory`) or a Firefox profile (`-P … -no-remote`). Safari and Arc have no profile support
- **Hide apps** — Hide any detected app from the browser list
- **Menu bar app** — Lives quietly in your menu bar
- **Settings panel** — Configure rules, default browser, and preferences
- **About panel** — View app version and info
- **XDG config** — Uses `~/.config/browserclutch/`
- **Zero config start** — Works out of the box with sensible defaults

For Chrome or Chrome Beta on macOS 27, open **Settings → Browsers**, click **Load Profiles…** next to the channel, then click **Open** in the folder picker. RockieBrowserSwitch saves the profile names and directory IDs so routing can use them after a restart. Use **Load Profiles…** again after creating or renaming a profile.

---

## Screenshots

<p align="center">
  <img src="assets/screenshot-settings.png" width="540" alt="Settings">
    <br><br>
  <img src="assets/screenshot-menu-bar.png" width="400" alt="Menu Bar">
</p>

---

## Installation

1. Download the latest DMG from [**Releases**](../../releases/latest)
2. Open the DMG and drag **RockieBrowserSwitch** to Applications
3. Launch RockieBrowserSwitch
4. Set as default browser: **System Settings → Desktop & Dock → Default web browser**

---

## FAQ

<details>
<summary><strong>How do I set RockieBrowserSwitch as my default browser?</strong></summary>
<br>
System Settings → Desktop & Dock → Default web browser → RockieBrowserSwitch
</details>

<details>
<summary><strong>Why does macOS say the app is damaged or unverified?</strong></summary>
<br>
The app is signed and notarized. If you see this warning, re-download the DMG from the latest release — older versions were unsigned.
</details>

<details>
<summary><strong>Where is the config?</strong></summary>
<br>
<code>~/.config/browserclutch/config.json</code>
</details>

<details>
<summary><strong>Where are the logs?</strong></summary>
<br>
<code>~/.config/browserclutch/debug.log</code>
</details>

<details>
<summary><strong>How do I configure rules?</strong></summary>
<br>
Open RockieBrowserSwitch from the menu bar and use the Settings to add rules.
</details>

---

## Pattern Examples

Domain patterns support wildcards and regex:

| Pattern | Matches | Description |
|---------|---------|-------------|
| `*.github.com` | `gist.github.com`, `raw.github.com` | Wildcard subdomain |
| `github.com` | `github.com` only | Exact match |
| `*google*` | `google.com`, `mail.google.com`, `google.co.uk` | Contains "google" |
| `^(?!.*mail).*google.*` | `google.com`, `docs.google.com` | Regex: google but NOT mail |
| `^.*\.(dev\|io)$` | `example.dev`, `app.io` | Regex: .dev or .io TLDs |

**Tip:** Use the Settings UI to add rules — no need to edit JSON manually.

---

## Roadmap

- [x] Private/Incognito mode support
- [x] Open in new window option
- [x] About panel
- [x] App menu with Settings shortcut
- [x] Use standard config directory (`~/.config/browserclutch/`)
- [x] Chrome and Firefox profile selection

---

## Contributing

1. Fork the repo
2. Create a feature branch (`git checkout -b feature/thing`)
3. Commit your changes
4. Push and open a PR

### Development

```bash
make build    # Build
make install  # Build + install to /Applications
make run      # Launch app
make logs     # View debug logs
```

---

## License

[Non-Commercial](LICENSE.md) — Free for personal use, no commercial use without permission.

---

<p align="center">
  <sub>⚠️ This app was partially vibe coded — it may contain bugs. Use at your own risk.</sub>
</p>

---

## Releasing (fork maintainers)

Releases are built on a local Mac, not in CI.

1. Need: `asc` profile `default` (RockieStar), the `Developer ID Application: RockieStar Inc.` certificate, `gh` login as `MikeChongCan`, Sparkle 2 tools in `~/.local/share/sparkle/bin`, and the Sparkle EdDSA private key in the login Keychain (account `RockieBrowserSwitch`).
2. Run `make patch` (or `minor` / `major`). The script bumps the version, archives, signs, notarizes the app and DMG with `asc`, signs the Sparkle zip, writes `appcast.xml`, commits, tags, pushes and creates the GitHub release.
3. Dry run (no push, no release): `make release-dry`.

The app checks `https://github.com/MikeChongCan/RockieBrowserSwitch/releases/latest/download/appcast.xml` for updates.
