# PassWall2 module

Adds management of **PassWall2** (`luci-app-passwall2`) to YALA, under
**More → Management Modules → PassWall2**, plus a dashboard status card
(hidden automatically when PassWall2 is not installed on the router).

## What it does

- **Status** — running/stopped (init service), main on/off switch
  (`passwall2.@global[0].enabled`), Restart / Stop, logs
  (`/tmp/log/passwall2.log` + system log).
- **Node switching** — pick the global TCP node and UDP node (including
  "Same as TCP" / "None") from a searchable list; tap any node in
  "All nodes" to make it the TCP node. Changes are committed via UCI and
  the service is restarted, like LuCI's Save & Apply.
- **Options** — proxy LAN clients (`client_proxy`), proxy the router
  itself (`localhost_proxy`), auto-switch (`auto_switch`), when present.
- **Subscriptions** — update one or all subscriptions using PassWall2's own
  updater (`lua /usr/share/passwall2/subscribe.lua <id>...`). Subscription
  URLs are shown masked (host only) because they contain secret tokens.
- **Ping** — ping a node's server from the router.
- **Rules overview** — ACL rules, shunt rules and SOCKS instances
  (read-only for now; edit in LuCI).

Node credentials (passwords, UUIDs, keys) are never read into the UI.

## How it talks to the router

Through YALA's existing LuCI RPC session (ubus): `uci get/set/commit`
on the `passwall2` config, `rc list` / service actions for the
`passwall2` init script, and `file exec` for the subscription updater,
logs and ping. No extra login or packages are needed beyond what YALA
already requires (uhttpd-mod-ubus + rpcd ACLs) and PassWall2 itself.

## Requirements

- OpenWrt router with `luci-app-passwall2` installed and set up once in
  LuCI (nodes/subscriptions), reachable from the phone.
- This fork's Android build installs side-by-side with upstream YALA
  (`com.nightcode.luci.passwall2`, "YALA + PassWall2").
