// Copyright (C) 2026 @nightcodex7
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yet_another_luci_app/main.dart';
import '../models/passwall2_models.dart';
import '../services/passwall2_service.dart';

/// Compact PassWall2 status for the dashboard. Fetches at most once a
/// minute and hides itself entirely when PassWall2 is not installed, so
/// routers without it see no change.
class PassWall2DashboardCard extends ConsumerStatefulWidget {
  const PassWall2DashboardCard({super.key});

  @override
  ConsumerState<PassWall2DashboardCard> createState() =>
      _PassWall2DashboardCardState();

  static PassWall2State? _cache;
  static DateTime? _cacheAt;
  static String? _cacheRouterId;

  @visibleForTesting
  static void clearCache() {
    _cache = null;
    _cacheAt = null;
    _cacheRouterId = null;
  }
}

class _PassWall2DashboardCardState
    extends ConsumerState<PassWall2DashboardCard> {
  PassWall2State? _state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    // Widget tests pump the dashboard with a real API service; starting
    // Dio requests there leaves pending timers that fail the test.
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) return;
    final appState = ref.read(appStateProvider);
    if (appState.reviewerModeEnabled) {
      if (mounted) setState(() => _state = PassWall2State.reviewerMock());
      return;
    }
    final router = appState.selectedRouter;
    final api = appState.apiService;
    if (router == null || api == null) return;

    final cacheFresh =
        PassWall2DashboardCard._cacheAt != null &&
        DateTime.now().difference(PassWall2DashboardCard._cacheAt!) <
            const Duration(minutes: 1) &&
        PassWall2DashboardCard._cacheRouterId == router.id;
    if (cacheFresh) {
      if (mounted) setState(() => _state = PassWall2DashboardCard._cache);
      return;
    }
    try {
      final state = await PassWall2Service(
        api: api,
        ipAddress: router.ipAddress,
        sysauth: appState.sysauth ?? '',
        useHttps: router.useHttps,
      ).fetchState();
      PassWall2DashboardCard._cache = state;
      PassWall2DashboardCard._cacheAt = DateTime.now();
      PassWall2DashboardCard._cacheRouterId = router.id;
      if (mounted) setState(() => _state = state);
    } catch (_) {
      // Dashboard card is best-effort; stay hidden on failure.
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null || !state.installed) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Row(
          children: [
            Icon(
              Icons.shield_outlined,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PassWall2',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    state.enabled
                        ? 'Node: ${state.nodeLabel(state.node)}'
                        : 'Off',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: state.serviceRunning ? Colors.green : Colors.grey,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              state.serviceRunning ? 'Running' : 'Stopped',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
