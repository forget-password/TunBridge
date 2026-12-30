enum AppLanguage { zh, en }

class AppStrings {
  const AppStrings(this.lang);

  final AppLanguage lang;

  bool get isEn => lang == AppLanguage.en;

  String t(String zh, String en) => isEn ? en : zh;

  // Sidebar & Toolbar
  String get groupGateway => t('网关', 'Gateway');
  String get groupSystem => t('系统', 'System');
  String get navOverview => t('总览', 'Overview');
  String get navProxyAndNetwork => t('代理与网络', 'Proxy & Network');
  String get navRulesAndEngine => t('规则与引擎', 'Rules & Engine');
  String get navSnapshotsAndLogs => t('快照与日志', 'Snapshots & Logs');

  String get stateStandby => t('网关待命', 'Standby');
  String get statePlainHotspot => t('普通直连热点', 'Plain Hotspot');
  String get stateDirectBypass => t('跳过 VPN 直连', 'Direct Bypass');
  String get stateHotspotVpn => t('热点走 VPN', 'Hotspot VPN');
  String get stateKillSwitch => t('防泄漏锁定', 'Kill-Switch Locked');

  String get tagIpv6Blocked => t('IPv6 阻断保护', 'IPv6 Fail-Closed');
  String get tagIpv6Allowed => t('IPv6 放行模式', 'IPv6 Pass-Through');
  String get btnSwitchLang => isEn ? '中文' : 'EN';

  // Dashboard
  String get btnEnableHotspot => t('去开启热点', 'Open Sharing');
  String get switch1Title => t('1. Wi-Fi 热点（普通直连）', '1. Wi-Fi Hotspot (Direct)');
  String get switch2Title =>
      t('2. 热点走 VPN（内存态无痕转发）', '2. Hotspot via VPN (Memory-Only)');

  String get wifiStatusOff => t('未开启', 'Off');
  String get wifiStatusPlain => t('运行中 (普通直连热点)', 'Active (Plain Direct)');
  String get wifiStatusDirectBypass =>
      t('运行中 (跳过宿主机 VPN 直连)', 'Active (Bypass Host VPN)');
  String get wifiStatusVpn => t('运行中 (已走 VPN)', 'Active (Via VPN)');

  String get vpnStatusNotInstalled => t('未安装授权服务', 'Helper Not Installed');
  String get vpnStatusIdle => t('未开启 (空闲 0 进程)', 'Off (0 Idle Procs)');
  String get vpnStatusBypass =>
      t('未开启 (内核直连绕过 TUN 中)', 'Off (Kernel Direct Bypass)');
  String vpnStatusRunning(String utun) =>
      isEn ? 'Tunneling ($utun)' : '透明代理中 ($utun)';
  String get vpnStatusLocked => t('防泄漏阻断锁定', 'Kill-Switch Locked');

  String proxyCoreLabel(String name, int port) => isEn
      ? 'Proxy Core: $name (127.0.0.1:$port)'
      : '代理核心: $name (127.0.0.1:$port)';
  String get proxyCoreNotFound =>
      t('未检测到 Mihomo / Clash 进程', 'No Mihomo / Clash process detected');
  String get btnInstalling => t('安装中...', 'Installing...');
  String get btnInstallHelper => t('安装按需授权服务', 'Install Helper');
  String get btnUpdateHelper => t('更新授权服务', 'Update Helper');
  String get btnUninstallHelper => t('卸载服务', 'Uninstall');

  String hostVpnHealthy(double rttMs) =>
      isEn ? 'Host VPN OK ($rttMs ms)' : '本机 VPN 正常 ($rttMs ms)';
  String get hostVpnUnhealthy =>
      t('本机 VPN 异常 (点击重检)', 'Host VPN Issue (Click to Recheck)');
  String get hostVpnCheckPrompt => t('点击自检本机 VPN', 'Check Host VPN');
  String outboundLabel(String upIf, String bridgeIf) => isEn
      ? 'Outbound: ${upIf.isEmpty ? "—" : upIf} • $bridgeIf'
      : '出口: ${upIf.isEmpty ? "—" : upIf} • $bridgeIf';
  String get btnSystemSharing => t('系统共享设置', 'Sharing Settings');

  // Throughput
  String get throughputTitle => t('实时转发吞吐', 'Live Throughput');
  String get rateInit => t('采样网卡: 初始化中', 'Interface: Initializing');
  String rateSource(String iface) =>
      isEn ? 'Interface: $iface (Kernel Counters)' : '采样网卡: $iface (实时内核计数)';
  String dnsMapTag(String subnet) =>
      isEn ? 'DNS Map: $subnet' : 'DNS 映射: $subnet';

