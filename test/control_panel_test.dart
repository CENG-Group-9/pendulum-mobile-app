import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pendulum_mobile_app/app/pendulum_session.dart';
import 'package:pendulum_mobile_app/control/target_logic.dart';
import 'package:pendulum_mobile_app/link/pendulum_link.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';
import 'package:pendulum_mobile_app/ui/control_panel.dart';
import 'package:pendulum_mobile_app/ui/home_page.dart';

/// A link that records commands and answers only when the test says so.
class ScriptedLink implements PendulumLink {
  ScriptedLink({this.isConnected = true});

  final bool isConnected;
  final StreamController<Telemetry> _telemetry = StreamController.broadcast();
  final StreamController<Ack> _acks = StreamController.broadcast();
  final StreamController<LinkConnectionState> _states =
      StreamController.broadcast();
  final List<Command> sent = [];

  @override
  Stream<Telemetry> get telemetry => _telemetry.stream;

  @override
  Stream<Ack> get acks => _acks.stream;

  @override
  Stream<LinkConnectionState> get connectionStates => _states.stream;

  @override
  LinkConnectionState get connectionState => isConnected
      ? LinkConnectionState.connected
      : LinkConnectionState.disconnected;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  void send(Command command) {
    if (isConnected) sent.add(command);
  }

  @override
  Future<void> dispose() async {
    unawaited(_telemetry.close());
    unawaited(_acks.close());
    unawaited(_states.close());
  }

  void emitTelemetry(PendulumMode mode) {
    _telemetry.add(
      Telemetry(
        timeMilliseconds: 0,
        cartPositionNormalized: 0,
        cartVelocityNormalizedPerSecond: 0,
        rodAngleDegrees: mode == PendulumMode.stabilize ? 0 : 180,
        rodAngularVelocityDegreesPerSecond: 0,
        targetCartPositionNormalized: 0,
        mode: mode,
        controller: ControllerKind.lqr,
        fault: null,
      ),
    );
  }

  void emitAck(int id, {bool accepted = true, String? reason}) {
    _acks.add(Ack(id: id, accepted: accepted, reason: reason));
  }
}

Future<(PendulumSession, ScriptedLink)> _openHome(
  WidgetTester tester, {
  bool connected = true,
  PendulumMode? mode,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 980));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final link = ScriptedLink(isConnected: connected);
  final session = PendulumSession(
    linkFactory: (_) => link,
    useAccelerometer: false,
  );
  await tester.pumpWidget(MaterialApp(home: HomePage(session: session)));
  await session.start();
  if (mode != null) link.emitTelemetry(mode);
  await tester.pump();
  return (session, link);
}

Future<void> _closeHome(WidgetTester tester, PendulumSession session) async {
  await tester.pumpWidget(const SizedBox());
  session.dispose();
}

/// Records the haptic calls the app makes through the platform channel.
List<String> _recordHaptics(WidgetTester tester) {
  final haptics = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return haptics;
}

Finder _button(String label) => find.widgetWithText(ControlButton, label);

ControlButton _buttonWidget(WidgetTester tester, String label) =>
    tester.widget<ControlButton>(_button(label));

double _scaleOf(WidgetTester tester, String label) => tester
    .widget<AnimatedScale>(
      find.descendant(of: _button(label), matching: find.byType(AnimatedScale)),
    )
    .scale;

