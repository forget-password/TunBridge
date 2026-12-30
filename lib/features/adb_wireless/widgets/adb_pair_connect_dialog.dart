import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/adb_models.dart';
import '../state/adb_wireless_controller.dart';

class AdbPairConnectDialog extends StatefulWidget {
  const AdbPairConnectDialog({
    super.key,
    required this.controller,
    required this.strings,
    required this.initialHost,
    required this.initialPairingPort,
    required this.initialConnectPort,
    required this.initialPairMode,
    required this.onCompleted,
  });

  final AdbWirelessController controller;
  final AppStrings strings;
  final String initialHost;
  final String initialPairingPort;
  final String initialConnectPort;
  final bool initialPairMode;
  final ValueChanged<String> onCompleted;

  @override
  State<AdbPairConnectDialog> createState() => _AdbPairConnectDialogState();
}

class _AdbPairConnectDialogState extends State<AdbPairConnectDialog> {
  late bool _pairMode;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _pairingPortCtrl;
  late final TextEditingController _pairingCodeCtrl;
  late final TextEditingController _connectPortCtrl;
  bool _submitting = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _pairMode = widget.initialPairMode;
    _hostCtrl = TextEditingController(text: widget.initialHost);
    _pairingPortCtrl = TextEditingController(text: widget.initialPairingPort);
    _pairingCodeCtrl = TextEditingController();
    _connectPortCtrl = TextEditingController(
      text: widget.initialConnectPort.isNotEmpty
          ? widget.initialConnectPort
          : '5555',
    );
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _pairingPortCtrl.dispose();
    _pairingCodeCtrl.dispose();
    _connectPortCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final String host = _hostCtrl.text.trim();
    if (host.isEmpty) return;

    setState(() {
      _submitting = true;
      _errorMessage = '';
    });

    if (_pairMode) {
      final int pairPort = int.tryParse(_pairingPortCtrl.text.trim()) ?? 0;
      final String code = _pairingCodeCtrl.text.trim();
      final int connPort = int.tryParse(widget.initialConnectPort) ?? 0;
      if (pairPort <= 0 || code.isEmpty) {
        setState(() {
          _submitting = false;
          _errorMessage = '请填写有效的配对端口与 6 位配对码';
        });
        return;
      }
      final AdbActionResult res = await widget.controller.pairDevice(
        host: host,
        pairingPort: pairPort,
        pairingCode: code,
        connectPort: connPort,
      );
      if (!mounted) return;
      if (res.succeeded) {
        Navigator.of(context).pop();
        widget.onCompleted(res.message);
      } else {
        setState(() {
          _submitting = false;
          _errorMessage = res.message;
        });
      }
    } else {
      final int connPort = int.tryParse(_connectPortCtrl.text.trim()) ?? 0;
      if (connPort <= 0) {
        setState(() {
          _submitting = false;
          _errorMessage = '请填写有效的无线调试连接端口';
        });
        return;
      }
      final String msg = await widget.controller.connectDevice(
        host: host,
        port: connPort,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onCompleted(msg);
    }
  }

  Widget _buildInputField({
    required String label,
    required TextEditingController controller,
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
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(
          height: 34,
          child: TextField(
            controller: controller,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textPrimary,
              fontSize: 12.5,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                color: MacDesktopPalette.textMuted,
                fontSize: 12,
              ),
              filled: true,
              fillColor: MacDesktopPalette.insetBg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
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
            spacing: 14,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    s.adbDialogPairTitle,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    s.adbDialogPairSubtitle,
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: MacButton(
                      label: s.adbModePairAndConnect,
                      primary: _pairMode,
                      compact: true,
                      onPressed: () => setState(() {
                        _pairMode = true;
                        _errorMessage = '';
                      }),
                    ),
                  ),
                  Expanded(
                    child: MacButton(
                      label: s.adbModeDirectConnect,
                      primary: !_pairMode,
                      compact: true,
                      onPressed: () => setState(() {
                        _pairMode = false;
                        _errorMessage = '';
                      }),
                    ),
                  ),
                ],
              ),
              _buildInputField(
                label: s.adbFieldHost,
                controller: _hostCtrl,
                hint: '192.168.2.2',
              ),
              if (_pairMode)
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: _buildInputField(
                        label: s.adbFieldPairingPort,
                        controller: _pairingPortCtrl,
                        hint: '38887',
                      ),
                    ),
                    Expanded(
                      child: _buildInputField(
                        label: s.adbFieldPairingCode,
                        controller: _pairingCodeCtrl,
                        hint: '123456',
                      ),
                    ),
                  ],
                )
              else
                _buildInputField(
                  label: s.adbFieldConnectPort,
                  controller: _connectPortCtrl,
                  hint: '42161',
                ),
              if (_errorMessage.isNotEmpty)
                Text(
                  _errorMessage,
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
                    onPressed:
                        _submitting ? null : () => Navigator.of(context).pop(),
                  ),
                  MacButton(
                    label: _pairMode ? s.btnConfirmPair : s.btnConfirmConnect,
                    primary: true,
                    onPressed: _submitting ? null : _submit,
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
