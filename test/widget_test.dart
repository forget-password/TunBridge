import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tun_bridge/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel diagChannel = MethodChannel('com.tunbridge/diagnostics');
  const MethodChannel mgmtChannel = MethodChannel('com.tunbridge/management');

  bool helperInstalled = true;
  bool helperNeedsUpdate = true;
  bool vpnRunning = false;
  bool directBypassRunning = false;
  bool lanBridgeRunning = false;
  bool bridgeUp = true;
  bool adbConnected = false;
  String lastPairedCode = '';
  Map<String, Object> savedTrafficRules = <String, Object>{
    'clientPolicies': <Object>[],
    'portForwards': <Object>[],
    'customDnsRules': <Object>[],
  };
  Map<Object?, Object?>? lastAppliedSpec;
  bool pcapCapturing = false;

  setUp(() {
    helperInstalled = true;
    helperNeedsUpdate = true;
    vpnRunning = false;
    directBypassRunning = false;
    lanBridgeRunning = false;
    bridgeUp = true;
    adbConnected = false;
    lastPairedCode = '';
    savedTrafficRules = <String, Object>{
      'clientPolicies': <Object>[],
      'portForwards': <Object>[],
      'customDnsRules': <Object>[],
    };
    lastAppliedSpec = null;
    pcapCapturing = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mgmtChannel, (MethodCall call) async {
      switch (call.method) {
        case 'loadPreferences':
          return <String, Object>{
            'autoResumeEnabled': true,
            'autoStartMode': 'guided',
            'lastHotspotWanted': false,
            'lastVpnBridgeWanted': false,
          };
        case 'savePreferences':
          final Map<Object?, Object?> args =
              (call.arguments as Map<Object?, Object?>?) ?? <Object?, Object?>{};
          return <String, Object>{
            'autoResumeEnabled': args['autoResumeEnabled'] as bool? ?? true,
            'autoStartMode': args['autoStartMode'] as String? ?? 'guided',
            'lastHotspotWanted': args['lastHotspotWanted'] as bool? ?? false,
            'lastVpnBridgeWanted': args['lastVpnBridgeWanted'] as bool? ?? false,
          };
        case 'listSnapshots':
          return <Map<String, Object>>[
            <String, Object>{
              'snapshotId': 'SNAP-20261228-163000',
              'timestamp': '16:30:00',
              'reason': '只读基线备份',
              'pfSummary': 'pf.conf#6fb5b26091 • ip.fwd=1 • nat=1',
              'routeSummary': 'default -> 192.168.99.254 (en7) • TUN: utun1024',
              'restoredCleanly': true,
            },
          ];
        case 'inspectHotspotRuntime':
          return <String, Object>{
            'internetSharingRunning': bridgeUp,
            'bootpdRunning': bridgeUp,
            'bridgeName': 'bridge100',
            'bridgeIp': bridgeUp ? '192.168.2.1' : '',
            'bridgeSubnet': '192.168.2.0/24',
            'bridgeUp': bridgeUp,
            'apActive': bridgeUp,
            'upstreamInterface': 'en7',
            'natPrimaryDevice': 'en7',
            'hostTunActive': true,
            'accessibilityTrusted': false,
            'canStartWifiHotspot': true,
            'blockerReason': '',
            'advisoryNote': '',
          };
        case 'inspectHelperStatus':
          return <String, Object>{
            'installed': helperInstalled,
            'needsUpdate': helperNeedsUpdate,
            'running': vpnRunning || directBypassRunning || lanBridgeRunning,
            'mode': vpnRunning
                ? 'vpn'
                : (directBypassRunning
                    ? 'direct_bypass'
                    : (lanBridgeRunning ? 'lan_bridge' : 'idle')),
            'killSwitchLocked': false,
            'utunName': vpnRunning ? 'utun9' : '',
            'pfAnchor': 'com.apple/050.tunbridge',
            'activeRules': '',
            'socksPort': vpnRunning ? 7897 : 0,
            'message': vpnRunning ? '运行中' : '空闲 0 进程',
          };
        case 'installHelper':
          helperInstalled = true;
          helperNeedsUpdate = false;
          return <String, Object>{
            'succeeded': true,
            'installed': true,
            'needsUpdate': false,
            'message': '按需授权服务已更新为最新版本',
          };
        case 'startDirectBypass':
          vpnRunning = false;
          directBypassRunning = true;
          return <String, Object>{
            'succeeded': true,
            'running': true,
            'mode': 'direct_bypass',
            'killSwitchLocked': false,
            'utunName': '',
            'pfAnchor': 'com.apple/050.tunbridge',
            'activeRules': '',
            'socksPort': 0,
            'message': '已启用热点直连跳过宿主机 VPN',
          };
        case 'startLanBridge':
          vpnRunning = false;
          directBypassRunning = false;
          lanBridgeRunning = true;
          return <String, Object>{
            'succeeded': true,
            'running': true,
            'mode': 'lan_bridge',
            'killSwitchLocked': false,
            'utunName': '',
            'pfAnchor': 'com.apple/050.tunbridge',
            'activeRules': '',
            'socksPort': 0,
            'message': '已启用热点跨网卡局域网互联桥接',
          };
        case 'startVpnBridge':
          vpnRunning = true;
          directBypassRunning = false;
          lanBridgeRunning = false;
          return <String, Object>{
            'succeeded': true,
            'running': true,
            'mode': 'vpn',
            'killSwitchLocked': false,
            'utunName': 'utun9',
            'pfAnchor': 'com.apple/050.tunbridge',
            'activeRules': '# live memory anchor',
            'socksPort': 7897,
            'message': '已启动专属隧道 utun9 并加载内存态 PF 锚点 com.apple/050.tunbridge',
          };
        case 'stopVpnBridge':
          vpnRunning = false;
          directBypassRunning = false;
          lanBridgeRunning = false;
          return <String, Object>{
            'succeeded': true,
            'running': false,
            'mode': 'idle',
            'killSwitchLocked': false,
            'utunName': '',
            'pfAnchor': 'com.apple/050.tunbridge',
            'activeRules': '',
            'socksPort': 0,
            'message': '已清空内存态 PF 子锚点并销毁专属 utun 隧道',
          };
        case 'verifyHostVpnHealth':
          return <String, Object>{
            'healthy': true,
            'rttMs': 0.35,
            'summary': '宿主机 VPN 健康 (SOCKS5 握手 0.35 ms • 出口 en7)',
            'checks': <Map<String, Object>>[
              <String, Object>{
                'name': 'Mihomo SOCKS5 协议握手',
                'passed': true,
                'detail': 'RFC 1928 SOCKS5 握手成功 (0.35 ms)',
              },
            ],
          };
        case 'verifyBaseline':
          return <String, Object>{
            'passed': true,
            'snapshotId': 'SNAP-20261228-163000',
            'summary': '基线核对通过',
            'checks': <Map<String, Object>>[],
          };
        case 'inspectAdbStatus':
          return <String, Object>{
            'adbAvailable': true,
            'adbPath': '/Users/maolin/Library/Android/sdk/platform-tools/adb',
            'devices': <Map<String, Object>>[
              <String, Object>{
                'id': '192.168.2.2',
                'deviceName': 'M2102J2SC',
                'ipAddress': '192.168.2.2',
                'connectPort': 42161,
                'pairingPort': 0,
                'state': adbConnected ? 'connected' : 'discovered',
                'serial': adbConnected ? '192.168.2.2:42161' : '',
                'apiLevel': '36',
                'onHotspot': true,
              },
            ],
          };
        case 'adbConnect':
          adbConnected = true;
          return <String, Object>{
            'succeeded': true,
            'message': 'connected to 192.168.2.2:42161',
          };
        case 'adbPair':
          final Map<Object?, Object?> args =
              (call.arguments as Map<Object?, Object?>?) ?? <Object?, Object?>{};
          lastPairedCode = args['pairingCode'] as String? ?? '';
          adbConnected = true;
          return <String, Object>{
            'succeeded': true,
            'message': '配对成功，已自动连接 192.168.2.2:42161',
          };
        case 'adbDisconnect':
          adbConnected = false;
          return <String, Object>{
            'succeeded': true,
            'message': 'disconnected 192.168.2.2:42161',
          };
        case 'adbRestartServer':
          return <String, Object>{
            'succeeded': true,
            'message': '已重启 ADB 服务',
          };
        case 'loadTrafficRules':
          return savedTrafficRules;
        case 'saveTrafficRules':
          final Map<Object?, Object?> args =
              (call.arguments as Map<Object?, Object?>?) ?? <Object?, Object?>{};
          savedTrafficRules = <String, Object>{
            'clientPolicies':
                (args['clientPolicies'] as List<Object?>?) ?? <Object>[],
            'portForwards':
                (args['portForwards'] as List<Object?>?) ?? <Object>[],
            'customDnsRules':
                (args['customDnsRules'] as List<Object?>?) ?? <Object>[],
          };
          return savedTrafficRules;
        case 'applyGatewaySpec':
          final Map<Object?, Object?> args =
              (call.arguments as Map<Object?, Object?>?) ?? <Object?, Object?>{};
          lastAppliedSpec = args['spec'] as Map<Object?, Object?>?;
          return <String, Object>{
            'succeeded': true,
            'running': true,
            'mode': (lastAppliedSpec?['mode'] as String?) ?? 'direct_bypass',
            'killSwitchLocked': false,
            'utunName': 'utun9',
            'pfAnchor': 'com.apple/050.tunbridge',
            'activeRules': '# hot-reloaded spec',
            'socksPort': 7897,
            'message': '已热更新内存态策略',
          };
        case 'pcapStart':
          pcapCapturing = true;
          return <String, Object>{
            'ok': true,
            'capturing': true,
            'interface': 'bridge100',
            'filterSummary': 'bridge100 • DNS',
            'capturedPackets': 2,
            'capturedBytes': 320,
            'pcapFilePath': '/tmp/tunbridge-capture.pcap',
            'elapsedSec': 3,
            'packets': <Map<String, Object>>[
              <String, Object>{
                'seq': 1,
                'timestamp': '13:50:01.120',
                'protocol': 'DNS',
                'src': '192.168.2.2:54321',
                'dst': '10.255.255.2:53',
                'length': 74,
                'info': 'DNS Query A api.github.com',
              },
            ],
            'message': '已开始抓包',
          };
        case 'pcapStop':
          pcapCapturing = false;
          return <String, Object>{
            'ok': true,
            'capturing': false,
            'interface': 'bridge100',
            'filterSummary': 'bridge100 • DNS',
            'capturedPackets': 2,
            'capturedBytes': 320,
            'pcapFilePath': '/tmp/tunbridge-capture.pcap',
            'elapsedSec': 5,
            'packets': <Map<String, Object>>[
              <String, Object>{
                'seq': 1,
                'timestamp': '13:50:01.120',
                'protocol': 'DNS',
                'src': '192.168.2.2:54321',
                'dst': '10.255.255.2:53',
                'length': 74,
                'info': 'DNS Query A api.github.com',
              },
            ],
            'message': '抓包已停止',
          };
        case 'pcapStatus':
          return <String, Object>{
            'ok': true,
            'capturing': pcapCapturing,
            'interface': 'bridge100',
            'filterSummary': 'bridge100 • DNS',
            'capturedPackets': 2,
            'capturedBytes': 320,
            'pcapFilePath': '/tmp/tunbridge-capture.pcap',
            'elapsedSec': 4,
            'packets': <Map<String, Object>>[
              <String, Object>{
                'seq': 1,
                'timestamp': '13:50:01.120',
                'protocol': 'DNS',
                'src': '192.168.2.2:54321',
                'dst': '10.255.255.2:53',
                'length': 74,
                'info': 'DNS Query A api.github.com',
              },
            ],
            'message': 'ok',
          };
        case 'exportPcapFile':
          return <String, Object>{
            'succeeded': true,
            'exportedPath': '/Users/maolin/Downloads/TunBridge-Capture.pcap',
            'message': '已导出 PCAP',
          };
        default:
          return true;
      }
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(diagChannel, (MethodCall call) async {
      if (call.method == 'collectSnapshot') {
        return <String, Object>{
          'capturedAt': '16:35:00',
          'hostHardware': 'Apple M4 (Mac16,12)',
          'hostOsVersion': 'Version 15.8.2 (Build 24H232)',
          'ipForwardingV4': 1,
          'ipForwardingV6': 0,
          'upstreamInterface': 'en7',
          'upstreamIp': '192.168.99.138/23',
          'upstreamGateway': '192.168.99.254',
          'rateSourceInterface': 'bridge100',
          'rxKbps': 128.4,
          'txKbps': 34.2,
          'hotspotSsid': 'maolindeMacBook-Air',
          'natPrimaryDevice': 'en7',
          'natType': 'Nat64',
          'natEnabled': true,
          'scopedDnsSummary': 'Scoped 10 (en7) -> 114.114.114.114',
          'interfaces': <Map<String, Object>>[
            <String, Object>{
              'name': 'en7',
              'displayRole': '物理上游网卡',
              'role': 'upstreamPhysical',
              'ipv4': '192.168.99.138/23',
              'ipv6': 'fe80::10b8',
              'mtu': 1500,
              'isActive': true,
              'summary': '默认网关 192.168.99.254 • 物理互联网出口',
            },
          ],
          'mihomoInstances': <Map<String, Object>>[
            <String, Object>{
              'id': 'clash-neo',
              'clientName': 'Clash-Neo',
              'controlEndpoint': '/tmp/clash-neo/clash-neo-mihomo.sock',
              'mixedPort': 7897,
              'tunDevice': 'utun1024',
              'tunStack': 'system',
              'strictRoute': false,
              'isProcessRunning': true,
            },
          ],
          'dhcpLeases': <Map<String, Object>>[],
          'riskFindings': <Map<String, Object>>[],
        };
      }
      if (call.method == 'refreshConnectedClients') {
        return <Map<String, Object>>[
          <String, Object>{
            'hostname': 'Xiaomi-10S',
            'ipAddress': '192.168.2.2',
            'macAddress': '8c:aa:ce:94:6d:9e',
            'activeSessions': 2,
            'rateLabel': '在线',
          },
        ];
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(diagChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mgmtChannel, null);
  });

  testWidgets(
      'TunBridge renders dual switches (Wi-Fi Hotspot & VPN Bridge) and all 4 analysis tabs',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1120, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const TunBridgeApp(enableLiveTicker: false));
    await tester.pumpAndSettle();

    expect(find.text('TunBridge'), findsOneWidget);
    expect(find.text('1. Wi-Fi 热点（普通直连）'), findsOneWidget);
    expect(find.text('2. 热点走 VPN（内存态无痕转发）'), findsOneWidget);
    // When Wi-Fi hotspot is ON, VPN switch is OFF, and host TUN is active -> auto direct bypass!
    expect(find.text('运行中 (跳过宿主机 VPN 直连)'), findsOneWidget);
    expect(find.text('未开启 (内核直连绕过 TUN 中)'), findsOneWidget);

    // Toggle Switch 2 (Hotspot VPN forwarding) ON
    final Finder switches = find.byType(CupertinoSwitch);
    expect(switches, findsNWidgets(2));
    await tester.tap(switches.at(1));
    await tester.pumpAndSettle();

    expect(find.text('运行中 (已走 VPN)'), findsOneWidget);
    expect(find.text('透明代理中 (utun9)'), findsOneWidget);

    // Toggle Switch 2 OFF -> seamlessly switches back to direct bypass (no disconnect!)
    await tester.tap(switches.at(1));
    await tester.pumpAndSettle();
    expect(find.text('运行中 (跳过宿主机 VPN 直连)'), findsOneWidget);
    expect(find.text('未开启 (内核直连绕过 TUN 中)'), findsOneWidget);

    // Verify 1-click helper update button appears when installed helper binary differs
    expect(find.text('更新授权服务'), findsOneWidget);
    await tester.tap(find.text('更新授权服务'));
    await tester.pumpAndSettle();
    expect(find.text('更新授权服务'), findsNothing);

    // Verify ADB Wireless Debugging Bonjour discovery, 1-click connect, disconnect & pairing dialog
    expect(find.text('ADB 无线调试 (1)'), findsOneWidget);
    expect(find.text('M2102J2SC'), findsOneWidget);
    expect(find.text('192.168.2.2:42161'), findsOneWidget);

    final Finder connectBtn = find.text('一键连接');
    await tester.ensureVisible(connectBtn);
    await tester.tap(connectBtn);
    await tester.pumpAndSettle();
    expect(find.text('ADB 已连接'), findsOneWidget);

    final Finder disconnectBtn = find.text('断开');
    await tester.ensureVisible(disconnectBtn);
    await tester.tap(disconnectBtn);
    await tester.pumpAndSettle();
    expect(find.text('发现无线调试'), findsOneWidget);

    // Test pairing dialog flow -> pair & auto-connect
    final Finder pairBtn = find.text('配对码配对');
    await tester.ensureVisible(pairBtn);
    await tester.tap(pairBtn);
    await tester.pumpAndSettle();
    expect(find.text('ADB 无线调试配对与连接'), findsOneWidget);

    final Finder textFields = find.byType(EditableText);
    expect(textFields, findsNWidgets(3));
    await tester.enterText(textFields.at(1), '38887');
    await tester.enterText(textFields.at(2), '654321');
    await tester.tap(find.text('开始配对并连接'));
    await tester.pumpAndSettle();
    expect(lastPairedCode, '654321');
    expect(find.text('ADB 已连接'), findsOneWidget);

    // Test Reset ADB Server button
    final Finder resetBtn = find.text('重置 ADB 服务');
    await tester.ensureVisible(resetBtn);
    await tester.tap(resetBtn);
    await tester.pumpAndSettle();

    // Verify remaining 3 analysis tabs
    await tester.tap(find.text('代理与网络'));
    await tester.pumpAndSettle();
    expect(find.text('代理上游核心 (SOCKS5 Mixed-Port)'), findsOneWidget);

    await tester.tap(find.text('规则与引擎'));
    await tester.pumpAndSettle();
    expect(find.text('下次启动自动恢复'), findsOneWidget);
    expect(find.textContaining('224.0.0.0/4'), findsOneWidget);
    expect(find.textContaining('(\$upstream_if)'), findsOneWidget);
    expect(find.textContaining('route-to \$bridge_if'), findsOneWidget);
    expect(find.textContaining('mdns_collab_bridge'), findsOneWidget);
    expect(find.textContaining('ff02::/16'), findsOneWidget);
    expect(find.textContaining('方式 1：零配置改动'), findsOneWidget);
    expect(find.textContaining('方式 2：实验性自动拉起热点'), findsOneWidget);

    await tester.tap(find.text('快照与日志'));
    await tester.pumpAndSettle();
    expect(find.text('网络配置快照与基线还原记录'), findsOneWidget);
    expect(find.text('ADB'), findsWidgets);
    await tester.tap(find.text('核对恢复状态'));
    await tester.pumpAndSettle();
    expect(find.text('基线核对通过'), findsWidgets);

    // Toggle language from Chinese -> English -> Chinese
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Network Baseline Snapshots & Verification'), findsOneWidget);

    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(find.text('总览'), findsOneWidget);
  });

  testWidgets(
      'Traffic Control (device blacklist/rate-limit/split, port mapping, custom DNS) & Packet Capture work end-to-end',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const TunBridgeApp(enableLiveTicker: false));
    await tester.pumpAndSettle();

    // Test Connected Devices top-right Refresh button (active liveness probe)
    expect(find.text('接入设备 (0)'), findsOneWidget);
    final Finder refreshDevicesBtn = find.text('刷新');
    await tester.ensureVisible(refreshDevicesBtn);
    await tester.tap(refreshDevicesBtn);
    await tester.pumpAndSettle();
    expect(find.text('接入设备 (1)'), findsOneWidget);
    expect(find.text('Xiaomi-10S'), findsOneWidget);

    // Navigate to Traffic Control tab (already shows Xiaomi-10S from active refresh!)
    await tester.tap(find.text('设备与流量控制'));
    await tester.pumpAndSettle();

    expect(find.text('单设备开关（黑名单）、分流与限速 (1)'), findsOneWidget);
    expect(find.text('端口映射 (0)'), findsOneWidget);
    expect(find.text('自定义 DNS 规则 (0)'), findsOneWidget);

    // 1. Add a per-device policy (force direct + 2 MB/s rate limit)
    await tester.tap(find.text('添加设备策略'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('强制直连'));
    await tester.tap(find.text('2 MB/s'));
    await tester.tap(find.text('保存生效'));
    await tester.pumpAndSettle();

    expect(find.text('单设备开关（黑名单）、分流与限速 (1)'), findsOneWidget);
    expect(find.text('允许联网'), findsOneWidget);
    expect(find.text('强制直连'), findsOneWidget);
    expect(lastAppliedSpec, isNotNull);

    // Toggle the device access switch OFF -> Blacklist!
    final Finder deviceSwitch = find.byType(CupertinoSwitch).first;
    await tester.tap(deviceSwitch);
    await tester.pumpAndSettle();
    expect(find.text('已断网 (黑名单)'), findsOneWidget);

    // 2. Add a Port Forwarding rule (:8080 -> 192.168.2.2:8080)
    await tester.tap(find.text('新增端口映射'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存生效'));
    await tester.pumpAndSettle();
    expect(find.text('端口映射 (1)'), findsOneWidget);
    expect(find.textContaining('0.0.0.0:8080  ->  192.168.2.2:8080'), findsOneWidget);

    // 3. Add a Custom DNS Block rule (*.ads.example.com)
    final Finder addDnsBtn = find.text('新增 DNS 规则');
    await tester.ensureVisible(addDnsBtn);
    await tester.tap(addDnsBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('拦截域名 (NXDOMAIN)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '*.ads.example.com');
    await tester.tap(find.text('保存生效'));
    await tester.pumpAndSettle();
    expect(find.text('自定义 DNS 规则 (1)'), findsOneWidget);
    expect(find.text('*.ads.example.com'), findsOneWidget);

    // 4. Navigate to Packet Capture tab -> Start Capture -> Verify Dissected DNS Packet -> Stop & Export
    await tester.tap(find.text('抓包诊断'));
    await tester.pumpAndSettle();
    expect(find.text('BPF 实时抓包诊断与 Wireshark 导出'), findsOneWidget);

    await tester.tap(find.text('开始抓包'));
    await tester.pumpAndSettle();
    expect(find.textContaining('DNS Query A api.github.com'), findsOneWidget);

    await tester.tap(find.text('停止抓包'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出 .pcap (Wireshark)'));
    await tester.pumpAndSettle();
  });
}
