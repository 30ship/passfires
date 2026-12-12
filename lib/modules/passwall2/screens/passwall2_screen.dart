// Copyright (C) 2026 @nightcodex7
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yet_another_luci_app/main.dart';
import 'package:yet_another_luci_app/widgets/luci_app_bar.dart';
import 'package:yet_another_luci_app/widgets/luci_toast.dart';
import '../models/passwall2_models.dart';
import '../services/passwall2_service.dart';

/// PassWall2 management screen: status, on/off, global node and shunt
/// default-node switching, subscription updates, logs, ACL toggles.
class PassWall2Screen extends ConsumerStatefulWidget {
  const PassWall2Screen({super.key});

  @override
  ConsumerState<PassWall2Screen> createState() => _PassWall2ScreenState();
}

class _PassWall2ScreenState extends ConsumerState<PassWall2Screen> {
  PassWall2State? _state;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _isReviewer => ref.read(appStateProvider).reviewerModeEnabled;

  PassWall2Service? get _service {
    final appState = ref.read(appStateProvider);
    final router = appState.selectedRouter;
    final api = appState.apiService;
    if (router == null || api == null) return null;
    return PassWall2Service(
      api: api,
      ipAddress: router.ipAddress,
      sysauth: appState.sysauth ?? '',
      useHttps: router.useHttps,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _loading = _state == null;
      _error = null;
    });
    try {
      if (_isReviewer) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (!mounted) return;
        setState(() {
          _state ??= PassWall2State.reviewerMock();
          _loading = false;
        });
        return;
      }
      final service = _service;
      if (service == null) {
        setState(() {
          _loading = false;
          _error = 'No router session. Connect to your router first.';
        });
        return;
      }
      final state = await service.fetchState();
      if (!mounted) return;
      setState(() {
        _state = state;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not read PassWall2 config: $e';
      });
    }
  }

  Future<void> _run(
    String successMessage,
    Future<bool> Function(PassWall2Service service, PassWall2State state) op, {
    PassWall2State Function(PassWall2State state)? reviewerUpdate,
  }) async {
    final state = _state;
    if (state == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (_isReviewer) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (!mounted) return;
        setState(() {
          if (reviewerUpdate != null) _state = reviewerUpdate(state);
          _busy = false;
        });
        LuciToastManager.showSuccess(context, successMessage);
        return;
      }
      final service = _service;
      if (service == null) throw StateError('No router session');
      final ok = await op(service, state);
      if (!mounted) return;
      if (ok) {
        LuciToastManager.showSuccess(context, successMessage);
      } else {
        LuciToastManager.showError(
          context,
          'PassWall2 change failed',
          subtitle:
              'The router rejected the change. Check the logs below or in LuCI.',
        );
      }
      setState(() => _busy = false);
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      LuciToastManager.showError(context, 'PassWall2 error', subtitle: '$e');
    }
  }

  Future<void> _setEnabled(bool value) => _run(
    value ? 'PassWall2 turned on' : 'PassWall2 turned off',
    (s, state) => s.setSectionOptions(state.globalSectionId, {
      'enabled': value ? '1' : '0',
    }),
    reviewerUpdate: (s) => s.copyWith(enabled: value, serviceRunning: value),
  );

  /// Pick the global node (`@global[0].node`) — can be a plain proxy
  /// node or a shunt/balancing node.
  Future<void> _selectGlobalNode() async {
    final state = _state;
    if (state == null) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _NodePickerSheet(
        title: 'Global node',
        nodes: state.nodes,
        currentValue: state.node,
      ),
    );
    if (picked == null || picked == state.node || !mounted) return;
    await _run(
      'Global node: ${state.nodeLabel(picked)}',
      (s, st) => s.setSectionOptions(st.globalSectionId, {
        'node': picked,
      }, restart: st.enabled),
      reviewerUpdate: (s) => s.copyWith(node: picked),
    );
  }

  /// When the global node is a shunt node, its `default_node` is the
  /// proxy most traffic actually uses — this is the everyday switch.
  Future<void> _selectShuntDefault(PassWall2Node shunt) async {
    final state = _state;
    if (state == null) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _NodePickerSheet(
        title: 'Shunt default node',
        nodes: state.nodes.where((n) => !n.isSpecial).toList(),
        currentValue: shunt.defaultNode,
        allowDirect: true,
        extraEntries: [
          for (final socks in state.socksInstances)
            (
              value: socks.id,
              title: socks.displayName,
              subtitle: 'SOCKS · ${state.nodeLabel(socks.node)}',
            ),
        ],
      ),
    );
    if (picked == null || picked == shunt.defaultNode || !mounted) return;
    await _run(
      'Default node: ${state.nodeLabel(picked)}',
      (s, st) => s.setSectionOptions(shunt.id, {
        'default_node': picked,
      }, restart: st.enabled),
      reviewerUpdate: (s) => s.copyWith(
        nodes: [
          for (final n in s.nodes)
            if (n.id == shunt.id)
              PassWall2Node(
                id: n.id,
                remarks: n.remarks,
                type: n.type,
                protocol: n.protocol,
                address: n.address,
                port: n.port,
                group: n.group,
                defaultNode: picked,
              )
            else
              n,
        ],
      ),
    );
  }

  /// Tapping a node in the list: plain nodes become the shunt default
  /// (when a shunt is active) or the global node; special nodes
  /// (shunt/balancing) always become the global node.
  Future<void> _tapNode(PassWall2Node node) async {
    final state = _state;
    if (state == null) return;
    final shunt = state.globalNode;
    final socksDefault = (shunt != null && shunt.isShunt)
        ? state.socksById(shunt.defaultNode)
        : null;
    if (!node.isSpecial && socksDefault != null) {
      // Shunt default is a SOCKS config: switching nodes means changing
      // the node that SOCKS instance forwards through, keeping the
      // shunt -> SOCKS wiring intact.
      if (node.id == socksDefault.node) return;
      await _run(
        '${socksDefault.displayName}: ${node.displayName}',
        (s, st) => s.setSectionOptions(socksDefault.id, {
          'node': node.id,
        }, restart: st.enabled),
        reviewerUpdate: (s) => s.copyWith(
          socksInstances: [
            for (final x in s.socksInstances)
              if (x.id == socksDefault.id)
                PassWall2Socks(
                  id: x.id,
                  remarks: x.remarks,
                  enabled: x.enabled,
                  node: node.id,
                  port: x.port,
                )
              else
                x,
          ],
        ),
      );
    } else if (!node.isSpecial && shunt != null && shunt.isShunt) {
      if (node.id == shunt.defaultNode) return;
      await _run(
        'Default node: ${node.displayName}',
        (s, st) => s.setSectionOptions(shunt.id, {
          'default_node': node.id,
        }, restart: st.enabled),
        reviewerUpdate: (s) => s.copyWith(
          nodes: [
            for (final n in s.nodes)
              if (n.id == shunt.id)
                PassWall2Node(
                  id: n.id,
                  remarks: n.remarks,
                  type: n.type,
                  protocol: n.protocol,
                  defaultNode: node.id,
                )
              else
                n,
          ],
        ),
      );
    } else {
      if (node.id == state.node) return;
      await _run(
        'Global node: ${node.displayName}',
        (s, st) => s.setSectionOptions(st.globalSectionId, {
          'node': node.id,
        }, restart: st.enabled),
        reviewerUpdate: (s) => s.copyWith(node: node.id),
      );
    }
  }

  Future<void> _toggleAcl(PassWall2AclRule acl, bool value) => _run(
    '${acl.displayName} ${value ? 'on' : 'off'}',
    (s, state) => s.setSectionOptions(acl.id, {
      'enabled': value ? '1' : '0',
    }, restart: state.enabled),
    reviewerUpdate: (s) => s.copyWith(
      aclRules: [
        for (final a in s.aclRules)
          if (a.id == acl.id)
            PassWall2AclRule(
              id: a.id,
              remarks: a.remarks,
              enabled: value,
              node: a.node,
            )
          else
            a,
      ],
    ),
  );

  Future<void> _selectSocksNode(PassWall2Socks socks) async {
    final state = _state;
    if (state == null) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _NodePickerSheet(
        title: '${socks.displayName} node',
        nodes: state.nodes.where((n) => !n.isSpecial).toList(),
        currentValue: socks.node,
        allowDirect: true,
      ),
    );
    if (picked == null || picked == socks.node || !mounted) return;
    await _run(
      '${socks.displayName}: ${state.nodeLabel(picked)}',
      (s, st) =>
          s.setSectionOptions(socks.id, {'node': picked}, restart: st.enabled),
      reviewerUpdate: (s) => s.copyWith(
        socksInstances: [
          for (final x in s.socksInstances)
            if (x.id == socks.id)
              PassWall2Socks(
                id: x.id,
                remarks: x.remarks,
                enabled: x.enabled,
                node: picked,
                port: x.port,
              )
            else
              x,
        ],
      ),
    );
  }

  Future<void> _toggleSocks(PassWall2Socks socks, bool value) => _run(
    '${socks.displayName} ${value ? 'on' : 'off'}',
    (s, state) => s.setSectionOptions(socks.id, {
      'enabled': value ? '1' : '0',
    }, restart: state.enabled),
    reviewerUpdate: (s) => s.copyWith(
      socksInstances: [
        for (final x in s.socksInstances)
          if (x.id == socks.id)
            PassWall2Socks(
              id: x.id,
              remarks: x.remarks,
              enabled: value,
              node: x.node,
              port: x.port,
            )
          else
            x,
      ],
    ),
  );

  Future<void> _toggleOption(String key, String label, bool value) => _run(
    '$label ${value ? 'on' : 'off'}',
    (s, state) => s.setSectionOptions(state.globalSectionId, {
      key: value ? '1' : '0',
    }, restart: state.enabled),
    reviewerUpdate: (s) => switch (key) {
      'localhost_proxy' => s.copyWith(localhostProxy: value),
      'client_proxy' => s.copyWith(clientProxy: value),
      'acl_enable' => s.copyWith(aclEnable: value),
      'socks_enabled' => s.copyWith(socksEnabled: value),
      _ => s,
    },
  );

  Future<void> _serviceAction(String action) => _run(
    'PassWall2 ${action == 'restart'
        ? 'restarted'
        : action == 'start'
        ? 'started'
        : 'stopped'}',
    (s, _) => s.serviceAction(action),
    reviewerUpdate: (s) => s.copyWith(serviceRunning: action != 'stop'),
  );

  Future<void> _updateSubscriptions(List<String> ids) => _run(
    'Subscription updated',
    (s, state) => s.updateSubscriptions(ids, restartAfter: state.enabled),
  );

  Future<void> _showLogs() async {
    String text;
    if (_isReviewer) {
      text =
          '2026-12-12 13:00:01: PassWall2 started (demo log)\n'
          '2026-12-12 13:00:02: TCP node: Amsterdam 01\n'
          '2026-12-12 13:00:03: DNS shunt ready';
    } else {
      final service = _service;
      if (service == null) return;
      setState(() => _busy = true);
      try {
        text = await service.fetchLogs();
      } catch (e) {
        text = 'Could not fetch logs: $e';
      }
      if (!mounted) return;
      setState(() => _busy = false);
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _TextSheet(title: 'PassWall2 logs', text: text),
    );
  }

  Future<void> _pingNode(PassWall2Node node) async {
    if (node.address.isEmpty) return;
    String text;
    if (_isReviewer) {
      text = 'PING ${node.address}: 3 packets, avg 24.1 ms (demo)';
    } else {
      final service = _service;
      if (service == null) return;
      setState(() => _busy = true);
      try {
        text = await service.pingNode(node.address);
      } catch (e) {
        text = 'Ping failed: $e';
      }
      if (!mounted) return;
      setState(() => _busy = false);
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) =>
          _TextSheet(title: 'Ping ${node.displayName}', text: text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      appBar: LuciAppBar(
        title: 'PassWall2',
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
            onPressed: _busy ? null : _refresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  if (_error != null) _errorCard(_error!),
                  if (state != null && !state.installed) _notInstalledCard(),
                  if (state != null && state.installed) ...[
                    _statusCard(state),
                    const SizedBox(height: 16),
                    _nodesCard(state),
                    if (state.socksInstances.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _socksCard(state),
                    ],
                    if (state.localhostProxy != null ||
                        state.clientProxy != null ||
                        state.aclEnable != null ||
                        state.socksEnabled != null) ...[
                      const SizedBox(height: 16),
                      _optionsCard(state),
                    ],
                    const SizedBox(height: 16),
                    _subscriptionsCard(state),
                    if (state.aclRules.isNotEmpty ||
                        state.shuntRules.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _rulesCard(state),
                    ],
                    const SizedBox(height: 16),
                    _allNodesCard(state),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _card({required String title, IconData? icon, required Widget child}) {
    final theme = Theme.of(context);
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _errorCard(String message) => _card(
    title: 'Something went wrong',
    icon: Icons.error_outline_rounded,
    child: Text(message),
  );

  Widget _notInstalledCard() => _card(
    title: 'PassWall2 not found on this router',
    icon: Icons.extension_off_outlined,
    child: const Text(
      'No /etc/config/passwall2 was found. Install luci-app-passwall2 on '
      'the router (LuCI → System → Software, or your firmware\'s package '
      'feed), set it up once in LuCI, then come back here to manage it '
      'from your phone.',
    ),
  );

  Widget _statusCard(PassWall2State state) {
    final theme = Theme.of(context);
    final running = state.serviceRunning;
    return _card(
      title: 'Status',
      icon: Icons.shield_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: running ? Colors.green : Colors.grey,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  running
                      ? 'Running'
                      : state.enabled
                      ? 'Enabled, but not running'
                      : 'Off',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Switch(
                value: state.enabled,
                onChanged: _busy ? null : _setEnabled,
              ),
            ],
          ),
          Text(
            state.enabled
                ? 'Node: ${state.nodeLabel(state.node)}'
                      '${state.globalNode?.isShunt == true ? ' · Default: ${state.nodeLabel(state.globalNode!.defaultNode)}' : ''}'
                : 'Turn on to proxy traffic through the selected node.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: _busy ? null : () => _serviceAction('restart'),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Restart'),
              ),
              FilledButton.tonalIcon(
                onPressed: _busy ? null : () => _serviceAction('stop'),
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('Stop'),
              ),
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _showLogs,
                icon: const Icon(Icons.article_outlined, size: 18),
                label: const Text('Logs'),
              ),
            ],
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }

  Widget _nodeRow({
    required String label,
    required String valueLabel,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: theme.textTheme.bodySmall),
      subtitle: Text(
        valueLabel,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.onSurface,
        ),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: _busy ? null : onTap,
    );
  }

  Widget _nodesCard(PassWall2State state) {
    final shunt = state.globalNode;
    return _card(
      title: 'Current node',
      icon: Icons.hub_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _nodeRow(
            label: 'Global node',
            valueLabel: state.nodeLabel(state.node),
            onTap: _selectGlobalNode,
          ),
          if (shunt != null && shunt.isShunt) ...[
            const Divider(height: 1),
            _nodeRow(
              label: 'Shunt default node (main proxy)',
              valueLabel: state.nodeLabel(shunt.defaultNode),
              onTap: () => _selectShuntDefault(shunt),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Your global node is a shunt (split-routing) node. '
                'Switching the default node changes the proxy most '
                'traffic uses, keeping your shunt rules intact.',
              ),
            ),
          ],
          if (state.nodes.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No nodes yet. Add a subscription below or in LuCI, '
                'then update it to import nodes.',
              ),
            ),
        ],
      ),
    );
  }

  Widget _socksCard(PassWall2State state) => _card(
    title: 'SOCKS configs',
    icon: Icons.settings_ethernet_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final socks in state.socksInstances)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              socks.enabled
                  ? Icons.check_circle_rounded
                  : Icons.circle_outlined,
              color: socks.enabled ? Colors.green : null,
            ),
            title: Text(socks.displayName),
            subtitle: Text('Node: ${state.nodeLabel(socks.node)}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  value: socks.enabled,
                  onChanged: _busy ? null : (v) => _toggleSocks(socks, v),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
            onTap: _busy ? null : () => _selectSocksNode(socks),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Tap a SOCKS config to change the node it forwards through.',
          ),
        ),
      ],
    ),
  );

  Widget _optionsCard(PassWall2State state) => _card(
    title: 'Options',
    icon: Icons.tune_rounded,
    child: Column(
      children: [
        if (state.clientProxy != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Proxy LAN clients'),
            subtitle: const Text('Devices on your network'),
            value: state.clientProxy!,
            onChanged: _busy
                ? null
                : (v) => _toggleOption('client_proxy', 'LAN client proxy', v),
          ),
        if (state.localhostProxy != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Proxy router itself'),
            subtitle: const Text('Traffic originating on the router'),
            value: state.localhostProxy!,
            onChanged: _busy
                ? null
                : (v) => _toggleOption('localhost_proxy', 'Router proxy', v),
          ),
        if (state.aclEnable != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Access control (ACL)'),
            subtitle: const Text('Per-device rules below'),
            value: state.aclEnable!,
            onChanged: _busy
                ? null
                : (v) => _toggleOption('acl_enable', 'ACL', v),
          ),
        if (state.socksEnabled != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('SOCKS proxy'),
            subtitle: const Text('Local SOCKS5 listener for the node'),
            value: state.socksEnabled!,
            onChanged: _busy
                ? null
                : (v) => _toggleOption('socks_enabled', 'SOCKS proxy', v),
          ),
      ],
    ),
  );

  Widget _subscriptionsCard(PassWall2State state) => _card(
    title: 'Subscriptions',
    icon: Icons.cloud_download_outlined,
    child: state.subscriptions.isEmpty
        ? const Text(
            'No subscriptions configured. Add one in LuCI → PassWall2 → '
            'Node Subscribe, then update it from here.',
          )
        : Column(
            children: [
              for (final sub in state.subscriptions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(sub.displayName),
                  subtitle: sub.maskedUrl.isEmpty ? null : Text(sub.maskedUrl),
                  trailing: IconButton(
                    icon: const Icon(Icons.sync_rounded),
                    tooltip: 'Update subscription',
                    onPressed: _busy
                        ? null
                        : () => _updateSubscriptions([sub.id]),
                  ),
                ),
              if (state.subscriptions.length > 1)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () => _updateSubscriptions(
                            state.subscriptions.map((s) => s.id).toList(),
                          ),
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: const Text('Update all'),
                  ),
                ),
            ],
          ),
  );

  Widget _rulesCard(PassWall2State state) => _card(
    title: 'Rules & access control',
    icon: Icons.rule_outlined,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final acl in state.aclRules)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              acl.enabled
                  ? Icons.person_outline_rounded
                  : Icons.person_off_outlined,
            ),
            title: Text(acl.displayName),
            subtitle: Text(
              acl.node.isEmpty
                  ? 'Node: global node'
                  : 'Node: ${state.nodeLabel(acl.node)}',
            ),
            trailing: Switch(
              value: acl.enabled,
              onChanged: _busy ? null : (v) => _toggleAcl(acl, v),
            ),
          ),
        for (final shunt in state.shuntRules)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.alt_route_rounded),
            title: Text(shunt.displayName),
            subtitle: const Text('Shunt rule'),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Toggle ACL rules here; edit rule details in LuCI.',
            style: TextStyle(fontStyle: FontStyle.italic),
          ),
        ),
      ],
    ),
  );

  Widget _allNodesCard(PassWall2State state) => _card(
    title: 'All nodes (${state.nodes.length})',
    icon: Icons.list_alt_rounded,
    child: state.nodes.isEmpty
        ? const Text('No nodes imported yet.')
        : Column(
            children: [
              for (final node in state.nodes)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    node.id == state.node ||
                            (state.globalNode?.isShunt == true &&
                                node.id == state.globalNode!.defaultNode) ||
                            state.socksInstances.any(
                              (x) => x.enabled && x.node == node.id,
                            )
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color:
                        node.id == state.node ||
                            (state.globalNode?.isShunt == true &&
                                node.id == state.globalNode!.defaultNode) ||
                            state.socksInstances.any(
                              (x) => x.enabled && x.node == node.id,
                            )
                        ? Colors.green
                        : null,
                  ),
                  title: Text(node.displayName),
                  subtitle: Text(
                    [
                      if (node.subtitle.isNotEmpty) node.subtitle,
                      for (final x in state.socksInstances)
                        if (x.node == node.id) 'In use by ${x.displayName}',
                    ].join(' · '),
                  ),
                  trailing: node.address.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.network_ping_rounded),
                          tooltip: 'Ping from router',
                          onPressed: _busy ? null : () => _pingNode(node),
                        ),
                  onTap: _busy ? null : () => _tapNode(node),
                ),
            ],
          ),
  );
}

