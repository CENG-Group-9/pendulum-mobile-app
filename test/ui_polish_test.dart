import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pendulum_mobile_app/app/app_theme.dart';
import 'package:pendulum_mobile_app/app/pendulum_session.dart';
import 'package:pendulum_mobile_app/link/pendulum_link.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';
import 'package:pendulum_mobile_app/ui/control_panel.dart';
import 'package:pendulum_mobile_app/ui/home_page.dart';
import 'package:pendulum_mobile_app/ui/twin_painter.dart';

/// A link the test controls: connected or not, with telemetry on demand.
class _Link implements PendulumLink {
  _Link({required this.isConnected});

  final bool isConnected;
  final StreamController<Telemetry> _telemetry = StreamController.broadcast();

  @override
  Stream<Telemetry> get telemetry => _telemetry.stream;

  @override
  Stream<Ack> get acks => const Stream.empty();

  @override
  Stream<LinkConnectionState> get connectionStates => const Stream.empty();

  @override
  LinkConnectionState get connectionState => isConnected
      ? LinkConnectionState.connected
      : LinkConnectionState.disconnected;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  void send(Command command) {}

  @override
  Future<void> dispose() async {
    unawaited(_telemetry.close());
  }

  void emitIdle() => _telemetry.add(
    const Telemetry(
      cartPositionMeters: 0,
      cartVelocityMetersPerSecond: 0,
      rodAngleRadians: math.pi,
      rodAngularVelocityRadiansPerSecond: 0,
      targetCartPositionMeters: 0,
      mode: PendulumMode.idle,
      controller: ControllerKind.lqr,
    ),
  );
}

Future<PendulumSession> _open(
  WidgetTester tester, {
  required bool connected,
  Size size = const Size(420, 980),
  ThemeMode themeMode = ThemeMode.dark,
  OrientationSetter? setOrientations,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final link = _Link(isConnected: connected);
  final session = PendulumSession(
    linkFactory: (_) => link,
    useAccelerometer: false,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme(),
      darkTheme: darkTheme(),
      themeMode: themeMode,
      home: HomePage(session: session, setOrientations: setOrientations),
    ),
  );
  await session.start();
  if (connected) link.emitIdle();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
  return session;
}

BoxDecoration _surface(WidgetTester tester, String label) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.widgetWithText(ControlButton, label),
      matching: find.byKey(const ValueKey('control-surface')),
    ),
  );
  return box.decoration as BoxDecoration;
}

bool _sameRgb(Color a, Color b) =>
    (a.r - b.r).abs() < 0.01 &&
    (a.g - b.g).abs() < 0.01 &&
    (a.b - b.b).abs() < 0.01;

double _contrast(Color a, Color b) {
  final high = math.max(a.computeLuminance(), b.computeLuminance());
  final low = math.min(a.computeLuminance(), b.computeLuminance());
  return (high + 0.05) / (low + 0.05);
}

Future<void> _close(WidgetTester tester, PendulumSession session) async {
  await tester.pumpWidget(const SizedBox());
  session.dispose();
}

