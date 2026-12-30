import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/traffic_control_models.dart';

class CustomDnsCard extends StatelessWidget {
  const CustomDnsCard({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  void _openAddDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => _CustomDnsDialog(
        strings: workspace.tr,
        onSave: workspace.traffic.upsertCustomDnsRule,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final List<CustomDnsRule> rules = workspace.traffic.customDnsRules;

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
                    s.customDnsTitle(rules.length),
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  MonoTag(
                    text: s.customDnsTag,
                    color: MacDesktopPalette.emerald,
                  ),
                ],
              ),
              MacButton(
                label: s.btnAddDnsRule,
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
                s.customDnsEmptyHint,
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
                for (final CustomDnsRule r in rules) _buildDnsRow(s, r),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildDnsRow(AppStrings s, CustomDnsRule rule) {
    final (String typeLabel, Color typeCol) = switch (rule.type) {
      CustomDnsRuleType.hosts => (s.dnsTypeHosts, MacDesktopPalette.emerald),
      CustomDnsRuleType.block => (s.dnsTypeBlock, MacDesktopPalette.crimson),
      CustomDnsRuleType.upstream => (
          s.dnsTypeUpstream,
          MacDesktopPalette.accentSky,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MacDesktopPalette.insetBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: MacDesktopPalette.border),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              MonoTag(text: typeLabel, color: typeCol),
              Text(
                rule.domain,
                style: const TextStyle(
                  fontFamily: MacDesktopPalette.monoFont,
                  color: MacDesktopPalette.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (rule.target.isNotEmpty)
                Text(
                  '->  ${rule.target}',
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
                    workspace.traffic.toggleCustomDnsRule(rule.id, val),
              ),
              MacButton(
                label: s.btnDelete,
                compact: true,
                tintColor: MacDesktopPalette.crimson,
                onPressed: () =>
                    workspace.traffic.removeCustomDnsRule(rule.id),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CustomDnsDialog extends StatefulWidget {
  const _CustomDnsDialog({
    required this.strings,
    required this.onSave,
  });

  final AppStrings strings;
  final ValueChanged<CustomDnsRule> onSave;

  @override
  State<_CustomDnsDialog> createState() => _CustomDnsDialogState();
}

class _CustomDnsDialogState extends State<_CustomDnsDialog> {
  final TextEditingController _domainCtrl = TextEditingController();
  final TextEditingController _targetCtrl = TextEditingController();
  CustomDnsRuleType _type = CustomDnsRuleType.hosts;
  String _err = '';

  @override
  void dispose() {
    _domainCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final String domain = _domainCtrl.text.trim();
    final String target = _targetCtrl.text.trim();
    if (domain.isEmpty) {
      setState(() => _err = '请填写域名匹配规则（如 api.local 或 *.corp.cn）');
      return;
    }
    if (_type != CustomDnsRuleType.block && target.isEmpty) {
      setState(() => _err = '请填写目标 IPv4 地址或上游 DNS 服务器地址');
      return;
    }
    final CustomDnsRule rule = CustomDnsRule(
      id: 'dns-${DateTime.now().millisecondsSinceEpoch}',
      domain: domain,
      type: _type,
      target: _type == CustomDnsRuleType.block ? '' : target,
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
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                s.dnsDialogTitle,
                style: const TextStyle(
                  color: MacDesktopPalette.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: MacButton(
                      label: s.dnsTypeHosts,
                      compact: true,
                      primary: _type == CustomDnsRuleType.hosts,
                      onPressed: () =>
                          setState(() => _type = CustomDnsRuleType.hosts),
                    ),
                  ),
                  Expanded(
                    child: MacButton(
                      label: s.dnsTypeBlock,
                      compact: true,
                      primary: _type == CustomDnsRuleType.block,
                      onPressed: () =>
                          setState(() => _type = CustomDnsRuleType.block),
                    ),
                  ),
                  Expanded(
                    child: MacButton(
                      label: s.dnsTypeUpstream,
                      compact: true,
                      primary: _type == CustomDnsRuleType.upstream,
                      onPressed: () =>
                          setState(() => _type = CustomDnsRuleType.upstream),
                    ),
                  ),
                ],
              ),
              _field(s.fieldDomainPattern, _domainCtrl, '*.corp.internal'),
              if (_type == CustomDnsRuleType.hosts)
                _field(s.fieldDnsTargetIp, _targetCtrl, '192.168.99.50')
              else if (_type == CustomDnsRuleType.upstream)
                _field(s.fieldDnsUpstreamServer, _targetCtrl, '192.168.99.1:53'),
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
