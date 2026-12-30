import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/traffic_control_models.dart';

class PortForwardCard extends StatelessWidget {
  const PortForwardCard({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  void _openAddDialog(BuildContext context) {
    final String defaultTargetIp =
        workspace.network.connectedClients.isNotEmpty
            ? workspace.network.connectedClients.first.ipAddress
            : '192.168.2.2';
    showDialog<void>(
      context: context,
      builder: (_) => _PortForwardDialog(
        strings: workspace.tr,
        defaultTargetIp: defaultTargetIp,
        onSave: workspace.traffic.upsertPortForward,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final traffic = workspace.traffic;
    final List<PortForwardRule> rules = traffic.portForwards;

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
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
                    s.portForwardsTitle(rules.length),
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  MonoTag(
                    text: s.portForwardsTag,
                    color: MacDesktopPalette.accentSky,
                  ),
                ],
              ),
              MacButton(
                label: s.btnAddPortForward,
                compact: true,
                primary: true,
                icon: CupertinoIcons.add,
                onPressed: () => _openAddDialog(context),
              ),
            ],
          ),
          if (rules.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: MacDesktopPalette.insetBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: MacDesktopPalette.border),
              ),
              child: Text(
                s.portForwardEmptyHint,
                style: const TextStyle(
                  color: MacDesktopPalette.textMuted,
                  fontSize: 11.8,
                  height: 1.4,
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (final PortForwardRule r in rules)
                  _buildRuleRow(s, r, traffic.metricForPortForward(r.id)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRuleRow(
    AppStrings s,
    PortForwardRule rule,
    PortForwardMetric? metric,
  ) {
    final bool hasErr = metric != null && metric.error.isNotEmpty;
    final bool active = rule.enabled && (metric?.listening ?? false);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MacDesktopPalette.insetBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasErr
              ? MacDesktopPalette.crimson.withValues(alpha: 0.5)
              : MacDesktopPalette.border,
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  MonoTag(
                    text: rule.protocol.toUpperCase(),
                    color: MacDesktopPalette.accentSky,
                  ),
                  Text(
                    rule.name.isEmpty ? 'Port ${rule.listenPort}' : rule.name,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  StatusPill(
                    label: hasErr
                        ? metric.error
                        : (active ? s.pfwdListening : s.pfwdStandby),
                    color: hasErr
                        ? MacDesktopPalette.crimson
                        : (active
                            ? MacDesktopPalette.emerald
                            : MacDesktopPalette.textMuted),
                  ),
                ],
              ),
              Text(
                '0.0.0.0:${rule.listenPort}  ->  ${rule.targetIp}:${rule.targetPort}'
                '${metric != null ? "  •  活跃连接 ${metric.activeConns}  •  累计 ${_formatBytes(metric.totalBytes)}" : ""}',
                style: const TextStyle(
                  fontFamily: MacDesktopPalette.monoFont,
                  color: MacDesktopPalette.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              CupertinoSwitch(
                value: rule.enabled,
                activeTrackColor: MacDesktopPalette.emerald,
                onChanged: (val) =>
                    workspace.traffic.togglePortForward(rule.id, val),
              ),
              MacButton(
                label: s.btnDelete,
                compact: true,
                tintColor: MacDesktopPalette.crimson,
                onPressed: () => workspace.traffic.removePortForward(rule.id),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PortForwardDialog extends StatefulWidget {
  const _PortForwardDialog({
    required this.strings,
    required this.defaultTargetIp,
    required this.onSave,
  });

  final AppStrings strings;
  final String defaultTargetIp;
  final ValueChanged<PortForwardRule> onSave;

  @override
  State<_PortForwardDialog> createState() => _PortForwardDialogState();
}

class _PortForwardDialogState extends State<_PortForwardDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _listenPortCtrl =
      TextEditingController(text: '8080');
  late final TextEditingController _targetIpCtrl;
  final TextEditingController _targetPortCtrl =
      TextEditingController(text: '8080');
  String _protocol = 'tcp';
  String _err = '';

  @override
  void initState() {
    super.initState();
    _targetIpCtrl = TextEditingController(text: widget.defaultTargetIp);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _listenPortCtrl.dispose();
    _targetIpCtrl.dispose();
    _targetPortCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final int lp = int.tryParse(_listenPortCtrl.text.trim()) ?? 0;
    final int tp = int.tryParse(_targetPortCtrl.text.trim()) ?? 0;
    final String tip = _targetIpCtrl.text.trim();
    if (lp <= 0 || lp > 65535 || tp <= 0 || tp > 65535 || tip.split('.').length != 4) {
      setState(() => _err = '请填写有效的端口 (1-65535) 与目标设备 IPv4 地址');
      return;
    }
    final PortForwardRule rule = PortForwardRule(
      id: 'pf-${DateTime.now().millisecondsSinceEpoch}',
      name: _nameCtrl.text.trim().isEmpty
          ? 'Port $lp -> $tip:$tp'
          : _nameCtrl.text.trim(),
      protocol: _protocol,
      listenPort: lp,
      targetIp: tip,
      targetPort: tp,
      enabled: true,
    );
    Navigator.of(context).pop();
    widget.onSave(rule);
  }

  Widget _field(String label, TextEditingController ctrl, String hint) {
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
            controller: ctrl,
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
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                s.portForwardDialogTitle,
                style: const TextStyle(
                  color: MacDesktopPalette.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              _field(s.fieldRuleName, _nameCtrl, '手机 Web 调试'),
              Row(
                spacing: 8,
                children: [
                  for (final String p in const <String>['tcp', 'udp', 'both'])
                    Expanded(
                      child: MacButton(
                        label: p == 'both' ? 'TCP + UDP' : p.toUpperCase(),
                        compact: true,
                        primary: _protocol == p,
                        onPressed: () => setState(() => _protocol = p),
                      ),
                    ),
                ],
              ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: _field(s.fieldListenPort, _listenPortCtrl, '8080'),
                  ),
                  Expanded(
                    flex: 2,
                    child: _field(s.fieldTargetIp, _targetIpCtrl, '192.168.2.2'),
                  ),
                  Expanded(
                    child: _field(s.fieldTargetPort, _targetPortCtrl, '8080'),
                  ),
                ],
              ),
              if (_err.isNotEmpty)
                Text(
                  _err,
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