  // Topology & Protocol Checks
  String get topologyTitle =>
      t('流量转发链路与协议自检', 'Forwarding Pipeline & Protocol Checks');
  String get hopHotspotBridge => t('Wi-Fi 热点网桥', 'Wi-Fi Hotspot Bridge');
  String get hopPfAnchor => t('PF 内存子锚点', 'PF Memory Anchor');
  String get hopPfIdle => t('未加载 (直连热点)', 'Idle (Plain Hotspot)');
  String get hopPfBypass => t('050.tunbridge (直连绕过)', '050.tunbridge (Bypass)');
  String get hopGoTunnel => t('Go 专属隧道', 'Go Tunnel Engine');
  String get hopGoIdle => t('空闲 (0 进程)', 'Idle (0 Procs)');
  String get hopGoBypass => t('纯内核直通 (0 隧道)', 'Kernel Direct (No utun)');
  String get hopNoProxy => t('未检测到代理', 'No Proxy Found');
  String get hopPortOffline => t('端口离线', 'Port Offline');
  String get hopOutboundGuard => t('物理出口守卫', 'Physical Outbound Guard');
  String get hopDisconnected => t('未连接', 'Disconnected');

  String get protoTcp => t('TCP 代理', 'TCP Proxy');
  String get protoUdp => t('UDP / QUIC', 'UDP / QUIC');
  String get protoDns => t('DNS 防泄漏', 'DNS Leak Guard');
  String get protoIpv6 => t('IPv6 保护', 'IPv6 Protection');
  String get protoWaitPort => t('等待代理端口', 'Waiting for Proxy');
  String get protoIpv6BlockHint =>
      t('PF 阻断非链路本地 IPv6', 'PF Blocks Public IPv6');
  String get protoIpv6PassHint => t('IPv6 放行模式', 'IPv6 Pass-Through');
  String get checkUntested => t('待启用', 'Idle');
  String get checkProtected => t('阻断保护', 'Protected');
  String get checkPassed => t('已接管', 'Active');
  String get checkFailed => t('异常', 'Failed');

  // Connected Devices
  String connectedDevicesTitle(int count) =>
      isEn ? 'Connected Devices ($count)' : '接入设备 ($count)';
  String get dhcpLeaseTag =>
      t('DHCP 租约监听: /var/db/dhcpd_leases', 'DHCP Leases: /var/db/dhcpd_leases');
  String get colDeviceName => t('设备名称', 'Device');
  String get colAssignedIp => t('分配 IP', 'Assigned IP');
  String get colMacAddress => t('MAC 地址', 'MAC Address');
  String get colActiveSessions => t('活跃会话', 'Sessions');
  String get colStatus => t('状态', 'Status');
  String get noDevicesHint => t('当前暂无热点客户端接入', 'No hotspot clients connected');

  // ADB Wireless Debugging
  String adbSectionTitle(int count) =>
      isEn ? 'ADB Wireless Debugging ($count)' : 'ADB 无线调试 ($count)';
  String get adbBonjourTag => t(
        '原生 Bonjour 发现 • _adb-tls-connect._tcp',
        'Native Bonjour • _adb-tls-connect._tcp',
      );
  String get adbNotInstalledTag =>
      t('未检测到本机 adb (Platform-Tools)', 'adb binary not found');
  String get btnAdbManual => t('手动配对 / 连接', 'Manual Pair / Connect');
  String get btnAdbResetServer => t('重置 ADB 服务', 'Reset ADB Server');
  String get btnAdbConnect => t('一键连接', 'Connect');
  String get btnAdbPair => t('配对码配对', 'Pair');
  String get btnAdbDisconnect => t('断开', 'Disconnect');
  String get adbTagHotspot => t('热点设备', 'Hotspot');
  String get adbStateConnected => t('ADB 已连接', 'Connected');
  String get adbStateUnauthorized => t('待手机授权确认', 'Unauthorized');
  String get adbStateOffline => t('连接离线', 'Offline');
  String adbStatePairingReady(int port) =>
      isEn ? 'Pairing Open (:$port)' : '配对弹窗就绪 (:$port)';
  String get adbStateDiscovered => t('发现无线调试', 'Ready to Connect');
  String get adbEmptyHint => t(
        '手机连上热点并在「开发者选项 → 无线调试」开启后，将自动发现动态端口；若 Android Studio 报 No route to host，点击右上角「重置 ADB 服务」即可修复。',
        'Enable "Developer options → Wireless debugging" on your hotspot phone to auto-discover its dynamic port. Click "Reset ADB Server" if IDE reports No route to host.',
      );
  String get adbDialogPairTitle =>
      t('ADB 无线调试配对与连接', 'ADB Wireless Pairing & Connection');
  String get adbDialogPairSubtitle => t(
        '在手机「无线调试 → 使用配对码配对设备」查看配对端口与 6 位配对码（配对成功后将自动连接调试端口）',
        'Open "Wireless debugging → Pair device with pairing code" on your phone',
      );
  String get adbModePairAndConnect => t('配对码配对', 'Pair with Code');
  String get adbModeDirectConnect => t('直接 IP:端口连接', 'Direct Connect');
  String get adbFieldHost => t('设备 IP 地址', 'Device IP Address');
  String get adbFieldPairingPort => t('配对弹窗端口', 'Pairing Port');
  String get adbFieldPairingCode => t('6 位配对码', '6-Digit Pairing Code');
  String get adbFieldConnectPort =>
      t('无线调试连接端口 (如 5555 或 4xxxx)', 'Connect Port (e.g. 5555 or 4xxxx)');
  String get btnCancel => t('取消', 'Cancel');
  String get btnConfirmPair => t('开始配对并连接', 'Pair & Connect');
  String get btnConfirmConnect => t('立即连接', 'Connect Now');

