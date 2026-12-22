import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tun_bridge/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel diagChannel = MethodChannel('com.tunbridge/diagnostics');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(diagChannel, (MethodCall call) async {
      if (call.method == 'collectSnapshot') {
        return <String, Object>{
          'capturedAt': '22:58:48',
          'hostHardware': 'Apple M4 (Mac16,12)',
          'hostOsVersion': 'Version 15.8.2 (Build 24H232)',
          'ipForwardingV4': 0,
          'ipForwardingV6': 0,
          'upstreamInterface': 'en7',
          'upstreamIp': '192.168.99.138/23',
          'upstreamGateway': '192.168.99.254',
          'rateSourceInterface': 'en7',
          'rxKbps': 128.4,
          'txKbps': 34.2,
          'hotspotSsid': 'maolindeMacBook-Air',
          'natPrimaryDevice': 'en7',
          'natType': 'Nat64',
          'natEnabled': false,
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
            <String, Object>{
              'name': 'utun1024',
              'displayRole': '宿主机 VPN 隧道',
              'role': 'mihomoUtun',
              'ipv4': '198.18.0.1/30 -> 198.18.0.1',
              'ipv6': '—',
              'mtu': 1500,
              'isActive': true,
              'summary': '承载宿主机 1/8..128.0/1 拆分路由',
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
          'riskFindings': <Map<String, Object>>[
            <String, Object>{
              'code': 'NAT64',
              'title': '系统共享配置包含 NatType = Nat64',
              'currentState': 'com.apple.nat.plist',
              'protectionRule': '独立 PF 锚点默认阻断非链路本地 IPv6',
              'isWarning': true,
            },
          ],
        };
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(diagChannel, null);
  });

  testWidgets(
      'TunBridge binds live Swift diagnostics channel and renders at 960x640',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(960, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const TunBridgeApp(enableLiveTicker: false));
    await tester.pumpAndSettle();

    expect(find.text('TunBridge'), findsOneWidget);
    expect(find.text('maolindeMacBook-Air'), findsOneWidget);
    expect(find.textContaining('Clash-Neo (127.0.0.1:7897)'), findsOneWidget);

    await tester.tap(find.text('启动网关...'));
    await tester.pumpAndSettle();

    expect(find.textContaining('启动热点透明代理网关'), findsOneWidget);
    await tester.tap(find.text('全选授权项'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('批准并启动'));
    await tester.pumpAndSettle();

    expect(find.text('正在共享代理'), findsOneWidget);

    await tester.tap(find.text('测试断流保护'));
    await tester.pumpAndSettle();

    expect(find.text('防泄漏已锁定'), findsOneWidget);

    await tester.tap(find.text('代理与网络'));
    await tester.pumpAndSettle();
    expect(find.text('代理上游核心 (SOCKS5 Mixed-Port)'), findsOneWidget);

    await tester.tap(find.text('规则与引擎'));
    await tester.pumpAndSettle();
    expect(find.textContaining('com.apple/050.tunbridge'), findsWidgets);

    await tester.tap(find.text('快照与日志'));
    await tester.pumpAndSettle();
    expect(find.text('网络配置快照与基线还原记录'), findsOneWidget);
  });
}
