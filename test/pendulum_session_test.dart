import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/app/command_feedback.dart';
import 'package:pendulum_mobile_app/app/pendulum_session.dart';
import 'package:pendulum_mobile_app/control/target_logic.dart';
import 'package:pendulum_mobile_app/link/pendulum_link.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';
import 'package:sensors_plus/sensors_plus.dart';

class FakeLink implements PendulumLink {
  final StreamController<Telemetry> _telemetryController =
      StreamController.broadcast();
  final StreamController<Ack> _ackController = StreamController.broadcast();
  final StreamController<LinkConnectionState> _stateController =
      StreamController.broadcast();
  final List<Command> sent = [];
  bool disposed = false;
  LinkConnectionState _state = LinkConnectionState.disconnected;

  @override
  Stream<Telemetry> get telemetry => _telemetryController.stream;

  @override
  Stream<Ack> get acks => _ackController.stream;

  @override
  Stream<LinkConnectionState> get connectionStates => _stateController.stream;

  @override
  LinkConnectionState get connectionState => _state;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  void send(Command command) {
    if (_state != LinkConnectionState.connected) return;
    sent.add(command);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    // Not awaited: close() futures of broadcast controllers need real async turns under fake time.
    unawaited(_telemetryController.close());
    unawaited(_ackController.close());
    unawaited(_stateController.close());
  }

  void setState(LinkConnectionState state) {
    _state = state;
    _stateController.add(state);
  }

  /// A null [mode] is a sample from firmware that only sends the four SI values.
  void emitTelemetry(
    PendulumMode? mode, {
    double cartPositionMeters = 0,
    String? fault,
  }) {
    _telemetryController.add(
      Telemetry(
        timeMilliseconds: 0,
        cartPositionMeters: cartPositionMeters,
        cartVelocityMetersPerSecond: 0,
        rodAngleRadians: 0,
        rodAngularVelocityRadiansPerSecond: 0,
        targetCartPositionMeters: 0,
        mode: mode,
        controller: ControllerKind.lqr,
        fault: fault,
      ),
    );
  }

  void emitAck(int id, {bool accepted = true}) {
    _ackController.add(Ack(id: id, accepted: accepted));
  }

  Iterable<Command> get setTargets =>
      sent.where((command) => command.kind == CommandKind.setTarget);
  Iterable<Command> get emergencyStops =>
      sent.where((command) => command.kind == CommandKind.emergencyStop);
}

AccelerometerEvent _accelerometerEvent(double rollDegrees) {
  final radians = rollDegrees * math.pi / 180;
  // Right edge down (positive roll) leans the measured "up" vector toward -x.
  return AccelerometerEvent(
    -9.81 * math.sin(radians),
    0,
    9.81 * math.cos(radians),
    DateTime(2026),
  );
}

class Harness {
  Harness(this.tester) {
    session = PendulumSession(
      linkFactory: (kind) {
        final link = FakeLink();
        links.add(link);
        return link;
      },
      accelerometerStreamFactory: () => sensor.stream,
      now: () => now,
    );
  }

  final WidgetTester tester;
  final StreamController<AccelerometerEvent> sensor =
      StreamController.broadcast();

  /// Phone roll (degrees) that [run] feeds to the session every step; null means no sensor events.
  double? roll;
  late final PendulumSession session;
  final List<FakeLink> links = [];
  DateTime now = DateTime(2026, 1, 1);

  FakeLink get link => links.last;

  /// Starts the session and brings the link up in the given mode (or with no mode at all).
  Future<void> startConnected({
    PendulumMode mode = PendulumMode.stabilize,
    bool unknownMode = false,
  }) async {
    await session.start();
    link.setState(LinkConnectionState.connected);
    link.emitTelemetry(unknownMode ? null : mode);
    await tester.pump();
  }

