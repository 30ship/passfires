// Copyright (C) 2026 @nightcodex7
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:yet_another_luci_app/services/interfaces/api_service_interface.dart';
import '../models/passwall2_models.dart';

/// Talks to PassWall2 on the router through the app's existing LuCI RPC
/// session (ubus `uci` / `rc` / `file exec`). No extra credentials needed:
/// it reuses the router login the user already made in YALA.
class PassWall2Service {
  final IApiService api;
  final String ipAddress;
  final String sysauth;
  final bool useHttps;

  const PassWall2Service({
    required this.api,
    required this.ipAddress,
    required this.sysauth,
    required this.useHttps,
  });

  static const configName = 'passwall2';
  static const serviceName = 'passwall2';

  /// Reads the full PassWall2 config + init-service status.
  Future<PassWall2State> fetchState() async {
    final results = await Future.wait<dynamic>([
      api
          .call(
            ipAddress,
            sysauth,
            useHttps,
            object: 'uci',
            method: 'get',
            params: {'config': configName},
          )
          .catchError((_) => null),
      api
          .call(ipAddress, sysauth, useHttps, object: 'rc', method: 'list')
          .catchError((_) => null),
    ]);

    var present = false;
    var running = false;
    var svcEnabled = false;
    final rcRes = results[1];
    Map<String, dynamic>? services;
    if (rcRes is List && rcRes.length > 1 && rcRes[0] == 0 && rcRes[1] is Map) {
      services = Map<String, dynamic>.from(rcRes[1] as Map);
    } else if (rcRes is Map) {
      services = Map<String, dynamic>.from(rcRes);
    }
    final meta = services?[serviceName];
    if (meta is Map) {
      present = true;
      running = meta['running'] == true || meta['running'] == 1;
      svcEnabled = meta['enabled'] == true || meta['enabled'] == 1;
    }

    return PassWall2State.fromUciResponse(
      results[0],
      servicePresent: present,
      serviceRunning: running,
      serviceEnabled: svcEnabled,
    );
  }

  /// Sets options on one UCI section (global, a shunt node, an ACL rule…),
  /// commits, and (by default) restarts the service so the change takes
  /// effect immediately — same as pressing "Save & Apply" in LuCI.
  Future<bool> setSectionOptions(
    String sectionId,
    Map<String, String> values, {
    bool restart = true,
  }) async {
    if (sectionId.isEmpty) return false;
    final setRes = await api.uciSet(
      ipAddress,
      sysauth,
      useHttps,
      config: configName,
      section: sectionId,
      values: values,
    );
    if (!ubusSucceeded(setRes)) return false;
    final commitRes = await api.uciCommit(
      ipAddress,
      sysauth,
      useHttps,
      config: configName,
    );
    if (!ubusSucceeded(commitRes)) return false;
    if (!restart) return true;
    return serviceAction('restart');
  }

  Future<bool> serviceAction(String action) {
    assert(const {'start', 'stop', 'restart', 'reload'}.contains(action));
    return api.manageServiceAction(
      ipAddress,
      sysauth,
      useHttps,
      serviceName: serviceName,
      action: action,
    );
  }

  /// Runs PassWall2's own subscription updater for the given subscription
  /// section ids (`lua /usr/share/passwall2/subscribe.lua <id>...`), then
  /// restarts the service if it was enabled so new nodes are picked up.
  Future<bool> updateSubscriptions(
    List<String> subscriptionIds, {
    required bool restartAfter,
  }) async {
    final ids = subscriptionIds.where(isSafeSectionId).toList();
    if (ids.isEmpty) return false;
    final res = await api.systemExec(
      ipAddress,
      sysauth,
      useHttps,
      command: 'lua /usr/share/passwall2/subscribe.lua ${ids.join(' ')}',
    );
    if (!api.execSucceeded(res)) return false;
    if (restartAfter) return serviceAction('restart');
    return true;
  }

  /// Last lines of the PassWall2 log, falling back to the system log.
  Future<String> fetchLogs({int lines = 200}) async {
    final n = lines.clamp(10, 1000);
    final res = await api.systemExec(
      ipAddress,
      sysauth,
      useHttps,
      command:
          'tail -n $n /tmp/log/passwall2.log 2>/dev/null; '
          'echo "--- system log ---"; '
          'logread 2>/dev/null | grep -i passwall2 | tail -n 50',
    );
    final out = execStdout(res).trim();
    return out.isEmpty
        ? 'No PassWall2 log lines found. The service may not have run yet, '
              'or debug logging is off (LuCI → PassWall2 → Other Settings).'
        : out;
  }

  /// Pings a node's server from the router; returns the raw ping output.
  Future<String> pingNode(String address) async {
    if (!isSafeHost(address)) return 'Invalid node address.';
    final res = await api.systemExec(
      ipAddress,
      sysauth,
      useHttps,
      command: 'ping -c 3 -W 2 $address 2>&1',
    );
    final out = execStdout(res).trim();
    return out.isEmpty ? 'No reply from $address.' : out;
  }
}
