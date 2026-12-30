import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/packet_capture_models.dart';

class PacketCaptureView extends StatefulWidget {
  const PacketCaptureView({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  @override
  State<PacketCaptureView> createState() => _PacketCaptureViewState();
}

class _PacketCaptureViewState extends State<PacketCaptureView> {
  static const List<String> _protocols = <String>[
    'all',
    'dns',
    'tcp',
    'udp',
    'mdns',
    'icmp',
    'arp',
  ];

  late final TextEditingController _ipCtrl;
  late final TextEditingController _portCtrl;

  @override
  void initState() {
    super.initState();
    final pcap = widget.workspace.pcap;
    _ipCtrl = TextEditingController(text: pcap.clientIpFilter);
    _portCtrl = TextEditingController(
      text: pcap.portFilter > 0 ? '${pcap.portFilter}' : '',
    );
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  void _showNotice(String msg) {
    if (msg.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: MacDesktopPalette.cardAltBg,
        content: Text(
          msg,
          style: const TextStyle(
            color: MacDesktopPalette.textPrimary,
            fontSize: 12,
          ),
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  List<String> _availableInterfaces() {
    final Set<String> out = <String>{
      widget.workspace.hotspot.hotspotBridgeInterface,
    };
    if (widget.workspace.network.upstreamInterface.isNotEmpty) {
      out.add(widget.workspace.network.upstreamInterface);
    }
    if (widget.workspace.hotspot.activeUtunName.isNotEmpty) {
      out.add(widget.workspace.hotspot.activeUtunName);
    }
    return out.toList(growable: false);
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  Color _protoColor(String proto) {
    return switch (proto.toUpperCase()) {
      'DNS' => MacDesktopPalette.accentSky,
      'MDNS' => MacDesktopPalette.amber,
      'TCP' => MacDesktopPalette.accentBlue,
      'UDP' => MacDesktopPalette.emerald,
      'ICMP' => MacDesktopPalette.crimson,
      _ => MacDesktopPalette.textSecondary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = widget.workspace.tr;
    final pcap = widget.workspace.pcap;
    final PacketCaptureStatus st = pcap.status;
    final List<String> ifaces = _availableInterfaces();
    final List<CapturedPacketItem> reversed = st.packets.reversed.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        MacCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Text(
                        s.pcapControlTitle,
                        style: const TextStyle(
                          color: MacDesktopPalette.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      MonoTag(
                        text: s.pcapSafetyTag,
                        color: MacDesktopPalette.emerald,
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      if (pcap.isCapturing)
                        MacButton(
                          label: s.btnStopCapture,
                          compact: true,
                          primary: true,
                          tintColor: MacDesktopPalette.crimson,
                          icon: CupertinoIcons.stop_fill,
                          onPressed: pcap.isBusy
                              ? null
                              : () async {
                                  final String msg = await pcap.stopCapture();
                                  _showNotice(msg);
                                },
                        )
                      else
                        MacButton(
                          label: s.btnStartCapture,
                          compact: true,
                          primary: true,
                          icon: CupertinoIcons.play_fill,
                          onPressed: pcap.isBusy
                              ? null
                              : () async {
                                  pcap.setClientIpFilter(_ipCtrl.text);
                                  pcap.setPortFilter(
                                    int.tryParse(_portCtrl.text.trim()) ?? 0,
                                  );
                                  final String msg = await pcap.startCapture();
                                  _showNotice(msg);
                                },
                        ),
                      MacButton(
                        label: s.btnExportPcap,
                        compact: true,
                        icon: CupertinoIcons.arrow_down_doc,
                        onPressed: (!st.hasExportablePcap || pcap.isBusy)
                            ? null
                            : () async {
                                final String msg = await pcap.exportPcap();
                                _showNotice(msg);
                              },
                      ),
                      MacButton(
                        label: s.btnClearCapture,
                        compact: true,
                        icon: CupertinoIcons.trash,
                        onPressed: pcap.isBusy
                            ? null
                            : () async {
                                final String msg = await pcap.clearCapture();
                                _showNotice(msg);
                              },
                      ),
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 5,
                    children: [
                      Text(
                        s.fieldCaptureIface,
                        style: const TextStyle(
                          color: MacDesktopPalette.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          for (final String iface in ifaces)
                            MacButton(
                              label: iface,
                              compact: true,
                              primary: pcap.selectedInterface == iface,
                              onPressed: pcap.isCapturing
                                  ? null
                                  : () => pcap.setSelectedInterface(iface),
                            ),
                        ],
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 5,
                    children: [
                      Text(
                        s.fieldFilterProto,
                        style: const TextStyle(
                          color: MacDesktopPalette.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          for (final String p in _protocols)
                            MacButton(
                              label: p.toUpperCase(),
                              compact: true,
                              primary: pcap.protocolFilter == p,
                              onPressed: pcap.isCapturing
                                  ? null
                                  : () => pcap.setProtocolFilter(p),
                            ),
                        ],
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 170,
                    child: _CompactFilterInput(
                      label: s.fieldFilterIp,
                      hint: '192.168.2.2',
                      controller: _ipCtrl,
                      enabled: !pcap.isCapturing,
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: _CompactFilterInput(
                      label: s.fieldFilterPort,
                      hint: '53 / 443',
                      controller: _portCtrl,
                      enabled: !pcap.isCapturing,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  StatusPill(
                    label: pcap.isCapturing
                        ? 'BPF 抓包进行中 (${st.elapsedSec}s)'
                        : '抓包待命',
                    color: pcap.isCapturing
                        ? MacDesktopPalette.emerald
                        : MacDesktopPalette.textMuted,
                  ),
                  MonoTag(
                    text:
                        '已捕获: ${st.capturedPackets} 包 (${_formatBytes(st.capturedBytes)})',
                    color: MacDesktopPalette.accentSky,
                  ),
                  if (st.filterSummary.isNotEmpty)
                    MonoTag(
                      text: '过滤器: ${st.filterSummary}',
                      color: MacDesktopPalette.textSecondary,
                    ),
                ],
              ),
            ],
          ),
        ),
        MacCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              MacSectionTitle(
                title: s.pcapPacketsTitle(st.capturedPackets, reversed.length),
                trailing: const MonoTag(
                  text: 'libpcap v2.4 • snaplen 512B',
                  color: MacDesktopPalette.textMuted,
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: MacDesktopPalette.insetBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: MacDesktopPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: MacDesktopPalette.border),
                        ),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 46, child: _Head('#')),
                          SizedBox(width: 88, child: _Head(s.colPcapTime)),
                          SizedBox(width: 66, child: _Head(s.colPcapProto)),
                          Expanded(
                            flex: 4,
                            child: _Head(s.colPcapEndpoints),
                          ),
                          SizedBox(width: 58, child: _Head(s.colPcapLen)),
                          Expanded(flex: 5, child: _Head(s.colPcapInfo)),
                        ],
                      ),
                    ),
                    if (reversed.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 28,
                        ),
                        child: Center(
                          child: Text(
                            s.pcapEmptyHint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: MacDesktopPalette.textMuted,
                              fontSize: 12,
                              height: 1.45,
                            ),
                          ),
                        ),
                      )
                    else
                      for (final CapturedPacketItem pkt in reversed)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom:
                                  BorderSide(color: MacDesktopPalette.border),
                            ),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 46,
                                child: Text(
                                  '${pkt.seq}',
                                  style: const TextStyle(
                                    fontFamily: MacDesktopPalette.monoFont,
                                    color: MacDesktopPalette.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 88,
                                child: Text(
                                  pkt.timestamp,
                                  style: const TextStyle(
                                    fontFamily: MacDesktopPalette.monoFont,
                                    color: MacDesktopPalette.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 66,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: MonoTag(
                                    text: pkt.protocol,
                                    color: _protoColor(pkt.protocol),
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 4,
                                child: Text(
                                  '${pkt.src} -> ${pkt.dst}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: MacDesktopPalette.monoFont,
                                    color: MacDesktopPalette.textPrimary,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 58,
                                child: Text(
                                  '${pkt.length}B',
                                  style: const TextStyle(
                                    fontFamily: MacDesktopPalette.monoFont,
                                    color: MacDesktopPalette.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 5,
                                child: SelectableText(
                                  pkt.info,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontFamily: MacDesktopPalette.monoFont,
                                    color: MacDesktopPalette.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: MacDesktopPalette.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _CompactFilterInput extends StatelessWidget {
  const _CompactFilterInput({
    required this.label,
    required this.hint,
    required this.controller,
    required this.enabled,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: MacDesktopPalette.textSecondary,
            fontSize: 11,
          ),
        ),
        SizedBox(
          height: 28,
          child: TextField(
            controller: controller,
            enabled: enabled,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textPrimary,
              fontSize: 11.5,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                color: MacDesktopPalette.textMuted,
                fontSize: 11,
              ),
              filled: true,
              fillColor: MacDesktopPalette.insetBg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 4,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: MacDesktopPalette.border),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: MacDesktopPalette.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(
                  color: MacDesktopPalette.accentBlue,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
