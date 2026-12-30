import 'package:material_ui/material_ui.dart';
import 'app/gateway_workspace_controller.dart';
import 'app/shell_screen.dart';
import 'core/theme/macos_theme.dart';

void main() {
  runApp(const TunBridgeApp());
}

class TunBridgeApp extends StatefulWidget {
  const TunBridgeApp({
    super.key,
    this.enableLiveTicker = true,
  });

  final bool enableLiveTicker;

  @override
  State<TunBridgeApp> createState() => _TunBridgeAppState();
}

class _TunBridgeAppState extends State<TunBridgeApp> {
  late final GatewayWorkspaceController _workspace = GatewayWorkspaceController(
    enableLiveTicker: widget.enableLiveTicker,
  );

  @override
  void dispose() {
    _workspace.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TunBridge',
      debugShowCheckedModeBanner: false,
      theme: buildMacDesktopTheme(),
      home: TunBridgeShellScreen(workspace: _workspace),
    );
  }
}
