// Copyright (C) 2026 @nightcodex7
// SPDX-License-Identifier: GPL-3.0-or-later

/// Models for the PassWall2 module.
///
/// PassWall2 (`luci-app-passwall2`) stores everything in the UCI config
/// `passwall2` (`/etc/config/passwall2`):
/// - `@global[0]`        main switch + global node selection (`node`;
///   unlike PassWall 1 there are no tcp_node/udp_node options — the global
///   node is often a shunt/split-routing node whose `default_node` is the
///   proxy most traffic uses)
/// - `@nodes[]`          proxy nodes (remarks/type/protocol/address/port)
/// - `@subscribe_list[]` subscription sources
/// - `@acl_rule[]`       per-client access-control rules
/// - `@shunt_rules[]`    traffic-splitting (shunt) rules
/// - `@socks[]`          local SOCKS instances
///
/// These classes only parse the `uci get passwall2` ubus response; they never
/// expose node credentials (passwords/UUIDs/keys) to the UI.
library;

bool _flag(dynamic v) => v == true || v == 1 || v == '1' || v == 'true';

String _str(dynamic v) => v?.toString().trim() ?? '';

class PassWall2Node {
  final String id;
  final String remarks;
  final String type;
  final String protocol;
  final String address;
  final String port;
  final String group;

  /// For shunt nodes (protocol `_shunt`): the `default_node` option.
  final String defaultNode;

  const PassWall2Node({
    required this.id,
    required this.remarks,
    this.type = '',
    this.protocol = '',
    this.address = '',
    this.port = '',
    this.group = '',
    this.defaultNode = '',
  });

  bool get isShunt => protocol == '_shunt';
  bool get isSpecial => protocol.startsWith('_');

  String get displayName => remarks.isNotEmpty ? remarks : id;

  /// e.g. `Xray · vless · example.com:443`
  String get subtitle {
    final parts = <String>[
      if (type.isNotEmpty) type,
      if (protocol.isNotEmpty) protocol,
      if (address.isNotEmpty) port.isNotEmpty ? '$address:$port' : address,
      if (group.isNotEmpty) group,
    ];
    return parts.join(' · ');
  }

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return displayName.toLowerCase().contains(q) ||
        type.toLowerCase().contains(q) ||
        protocol.toLowerCase().contains(q) ||
        address.toLowerCase().contains(q) ||
        group.toLowerCase().contains(q);
  }
}

class PassWall2Subscription {
  final String id;
  final String remarks;
  final String url;
  final bool enabled;

  const PassWall2Subscription({
    required this.id,
    required this.remarks,
    this.url = '',
    this.enabled = true,
  });

  String get displayName => remarks.isNotEmpty ? remarks : id;

  /// Host only — subscription URLs usually carry a secret token in the
  /// path/query, so the full URL is never shown.
  String get maskedUrl {
    if (url.isEmpty) return '';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return '•••';
    return '${uri.scheme}://${uri.host}/•••';
  }
}

class PassWall2AclRule {
  final String id;
  final String remarks;
  final bool enabled;

  /// Override node; empty means "use the global node".
  final String node;

  const PassWall2AclRule({
    required this.id,
    required this.remarks,
    this.enabled = true,
    this.node = '',
  });

  String get displayName => remarks.isNotEmpty ? remarks : id;
}

class PassWall2NamedSection {
  final String id;
  final String remarks;
  final bool enabled;

  const PassWall2NamedSection({
    required this.id,
    required this.remarks,
    this.enabled = true,
  });

  String get displayName => remarks.isNotEmpty ? remarks : id;
}

/// A local SOCKS instance (`@socks[]`, LuCI "Socks Config"). Its `node`
/// is the proxy node it forwards through. A shunt node's `default_node`
/// (or a shunt rule target) may point at a SOCKS instance instead of a
/// plain node — the instance's node is then the effective main proxy.
class PassWall2Socks {
  final String id;
  final String remarks;
  final bool enabled;

  /// Node section id this instance forwards through.
  final String node;
  final String port;

  const PassWall2Socks({
    required this.id,
    this.remarks = '',
    this.enabled = true,
    this.node = '',
    this.port = '',
  });

  String get displayName => remarks.isNotEmpty
      ? remarks
      : (port.isNotEmpty ? 'Socks Config [$port]' : 'Socks Config');
}

class PassWall2State {
  /// Whether `/etc/config/passwall2` exists on the router.
  final bool installed;

  /// Whether the `passwall2` init service is present / running (rc list).
  final bool servicePresent;
  final bool serviceRunning;
  final bool serviceEnabled;

  /// UCI section id of `@global[0]` (needed for `uci set`).
  final String globalSectionId;
  final bool enabled;

  /// `@global[0].node` — may point at a shunt/balancing node.
  final String node;
  final bool? localhostProxy;
  final bool? clientProxy;
  final bool? aclEnable;
  final bool? socksEnabled;

  final List<PassWall2Node> nodes;
  final List<PassWall2Subscription> subscriptions;
  final List<PassWall2AclRule> aclRules;
  final List<PassWall2NamedSection> shuntRules;
  final List<PassWall2Socks> socksInstances;

