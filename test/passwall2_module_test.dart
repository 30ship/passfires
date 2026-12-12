// Copyright (C) 2026 @nightcodex7
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:yet_another_luci_app/modules/passwall2/models/passwall2_models.dart';

void main() {
  group('PassWall2State.fromUciResponse', () {
    final sample = [
      0,
      {
        'values': {
          'cfg0global': {
            '.type': 'global',
            '.name': 'cfg0global',
            'enabled': '1',
            'node': 'rulenode',
            'localhost_proxy': '1',
            'client_proxy': '0',
            'acl_enable': '1',
            'socks_enabled': '0',
          },
          'rulenode': {
            '.type': 'nodes',
            'remarks': 'rulenode',
            'type': 'Xray',
            'protocol': '_shunt',
            'default_node': 'node1',
          },
          'node1': {
            '.type': 'nodes',
            'remarks': 'Amsterdam 01',
            'type': 'Xray',
            'protocol': 'vless',
            'address': 'ams.example.net',
            'port': '443',
            'group': 'MySub',
            'password': 'should-never-surface',
          },
          'node2': {
            '.type': 'nodes',
            'remarks': 'Frankfurt 02',
            'type': 'sing-box',
            'protocol': 'hysteria2',
            'address': 'fra.example.net',
            'port': '8443',
          },
          'sub1': {
            '.type': 'subscribe_list',
            'remarks': 'MySub',
            'url': 'https://sub.example.net/secret-token-path',
          },
          'acl1': {
            '.type': 'acl_rule',
            'remarks': 'TV',
            'enabled': '1',
            'node': '_direct',
          },
          'shunt1': {'.type': 'shunt_rules', 'remarks': 'Streaming'},
          'socks1': {
            '.type': 'socks',
            'enabled': '1',
            'node': 'node2',
            'port': '1081',
          },
        },
      },
    ];

    test('parses global, nodes, subscriptions, acl and shunt rules', () {
      final state = PassWall2State.fromUciResponse(
        sample,
        servicePresent: true,
        serviceRunning: true,
      );
      expect(state.installed, isTrue);
      expect(state.enabled, isTrue);
      expect(state.globalSectionId, 'cfg0global');
      expect(state.node, 'rulenode');
      expect(state.globalNode?.isShunt, isTrue);
      expect(state.globalNode?.defaultNode, 'node1');
      expect(state.localhostProxy, isTrue);
      expect(state.clientProxy, isFalse);
      expect(state.aclEnable, isTrue);
      expect(state.socksEnabled, isFalse);
      expect(state.nodes, hasLength(3));
      expect(state.nodeLabel('node1'), 'Amsterdam 01');
      expect(state.nodeLabel('rulenode'), 'rulenode (shunt)');
      expect(state.nodeLabel('_direct'), 'Direct (no proxy)');
      expect(state.nodeLabel('nil'), 'None');
      expect(state.nodeLabel(''), 'None');
      expect(state.aclRules.single.node, '_direct');
      expect(state.subscriptions.single.displayName, 'MySub');
      expect(state.aclRules.single.displayName, 'TV');
      expect(state.shuntRules.single.displayName, 'Streaming');
      expect(state.socksInstances.single.port, '1081');
      expect(state.socksInstances.single.node, 'node2');
      expect(state.socksById('socks1')?.displayName, 'Socks Config [1081]');
      // Shunt default may point at a SOCKS config; label resolves through it.
      expect(state.nodeLabel('socks1'), contains('Socks Config [1081]'));
    });

    test('never exposes node credentials or subscription tokens', () {
      final state = PassWall2State.fromUciResponse(sample);
      expect(state.nodes.first.subtitle, isNot(contains('should-never')));
      expect(
        state.subscriptions.single.maskedUrl,
        'https://sub.example.net/•••',
      );
    });

    test('missing config means not installed', () {
      expect(PassWall2State.fromUciResponse([4]).installed, isFalse);
      expect(PassWall2State.fromUciResponse(null).installed, isFalse);
      expect(
        PassWall2State.fromUciResponse([
          0,
          {'values': <String, dynamic>{}},
        ]).installed,
        isFalse,
      );
      // Nodes without a global section are not a usable install.
      expect(
        PassWall2State.fromUciResponse([
          0,
          {
            'values': {
              'node1': {'.type': 'nodes', 'remarks': 'x'},
            },
          },
        ]).installed,
        isFalse,
      );
    });
  });

  group('helpers', () {
    test('ubusSucceeded / execStdout', () {
      expect(ubusSucceeded([0, {}]), isTrue);
      expect(ubusSucceeded([5]), isFalse);
      expect(
        execStdout([
          0,
          {'code': 0, 'stdout': 'hello'},
        ]),
        'hello',
      );
    });

    test('shell-safety validators', () {
      expect(isSafeSectionId('cfg01a2b3'), isTrue);
      expect(isSafeSectionId('a; rm -rf /'), isFalse);
      expect(isSafeHost('ams.example.net'), isTrue);
      expect(isSafeHost('1.2.3.4'), isTrue);
      expect(isSafeHost('-oProxyCommand=x'), isFalse);
      expect(isSafeHost('a b'), isFalse);
    });

    test('node search matches name/protocol/address', () {
      const node = PassWall2Node(
        id: 'n1',
        remarks: 'Amsterdam 01',
        protocol: 'vless',
        address: 'ams.example.net',
      );
      expect(node.matches('amster'), isTrue);
      expect(node.matches('VLESS'), isTrue);
      expect(node.matches('tokyo'), isFalse);
    });
  });
}