class _NodePickerSheet extends StatefulWidget {
  final String title;
  final List<PassWall2Node> nodes;
  final String currentValue;
  final bool allowDirect;

  /// Non-node targets (e.g. SOCKS configs) shown above the node list.
  final List<({String value, String title, String subtitle})> extraEntries;

  const _NodePickerSheet({
    required this.title,
    required this.nodes,
    required this.currentValue,
    this.allowDirect = false,
    this.extraEntries = const [],
  });

  @override
  State<_NodePickerSheet> createState() => _NodePickerSheetState();
}

class _NodePickerSheetState extends State<_NodePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.nodes.where((n) => n.matches(_query)).toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search nodes…',
                    prefixIcon: Icon(Icons.search_rounded),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: [
                    for (final entry in widget.extraEntries)
                      ListTile(
                        leading: Icon(
                          entry.value == widget.currentValue
                              ? Icons.check_circle_rounded
                              : Icons.settings_ethernet_rounded,
                          color: entry.value == widget.currentValue
                              ? Colors.green
                              : null,
                        ),
                        title: Text(entry.title),
                        subtitle: Text(entry.subtitle),
                        onTap: () => Navigator.of(context).pop(entry.value),
                      ),
                    if (widget.allowDirect)
                      ListTile(
                        leading: Icon(
                          widget.currentValue == '_direct'
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                        ),
                        title: const Text('Direct (no proxy)'),
                        onTap: () => Navigator.of(context).pop('_direct'),
                      ),
                    const Divider(height: 1),
                    for (final node in filtered)
                      ListTile(
                        leading: Icon(
                          node.id == widget.currentValue
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          color: node.id == widget.currentValue
                              ? Colors.green
                              : null,
                        ),
                        title: Text(node.displayName),
                        subtitle: node.subtitle.isEmpty
                            ? null
                            : Text(node.subtitle),
                        onTap: () => Navigator.of(context).pop(node.id),
                      ),
                    if (filtered.isEmpty)
                      const ListTile(title: Text('No nodes match.')),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextSheet extends StatelessWidget {
  final String title;
  final String text;

  const _TextSheet({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded),
                    tooltip: 'Copy',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        LuciToastManager.showSuccess(context, 'Copied');
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: SelectableText(
                  text,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
