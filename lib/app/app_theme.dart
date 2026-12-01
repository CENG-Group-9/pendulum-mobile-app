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
    required this.surface,
    required this.surface2,
    required this.text,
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

  /// Card fill, a raised fill (selected segment, chips) and the main text colour.
  final Color surface;
  final Color surface2;
  final Color text;

  /// The one card look: surface, 1 px line border, soft shadow.
  BoxDecoration card({Color? borderColor, double radius = cardRadius}) =>
      BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: neon ? 0.35 : 0.06),
            blurRadius: neon ? 14 : 8,
            offset: const Offset(0, 3),
          ),
        ],
      );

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
      surface: scheme.surface,
      surface2: scheme.surfaceContainerHighest,
      text: scheme.onSurface,
    );
  }

  @override
  BalerionColors copyWith() => this;

  @override
  BalerionColors lerp(BalerionColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

/// 8-pt spacing scale and the one card radius.
abstract final class Space {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 12;
  static const double x4 = 16;
}

const double cardRadius = 14;

/// The site's light tokens.
abstract final class SiteLight {
  static const bg = Color(0xFFF8F5F1);
  static const surface = Color(0xFFFFFFFF);
  static const surface2 = Color(0xFFF1ECE6);
  static const line = Color(0xFFE6DED6);
  static const text = Color(0xFF1C1714);
  static const muted = Color(0xFF6B5F58);
  static const red = Color(0xFFD0192B);
  static const blue = Color(0xFF1D4ED8);
  static const purple = Color(0xFF8A17D6);
  static const good = Color(0xFF15803D);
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

/// The site's light face: warm paper, the same red / purple / blue roles, no glow.
ThemeData lightTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: SiteLight.purple).copyWith(
    primary: SiteLight.purple,
    onPrimary: Colors.white,
    secondary: SiteLight.blue,
    onSecondary: Colors.white,
    tertiary: SiteLight.red,
    error: SiteLight.red,
    surface: SiteLight.surface,
    onSurface: SiteLight.text,
    onSurfaceVariant: SiteLight.muted,
    surfaceContainerLowest: SiteLight.bg,
    surfaceContainerLow: SiteLight.bg,
    surfaceContainer: SiteLight.surface,
    surfaceContainerHigh: SiteLight.surface2,
    surfaceContainerHighest: SiteLight.surface2,
    outline: SiteLight.line,
    outlineVariant: SiteLight.line,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final text = _fonts(base.textTheme)
      .apply(bodyColor: SiteLight.text, displayColor: SiteLight.text);
  return base.copyWith(
    scaffoldBackgroundColor: SiteLight.bg,
    canvasColor: SiteLight.bg,
    dividerColor: SiteLight.line,
    textTheme: text,
    primaryTextTheme: _fonts(base.primaryTextTheme),
    appBarTheme: const AppBarTheme(
      backgroundColor: SiteLight.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: SiteLight.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ).copyWith(titleTextStyle: text.titleLarge),
    cardTheme: CardThemeData(
      color: SiteLight.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cardRadius),
        side: const BorderSide(color: SiteLight.line),
      ),
      margin: EdgeInsets.zero,
    ),
    segmentedButtonTheme: _segmentedTheme(
      track: SiteLight.surface,
      selected: SiteLight.surface2,
      line: SiteLight.line,
      text: SiteLight.text,
      muted: SiteLight.muted,
      accent: SiteLight.purple,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? Colors.white : SiteLight.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? SiteLight.purple
            : SiteLight.surface2,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(SiteLight.line),
    ),
    extensions: const [
      BalerionColors(
        neon: false,
        red: SiteLight.red,
        purple: SiteLight.purple,
        blue: SiteLight.blue,
        good: SiteLight.good,
        bad: SiteLight.red,
        line: SiteLight.line,
        muted: SiteLight.muted,
        surface: SiteLight.surface,
        surface2: SiteLight.surface2,
        text: SiteLight.text,
      ),
    ],
  );
}

/// The site's `.seg`: surface track, raised selected segment with a line ring and a tint.
SegmentedButtonThemeData _segmentedTheme({
  required Color track,
  required Color selected,
  required Color line,
  required Color text,
  required Color muted,
  required Color accent,
}) {
  return SegmentedButtonThemeData(
    style: ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(
          fontFamily: displayFont,
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
      side: WidgetStateProperty.resolveWith(
        (s) => BorderSide(
          color: s.contains(WidgetState.selected)
              ? accent.withValues(alpha: 0.6)
              : line,
        ),
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Color.alphaBlend(accent.withValues(alpha: 0.16), selected)
            : track,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? text : muted,
      ),
    ),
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
    borderRadius: BorderRadius.circular(cardRadius),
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
    segmentedButtonTheme: _segmentedTheme(
      track: SiteDark.surface,
      selected: SiteDark.surface2,
      line: SiteDark.line,
      text: SiteDark.text,
      muted: SiteDark.muted,
      accent: SiteDark.purple,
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
        surface: SiteDark.surface,
        surface2: SiteDark.surface2,
        text: SiteDark.text,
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

/// The round, bordered look shared by the theme and rotate buttons.
ButtonStyle chromeButtonStyle(BuildContext context) {
  final site = BalerionColors.of(context);
  return IconButton.styleFrom(
    minimumSize: const Size(44, 44),
    fixedSize: const Size(44, 44),
    backgroundColor: site.surface,
    foregroundColor: site.text,
    side: BorderSide(color: site.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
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
      style: chromeButtonStyle(context),
      onPressed: controller.toggle,
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    );
  }
}

/// Sets the allowed screen orientations; tests inject a recorder instead of [SystemChrome].
typedef OrientationSetter = Future<void> Function(
  List<DeviceOrientation> orientations,
);

/// Portrait and both landscape sides, the app's normal automatic rotation.
const List<DeviceOrientation> autoOrientations = [
  DeviceOrientation.portraitUp,
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

const List<DeviceOrientation> landscapeOrientations = [
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

const List<DeviceOrientation> portraitOrientations = [
  DeviceOrientation.portraitUp,
];

/// Rotates the screen at once: portrait goes to a landscape lock, landscape to a portrait lock;
/// a long press returns to automatic rotation. The lock lives in memory only.
class RotateButton extends StatelessWidget {
  const RotateButton({
    super.key,
    required this.locked,
    required this.onRotate,
    required this.onAuto,
  });

  /// True while a lock is active (shows the lock icon).
  final bool locked;
  final VoidCallback onRotate;
  final VoidCallback onAuto;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Rotate',
      // A long press means "auto", so it must not open the tooltip.
      triggerMode: TooltipTriggerMode.manual,
      child: GestureDetector(
        onLongPress: onAuto,
        child: IconButton(
          key: const ValueKey('rotate-toggle'),
          style: chromeButtonStyle(context),
          onPressed: onRotate,
          icon: Icon(
            locked ? Icons.screen_lock_rotation : Icons.screen_rotation,
          ),
        ),
      ),
    );
  }
}

/// The app title; it carries the site's red > purple > blue gradient in both themes.
class GradientTitle extends StatelessWidget {
  const GradientTitle(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final colors = BalerionColors.of(context);
    final label = Text(
      text,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => colors.gradient.createShader(bounds),
      child: label,
    );
  }
}