  /// Advances fake time in 50 ms steps, re-emitting fresh telemetry each step if [mode] is set.
  Future<void> run(
    int milliseconds, {
    PendulumMode? mode = PendulumMode.stabilize,
    bool unknownMode = false,
  }) async {
    for (var elapsed = 0; elapsed < milliseconds; elapsed += 50) {
      now = now.add(const Duration(milliseconds: 50));
      if (unknownMode) {
        link.emitTelemetry(null);
      } else if (mode != null) {
        link.emitTelemetry(mode);
      }
      if (roll != null) sensor.add(_accelerometerEvent(roll!));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Delivers one accelerometer event for [rollDegrees] right away.
  Future<void> emitRoll(double rollDegrees) async {
    sensor.add(_accelerometerEvent(rollDegrees));
    await tester.pump();
  }

  void finish() {
    session.dispose();
    unawaited(sensor.close());
  }
}

void main() {
  group('emergency stop', () {
    testWidgets('is delivered after connect and retried until acked', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.session.start();
      expect(harness.link.connectionState, LinkConnectionState.disconnected);

      harness.session.emergencyStop();
      expect(harness.link.emergencyStops, isEmpty);
      expect(harness.session.emergencyStopState, EmergencyStopState.pending);

      harness.link.setState(LinkConnectionState.connected);
      await tester.pump();
      expect(harness.link.sent.first.kind, CommandKind.emergencyStop);
      final id = harness.link.sent.first.id;

      await harness.run(600, mode: null);
      expect(harness.link.emergencyStops.length, greaterThan(2));
      expect(
        harness.link.emergencyStops.every((command) => command.id == id),
        isTrue,
      );

      harness.link.emitAck(id);
      await tester.pump();
      expect(
        harness.session.emergencyStopState,
        EmergencyStopState.acknowledged,
      );
      final countAfterAck = harness.link.emergencyStops.length;
      await harness.run(600, mode: null);
      expect(harness.link.emergencyStops.length, countAfterAck);
      harness.finish();
    });

    testWidgets('gives up after ten unacknowledged sends', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.session.emergencyStop();
      await harness.run(3000);
      expect(
        harness.link.emergencyStops.length,
        PendulumSession.emergencyMaxAttempts,
      );
      expect(harness.session.emergencyStopState, EmergencyStopState.failed);
      expect(
        harness.session.feedback?.status,
        CommandFeedbackStatus.unconfirmed,
      );
      harness.finish();
    });

    testWidgets('blocks other commands while it is still pending', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.session.start();
      harness.session.emergencyStop();
      harness.link.setState(LinkConnectionState.connected);
      harness.session.swingUp();
      harness.session.stop();
      await tester.pump();
      expect(harness.link.sent.map((command) => command.kind), [
        CommandKind.emergencyStop,
      ]);
      harness.finish();
    });
  });

  group('emergency stop feedback and blocking', () {
    testWidgets(
      'a blocked tap does not overwrite the in-flight EMERGENCY STOP line',
      (tester) async {
        final harness = Harness(tester);
        await harness.startConnected();
        harness.session.emergencyStop();
        final id = harness.link.emergencyStops.first.id;
        harness.session.reportBlocked('Swing-up', 'Not connected');
        expect(harness.session.feedback?.label, 'EMERGENCY STOP');
        expect(harness.session.feedback?.status, CommandFeedbackStatus.sent);

        harness.link.emitAck(id);
        await tester.pump();
        expect(harness.session.feedback?.label, 'EMERGENCY STOP');
        expect(
          harness.session.feedback?.status,
          CommandFeedbackStatus.accepted,
        );

        // Still shown after the blocked-message duration.
        await tester.pump(PendulumSession.blockedMessageDuration * 2);
        expect(harness.session.feedback?.label, 'EMERGENCY STOP');

        // Once acked, a blocked tap explains itself again.
        harness.session.reportBlocked('Swing-up', 'Not connected');
        expect(harness.session.feedback?.status, CommandFeedbackStatus.blocked);
        expect(harness.session.feedback?.message, 'Not connected');
        await tester.pump(PendulumSession.blockedMessageDuration * 2);
        harness.finish();
      },
    );

    testWidgets('blockedReason explains every action while e-stop is pending', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      expect(harness.session.blockedReason(ControlAction.stop), isNull);
      harness.session.emergencyStop();
      for (final action in ControlAction.values) {
        expect(
          harness.session.blockedReason(action),
          'Sending emergency stop, please wait',
          reason: '$action',
        );
      }
      harness.link.emitAck(harness.link.emergencyStops.first.id);
      await tester.pump();
      expect(harness.session.blockedReason(ControlAction.stop), isNull);
      harness.finish();
    });

    testWidgets('reportBlocked and selectLink are inert after dispose', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.session.dispose();
      harness.session.reportBlocked('Swing-up', 'Not connected');
      await harness.session.selectLink(LinkKind.esp32);
      expect(harness.links.length, 1);
      await tester.pump(PendulumSession.blockedMessageDuration * 2);
    });
  });

  group('selectLink', () {
    testWidgets('concurrent switches leave exactly one live link', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.session.start();
      final original = harness.link;

      final first = harness.session.selectLink(LinkKind.esp32);
      final second = harness.session.selectLink(LinkKind.simulation);
      final third = harness.session.selectLink(LinkKind.esp32);
      await tester.runAsync(() => Future.wait([first, second, third]));
      await tester.pump();

      expect(original.disposed, isTrue);
      expect(harness.links.where((link) => !link.disposed).length, 1);
      expect(harness.links.last.disposed, isFalse);
      expect(harness.session.linkKind, LinkKind.esp32);
      harness.finish();
    });

    testWidgets(
      'start followed immediately by another switch leaves one live link',
      (tester) async {
        final harness = Harness(tester);
        final start = harness.session.start();
        final switched = harness.session.selectLink(LinkKind.esp32);
        await tester.runAsync(() => Future.wait([start, switched]));
        expect(harness.links.where((link) => !link.disposed).length, 1);
        harness.finish();
      },
    );

    testWidgets('dispose during a switch does not create a link', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.session.start();
      final switching = harness.session.selectLink(LinkKind.esp32);
      harness.finish();
      await tester.runAsync(() => switching);
      expect(harness.links.length, 1);
      expect(harness.links.every((link) => link.disposed), isTrue);
    });
  });

  group('input release', () {
    testWidgets('releasing the button stops set_target frames', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();

      harness.session.startHold(HoldDirection.right);
      await harness.run(300);
      expect(harness.link.setTargets, isNotEmpty);

      harness.session.stopHold();
      harness.link.sent.clear();
      await harness.run(300);
      expect(harness.link.setTargets, isEmpty);
      harness.finish();
    });

    testWidgets('hold speed follows real elapsed time', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.session.startHold(HoldDirection.right);
      await harness.run(500);
      final lastTarget = harness.link.setTargets.last.targetCartPositionMeters!;
      expect(lastTarget, closeTo(0.5 * holdTargetSpeedMetersPerSecond, 0.03));
      harness.finish();
    });

    testWidgets(
      'disconnect during hold releases it; no set_target after reconnect',
      (tester) async {
        final harness = Harness(tester);
        await harness.startConnected();
        harness.session.startHold(HoldDirection.left);
        await harness.run(200);
        expect(harness.session.holdDirection, HoldDirection.left);

        harness.link.setState(LinkConnectionState.disconnected);
        await tester.pump();
        expect(harness.session.holdDirection, HoldDirection.none);

        harness.link.setState(LinkConnectionState.connected);
        harness.link.sent.clear();
        await harness.run(400);
        expect(harness.link.setTargets, isEmpty);

        harness.session.startHold(HoldDirection.left);
        await harness.run(200);
        expect(harness.link.setTargets, isNotEmpty);
        harness.finish();
      },
    );

    testWidgets('disconnect turns tilt mode off', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);
      harness.link.setState(LinkConnectionState.disconnected);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      harness.finish();
    });

    testWidgets('leaving idle or stabilize releases hold and tilt', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.session.startHold(HoldDirection.right);
      harness.link.emitTelemetry(PendulumMode.fault);
      await tester.pump();
      expect(harness.session.holdDirection, HoldDirection.none);

      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);
      harness.link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      harness.finish();
    });

    testWidgets('inputs are released when the mode becomes swing_up', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.left);
      harness.link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      expect(harness.session.holdDirection, HoldDirection.none);
      harness.finish();
    });

    testWidgets('stale telemetry is not stabilizing and releases inputs', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      expect(harness.session.isStabilizing, isTrue);
      harness.session.startHold(HoldDirection.right);
      harness.link.sent.clear();
      await harness.run(700, mode: null);
      expect(harness.session.isStabilizing, isFalse);
      expect(harness.session.holdDirection, HoldDirection.none);
      expect(harness.link.setTargets.length, lessThanOrEqualTo(10));
      harness.finish();
    });

    testWidgets('lifecycle paused releases inputs', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.session.startHold(HoldDirection.right);
      expect(harness.session.holdDirection, HoldDirection.right);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(harness.session.holdDirection, HoldDirection.none);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(harness.session.tiltEnabled, isFalse);
      harness.link.sent.clear();
      await harness.run(300);
      expect(harness.link.setTargets, isEmpty);
      harness.finish();
    });

    testWidgets('Center sends in idle and stabilize, not in swing_up', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.swingUp);
      harness.session.centerTarget();
      expect(harness.link.setTargets, isEmpty);

      harness.link.emitTelemetry(PendulumMode.idle);
      await tester.pump();
      harness.session.centerTarget();
      expect(harness.link.setTargets.length, 1);

      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      harness.session.centerTarget();
      expect(harness.link.setTargets.length, 2);
      harness.finish();
    });
  });

  group('cart movement permission', () {
    testWidgets('moves are allowed in idle, blocked in swing_up and fault', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      await harness.emitRoll(0);
      const actions = [
        ControlAction.holdMove,
        ControlAction.centerTarget,
        ControlAction.tilt,
      ];
      for (final action in actions) {
        expect(harness.session.blockedReason(action), isNull);
      }

      harness.link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      for (final action in actions) {
        expect(harness.session.blockedReason(action), 'Swing-up in progress');
      }

      harness.link.emitTelemetry(PendulumMode.fault);
      await tester.pump();
      expect(
        harness.session.blockedReason(ControlAction.holdMove),
        'Press Stop first',
      );
      harness.link.emitTelemetry(PendulumMode.emergencyStop);
      await tester.pump();
      expect(
        harness.session.blockedReason(ControlAction.centerTarget),
        'Press Stop first',
      );
      harness.finish();
    });

    testWidgets('Left/Right do not start while an e-stop is not cleared', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      harness.session.emergencyStop();
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.none);

      harness.link.emitAck(harness.link.emergencyStops.first.id);
      await tester.pump();
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.none);
      expect(
        harness.session.blockedReason(ControlAction.holdMove),
        'Press Stop first',
      );

      harness.session.stop();
      harness.link.emitTelemetry(PendulumMode.idle);
      await tester.pump();
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.left);
      harness.finish();
    });

    testWidgets('holding Left in idle starts from the cart position', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      harness.session.startHold(HoldDirection.left);
      await harness.run(200, mode: PendulumMode.idle);
      expect(harness.link.setTargets, isNotEmpty);
      // The fake telemetry has the cart at 0 and an old target of 0, so check the sign and size.
      final first = harness.link.setTargets.first.targetCartPositionMeters!;
      expect(first, lessThan(0));
      expect(first, greaterThan(-0.1));
      harness.finish();
    });
  });

  group('Hold upright toggle', () {
    testWidgets('in stabilize it sends idle labelled Hold upright off', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.stabilize);
      harness.session.holdUpright();
      expect(harness.link.sent.single.kind, CommandKind.idle);
      expect(harness.session.feedback?.label, 'Hold upright off');
      harness.finish();
    });

    testWidgets('in swing_up it sends idle', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.swingUp);
      harness.session.holdUpright();
      expect(harness.link.sent.single.kind, CommandKind.idle);
      harness.finish();
    });

    testWidgets('in idle it sends hold_upright', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      harness.session.holdUpright();
      expect(harness.link.sent.single.kind, CommandKind.holdUpright);
      expect(harness.session.feedback?.label, 'Hold upright');
      harness.finish();
    });

    testWidgets('is blocked after an acknowledged e-stop until Stop', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.stabilize);
      harness.session.emergencyStop();
      harness.link.emitAck(harness.link.emergencyStops.first.id);
      await tester.pump();
      expect(
        harness.session.emergencyStopState,
        EmergencyStopState.acknowledged,
      );
      harness.link.sent.clear();
      harness.session.holdUpright();
      expect(harness.link.sent, isEmpty);
      expect(
        harness.session.blockedReason(ControlAction.holdUpright),
        'Press Stop first',
      );

      harness.session.stop();
      harness.link.emitTelemetry(PendulumMode.idle);
      await tester.pump();
      harness.link.sent.clear();
      harness.session.holdUpright();
      expect(harness.link.sent.single.kind, CommandKind.holdUpright);
      harness.finish();
    });

    testWidgets('is blocked when telemetry shows emergency_stop or fault', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.emergencyStop);
      harness.session.holdUpright();
      expect(harness.link.sent, isEmpty);
      expect(
        harness.session.blockedReason(ControlAction.holdUpright),
        'Press Stop first',
      );
      harness.link.emitTelemetry(PendulumMode.fault);
      await tester.pump();
      harness.session.holdUpright();
      expect(harness.link.sent, isEmpty);
      harness.finish();
    });

    testWidgets('is blocked without fresh telemetry', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.stabilize);
      await harness.run(700, mode: null);
      expect(
        harness.session.blockedReason(ControlAction.holdUpright),
        'No telemetry',
      );
      harness.link.sent.clear();
      harness.session.holdUpright();
      expect(harness.link.sent, isEmpty);
      harness.finish();
    });

    testWidgets('is blocked before any telemetry arrives', (tester) async {
      final harness = Harness(tester);
      await harness.session.start();
      harness.link.setState(LinkConnectionState.connected);
      await tester.pump();
      expect(
        harness.session.blockedReason(ControlAction.holdUpright),
        'No telemetry',
      );
      harness.finish();
    });

    testWidgets('while an e-stop is pending nothing else is sent', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.stabilize);
      harness.session.emergencyStop();
      harness.link.sent.clear();
      harness.session.holdUpright();
      expect(
        harness.link.sent.where(
          (command) => command.kind != CommandKind.emergencyStop,
        ),
        isEmpty,
      );
      harness.finish();
    });
  });

  group('tilt control', () {
    testWidgets('no accelerometer event within a second means no sensor', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      expect(harness.session.tiltSensorStatus, TiltSensorStatus.checking);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(harness.session.tiltSensorStatus, TiltSensorStatus.unavailable);
      expect(
        harness.session.blockedReason(ControlAction.tilt),
        'Tilt sensor not available',
      );
      harness.session.setTiltControl(true);
      expect(harness.session.tiltEnabled, isFalse);
      expect(harness.session.feedback?.message, 'Tilt sensor not available');
      // The buttons stay usable.
      expect(harness.session.blockedReason(ControlAction.holdMove), isNull);
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.left);
      harness.finish();
    });

    testWidgets('a failing sensor stream marks the sensor unavailable', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.sensor.addError(StateError('no sensor'));
      await tester.pump();
      expect(harness.session.tiltSensorStatus, TiltSensorStatus.unavailable);
      harness.finish();
    });

    testWidgets('a throwing stream factory does not crash', (tester) async {
      final session = PendulumSession(
        linkFactory: (_) => FakeLink(),
        accelerometerStreamFactory: () => throw StateError('no plugin'),
      );
      await session.start();
      expect(session.tiltSensorStatus, TiltSensorStatus.unavailable);
      session.dispose();
    });

    testWidgets('turns on by itself when the rod becomes balanced', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      await harness.emitRoll(0);
      expect(harness.session.tiltSensorStatus, TiltSensorStatus.available);
      expect(harness.session.tiltEnabled, isFalse);

      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isTrue);

      // Leaving stabilize releases it; balancing again turns it on again.
      harness.link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });

    testWidgets('turns on when the sensor shows up after balancing started', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      expect(harness.session.tiltEnabled, isFalse);
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });

    testWidgets('does not turn on by itself in idle', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isFalse);
      harness.finish();
    });

    testWidgets('a user switch-off is respected in this session', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);

      harness.session.setTiltControl(false);
      expect(harness.session.tiltEnabled, isFalse);
      harness.link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);

      // Switching it on by hand clears the user's choice.
      harness.session.setTiltControl(true);
      expect(harness.session.tiltEnabled, isTrue);
      harness.link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });

    testWidgets('switch-on starts at the cart position and ramps to the tilt', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.link.emitTelemetry(
        PendulumMode.stabilize,
        cartPositionMeters: -0.3,
      );
      harness.roll = tiltFullScaleDegrees + 5;
      await harness.emitRoll(harness.roll!);
      expect(harness.session.tiltEnabled, isTrue);
      harness.link.sent.clear();

      await harness.run(200);
      final firstTargets = harness.link.setTargets
          .map((command) => command.targetCartPositionMeters!)
          .toList();
      expect(firstTargets, isNotEmpty);
      expect(firstTargets.first, closeTo(-0.3, 0.02));

      await harness.run(4000);
      final targets = harness.link.setTargets
          .map((command) => command.targetCartPositionMeters!)
          .toList();
      // Never faster than the hold speed (20 Hz ticks, small tolerance), and it arrives.
      for (var index = 1; index < targets.length; index++) {
        expect(
          targets[index] - targets[index - 1],
          lessThanOrEqualTo(holdTargetSpeedMetersPerSecond * 0.25),
        );
      }
      expect(targets.last, closeTo(targetLimitMeters, 1e-9));
      harness.finish();
    });

    testWidgets('after the ramp the target follows the phone directly', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.roll = 0;
      await harness.emitRoll(0);
      await harness.run(500);
      harness.link.sent.clear();

      harness.roll = -tiltFullScaleDegrees;
      await harness.run(1500);
      expect(
        harness.link.setTargets.last.targetCartPositionMeters,
        closeTo(-targetLimitMeters, 0.01),
      );
      // The first tilted samples already moved the target faster than the hold ramp would.
      final targets = harness.link.setTargets
          .map((command) => command.targetCartPositionMeters!)
          .toList();
      expect(
        targets[3].abs(),
        greaterThan(holdTargetSpeedMetersPerSecond * 0.2),
      );
      harness.finish();
    });

    testWidgets('Set level makes the current roll the zero', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.roll = 15;
      await harness.emitRoll(15);
      await harness.run(1500);
      expect(harness.session.tiltTargetMeters, greaterThan(0.08));

      harness.session.setLevel();
      expect(harness.session.tiltTargetMeters, closeTo(0, 1e-9));
      expect(harness.session.tiltRollDegrees, closeTo(0, 1e-9));
      harness.link.sent.clear();
      await harness.run(2500);
      expect(
        harness.link.setTargets.last.targetCartPositionMeters,
        closeTo(0, 1e-9),
      );

      // Tilting 10 degrees from the new level maps like 10 degrees from flat.
      harness.roll = 25;
      await harness.run(1000);
      expect(
        harness.session.tiltTargetMeters,
        closeTo(targetMetersFromRollDegrees(10), 0.01),
      );
      harness.finish();
    });

    testWidgets('Set level without a sensor says so', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await tester.pump(const Duration(milliseconds: 1100));
      harness.session.setLevel();
      expect(harness.session.feedback?.message, 'Tilt sensor not available');
      harness.finish();
    });

    testWidgets('Left and Right are blocked with a reason while tilt is on', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);
      expect(
        harness.session.blockedReason(ControlAction.holdMove),
        'Tilt control is on',
      );
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.none);
      harness.finish();
    });

    testWidgets('Center switches tilt off first, then sends target 0', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);
      harness.link.sent.clear();

      harness.session.centerTarget();
      expect(harness.session.tiltEnabled, isFalse);
      expect(harness.link.setTargets.length, 1);
      expect(harness.link.setTargets.single.targetCartPositionMeters, 0);
      expect(harness.session.feedback?.label, 'Center, tilt off');

      // It stays off, also across the next balancing.
      harness.link.emitTelemetry(PendulumMode.swingUp);
      await tester.pump();
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      harness.finish();
    });

    testWidgets('stale telemetry releases tilt and stops set_target', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.roll = 20;
      await harness.emitRoll(20);
      expect(harness.session.tiltEnabled, isTrue);
      await harness.run(200);
      harness.link.sent.clear();
      await harness.run(900, mode: null);
      expect(harness.session.tiltEnabled, isFalse);
      expect(harness.link.setTargets.length, lessThanOrEqualTo(10));
      harness.finish();
    });

    testWidgets('an emergency stop releases tilt and it stays off', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);

      harness.session.emergencyStop();
      expect(harness.session.tiltEnabled, isFalse);
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      harness.link.emitAck(harness.link.emergencyStops.first.id);
      await tester.pump();
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      expect(
        harness.session.blockedReason(ControlAction.tilt),
        'Press Stop first',
      );
      harness.finish();
    });

    testWidgets('reconnecting while balanced turns tilt on again', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      harness.link.setState(LinkConnectionState.disconnected);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      harness.link.setState(LinkConnectionState.connected);
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });
  });

  group('tilt safety', () {
    testWidgets(
      'a stalled sensor releases tilt, stops set_target and returns',
      (tester) async {
        final harness = Harness(tester);
        await harness.startConnected();
        harness.roll = 20;
        await harness.emitRoll(20);
        await harness.run(200);
        expect(harness.session.tiltEnabled, isTrue);

        harness.roll = null;
        await harness.run(600);
        expect(harness.session.tiltEnabled, isFalse);
        expect(harness.session.tiltSensorStatus, TiltSensorStatus.unavailable);
        expect(harness.session.feedback?.message, 'Tilt sensor stalled');
        harness.link.sent.clear();
        await harness.run(500);
        expect(harness.link.setTargets, isEmpty);

        // Events again: the sensor is back and auto-on re-arms with fresh telemetry.
        harness.roll = 20;
        await harness.run(100);
        expect(harness.session.tiltSensorStatus, TiltSensorStatus.available);
        expect(harness.session.tiltEnabled, isTrue);
        harness.finish();
      },
    );

    testWidgets('a sensor stream that ends releases tilt', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);
      harness.link.sent.clear();

      await harness.sensor.close();
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);
      expect(harness.session.tiltSensorStatus, TiltSensorStatus.unavailable);
      expect(harness.session.feedback?.message, 'Tilt sensor stalled');
      await harness.run(300);
      expect(harness.link.setTargets, isEmpty);
      harness.finish();
    });

    testWidgets(
      'the first sample after a stall does not make the target jump',
      (tester) async {
        final harness = Harness(tester);
        await harness.startConnected();
        harness.roll = 0;
        await harness.emitRoll(0);
        await harness.run(1000);
        expect(harness.session.tiltEnabled, isTrue);

        harness.roll = null;
        await harness.run(700);
        expect(harness.session.tiltEnabled, isFalse);
        harness.link.sent.clear();

        harness.roll = tiltFullScaleDegrees;
        await harness.run(500);
        final targets = harness.link.setTargets
            .map((command) => command.targetCartPositionMeters!)
            .toList();
        expect(targets, isNotEmpty);
        expect(targets.first.abs(), lessThan(0.1));
        for (var index = 1; index < targets.length; index++) {
          expect(
            targets[index] - targets[index - 1],
            lessThanOrEqualTo(holdTargetSpeedMetersPerSecond * 0.25),
          );
        }
        harness.finish();
      },
    );

    testWidgets('a pending or acknowledged e-stop sends no set_target', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.roll = 15;
      await harness.emitRoll(15);
      await harness.run(200);
      expect(harness.session.tiltEnabled, isTrue);

      harness.session.emergencyStop();
      harness.link.sent.clear();
      await harness.run(500);
      expect(harness.session.emergencyStopState, EmergencyStopState.pending);
      expect(harness.link.setTargets.length, 0);

      harness.link.emitAck(harness.link.emergencyStops.first.id);
      await tester.pump();
      harness.link.sent.clear();
      await harness.run(500);
      expect(
        harness.session.emergencyStopState,
        EmergencyStopState.acknowledged,
      );
      expect(harness.link.setTargets.length, 0);
      expect(harness.session.tiltEnabled, isFalse);
      harness.finish();
    });

    testWidgets('a failed e-stop blocks auto-on and manual switch-on', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.session.emergencyStop();
      await harness.run(3000);
      expect(harness.session.emergencyStopState, EmergencyStopState.failed);

      await harness.emitRoll(0);
      expect(harness.session.tiltSensorStatus, TiltSensorStatus.available);
      expect(harness.session.tiltEnabled, isFalse);
      expect(
        harness.session.blockedReason(ControlAction.tilt),
        'Press Stop first',
      );
      harness.session.setTiltControl(true);
      expect(harness.session.tiltEnabled, isFalse);
      expect(harness.session.feedback?.message, 'Press Stop first');

      // After Stop it works again.
      harness.session.stop();
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });

    testWidgets('stale telemetry releases tilt, says why and re-arms auto-on', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.roll = 0;
      await harness.emitRoll(0);
      await harness.run(200);
      expect(harness.session.tiltEnabled, isTrue);

      await harness.run(900, mode: null);
      expect(harness.session.tiltEnabled, isFalse);
      expect(
        harness.session.feedback?.message,
        'Tilt released: telemetry stale',
      );

      await harness.run(100);
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });

    testWidgets('lifecycle paused then resumed re-arms auto-on', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      expect(harness.session.tiltEnabled, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(harness.session.tiltEnabled, isFalse);
      expect(
        harness.session.feedback?.message,
        'Tilt released: app in background',
      );
      // Fresh telemetry while in the background does not switch it on.
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });

    testWidgets('Center keeps auto-on off across a lifecycle round trip', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      await harness.emitRoll(0);
      harness.session.centerTarget();
      expect(harness.session.tiltEnabled, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      expect(harness.session.tiltEnabled, isFalse);

      harness.session.setTiltControl(true);
      expect(harness.session.tiltEnabled, isTrue);
      harness.finish();
    });
  });

  group('firmware that sends only the four SI values (mode unknown)', () {
    testWidgets('Left, Right and Center are not gated by the mode', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.link.emitTelemetry(null, cartPositionMeters: 0.1);
      await tester.pump();

      expect(harness.session.canMoveCart, isTrue);
      expect(harness.session.blockedReason(ControlAction.holdMove), isNull);
      expect(harness.session.blockedReason(ControlAction.centerTarget), isNull);

      harness.session.startHold(HoldDirection.right);
      await harness.run(500, unknownMode: true);
      expect(harness.session.holdDirection, HoldDirection.right);
      final targets = harness.link.setTargets
          .map((command) => command.targetCartPositionMeters!)
          .toList();
      expect(targets, isNotEmpty);
      // The hold starts from the cart position and moves right at the hold speed.
      expect(targets.first, closeTo(0.1, 0.02));
      expect(targets.last, greaterThan(targets.first));
      harness.session.stopHold();

      harness.link.sent.clear();
      harness.session.centerTarget();
      expect(harness.link.setTargets.single.targetCartPositionMeters, 0);
      harness.finish();
    });

    testWidgets('tilt is manual only: no auto-on, switch-on works', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.roll = 0;
      await harness.emitRoll(0);
      await harness.run(500, unknownMode: true);
      expect(harness.session.isStabilizing, isFalse);
      expect(harness.session.tiltEnabled, isFalse);
      expect(harness.session.blockedReason(ControlAction.tilt), isNull);

      harness.session.setTiltControl(true);
      expect(harness.session.tiltEnabled, isTrue);
      harness.link.sent.clear();
      await harness.run(300, unknownMode: true);
      expect(harness.session.tiltEnabled, isTrue);
      expect(harness.link.setTargets, isNotEmpty);
      harness.finish();
    });

    testWidgets('Hold upright always sends hold_upright', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.session.holdUpright();
      harness.session.holdUpright();
      expect(harness.link.sent.map((command) => command.kind), [
        CommandKind.holdUpright,
        CommandKind.holdUpright,
      ]);
      harness.finish();
    });

    testWidgets('stale telemetry still blocks the cart buttons', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      expect(harness.session.canMoveCart, isTrue);
      harness.now = harness.now.add(const Duration(milliseconds: 600));
      expect(harness.session.canMoveCart, isFalse);
      expect(
        harness.session.blockedReason(ControlAction.holdUpright),
        'No telemetry',
      );
      harness.finish();
    });

    testWidgets('a known mode still gates the buttons', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.swingUp);
      expect(harness.session.canMoveCart, isFalse);
      harness.link.emitTelemetry(PendulumMode.fault);
      await tester.pump();
      expect(harness.session.canMoveCart, isFalse);
      harness.finish();
    });
  });

  group('commands without acks', () {
    testWidgets(
      'the line says "Sent" first, then "no confirmation" after 1 s',
      (tester) async {
        final harness = Harness(tester);
        await harness.startConnected(unknownMode: true);
        harness.session.swingUp();
        expect(harness.session.feedback?.label, 'Swing-up');
        expect(harness.session.feedback?.status, CommandFeedbackStatus.sent);

        await tester.pump(const Duration(milliseconds: 900));
        expect(harness.session.feedback?.status, CommandFeedbackStatus.sent);
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          harness.session.feedback?.status,
          CommandFeedbackStatus.unconfirmed,
        );
        harness.finish();
      },
    );

    testWidgets('an ack inside the second keeps the normal path', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.session.swingUp();
      harness.link.emitAck(harness.link.sent.last.id);
      await tester.pump(const Duration(seconds: 2));
      expect(harness.session.feedback?.status, CommandFeedbackStatus.accepted);
      harness.finish();
    });

    testWidgets('a late ack still turns an unconfirmed line into accepted', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.session.swingUp();
      await tester.pump(const Duration(seconds: 2));
      expect(
        harness.session.feedback?.status,
        CommandFeedbackStatus.unconfirmed,
      );
      harness.link.emitAck(harness.link.sent.last.id);
      await tester.pump();
      expect(harness.session.feedback?.status, CommandFeedbackStatus.accepted);
      harness.finish();
    });

    testWidgets('a newer command restarts the one-second wait', (tester) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.session.swingUp();
      await tester.pump(const Duration(milliseconds: 800));
      harness.session.stop();
      await tester.pump(const Duration(milliseconds: 800));
      expect(harness.session.feedback?.label, 'Stop');
      expect(harness.session.feedback?.status, CommandFeedbackStatus.sent);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        harness.session.feedback?.status,
        CommandFeedbackStatus.unconfirmed,
      );
      harness.finish();
    });

    testWidgets('emergency stop gives up after ten sends and says so', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.session.emergencyStop();
      await harness.run(500, unknownMode: true);
      // Still retrying, the line stays on "Sent" (no one-second "no confirmation" for e-stop).
      expect(harness.session.feedback?.status, CommandFeedbackStatus.sent);

      await harness.run(2500, unknownMode: true);
      expect(
        harness.link.emergencyStops.length,
        PendulumSession.emergencyMaxAttempts,
      );
      expect(harness.session.emergencyStopState, EmergencyStopState.failed);
      expect(harness.session.feedback?.label, emergencyStopLabel);
      expect(
        harness.session.feedback?.status,
        CommandFeedbackStatus.unconfirmed,
      );

      // It gave up: no more sends.
      final sends = harness.link.emergencyStops.length;
      await harness.run(1000, unknownMode: true);
      expect(harness.link.emergencyStops.length, sends);
      harness.finish();
    });

    testWidgets('an ack for the emergency stop still ends the retries', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.session.emergencyStop();
      await harness.run(400, unknownMode: true);
      harness.link.emitAck(harness.link.emergencyStops.first.id);
      await tester.pump();
      expect(
        harness.session.emergencyStopState,
        EmergencyStopState.acknowledged,
      );
      expect(harness.session.feedback?.status, CommandFeedbackStatus.accepted);
      harness.finish();
    });
  });

  group('after the emergency stop gave up', () {
    Future<Harness> giveUp(WidgetTester tester) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.roll = 0;
      await harness.emitRoll(0);
      harness.session.emergencyStop();
      await harness.run(3000, unknownMode: true);
      expect(harness.session.emergencyStopState, EmergencyStopState.failed);
      return harness;
    }

    testWidgets('movement and hold_upright stay blocked until Stop', (
      tester,
    ) async {
      final harness = await giveUp(tester);
      expect(harness.session.canMoveCart, isFalse);
      for (final action in [
        ControlAction.holdMove,
        ControlAction.centerTarget,
        ControlAction.holdUpright,
        ControlAction.tilt,
      ]) {
        expect(
          harness.session.blockedReason(action),
          'Press Stop first',
          reason: '$action',
        );
      }
      final sentBefore = harness.link.sent.length;
      harness.session.startHold(HoldDirection.right);
      harness.session.centerTarget();
      harness.session.holdUpright();
      harness.session.setTiltControl(true);
      await harness.run(500, unknownMode: true);
      expect(harness.session.holdDirection, HoldDirection.none);
      expect(harness.session.tiltEnabled, isFalse);
      expect(harness.link.sent.length, sentBefore);

      harness.session.stop();
      await harness.run(100, unknownMode: true);
      expect(harness.session.emergencyStopState, EmergencyStopState.none);
      expect(harness.session.canMoveCart, isTrue);
      harness.link.sent.clear();
      harness.session.startHold(HoldDirection.right);
      await harness.run(300, unknownMode: true);
      expect(harness.link.setTargets, isNotEmpty);
      harness.session.stopHold();
      harness.session.holdUpright();
      expect(harness.link.sent.last.kind, CommandKind.holdUpright);
      harness.finish();
    });

    testWidgets('a late ack for the last e-stop confirms it', (tester) async {
      final harness = await giveUp(tester);
      harness.link.emitAck(harness.link.emergencyStops.last.id);
      await tester.pump();
      expect(
        harness.session.emergencyStopState,
        EmergencyStopState.acknowledged,
      );
      expect(harness.session.feedback?.status, CommandFeedbackStatus.accepted);
      // Still not cleared: only Stop releases it.
      expect(harness.session.canMoveCart, isFalse);
      harness.finish();
    });

    testWidgets('an ack for some other id does not', (tester) async {
      final harness = await giveUp(tester);
      harness.link.emitAck(harness.link.emergencyStops.last.id + 50);
      await tester.pump();
      expect(harness.session.emergencyStopState, EmergencyStopState.failed);
      harness.finish();
    });
  });

  group('faults and broken samples', () {
    testWidgets('a fault alone blocks movement even with an unknown mode', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(unknownMode: true);
      harness.link.emitTelemetry(null, fault: 'rod_fell');
      await tester.pump();
      expect(harness.session.canMoveCart, isFalse);
      for (final action in [
        ControlAction.holdMove,
        ControlAction.centerTarget,
        ControlAction.holdUpright,
      ]) {
        expect(
          harness.session.blockedReason(action),
          'Fault: rod_fell — press Stop',
          reason: '$action',
        );
      }
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.none);

      // A sample without the fault (cleared by idle / Stop) unblocks it.
      harness.link.emitTelemetry(null);
      await tester.pump();
      expect(harness.session.canMoveCart, isTrue);
      harness.finish();
    });

    testWidgets('a non-finite accelerometer sample never reaches set_target', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected();
      harness.roll = 20;
      await harness.emitRoll(20);
      await harness.run(500);
      expect(harness.session.tiltEnabled, isTrue);
      harness.sensor.add(
        AccelerometerEvent(double.nan, 0, 9.81, DateTime(2026)),
      );
      await harness.run(500);
      expect(harness.link.setTargets, isNotEmpty);
      for (final command in harness.link.setTargets) {
        expect(command.targetCartPositionMeters!.isFinite, isTrue);
      }
      harness.finish();
    });
  });
}
