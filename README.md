# Passfires 🔥

**Passfires** is an Android app for managing your OpenWrt router from your phone — with native **PassWall2** support built in. It talks straight to your router over LuCI JSON-RPC, `ubus`, and SSH: no cloud accounts, no relay servers, no tracking.

Passfires is a fork of [YALA (Yet Another LuCI App)](https://github.com/nightcodex7/yala). Everything YALA does is here; Passfires adds the PassWall2 module YALA was missing.

## PassWall2

- **Status at a glance** — installed / enabled / running, on the dashboard and in the module
- **On / off / restart / stop** PassWall2 from your phone
- **Node switching** — global node, shunt default node, and a searchable node list with tap-to-switch
- **SOCKS config support** — if your shunt default points at a SOCKS config (e.g. `Socks Config [1081]`), Passfires shows that config, its port and current node, and switching a node changes the node *inside* the SOCKS config, preserving your shunt → SOCKS wiring
- **Subscription updates** — update one subscription or all of them (`subscribe.lua` on the router)
- **Logs** — PassWall2 log view
- **Node ping** — ping a node's address from the router
- **Toggles** — LAN client proxy, router-itself (localhost) proxy, ACL enable, SOCKS enable, and per-ACL-rule enable/disable
- **Shunt-rule overview** — read-only view of your shunt rules and their targets

Node credentials (passwords, UUIDs, keys) are never shown in the app, and subscription URLs are displayed masked. Editing node credentials, creating nodes/subscriptions, and editing shunt-rule contents remain LuCI tasks for now.

Changes are committed to UCI and PassWall2 is restarted when enabled, matching LuCI's "Save & Apply".

## Router management

Inherited from YALA and fully working:

- Live wired/wireless client traffic and per-device bandwidth caps
- Wi-Fi radios and guest networks
- AdGuard Home DNS filtering control
- WireGuard, OpenVPN, and Tailscale tunnel monitoring
- SQM/Cake QoS tuning
- `logread`/`dmesg` log inspection
- Router-side WAN speed tests and network diagnostics
- Dual-boot firmware slot switching
- `opkg`/`apk` package installation

## Install

Download the APK from **[Releases](https://github.com/30ship/passfires/releases)** — `app-arm64-v8a-release.apk` fits most phones, or grab `app-universal-release.apk` if you're unsure. The app installs as **Passfires** (`com.nightcode.luci.passwall2`), side by side with upstream YALA, so it never overwrites an existing install or its saved routers.

Then add your router with the same address, username, and password you use for LuCI, and open the **PassWall2** module.

## Building

APKs are built by GitHub Actions (`.github/workflows/build-apk.yml`) — automatically on every push to the `passwall2` branch, or manually via **Run workflow**. Public versions publish to **Releases** automatically: pushing a version bump in `pubspec.yaml` to `passwall2` runs the Release workflow, which reads the version from pubspec (manual **Run workflow** still works too). Signing uses the repository secrets `ANDROID_KEYSTORE_BASE64` and `ANDROID_KEY_PROPERTIES_BASE64`, so every build is signed with the same key and updates install over the previous version.

## Branch layout

- `main` — tracks upstream YALA
- `passwall2` — Passfires changes (PassWall2 module, app name/ID, version)

## License & attribution

GPL-3.0-or-later, same as upstream. Passfires is a fork of [nightcodex7/yala](https://github.com/nightcodex7/yala); all upstream credit belongs to its authors.