  // Proxy & Network Diagnostics
  String get proxyCoresTitle =>
      t('代理上游核心 (SOCKS5 Mixed-Port)', 'Upstream Proxy Core (SOCKS5 Mixed-Port)');
  String get tagAutoDetect => t('自动探测', 'Auto-Detect');
  String get statusOnline => t('在线', 'Online');
  String get statusOffline => t('未运行', 'Stopped');
  String get ifaceTopologyTitle => t('网络接口拓扑', 'Network Interface Topology');
  String get tagDynamicDetect =>
      t('动态识别 • 不依赖固定序号', 'Dynamic Detection • No Hardcoded Index');
  String get colInterface => t('接口', 'Interface');
  String get colRole => t('角色', 'Role');
  String get colIpAddrs => 'IPv4 / IPv6';
  String get colMtu => 'MTU';
  String get colSummary => t('状态说明', 'Status');
  String get riskAuditTitle =>
      t('系统路由与 DNS 冲突防护', 'Routing & DNS Conflict Protection');
  String riskDetectedState(String state) =>
      isEn ? 'Detected: $state' : '检测状态: $state';
  String riskProtectionRule(String rule) =>
      isEn ? 'Protection: $rule' : '防护策略: $rule';

  // Rules & Engine
  String copiedToast(String label) => isEn ? 'Copied $label' : '已复制 $label';
  String get btnCopy => t('复制', 'Copy');
  String get ipv6PolicyTitle => t('IPv6 流量策略', 'IPv6 Traffic Policy');
  String get ipv6BlockTitle => t('防泄漏阻断模式 (默认)', 'Fail-Closed Guard (Default)');
  String get ipv6BlockDesc => t(
        '拦截非链路本地 IPv6 与系统 NAT64 直连旁路',
        'Blocks public IPv6 & NAT64 bypass leaks',
      );
  String get ipv6PassTitle => t('IPv6 放行模式', 'IPv6 Pass-Through');
  String get ipv6PassDesc => t(
        '保留本地链路 IPv6，不强制阻断热点 IPv6 流量',
        'Keeps link-local IPv6 without blocking hotspot IPv6',
      );
  String get autoResumeTitle => t('下次启动自动恢复', 'Auto-Resume on Launch');
  String get mode1Title =>
      t('方式 1：零配置改动（默认，推荐）', 'Mode 1: Zero Config Edits (Default)');
  String get mode1Desc => t(
        '热点在线时全自动恢复 VPN 转发，热点未开时弹窗一键跳转系统设置。',
        'Never touches com.apple.nat.plist; auto-resumes VPN when hotspot is up, or opens Sharing Settings.',
      );
  String get mode2Title =>
      t('方式 2：实验性自动拉起热点（可选）', 'Mode 2: Experimental Auto-Start (Optional)');
  String get mode2Desc => t(
        '尝试通过授权服务自动拉起互联网共享（会修改系统 nat.plist，失败自动降级跳转系统设置）。',
        'Uses helper to set Enabled=1 in com.apple.nat.plist; may be blocked on newer macOS and falls back to Settings.',
      );
  String pfRulesTitle(String anchor) =>
      isEn ? 'PF Memory Sub-Anchor Rules ($anchor)' : 'PF 内存子锚点规则 ($anchor)';
  String get pfTagVpn => t('已加载 VPN 转发规则', 'VPN Rules Loaded');
  String get pfTagBypass => t('已加载直连绕过 TUN 规则', 'Direct Bypass Loaded');
  String get pfTagPreview => t('预览 (0 磁盘修改)', 'Preview (0 Disk Edits)');
  String get goEngineTitle =>
      t('Go 按需唤醒引擎 (tunbridge-helper)', 'Go On-Demand Engine (tunbridge-helper)');
  String get goTagInstalled =>
      t('按需唤醒 (空闲 0 进程)', 'On-Demand (0 Idle Procs)');
  String get goTagNotInstalled => t('未安装授权服务', 'Helper Not Installed');
  String get utunOnDemandLabel => t('utun (按需分配)', 'utun (on-demand)');

  // Snapshots & Logs
  String get snapshotsTitle =>
      t('网络配置快照与基线还原记录', 'Network Baseline Snapshots & Verification');
  String get btnSaveSnapshot => t('保存基线快照', 'Save Snapshot');
  String get btnVerifyBaseline => t('核对恢复状态', 'Verify Baseline');
  String get snapClean => t('基线一致', 'Baseline Match');
  String get snapActive => t('会话运行中', 'Session Active');
  String get logsTitle => t('系统与审计日志', 'System & Audit Logs');
}