void main() {
  group('colour roles in the dark theme', () {
    testWidgets('Left has the blue accent, Center the purple one', (
      tester,
    ) async {
      final session = await _open(tester, connected: true);
      final left = _surface(tester, 'Left');
      expect(left.gradient, isNull);
      expect(_sameRgb(left.color!, SiteDark.blue), isTrue);
      expect(
        _sameRgb((left.border! as Border).top.color, SiteDark.blue),
        isTrue,
      );
      expect(left.color!.a, closeTo(0.15, 0.01));
      final center = _surface(tester, 'Center');
      expect(_sameRgb(center.color!, SiteDark.purple), isTrue);
      await _close(tester, session);
    });

    testWidgets(
      'Hold upright has the red > purple > blue gradient and a glow',
      (tester) async {
        final session = await _open(tester, connected: true);
        final hold = _surface(tester, 'Hold upright');
        final gradient = hold.gradient! as LinearGradient;
        expect(gradient.colors, hasLength(3));
        expect(_sameRgb(gradient.colors[0], SiteDark.red), isTrue);
        expect(_sameRgb(gradient.colors[1], SiteDark.purple), isTrue);
        expect(_sameRgb(gradient.colors[2], SiteDark.blue), isTrue);
        expect(hold.boxShadow, isNotEmpty);
        final swing = _surface(tester, 'Swing-up').gradient! as LinearGradient;
        expect(_sameRgb(swing.colors.first, SiteDark.purple), isTrue);
        expect(_sameRgb(swing.colors.last, SiteDark.blue), isTrue);
        await _close(tester, session);
      },
    );

    testWidgets('EMERGENCY STOP is solid red with a strong glow', (
      tester,
    ) async {
      final session = await _open(tester, connected: true);
      final stop = _surface(tester, 'EMERGENCY STOP');
      expect(_sameRgb(stop.color!, SiteDark.red), isTrue);
      expect(stop.boxShadow, isNotEmpty);
      await _close(tester, session);
    });

    testWidgets('disabled controls are desaturated and have no glow', (
      tester,
    ) async {
      final session = await _open(tester, connected: false);
      for (final label in ['Left', 'Center', 'Hold upright', 'Swing-up']) {
        final decoration = _surface(tester, label);
        expect(decoration.boxShadow ?? const [], isEmpty, reason: label);
        expect(decoration.gradient, isNull, reason: label);
        final border = (decoration.border! as Border).top.color;
        expect(_sameRgb(border, SiteDark.line), isTrue, reason: label);
      }
      await _close(tester, session);
    });

    testWidgets('the light theme has the same roles and no glow', (
      tester,
    ) async {
      final session = await _open(
        tester,
        connected: true,
        themeMode: ThemeMode.light,
      );
      final left = _surface(tester, 'Left');
      expect(_sameRgb(left.color!, SiteLight.blue), isTrue);
      final hold = _surface(tester, 'Hold upright');
      expect(hold.gradient, isNotNull);
      expect(hold.boxShadow ?? const [], isEmpty);
      await _close(tester, session);
    });
  });

  group('rotate button', () {
    testWidgets(
      'portrait locks landscape, landscape locks portrait, long press is auto',
      (tester) async {
        final calls = <List<DeviceOrientation>>[];
        final session = await _open(
          tester,
          connected: true,
          size: const Size(375, 812),
          setOrientations: (orientations) async => calls.add(orientations),
        );
        expect(find.byTooltip('Rotate'), findsOneWidget);
        expect(find.byIcon(Icons.screen_rotation), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('rotate-toggle')));
        await tester.pump();
        expect(calls.single, landscapeOrientations);
        expect(find.byIcon(Icons.screen_lock_rotation), findsOneWidget);

        // The phone turned: now it is landscape, where the button sits beside the link selector.
        await tester.binding.setSurfaceSize(const Size(812, 375));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(AppBar), findsNothing);
        expect(find.byKey(const ValueKey('rotate-toggle')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('rotate-toggle')));
        await tester.pump();
        expect(calls.last, portraitOrientations);
        expect(calls, hasLength(2));

        await tester.longPress(find.byKey(const ValueKey('rotate-toggle')));
        await tester.pump();
        expect(calls.last, autoOrientations);
        expect(find.byIcon(Icons.screen_rotation), findsOneWidget);
        expect(find.byIcon(Icons.screen_lock_rotation), findsNothing);
        expect(tester.takeException(), isNull);

        await _close(tester, session);
      },
    );

    testWidgets('a setter that throws does not break the button', (
      tester,
    ) async {
      final session = await _open(
        tester,
        connected: true,
        size: const Size(375, 812),
        setOrientations: (_) => throw PlatformException(code: 'unsupported'),
      );
      await tester.tap(find.byKey(const ValueKey('rotate-toggle')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _close(tester, session);
    });

    testWidgets('the app bar shows the gradient title with the subtitle', (
      tester,
    ) async {
      final session = await _open(
        tester,
        connected: true,
        size: const Size(412, 915),
      );
      expect(find.text('Balerion'), findsOneWidget);
      expect(find.text('Inverted Pendulum'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _close(tester, session);
    });
  });

  test('the dark belt and rig parts contrast with the twin backdrop', () {
    for (final backdrop in [
      TwinPainter.darkBackdropTopColor,
      TwinPainter.darkBackdropBottomColor,
    ]) {
      expect(
        _contrast(TwinPainter.darkBeltColor, backdrop),
        greaterThanOrEqualTo(3),
      );
      expect(
        _contrast(TwinPainter.darkSteelColor, backdrop),
        greaterThanOrEqualTo(3),
      );
      expect(
        _contrast(TwinPainter.darkStandColor, backdrop),
        greaterThanOrEqualTo(3),
      );
      expect(
        _contrast(TwinPainter.darkMotorColor, backdrop),
        greaterThanOrEqualTo(3),
      );
    }
    // The belt edge separates the belt from the rail and from itself.
    expect(
      _contrast(TwinPainter.darkBeltColor, TwinPainter.darkBeltEdgeColor),
      greaterThanOrEqualTo(3),
    );
  });
}
