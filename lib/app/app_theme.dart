import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The site's two faces: Chakra Petch for titles and labels, Barlow for body text.
const String displayFont = 'ChakraPetch';
const String bodyFont = 'Barlow';

/// Colours the widgets reach for when they want the site's neon look. In the light theme the
/// same names hold plain, calm values, so a widget never has to ask which theme it is in.
@immutable
class BalerionColors extends ThemeExtension<BalerionColors> {
  const BalerionColors({
    required this.neon,
    required this.red,
    required this.purple,
    required this.blue,
    required this.good,
    required this.bad,
    required this.line,
    required this.muted,
  });

  /// True in the dark theme: gradients and glows are drawn only then.
  final bool neon;
  final Color red;
  final Color purple;
  final Color blue;
  final Color good;
  final Color bad;
  final Color line;
  final Color muted;

  /// Red > purple > blue, the site's --grad.
  LinearGradient get gradient => LinearGradient(
    colors: [red, purple, blue],
    stops: const [0.08, 0.5, 0.92],
  );

  /// A soft coloured glow, or nothing in the light theme.
  List<BoxShadow> glow(Color color, {double blur = 18, double alpha = 0.45}) =>
      neon
      ? [
          BoxShadow(
            color: color.withValues(alpha: alpha),
            blurRadius: blur,
          ),
        ]
      : const [];

  /// The theme's colours; a theme built elsewhere (tests, previews) gets the calm light values.
  static BalerionColors of(BuildContext context) {
    final theme = Theme.of(context);
    final own = theme.extension<BalerionColors>();
    if (own != null) return own;
    final scheme = theme.colorScheme;
    return BalerionColors(
      neon: false,
      red: Colors.red.shade700,
      purple: scheme.primary,
      blue: scheme.primary,
      good: Colors.green.shade700,
      bad: Colors.red.shade700,
      line: scheme.outlineVariant,
      muted: scheme.onSurfaceVariant,
    );
  }

  @override
  BalerionColors copyWith() => this;

  @override
  BalerionColors lerp(BalerionColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

/// The site's dark tokens (style.css :root).
abstract final class SiteDark {
  static const bg = Color(0xFF0B0A0D);
  static const bg2 = Color(0xFF110F14);
  static const surface = Color(0xFF16131A);
  static const surface2 = Color(0xFF1D1922);
  static const line = Color(0xFF2A2530);
  static const text = Color(0xFFEFE9E4);
  static const muted = Color(0xFFA1969D);
  static const red = Color(0xFFFF2D3D);
  static const blue = Color(0xFF4F8CFF);
  static const purple = Color(0xFFB026FF);
  static const good = Color(0xFF3ECF8E);
  static const bad = Color(0xFFFF6B6B);
}

TextTheme _fonts(TextTheme base) {
  TextStyle? display(TextStyle? s) =>
      s?.copyWith(fontFamily: displayFont, fontWeight: FontWeight.w700);
  TextStyle? label(TextStyle? s) => s?.copyWith(
    fontFamily: displayFont,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.3,
  );
  return base
      .apply(fontFamily: bodyFont)
      .copyWith(
        displayLarge: display(base.displayLarge),
        displayMedium: display(base.displayMedium),
        displaySmall: display(base.displaySmall),
        headlineLarge: display(base.headlineLarge),
        headlineMedium: display(base.headlineMedium),
        headlineSmall: display(base.headlineSmall),
        titleLarge: display(base.titleLarge),
        titleMedium: label(base.titleMedium),
        titleSmall: label(base.titleSmall),
        labelLarge: label(base.labelLarge),
        labelMedium: label(base.labelMedium),
        labelSmall: label(base.labelSmall),
      );
}

/// Plain Material, only the fonts follow the site.
ThemeData lightTheme() {
  final base = ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
    useMaterial3: true,
  );
  final scheme = base.colorScheme;
  return base.copyWith(
    textTheme: _fonts(base.textTheme),
    primaryTextTheme: _fonts(base.primaryTextTheme),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: _fonts(base.textTheme).titleLarge
          ?.copyWith(color: scheme.onSurface),
    ),
    extensions: [
      BalerionColors(
        neon: false,
        red: Colors.red.shade700,
        purple: scheme.primary,
        blue: scheme.primary,
        good: Colors.green.shade700,
        bad: Colors.red.shade700,
        line: scheme.outlineVariant,
        muted: scheme.onSurfaceVariant,
      ),
    ],
  );
}

