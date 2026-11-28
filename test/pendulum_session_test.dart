import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/app/command_feedback.dart';
import 'package:pendulum_mobile_app/app/pendulum_session.dart';
import 'package:pendulum_mobile_app/control/target_logic.dart';
import 'package:pendulum_mobile_app/link/pendulum_link.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';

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

  void emitTelemetry(PendulumMode mode) {
    _telemetryController.add(
      Telemetry(
        timeMilliseconds: 0,
        cartPositionNormalized: 0,
        cartVelocityNormalizedPerSecond: 0,
        rodAngleDegrees: 0,
        rodAngularVelocityDegreesPerSecond: 0,
        targetCartPositionNormalized: 0,
        mode: mode,
        controller: ControllerKind.lqr,
        fault: null,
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

class Harness {
  Harness(this.tester) {
    session = PendulumSession(
      linkFactory: (kind) {
        final link = FakeLink();
        links.add(link);
        return link;
      },
      useAccelerometer: false,
      now: () => now,
    );
  }

  final WidgetTester tester;
  late final PendulumSession session;
  final List<FakeLink> links = [];
  DateTime now = DateTime(2026, 1, 1);

  FakeLink get link => links.last;

  /// Starts the session and brings the link up in the given mode.
  Future<void> startConnected({
    PendulumMode mode = PendulumMode.stabilize,
  }) async {
    await session.start();
    link.setState(LinkConnectionState.connected);
    link.emitTelemetry(mode);
    await tester.pump();
  }

  /// Advances fake time in 50 ms steps, re-emitting fresh telemetry each step if [mode] is set.
  Future<void> run(
    int milliseconds, {
    PendulumMode? mode = PendulumMode.stabilize,
  }) async {
    for (var elapsed = 0; elapsed < milliseconds; elapsed += 50) {
      now = now.add(const Duration(milliseconds: 50));
      if (mode != null) link.emitTelemetry(mode);
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  void finish() => session.dispose();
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
      'a blocked tap does not overwrite the in-flight ACİL DUR line',
      (tester) async {
        final harness = Harness(tester);
        await harness.startConnected();
        harness.session.emergencyStop();
        final id = harness.link.emergencyStops.first.id;
        harness.session.reportBlocked('Swing-up', 'Bağlantı yok');
        expect(harness.session.feedback?.label, 'ACİL DUR');
        expect(harness.session.feedback?.status, CommandFeedbackStatus.sent);

        harness.link.emitAck(id);
        await tester.pump();
        expect(harness.session.feedback?.label, 'ACİL DUR');
        expect(
          harness.session.feedback?.status,
          CommandFeedbackStatus.accepted,
        );

        // Still shown after the blocked-message duration.
        await tester.pump(PendulumSession.blockedMessageDuration * 2);
        expect(harness.session.feedback?.label, 'ACİL DUR');

        // Once acked, a blocked tap explains itself again.
        harness.session.reportBlocked('Swing-up', 'Bağlantı yok');
        expect(harness.session.feedback?.status, CommandFeedbackStatus.blocked);
        expect(harness.session.feedback?.message, 'Bağlantı yok');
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
          'ACİL DUR gönderiliyor, bekleyin',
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
      harness.session.reportBlocked('Swing-up', 'Bağlantı yok');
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
      final lastTarget =
          harness.link.setTargets.last.targetCartPositionNormalized!;
      expect(
        lastTarget,
        closeTo(0.5 * holdTargetSpeedNormalizedPerSecond, 0.03),
      );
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
      harness.session.toggleTilt();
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
      harness.session.toggleTilt();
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

      harness.link.emitTelemetry(PendulumMode.stabilize);
      await tester.pump();
      harness.session.toggleTilt();
      expect(harness.session.tiltEnabled, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(harness.session.tiltEnabled, isFalse);
      harness.link.sent.clear();
      await harness.run(300);
      expect(harness.link.setTargets, isEmpty);
      harness.finish();
    });

    testWidgets('Merkeze al sends in idle and stabilize, not in swing_up', (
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
        expect(harness.session.blockedReason(action), 'Swing-up sürüyor');
      }

      harness.link.emitTelemetry(PendulumMode.fault);
      await tester.pump();
      expect(
        harness.session.blockedReason(ControlAction.holdMove),
        "Önce Durdur'a basın",
      );
      harness.link.emitTelemetry(PendulumMode.emergencyStop);
      await tester.pump();
      expect(
        harness.session.blockedReason(ControlAction.centerTarget),
        "Önce Durdur'a basın",
      );
      harness.finish();
    });

    testWidgets('Sola/Sağa do not start while an e-stop is not cleared', (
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
        "Önce Durdur'a basın",
      );

      harness.session.stop();
      harness.link.emitTelemetry(PendulumMode.idle);
      await tester.pump();
      harness.session.startHold(HoldDirection.left);
      expect(harness.session.holdDirection, HoldDirection.left);
      harness.finish();
    });

    testWidgets('holding Sola in idle starts from the cart position', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.idle);
      harness.session.startHold(HoldDirection.left);
      await harness.run(200, mode: PendulumMode.idle);
      expect(harness.link.setTargets, isNotEmpty);
      // The fake telemetry has the cart at 0 and an old target of 0, so check the sign and size.
      final first = harness.link.setTargets.first.targetCartPositionNormalized!;
      expect(first, lessThan(0));
      expect(first, greaterThan(-0.1));
      harness.finish();
    });
  });

  group('Dik tut toggle', () {
    testWidgets('in stabilize it sends idle labelled Dik tut kapat', (
      tester,
    ) async {
      final harness = Harness(tester);
      await harness.startConnected(mode: PendulumMode.stabilize);
      harness.session.holdUpright();
      expect(harness.link.sent.single.kind, CommandKind.idle);
      expect(harness.session.feedback?.label, 'Dik tut kapat');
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
      expect(harness.session.feedback?.label, 'Dik tut');
      harness.finish();
    });

    testWidgets('is blocked after an acknowledged e-stop until Durdur', (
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
        "Önce Durdur'a basın",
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
        "Önce Durdur'a basın",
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
        'Telemetri yok',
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
        'Telemetri yok',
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
}
