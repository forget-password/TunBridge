import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tun_bridge/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel diagChannel = MethodChannel('com.tunbridge/diagnostics');
  const MethodChannel mgmtChannel = MethodChannel('com.tunbridge/management');

  bool helperInstalled = true;
  bool vpnRunning = false;
  bool directBypassRunning = false;
  bool bridgeUp = true;

  setUp(() {
    helperInstalled = true;
    vpnRunning = false;
    directBypassRunning = false;
    bridgeUp = true;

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
            'running': vpnRunning || directBypassRunning,
            'mode': vpnRunning
                ? 'vpn'
                : (directBypassRunning ? 'direct_bypass' : 'idle'),
            'killSwitchLocked': false,
            'utunName': vpnRunning ? 'utun9' : '',
            'pfAnchor': 'com.apple/050.tunbridge',
            'activeRules': vpnRunning
                ? '# live memory anchor'
                : (directBypassRunning ? '# direct bypass anchor' : ''),
            'socksPort': vpnRunning ? 7897 : 0,
            'message': vpnRunning ? '运行中' : '空闲 0 进程',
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
            'activeRules': '# direct bypass anchor',
            'socksPort': 0,
            'message': '已启用热点直连跳过宿主机 VPN',
          };
        case 'startVpnBridge':
          vpnRunning = true;
          directBypassRunning = false;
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

    // Verify remaining 3 analysis tabs
    await tester.tap(find.text('代理与网络'));
    await tester.pumpAndSettle();
    expect(find.text('代理上游核心 (SOCKS5 Mixed-Port)'), findsOneWidget);

    await tester.tap(find.text('规则与引擎'));
    await tester.pumpAndSettle();
    expect(find.text('下次启动自动恢复'), findsOneWidget);
    expect(find.textContaining('方式 1：零配置改动'), findsOneWidget);
    expect(find.textContaining('方式 2：实验性自动拉起热点'), findsOneWidget);

    await tester.tap(find.text('快照与日志'));
    await tester.pumpAndSettle();
    expect(find.text('网络配置快照与基线还原记录'), findsOneWidget);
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
}
