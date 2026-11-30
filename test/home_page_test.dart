import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pendulum_mobile_app/app/pendulum_session.dart';
import 'package:pendulum_mobile_app/link/pendulum_link.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';
import 'package:pendulum_mobile_app/main.dart';
import 'package:pendulum_mobile_app/ui/control_panel.dart';
import 'package:pendulum_mobile_app/ui/home_page.dart';
import 'package:pendulum_mobile_app/ui/twin_view.dart';

/// A link the test feeds with arbitrary telemetry.
class _ScriptedLink implements PendulumLink {
  final StreamController<Telemetry> telemetryController =
      StreamController.broadcast();
  final StreamController<LinkConnectionState> stateController =
      StreamController.broadcast();

  @override
  Stream<Telemetry> get telemetry => telemetryController.stream;

  @override
  Stream<Ack> get acks => const Stream.empty();

  @override
  Stream<LinkConnectionState> get connectionStates => stateController.stream;

  @override
  LinkConnectionState get connectionState => LinkConnectionState.connected;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  void send(Command command) {}

  @override
  Future<void> dispose() async {
    unawaited(telemetryController.close());
    unawaited(stateController.close());
  }
}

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

  testWidgets(
    'the twin keeps exactly the same size whatever the telemetry and status line',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final link = _ScriptedLink();
      final session = PendulumSession(
        useAccelerometer: false,
        linkFactory: (_) => link,
      );
      await tester.pumpWidget(MaterialApp(home: HomePage(session: session)));
      await session.start();
      await tester.pump(const Duration(milliseconds: 200));
      link.telemetryController.add(
        const Telemetry(
          cartPositionMeters: 0,
          cartVelocityMetersPerSecond: 0,
          rodAngleRadians: 3,
          rodAngularVelocityRadiansPerSecond: 0,
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);

      Size twin() => tester.getSize(find.byType(TwinView));
      final reference = twin();
      expect(reference.height, greaterThanOrEqualTo(minTwinHeight));

      Telemetry make({
        double position = 0,
        double? target,
        PendulumMode? mode,
        String? fault,
        double speed = 0,
      }) => Telemetry(
        cartPositionMeters: position,
        cartVelocityMetersPerSecond: speed,
        rodAngleRadians: position,
        rodAngularVelocityRadiansPerSecond: speed,
        targetCartPositionMeters: target,
        mode: mode,
        fault: fault,
      );

      final variants = <Telemetry>[
        make(position: -12345.678, speed: -99999.999),
        make(position: 0.007, speed: 0.0004),
        make(position: -0.036, target: 0),
        make(position: 0.5, target: -0.123456, mode: PendulumMode.stabilize),
        make(
          mode: PendulumMode.fault,
          fault: 'a_very_long_fault_name_that_would_wrap_somewhere',
        ),
        make(position: 0.1, mode: PendulumMode.idle),
      ];
      for (final telemetry in variants) {
        link.telemetryController.add(telemetry);
        await tester.pump(const Duration(milliseconds: 20));
        expect(twin(), reference);
      }

      for (final message in [
        'A very long message that certainly needs more than one line to show in full on a phone',
        'Short',
      ]) {
        session.reportBlocked('x', message);
        await tester.pump(const Duration(milliseconds: 20));
        expect(twin(), reference);
      }

      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
}
