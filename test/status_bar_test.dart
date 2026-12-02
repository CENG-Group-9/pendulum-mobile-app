import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pendulum_mobile_app/app/command_feedback.dart';
import 'package:pendulum_mobile_app/link/pendulum_link.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';
import 'package:pendulum_mobile_app/ui/command_status_line.dart';
import 'package:pendulum_mobile_app/ui/status_bar.dart';

Future<void> _pumpStatusBar(WidgetTester tester, Telemetry? telemetry) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatusBar(
            connectionState: LinkConnectionState.connected,
            telemetry: telemetry,
          ),
        ),
      ),
    );

String _bodyText(WidgetTester tester) {
  final texts = tester.widgetList<Text>(find.byType(Text));
  return texts
      .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
      .join('|');
}

void main() {
  group('StatusBar', () {
    testWidgets('shows the four SI values and dashes for what is unknown', (
      tester,
    ) async {
      await _pumpStatusBar(
        tester,
        const Telemetry(
          cartPositionMeters: 0,
          cartVelocityMetersPerSecond: 0,
          rodAngleRadians: math.pi,
          rodAngularVelocityRadiansPerSecond: 0,
        ),
      );
      final text = _bodyText(tester);
      expect(text, contains('Position +0.000 m'));
      expect(text, contains('Speed +0.000 m/s'));
      expect(text, contains('Angle +3.142 rad'));
      expect(text, contains('Angular speed +0.00 rad/s'));
      expect(text, contains('Target —'));
      expect(text, contains('Mode: —'));
      expect(text, contains('Controller: —'));
      expect(text, contains('Fault: —'));
    });

    testWidgets('shows target, mode, controller and fault when known', (
      tester,
    ) async {
      await _pumpStatusBar(
        tester,
        const Telemetry(
          cartPositionMeters: 0.1234,
          cartVelocityMetersPerSecond: -0.0567,
          rodAngleRadians: -0.0314,
          rodAngularVelocityRadiansPerSecond: 1.234,
          targetCartPositionMeters: 0.378,
          mode: PendulumMode.fault,
          controller: ControllerKind.lqr,
          fault: 'rod_fell',
        ),
      );
      final text = _bodyText(tester);
      expect(text, contains('Position +0.123 m'));
      expect(text, contains('Speed -0.057 m/s'));
      expect(text, contains('Target +0.378 m'));
      expect(text, contains('Angle -0.031 rad'));
      expect(text, contains('Angular speed +1.23 rad/s'));
      expect(text, contains('Mode: Fault'));
      expect(text, contains('Controller: LQR'));
      expect(text, contains('Fault: rod_fell'));
    });

    testWidgets('shows dashes without telemetry', (tester) async {
      await _pumpStatusBar(tester, null);
      final text = _bodyText(tester);
      expect(text, contains('Position —'));
      expect(text, contains('Angular speed —'));
    });

    testWidgets('keeps its height whatever the values are', (tester) async {
      Future<Size> sizeFor(Telemetry? telemetry) async {
        await _pumpStatusBar(tester, telemetry);
        return tester.getSize(find.byType(StatusBar));
      }

      final reference = await sizeFor(null);
      for (final telemetry in [
        const Telemetry(
          cartPositionMeters: -12345.678,
          cartVelocityMetersPerSecond: -9999.999,
          rodAngleRadians: -123.456,
          rodAngularVelocityRadiansPerSecond: -99999.99,
          targetCartPositionMeters: -8888.888,
          mode: PendulumMode.emergencyStop,
          controller: ControllerKind.lqr,
          fault: 'a_very_long_fault_name_that_would_wrap_somewhere',
        ),
        const Telemetry(
          cartPositionMeters: 0,
          cartVelocityMetersPerSecond: 0.007,
          rodAngleRadians: 3.1,
          rodAngularVelocityRadiansPerSecond: 0,
        ),
      ]) {
        expect(await sizeFor(telemetry), reference);
      }
    });

    test('signedFixed always shows a sign and fixed decimals', () {
      expect(signedFixed(0.0004, 3), '+0.000');
      expect(signedFixed(-0.0004, 3), '+0.000');
      expect(signedFixed(-0.036, 3), '-0.036');
      expect(signedFixed(12.5, 2), '+12.50');
    });
  });

  group('CommandStatusLine', () {
    Future<void> pumpLine(WidgetTester tester, CommandFeedback? feedback) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: CommandStatusLine(feedback: feedback)),
          ),
        );

    testWidgets('has the same height for short and long messages', (
      tester,
    ) async {
      Future<double> heightFor(CommandFeedback? feedback) async {
        await pumpLine(tester, feedback);
        return tester
            .getSize(find.byKey(const ValueKey('command-status-line')))
            .height;
      }

      final none = await heightFor(null);
      final long = await heightFor(
        const CommandFeedback(
          label: 'x',
          status: CommandFeedbackStatus.blocked,
          message: 'A very long message that certainly needs more than one line to show in full on a phone',
        ),
      );
      final accepted = await heightFor(
        const CommandFeedback(
          label: 'Swing-up',
          status: CommandFeedbackStatus.accepted,
          id: 1,
        ),
      );
      expect(long, none);
      expect(accepted, none);
    });

    testWidgets('sent', (tester) async {
      await pumpLine(
        tester,
        const CommandFeedback(
          label: 'Swing-up',
          status: CommandFeedbackStatus.sent,
          id: 1,
        ),
      );
      expect(find.text('Sent: Swing-up'), findsOneWidget);
    });

    testWidgets('sent without an ack for a second', (tester) async {
      await pumpLine(
        tester,
        const CommandFeedback(
          label: 'Swing-up',
          status: CommandFeedbackStatus.unconfirmed,
          id: 1,
        ),
      );
      expect(find.text('Sent: Swing-up (no confirmation)'), findsOneWidget);
    });

    testWidgets('emergency stop the device does not confirm', (tester) async {
      await pumpLine(
        tester,
        const CommandFeedback(
          label: emergencyStopLabel,
          status: CommandFeedbackStatus.unconfirmed,
          id: 2,
        ),
      );
      expect(
        find.text(
          'Emergency stop sent, device does not confirm — check the rig',
        ),
        findsOneWidget,
      );
    });
  });
}
