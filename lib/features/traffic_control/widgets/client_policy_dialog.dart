import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/traffic_control_models.dart';

class ClientPolicyDialog extends StatefulWidget {
  const ClientPolicyDialog({
    super.key,
    required this.strings,
    required this.initialPolicy,
    required this.ipEditable,
    required this.onSave,
  });

  final AppStrings strings;
  final ClientPolicyRule initialPolicy;
  final bool ipEditable;
  final ValueChanged<ClientPolicyRule> onSave;

  @override
  State<ClientPolicyDialog> createState() => _ClientPolicyDialogState();
}

class _ClientPolicyDialogState extends State<ClientPolicyDialog> {
  static const List<int> _ratePresetsKbps = <int>[0, 512, 1024, 2048, 5120, 10240];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _ipCtrl;
  late final TextEditingController _rxCtrl;
  late final TextEditingController _txCtrl;
  late bool _allowed;
  late ClientRoutingMode _routingMode;
  String _errorMsg = '';

  @override
  void initState() {
    super.initState();
    final ClientPolicyRule p = widget.initialPolicy;
    _nameCtrl = TextEditingController(text: p.name);
    _ipCtrl = TextEditingController(text: p.ip);
    _rxCtrl = TextEditingController(
      text: p.rxLimitKbps > 0 ? '${p.rxLimitKbps}' : '0',
    );
    _txCtrl = TextEditingController(
      text: p.txLimitKbps > 0 ? '${p.txLimitKbps}' : '0',
    );
    _allowed = !p.blocked;
    _routingMode = p.routingMode;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ipCtrl.dispose();
    _rxCtrl.dispose();
    _txCtrl.dispose();
    super.dispose();
  }

  String _presetLabel(int kbps) {
    if (kbps <= 0) return widget.strings.rateUnlimited;
    if (kbps >= 1024) return '${kbps ~/ 1024} MB/s';
    return '$kbps KB/s';
  }

  void _submit() {
    final String ip = _ipCtrl.text.trim();
    final List<String> parts = ip.split('.');
    final bool validIp = parts.length == 4 &&
        parts.every((seg) {
          final int? n = int.tryParse(seg);
          return n != null && n >= 0 && n <= 255;
        });
    if (!validIp) {
      setState(() => _errorMsg = '请输入有效的 IPv4 地址（如 192.168.2.2）');
      return;
    }

    final int rx = int.tryParse(_rxCtrl.text.trim()) ?? 0;
    final int tx = int.tryParse(_txCtrl.text.trim()) ?? 0;

    final ClientPolicyRule rule = ClientPolicyRule(
      ip: ip,
      mac: widget.initialPolicy.mac,
      name: _nameCtrl.text.trim(),
      blocked: !_allowed,
      routingMode: _routingMode,
      rxLimitKbps: rx > 0 ? rx : 0,
      txLimitKbps: tx > 0 ? tx : 0,
    );
    Navigator.of(context).pop();
    widget.onSave(rule);
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    bool enabled = true,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: MacDesktopPalette.textSecondary,
            fontSize: 11.5,
          ),
        ),
        SizedBox(
          height: 32,
          child: TextField(
            controller: controller,
            enabled: enabled,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textPrimary,
              fontSize: 12,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                color: MacDesktopPalette.textMuted,
                fontSize: 11.5,
              ),
              filled: true,
              fillColor: MacDesktopPalette.insetBg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(color: MacDesktopPalette.border),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(color: MacDesktopPalette.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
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

  @override
  Widget build(BuildContext context) {
    final AppStrings s = widget.strings;

    return Dialog(
      backgroundColor: MacDesktopPalette.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: MacDesktopPalette.borderStrong, width: 1),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 13,
            children: [
              Text(
                s.devicePolicyDialogTitle,
                style: const TextStyle(
                  color: MacDesktopPalette.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: _buildField(
                      label: s.fieldDeviceIp,
                      controller: _ipCtrl,
                      enabled: widget.ipEditable,
                      hint: '192.168.2.2',
                    ),
                  ),
                  Expanded(
                    child: _buildField(
                      label: s.fieldDeviceName,
                      controller: _nameCtrl,
                      hint: 'Xiaomi 10S',
                    ),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: MacDesktopPalette.insetBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _allowed
                        ? MacDesktopPalette.border
                        : MacDesktopPalette.crimson.withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        s.fieldAccessSwitch,
                        style: const TextStyle(
                          color: MacDesktopPalette.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    CupertinoSwitch(
                      value: _allowed,
                      activeTrackColor: MacDesktopPalette.emerald,
                      onChanged: (val) => setState(() => _allowed = val),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    s.fieldRoutingMode,
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: MacButton(
                          label: s.routeFollow,
                          compact: true,
                          primary: _routingMode == ClientRoutingMode.follow,
                          onPressed: () => setState(
                            () => _routingMode = ClientRoutingMode.follow,
                          ),
                        ),
                      ),
                      Expanded(
                        child: MacButton(
                          label: s.routeForceVpn,
                          compact: true,
                          primary: _routingMode == ClientRoutingMode.vpn,
                          onPressed: () => setState(
                            () => _routingMode = ClientRoutingMode.vpn,
                          ),
                        ),
                      ),
                      Expanded(
                        child: MacButton(
                          label: s.routeForceDirect,
                          compact: true,
                          primary: _routingMode == ClientRoutingMode.direct,
                          onPressed: () => setState(
                            () => _routingMode = ClientRoutingMode.direct,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: _buildField(
                      label: s.fieldRxLimit,
                      controller: _rxCtrl,
                      hint: '0',
                    ),
                  ),
                  Expanded(
                    child: _buildField(
                      label: s.fieldTxLimit,
                      controller: _txCtrl,
                      hint: '0',
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final int preset in _ratePresetsKbps)
                    MacButton(
                      label: _presetLabel(preset),
                      compact: true,
                      onPressed: () => setState(() {
                        _rxCtrl.text = '$preset';
                        _txCtrl.text = '$preset';
                      }),
                    ),
                ],
              ),
              if (_errorMsg.isNotEmpty)
                Text(
                  _errorMsg,
                  style: const TextStyle(
                    color: MacDesktopPalette.crimson,
                    fontSize: 11.5,
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  MacButton(
                    label: s.btnCancel,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  MacButton(
                    label: s.btnSave,
                    primary: true,
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
