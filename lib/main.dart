import 'package:material_ui/material_ui.dart';
import 'state/tun_bridge_controller.dart';
import 'theme/macos_theme.dart';
import 'views/shell_screen.dart';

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
  late final TunBridgeController _controller = TunBridgeController(
    enableLiveTicker: widget.enableLiveTicker,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TunBridge',
      debugShowCheckedModeBanner: false,
      theme: buildMacDesktopTheme(),
      home: TunBridgeShellScreen(controller: _controller),
    );
  }
}