/// The site, one to one: near-black, neon red / purple / blue.
ThemeData darkTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: SiteDark.purple,
    onPrimary: Colors.white,
    primaryContainer: Color(0xFF3A1460),
    onPrimaryContainer: Color(0xFFF3E3FF),
    secondary: SiteDark.blue,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFF1B2C52),
    onSecondaryContainer: Color(0xFFDCE6FF),
    tertiary: SiteDark.red,
    onTertiary: Colors.white,
    error: SiteDark.bad,
    onError: Colors.black,
    surface: SiteDark.surface,
    onSurface: SiteDark.text,
    onSurfaceVariant: SiteDark.muted,
    surfaceContainerLowest: SiteDark.bg,
    surfaceContainerLow: SiteDark.bg2,
    surfaceContainer: SiteDark.surface,
    surfaceContainerHigh: SiteDark.surface2,
    surfaceContainerHighest: SiteDark.surface2,
    outline: SiteDark.line,
    outlineVariant: SiteDark.line,
    shadow: Colors.black,
    inverseSurface: SiteDark.text,
    onInverseSurface: SiteDark.bg,
  );
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: Brightness.dark,
  );
  final text = _fonts(base.textTheme)
      .apply(bodyColor: SiteDark.text, displayColor: SiteDark.text);
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
    side: const BorderSide(color: SiteDark.line),
  );
  return base.copyWith(
    scaffoldBackgroundColor: SiteDark.bg,
    canvasColor: SiteDark.bg,
    dividerColor: SiteDark.line,
    textTheme: text,
    primaryTextTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: SiteDark.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: SiteDark.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: SiteDark.bg,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    ).copyWith(titleTextStyle: text.titleLarge),
    cardTheme: CardThemeData(
      color: SiteDark.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: shape,
      margin: EdgeInsets.zero,
    ),
    dividerTheme: const DividerThemeData(color: SiteDark.line, thickness: 1),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide(color: SiteDark.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? SiteDark.purple.withValues(alpha: 0.22)
              : SiteDark.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? Colors.white : SiteDark.muted,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SiteDark.purple,
        foregroundColor: Colors.white,
        disabledBackgroundColor: SiteDark.surface2,
        disabledForegroundColor: SiteDark.muted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SiteDark.text,
        side: const BorderSide(color: SiteDark.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: SiteDark.surface2,
        foregroundColor: SiteDark.text,
        elevation: 0,
        side: const BorderSide(color: SiteDark.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: SiteDark.blue),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : SiteDark.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? SiteDark.purple
            : SiteDark.surface2,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(SiteDark.line),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: SiteDark.purple,
      inactiveTrackColor: SiteDark.line,
      thumbColor: Colors.white,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: SiteDark.surface,
      side: const BorderSide(color: SiteDark.line),
      labelStyle: text.labelMedium,
    ),
    iconTheme: const IconThemeData(color: SiteDark.text),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: SiteDark.surface2,
      contentTextStyle: TextStyle(color: SiteDark.text),
    ),
    extensions: const [
      BalerionColors(
        neon: true,
        red: SiteDark.red,
        purple: SiteDark.purple,
        blue: SiteDark.blue,
        good: SiteDark.good,
        bad: SiteDark.bad,
        line: SiteDark.line,
        muted: SiteDark.muted,
      ),
    ],
  );
}

/// Light or dark, remembered between launches. Defaults to dark, like the site.
class ThemeController extends ChangeNotifier {
  ThemeController({ThemeMode initial = ThemeMode.dark, this.persist = true})
    : _mode = initial;

  static const _key = 'theme-mode';
  final bool persist;
  ThemeMode _mode;
  ThemeMode get mode => _mode;
  bool get isDark => _mode == ThemeMode.dark;

  /// Reads the saved choice; keeps the default when nothing is stored or storage fails.
  Future<void> load() async {
    if (!persist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved == 'light' || saved == 'dark') {
        _mode = saved == 'light' ? ThemeMode.light : ThemeMode.dark;
        notifyListeners();
      }
    } catch (_) {}
  }

  void toggle() {
    _mode = isDark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    if (!persist) return;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_key, isDark ? 'dark' : 'light'))
        .catchError((_) => false);
  }
}

/// Hands the controller to any widget below the app.
class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()!.notifier!;

  static ThemeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()?.notifier;
}

/// Sun in the dark theme, moon in the light one, like the site's switch.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = ThemeScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();
    final dark = controller.isDark;
    return IconButton(
      key: const ValueKey('theme-toggle'),
      tooltip: dark ? 'Light theme' : 'Dark theme',
      onPressed: controller.toggle,
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    );
  }
}

/// The app title; in the dark theme it carries the site's red > purple > blue gradient.
class GradientTitle extends StatelessWidget {
  const GradientTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = BalerionColors.of(context);
    final label = Text(text);
    if (!colors.neon) return label;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => colors.gradient.createShader(bounds),
      child: label,
    );
  }
}
