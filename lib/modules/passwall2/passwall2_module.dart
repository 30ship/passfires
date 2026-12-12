// Copyright (C) 2026 @nightcodex7
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/material.dart';
import '../core/luci_module.dart';
import 'screens/passwall2_screen.dart';
import 'widgets/passwall2_dashboard_card.dart';

/// Module descriptor for PassWall2 (luci-app-passwall2) management.
class PassWall2Module extends LuciModule {
  @override
  String get id => 'passwall2';

  @override
  String get name => 'PassWall2';

  @override
  String get description =>
      'Proxy nodes, on/off, node & shunt switching, subscriptions & logs';

  @override
  IconData get icon => Icons.shield_outlined;

  @override
  IconData get selectedIcon => Icons.shield_rounded;

  @override
  LuciModuleCategory get category => LuciModuleCategory.network;

  @override
  int get priority => 34;

  @override
  Widget buildScreen(BuildContext context, {Map<String, dynamic>? params}) {
    return const PassWall2Screen();
  }

  @override
  Widget? buildDashboardWidget(BuildContext context) {
    return const PassWall2DashboardCard();
  }
}
