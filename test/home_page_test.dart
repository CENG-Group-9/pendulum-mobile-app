import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pendulum_mobile_app/app/pendulum_session.dart';
import 'package:pendulum_mobile_app/main.dart';
import 'package:pendulum_mobile_app/ui/control_panel.dart';
import 'package:pendulum_mobile_app/ui/home_page.dart';
import 'package:pendulum_mobile_app/ui/twin_view.dart';

void main() {
  testWidgets(
    'shows controls in English and reacts to Swing-up in simulation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        PendulumApp(
          sessionFactory: () => PendulumSession(useAccelerometer: false),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      for (final label in [
        'Simulation',
        'ESP32',
        'Left',
        'Right',
        'Hold upright',
        'Swing-up',
        'Center',
        'Tilt control',
        'Set level',
        'Stop',
        'EMERGENCY STOP',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Mode: Idle'), findsOneWidget);

      await tester.tap(find.text('Swing-up'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Mode: Swing-up'), findsOneWidget);

      await tester.tap(find.text('EMERGENCY STOP'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Mode: Emergency stop'), findsOneWidget);

      // Dispose the app so the periodic timers are cancelled.
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'fits 360x640 at text scale 1.3 with the banner and keeps EMERGENCY STOP visible',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = PendulumSession(useAccelerometer: false);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: HomePage(session: session),
        ),
      );
      await session.start();
      await tester.pump(const Duration(milliseconds: 200));
      session.emergencyStop();
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.takeException(), isNull);
      final banner = find.byKey(const ValueKey('emergency-banner'));
      expect(banner, findsOneWidget);
      final emergencyStop = tester.getRect(find.byType(EmergencyStopButton));
      expect(emergencyStop.bottom, lessThanOrEqualTo(640));
      expect(
        tester.getRect(banner).bottom,
        lessThanOrEqualTo(emergencyStop.top),
      );
      // The twin keeps its minimum and the rest scrolls instead of overflowing.
      expect(
        tester.getSize(find.byType(TwinView)).height,
        greaterThanOrEqualTo(minTwinHeight),
      );

      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );

  testWidgets('the twin fills the free height at 375x812 without scrolling', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = PendulumSession(useAccelerometer: false);
    // The test font (Ahem) is much wider than a real font and wraps the status text onto many
    // lines, so the text is scaled down to match real glyph widths.
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(0.6)),
          child: child!,
        ),
        home: HomePage(session: session),
      ),
    );
    await session.start();
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    final twinHeight = tester.getSize(find.byType(TwinView)).height;
    // ignore: avoid_print
    print('twin height at 375x812: $twinHeight');
    expect(twinHeight, greaterThanOrEqualTo(260));
    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scrollable.position.maxScrollExtent, 0);

    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
}
