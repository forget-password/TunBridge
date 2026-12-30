import 'package:material_ui/material_ui.dart';

class MacDesktopPalette {
  const MacDesktopPalette._();

  static const Color sidebarBg = Color(0xFF14161B);
  static const Color windowBg = Color(0xFF191C23);
  static const Color toolbarBg = Color(0xFF171A21);
  static const Color cardBg = Color(0xFF20242D);
  static const Color cardAltBg = Color(0xFF252A35);
  static const Color insetBg = Color(0xFF13151A);

  static const Color border = Color(0xFF2B303C);
  static const Color borderStrong = Color(0xFF394050);

  static const Color textPrimary = Color(0xFFECEFF4);
  static const Color textSecondary = Color(0xFF949CB0);
  static const Color textMuted = Color(0xFF646C80);

  static const Color accentBlue = Color(0xFF3B82F6);
  static const Color accentSky = Color(0xFF38BDF8);
  static const Color emerald = Color(0xFF22C55E);
  static const Color amber = Color(0xFFF59E0B);
  static const Color crimson = Color(0xFFEF4444);

  static const String monoFont = 'Menlo';
  static const List<FontFeature> tabularNums = [FontFeature.tabularFigures()];
}

ThemeData buildMacDesktopTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: MacDesktopPalette.windowBg,
    colorScheme: const ColorScheme.dark(
      primary: MacDesktopPalette.accentBlue,
      secondary: MacDesktopPalette.accentSky,
      surface: MacDesktopPalette.cardBg,
      error: MacDesktopPalette.crimson,
    ),
    dividerColor: MacDesktopPalette.border,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Colors.white.withValues(alpha: 0.04),
  );
}

class MacCard extends StatelessWidget {
  const MacCard({
    super.key,
    required this.child,
    this.borderColor,
    this.backgroundColor,
    this.horizontalPadding = 16,
    this.verticalPadding = 14,
  });

  final Widget child;
  final Color? borderColor;
  final Color? backgroundColor;
  final double horizontalPadding;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: verticalPadding,
      ),
      decoration: BoxDecoration(
        color: backgroundColor ?? MacDesktopPalette.cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor ?? MacDesktopPalette.border,
          width: 1,
        ),
      ),
      child: child,
    );
  }
}

class MacSectionTitle extends StatelessWidget {
  const MacSectionTitle({
    super.key,
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: MacDesktopPalette.textSecondary,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.showDot = true,
  });

  final String label;
  final Color color;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (showDot)
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class MonoTag extends StatelessWidget {
  const MonoTag({
    super.key,
    required this.text,
    this.color = MacDesktopPalette.textSecondary,
  });

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 21,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: MacDesktopPalette.insetBg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: MacDesktopPalette.border,
          width: 1,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: MacDesktopPalette.monoFont,
          fontFeatures: MacDesktopPalette.tabularNums,
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class MacButton extends StatelessWidget {
  const MacButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.tintColor,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final Color? tintColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    final Color baseTint = tintColor ?? MacDesktopPalette.accentBlue;

    final Color bg = !enabled
        ? MacDesktopPalette.cardAltBg
        : (primary ? baseTint : MacDesktopPalette.cardAltBg);
    final Color borderCol = !enabled
        ? MacDesktopPalette.border
        : (primary
            ? baseTint.withValues(alpha: 0.9)
            : (tintColor != null
                ? tintColor!.withValues(alpha: 0.45)
                : MacDesktopPalette.borderStrong));
    final Color fg = !enabled
        ? MacDesktopPalette.textMuted
        : (primary
            ? Colors.white
            : (tintColor ?? MacDesktopPalette.textPrimary));

    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        height: compact ? 26 : 30,
        padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: borderCol, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            if (icon != null) Icon(icon, size: 13.5, color: fg),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