void main() {
  group('pressed state', () {
    testWidgets(
      'a pressed button shrinks, has a ripple and gives a light haptic',
      (tester) async {
        final haptics = _recordHaptics(tester);
        final (session, link) = await _openHome(
          tester,
          mode: PendulumMode.idle,
        );

        expect(_scaleOf(tester, 'Swing-up'), 1);
        final gesture = await tester.startGesture(
          tester.getCenter(_button('Swing-up')),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(_scaleOf(tester, 'Swing-up'), ControlButton.pressedScale);
        expect(
          find.descendant(
            of: _button('Swing-up'),
            matching: find.byType(InkWell),
          ),
          findsOneWidget,
        );
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 150));
        expect(_scaleOf(tester, 'Swing-up'), 1);
        expect(link.sent.single.kind, CommandKind.swingUp);
        expect(haptics, ['HapticFeedbackType.lightImpact']);

        await _closeHome(tester, session);
      },
    );

    testWidgets('ACİL DUR gives a heavy haptic and sends emergency_stop', (
      tester,
    ) async {
      final haptics = _recordHaptics(tester);
      final (session, link) = await _openHome(
        tester,
        mode: PendulumMode.stabilize,
      );

      await tester.tap(_button('ACİL DUR'));
      await tester.pump();
      expect(haptics, ['HapticFeedbackType.heavyImpact']);
      expect(link.sent.first.kind, CommandKind.emergencyStop);

      await _closeHome(tester, session);
    });

    testWidgets('Sola stays highlighted while held and lets go after', (
      tester,
    ) async {
      final (session, _) = await _openHome(
        tester,
        mode: PendulumMode.stabilize,
      );

      expect(_buttonWidget(tester, 'Sola').isActive, isFalse);
      final gesture = await tester.startGesture(
        tester.getCenter(_button('Sola')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(session.holdDirection, HoldDirection.left);
      expect(_buttonWidget(tester, 'Sola').isActive, isTrue);
      expect(_buttonWidget(tester, 'Sağa').isActive, isFalse);
      expect(_scaleOf(tester, 'Sola'), ControlButton.pressedScale);

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 150));
      expect(session.holdDirection, HoldDirection.none);
      expect(_buttonWidget(tester, 'Sola').isActive, isFalse);

      await _closeHome(tester, session);
    });
  });

  group('active mode', () {
    testWidgets('Swing-up is active while swinging up', (tester) async {
      final (session, link) = await _openHome(tester, mode: PendulumMode.idle);
      expect(_buttonWidget(tester, 'Swing-up').isActive, isFalse);
      expect(_buttonWidget(tester, 'Dik tut').isActive, isFalse);

      link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      expect(_buttonWidget(tester, 'Swing-up').isActive, isTrue);
      expect(_buttonWidget(tester, 'Dik tut').isActive, isFalse);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);

      await _closeHome(tester, session);
    });

    testWidgets('Dik tut is active while stabilizing', (tester) async {
      final (session, link) = await _openHome(
        tester,
        mode: PendulumMode.swingUp,
      );
      link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(_buttonWidget(tester, 'Dik tut').isActive, isTrue);
      expect(_buttonWidget(tester, 'Swing-up').isActive, isFalse);

      await _closeHome(tester, session);
    });

    testWidgets('Eğim modu is active while tilt mode is on', (tester) async {
      final (session, _) = await _openHome(
        tester,
        mode: PendulumMode.stabilize,
      );
      expect(_buttonWidget(tester, 'Eğim modu').isActive, isFalse);

      await tester.tap(_button('Eğim modu'));
      await tester.pump();
      expect(session.tiltEnabled, isTrue);
      expect(_buttonWidget(tester, 'Eğim modu').isActive, isTrue);

      await tester.tap(_button('Eğim modu'));
      await tester.pump();
      expect(_buttonWidget(tester, 'Eğim modu').isActive, isFalse);

      await _closeHome(tester, session);
    });
  });

  group('status line', () {
    testWidgets('shows sent, then accepted from the ack', (tester) async {
      final (session, link) = await _openHome(tester, mode: PendulumMode.idle);
      expect(find.text('Henüz komut gönderilmedi'), findsOneWidget);

      await tester.tap(_button('Swing-up'));
      await tester.pump();
      expect(find.text('Gönderildi: Swing-up'), findsOneWidget);

      link.emitAck(link.sent.single.id);
      await tester.pump();
      expect(find.text('✓ Kabul edildi'), findsOneWidget);
      expect(find.text('Gönderildi: Swing-up'), findsNothing);

      await _closeHome(tester, session);
    });

    testWidgets('shows the Turkish reason when the ack rejects the command', (
      tester,
    ) async {
      final (session, link) = await _openHome(tester, mode: PendulumMode.idle);

      await tester.tap(_button('Dik tut'));
      await tester.pump();
      expect(find.text('Gönderildi: Dik tut'), findsOneWidget);

      link.emitAck(
        link.sent.single.id,
        accepted: false,
        reason: 'rod_not_upright',
      );
      await tester.pump();
      expect(find.text('✗ Reddedildi: çubuk dik değil'), findsOneWidget);

      await _closeHome(tester, session);
    });

    testWidgets('ignores acks of other commands', (tester) async {
      final (session, link) = await _openHome(tester, mode: PendulumMode.idle);
      await tester.tap(_button('Swing-up'));
      await tester.pump();

      link.emitAck(link.sent.single.id + 50);
      await tester.pump();
      expect(find.text('Gönderildi: Swing-up'), findsOneWidget);

      await _closeHome(tester, session);
    });
  });

  group('disabled buttons explain themselves', () {
    testWidgets(
      'Sola without a balanced rod says the rod must be upright first',
      (tester) async {
        final (session, link) = await _openHome(
          tester,
          mode: PendulumMode.idle,
        );

        await tester.tap(_button('Sola'));
        await tester.pump();
        expect(find.text('Önce sarkaç dik olmalı'), findsOneWidget);
        expect(session.holdDirection, HoldDirection.none);
        expect(link.sent, isEmpty);

        await tester.tap(_button('Merkeze al'));
        await tester.pump();
        expect(find.text('Önce sarkaç dik olmalı'), findsOneWidget);

        // The message goes away after a few seconds.
        await tester.pump(
          PendulumSession.blockedMessageDuration +
              const Duration(milliseconds: 100),
        );
        expect(find.text('Önce sarkaç dik olmalı'), findsNothing);

        await _closeHome(tester, session);
      },
    );

    testWidgets('without a connection a command button says so', (
      tester,
    ) async {
      final (session, link) = await _openHome(tester, connected: false);

      await tester.tap(_button('Swing-up'));
      await tester.pump();
      expect(find.text('Bağlantı yok'), findsWidgets);
      expect(link.sent, isEmpty);
      expect(_buttonWidget(tester, 'Swing-up').blockedReason, 'Bağlantı yok');

      await _closeHome(tester, session);
    });

    testWidgets('ACİL DUR is never blocked', (tester) async {
      final (session, _) = await _openHome(tester, connected: false);
      expect(_buttonWidget(tester, 'ACİL DUR').blockedReason, isNull);
      await tester.tap(_button('ACİL DUR'));
      await tester.pump();
      expect(session.emergencyStopState, EmergencyStopState.pending);

      await _closeHome(tester, session);
    });
  });
}
