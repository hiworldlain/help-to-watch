import 'package:material_ui/material_ui.dart';

/// Color tokens and the light / dark themes, plus the few building blocks
/// (section cards, tinted panels) that every screen shares.
class AppTheme {
  static const Color primarySeed = Color(0xFF4F46E5); // indigo
  static const Color accentEmerald = Color(0xFF10B981);
  static const Color accentAmber = Color(0xFFF59E0B);
  static const Color accentRose = Color(0xFFF43F5E);
  static const Color accentIndigo = Color(0xFF6366F1);
  static const Color accentViolet = Color(0xFF818CF8);
  static const Color accentSky = Color(0xFF38BDF8);
  static const Color accentMint = Color(0xFF34D399);

  static ThemeData darkTheme() => _build(
    brightness: Brightness.dark,
    surface: const Color(0xFF0F172A),
    background: const Color(0xFF0B1120),
    card: const Color(0xFF111C33),
    bar: const Color(0xFF0F172A),
    field: const Color(0xFF16223C),
    outline: Colors.white.withValues(alpha: 0.08),
    fieldOutline: Colors.white.withValues(alpha: 0.12),
    focus: accentViolet,
    indicatorAlpha: 0.28,
  );

  static ThemeData lightTheme() => _build(
    brightness: Brightness.light,
    surface: const Color(0xFFF8FAFC),
    background: const Color(0xFFF1F5F9),
    card: Colors.white,
    bar: Colors.white,
    field: const Color(0xFFF8FAFC),
    outline: Colors.black.withValues(alpha: 0.07),
    fieldOutline: Colors.black.withValues(alpha: 0.12),
    focus: primarySeed,
    indicatorAlpha: 0.14,
  );

  static ThemeData _build({
    required Brightness brightness,
    required Color surface,
    required Color background,
    required Color card,
    required Color bar,
    required Color field,
    required Color outline,
    required Color fieldOutline,
    required Color focus,
    required double indicatorAlpha,
  }) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    final indicator = primarySeed.withValues(alpha: indicatorAlpha);
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primarySeed,
        brightness: brightness,
        surface: surface,
      ),
      scaffoldBackgroundColor: background,
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: outline),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: bar,
        indicatorColor: indicator,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: bar,
        indicatorColor: indicator,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        border: border(fieldOutline),
        enabledBorder: border(fieldOutline),
        focusedBorder: border(focus, 1.5),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

/// A padded card with a bold title, an optional leading icon and description.
class SectionCard extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Color? iconColor;

  /// Shown before the title instead of [icon].
  final Widget? leading;
  final String? description;

  /// Space between the header and [children].
  final double gap;
  final List<Widget> children;

  const SectionCard({
    super.key,
    required this.title,
    this.icon,
    this.iconColor,
    this.leading,
    this.description,
    this.gap = 12,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (leading != null || icon != null) ...[
                  leading ?? Icon(icon, color: iconColor),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (description != null) ...[
              const SizedBox(height: 6),
              Text(description!, style: text.bodySmall),
            ],
            SizedBox(height: gap),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A softly tinted, rounded box for status read-outs inside a card.
class InfoPanel extends StatelessWidget {
  final Widget child;
  final Color? accent;
  final EdgeInsetsGeometry padding;

  const InfoPanel({
    super.key,
    required this.child,
    this.accent,
    this.padding = const EdgeInsets.all(12),
  });

  @override
  Widget build(BuildContext context) {
    final a = accent;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color:
            a?.withValues(alpha: 0.12) ??
            Theme.of(context).colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(a == null ? 12 : 10),
        border: a == null ? null : Border.all(color: a.withValues(alpha: 0.35)),
      ),
      child: child,
    );
  }
}

/// A small spinner sized to sit in a button's icon slot.
class ButtonSpinner extends StatelessWidget {
  final Color? color;

  const ButtonSpinner({super.key, this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 15,
    height: 15,
    child: CircularProgressIndicator(strokeWidth: 2, color: color),
  );
}