  const PassWall2State({
    required this.installed,
    this.servicePresent = false,
    this.serviceRunning = false,
    this.serviceEnabled = false,
    this.globalSectionId = '',
    this.enabled = false,
    this.node = '',
    this.localhostProxy,
    this.clientProxy,
    this.aclEnable,
    this.socksEnabled,
    this.nodes = const [],
    this.subscriptions = const [],
    this.aclRules = const [],
    this.shuntRules = const [],
    this.socksInstances = const [],
  });

  static const notInstalled = PassWall2State(installed: false);

  PassWall2Node? nodeById(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  /// The global node section, if it resolves.
  PassWall2Node? get globalNode => nodeById(node);

  PassWall2Socks? socksById(String id) {
    for (final s in socksInstances) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Human label for a node-id value, including PassWall2's special
  /// values (`_direct`, `_block`, empty/`nil` = none).
  String nodeLabel(String value) {
    if (value.isEmpty || value == 'nil') return 'None';
    if (value == '_direct') return 'Direct (no proxy)';
    if (value == '_block') return 'Block';
    if (value == '_default') return 'Default node';
    final n = nodeById(value);
    if (n != null) {
      return n.isShunt ? '${n.displayName} (shunt)' : n.displayName;
    }
    final socks = socksById(value);
    if (socks != null) {
      final inner = nodeById(socks.node);
      return inner == null
          ? socks.displayName
          : '${socks.displayName} · ${inner.displayName}';
    }
    return value;
  }

  PassWall2State copyWith({
    bool? serviceRunning,
    bool? enabled,
    String? node,
    bool? localhostProxy,
    bool? clientProxy,
    bool? aclEnable,
    bool? socksEnabled,
    List<PassWall2Node>? nodes,
    List<PassWall2AclRule>? aclRules,
    List<PassWall2Socks>? socksInstances,
  }) {
    return PassWall2State(
      installed: installed,
      servicePresent: servicePresent,
      serviceRunning: serviceRunning ?? this.serviceRunning,
      serviceEnabled: serviceEnabled,
      globalSectionId: globalSectionId,
      enabled: enabled ?? this.enabled,
      node: node ?? this.node,
      localhostProxy: localhostProxy ?? this.localhostProxy,
      clientProxy: clientProxy ?? this.clientProxy,
      aclEnable: aclEnable ?? this.aclEnable,
      socksEnabled: socksEnabled ?? this.socksEnabled,
      nodes: nodes ?? this.nodes,
      subscriptions: subscriptions,
      aclRules: aclRules ?? this.aclRules,
      shuntRules: shuntRules,
      socksInstances: socksInstances ?? this.socksInstances,
    );
  }

  /// Parses the payload of `ubus call uci get '{"config":"passwall2"}'`.
  ///
  /// Accepts the raw RPC result (`[0, {"values": {...}}]`), the inner map,
  /// or the values map itself. Returns [notInstalled] when the config is
  /// missing/empty or has no global section.
  factory PassWall2State.fromUciResponse(
    dynamic res, {
    bool servicePresent = false,
    bool serviceRunning = false,
    bool serviceEnabled = false,
  }) {
    final values = extractUciValues(res);
    if (values == null || values.isEmpty) return notInstalled;

    String globalId = '';
    Map<String, dynamic>? global;
    final nodes = <PassWall2Node>[];
    final subs = <PassWall2Subscription>[];
    final acls = <PassWall2AclRule>[];
    final shunts = <PassWall2NamedSection>[];
    final socks = <PassWall2Socks>[];

    values.forEach((sectionId, raw) {
      if (raw is! Map) return;
      final section = Map<String, dynamic>.from(raw);
      final type = _str(section['.type']);
      switch (type) {
        case 'global':
          if (global == null) {
            global = section;
            globalId = sectionId;
          }
          break;
        case 'nodes':
          nodes.add(
            PassWall2Node(
              id: sectionId,
              remarks: _str(section['remarks']),
              type: _str(section['type']),
              protocol: _str(section['protocol']),
              address: _str(section['address']),
              port: _str(section['port']),
              group: _str(section['group']),
              defaultNode: _str(section['default_node']),
            ),
          );
          break;
        case 'subscribe_list':
          subs.add(
            PassWall2Subscription(
              id: sectionId,
              remarks: _str(section['remarks']),
              url: _str(section['url']),
              enabled: section['enabled'] == null
                  ? true
                  : _flag(section['enabled']),
            ),
          );
          break;
        case 'acl_rule':
          acls.add(
            PassWall2AclRule(
              id: sectionId,
              remarks: _str(section['remarks']),
              enabled: section['enabled'] == null
                  ? true
                  : _flag(section['enabled']),
              node: _str(section['node']),
            ),
          );
          break;
        case 'shunt_rules':
          shunts.add(
            PassWall2NamedSection(
              id: sectionId,
              remarks: _str(section['remarks']),
              enabled: section['enabled'] == null
                  ? true
                  : _flag(section['enabled']),
            ),
          );
          break;
        case 'socks':
          socks.add(
            PassWall2Socks(
              id: sectionId,
              remarks: _str(section['remarks']),
              enabled: section['enabled'] == null
                  ? true
                  : _flag(section['enabled']),
              node: _str(section['node']),
              port: _str(section['port']),
            ),
          );
          break;
      }
    });

    if (global == null) return notInstalled;
    final g = global!;

    nodes.sort(
      (a, b) =>
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
    );

    bool? optFlag(String key) => g.containsKey(key) ? _flag(g[key]) : null;

    return PassWall2State(
      installed: true,
      servicePresent: servicePresent,
      serviceRunning: serviceRunning,
      serviceEnabled: serviceEnabled,
      globalSectionId: globalId,
      enabled: _flag(g['enabled']),
      node: _str(g['node']),
      localhostProxy: optFlag('localhost_proxy'),
      clientProxy: optFlag('client_proxy'),
      aclEnable: optFlag('acl_enable'),
      socksEnabled: optFlag('socks_enabled'),
      nodes: nodes,
      subscriptions: subs,
      aclRules: acls,
      shuntRules: shunts,
      socksInstances: socks,
    );
  }

  /// Sample data for reviewer/demo mode (no router connected).
  factory PassWall2State.reviewerMock() {
    return const PassWall2State(
      installed: true,
      servicePresent: true,
      serviceRunning: true,
      serviceEnabled: true,
      globalSectionId: 'cfg01a2b3',
      enabled: true,
      node: 'rulenode',
      localhostProxy: true,
      clientProxy: true,
      aclEnable: false,
      socksEnabled: false,
      nodes: [
        PassWall2Node(
          id: 'rulenode',
          remarks: 'rulenode',
          type: 'Xray',
          protocol: '_shunt',
          defaultNode: 'node_demo_1',
        ),
        PassWall2Node(
          id: 'node_demo_1',
          remarks: '🇳🇱 Amsterdam 01',
          type: 'Xray',
          protocol: 'vless',
          address: 'ams.example.net',
          port: '443',
          group: 'DemoSub',
        ),
        PassWall2Node(
          id: 'node_demo_2',
          remarks: '🇩🇪 Frankfurt 02',
          type: 'sing-box',
          protocol: 'hysteria2',
          address: 'fra.example.net',
          port: '8443',
          group: 'DemoSub',
        ),
        PassWall2Node(
          id: 'node_demo_3',
          remarks: '🇸🇪 Stockholm 01',
          type: 'Xray',
          protocol: 'trojan',
          address: 'sto.example.net',
          port: '443',
          group: 'DemoSub',
        ),
      ],
      subscriptions: [
        PassWall2Subscription(
          id: 'sub_demo_1',
          remarks: 'DemoSub',
          url: 'https://sub.example.net/demo-token',
        ),
      ],
      aclRules: [
        PassWall2AclRule(
          id: 'acl_demo_1',
          remarks: 'TV (direct)',
          node: '_direct',
        ),
      ],
      socksInstances: [
        PassWall2Socks(
          id: 'socks_demo_1',
          enabled: true,
          node: 'node_demo_2',
          port: '1081',
        ),
      ],
      shuntRules: [
        PassWall2NamedSection(id: 'shunt_demo_1', remarks: 'Streaming'),
        PassWall2NamedSection(id: 'shunt_demo_2', remarks: 'Direct'),
      ],
    );
  }
}

/// Extracts the `values` map from a ubus `uci get` response, or null when
/// the call failed / the config does not exist.
Map<String, dynamic>? extractUciValues(dynamic res) {
  dynamic body = res;
  if (res is List) {
    if (res.isEmpty || res[0] != 0) return null;
    body = res.length > 1 ? res[1] : null;
  }
  if (body is Map) {
    final values = body['values'];
    if (values is Map) return Map<String, dynamic>.from(values);
    // Already a values map (sectionId -> section).
    if (body.values.any((v) => v is Map && v.containsKey('.type'))) {
      return Map<String, dynamic>.from(body);
    }
  }
  return null;
}

/// True when a ubus response reports success (`[0, ...]`).
bool ubusSucceeded(dynamic res) {
  if (res is List) return res.isNotEmpty && res[0] == 0;
  if (res is Map) return res['code'] == 0 || res['rc'] == 0;
  return res == 0 || res == true;
}

/// Extracts stdout from a `file exec` ubus response.
String execStdout(dynamic res) {
  dynamic body = res;
  if (res is List && res.length > 1) body = res[1];
  if (body is Map) {
    return (body['stdout'] ?? body['data'] ?? body['out'] ?? '').toString();
  }
  return body is String ? body : '';
}

/// UCI section ids are generated identifiers; only allow safe characters
/// before interpolating one into a shell command (subscription update).
bool isSafeSectionId(String id) =>
    RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id);

/// Hostnames / IPv4 / IPv6 literals only, for the node ping test.
bool isSafeHost(String host) =>
    host.isNotEmpty &&
    host.length <= 253 &&
    RegExp(r'^[A-Za-z0-9._:\-]+$').hasMatch(host) &&
    !host.startsWith('-');
