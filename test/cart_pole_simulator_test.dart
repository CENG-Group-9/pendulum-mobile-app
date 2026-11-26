import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/link/simulation_constants.dart';
import 'package:pendulum_mobile_app/link/cart_pole_simulator.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';

const double _stepSeconds = 0.02;

/// Steps the simulator and calls [onStep] after every tick; returns the final telemetry.
Telemetry _run(
  CartPoleSimulator simulator,
  double durationSeconds, {
  void Function(Telemetry telemetry)? onStep,
}) {
  final stepCount = (durationSeconds / _stepSeconds).round();
  for (var index = 0; index < stepCount; index++) {
    simulator.step(_stepSeconds);
    onStep?.call(simulator.telemetry);
  }
  return simulator.telemetry;
}

void main() {
  group('stabilize', () {
    test('keeps the rod within 10 degrees for 10 s from a 5 degree offset', () {
      final simulator = CartPoleSimulator(
        initialRodAngleDegrees: 5,
        initialMode: PendulumMode.stabilize,
      );
      var worstAngleDegrees = 0.0;
      final last = _run(
        simulator,
        10,
        onStep: (telemetry) {
          worstAngleDegrees =
              worstAngleDegrees < telemetry.rodAngleDegrees.abs()
              ? telemetry.rodAngleDegrees.abs()
              : worstAngleDegrees;
        },
      );
      expect(worstAngleDegrees, lessThan(10));
      expect(last.mode, PendulumMode.stabilize);
      expect(last.fault, isNull);
    });

    test('moves the cart to target 0.5 within 0.05 in 6 s while upright', () {
      final simulator = CartPoleSimulator(
        initialRodAngleDegrees: 5,
        initialMode: PendulumMode.stabilize,
      );
      final ack = simulator.handleCommand(const Command.setTarget(1, 0.5));
      expect(ack.accepted, isTrue);
      var worstAngleDegrees = 0.0;
      final last = _run(
        simulator,
        6,
        onStep: (telemetry) {
          worstAngleDegrees =
              worstAngleDegrees < telemetry.rodAngleDegrees.abs()
              ? telemetry.rodAngleDegrees.abs()
              : worstAngleDegrees;
        },
      );
      expect(last.cartPositionNormalized, closeTo(0.5, 0.05));
      expect(worstAngleDegrees, lessThan(10));
    });

    test('clamps set_target to 0.9', () {
      final simulator = CartPoleSimulator(
        initialRodAngleDegrees: 0,
        initialMode: PendulumMode.stabilize,
      );
      simulator.handleCommand(const Command.setTarget(1, 3));
      expect(simulator.telemetry.targetCartPositionNormalized, 0.9);
      simulator.handleCommand(const Command.setTarget(2, -3));
      expect(simulator.telemetry.targetCartPositionNormalized, -0.9);
    });
  });

  group('free swing', () {
    test('released from 90 degrees the rod decays within a minute', () {
      final simulator = CartPoleSimulator(initialRodAngleDegrees: 90);
      double amplitudeFromHangingDegrees(Telemetry telemetry) =>
          (180 - telemetry.rodAngleDegrees.abs()).abs();
      var firstTenSeconds = 0.0;
      _run(
        simulator,
        10,
        onStep: (telemetry) {
          firstTenSeconds = math.max(
            firstTenSeconds,
            amplitudeFromHangingDegrees(telemetry),
          );
        },
      );
      var lastTenSeconds = 0.0;
      _run(
        simulator,
        50,
        onStep: (telemetry) {
          if (simulator.elapsedSeconds > 50) {
            lastTenSeconds = math.max(
              lastTenSeconds,
              amplitudeFromHangingDegrees(telemetry),
            );
          }
        },
      );
      expect(
        firstTenSeconds,
        greaterThan(60),
        reason: 'should swing for several seconds',
      );
      expect(lastTenSeconds, lessThan(1));
      expect(simulator.mode, PendulumMode.idle);
    });
  });

  group('swing_up', () {
    test('is a gentle stepper swing-up: 3-6 s, 3-5 growing swings, <= 1 m/s, <= 300 mm', () {
      final simulator = CartPoleSimulator();
      expect(
        simulator.handleCommand(const Command.swingUp(1)).accepted,
        isTrue,
      );
      var reachedStabilizeAt = -1.0;
      var peakSpeedMetersPerSecond = 0.0;
      var peakTravelMeters = 0.0;
      var reversals = 0;
      var lastDirection = 0;
      var previousAngleDegrees = simulator.telemetry.rodAngleDegrees;
      var unwrappedAngleDegrees = previousAngleDegrees;
      var lowestUnwrappedDegrees = unwrappedAngleDegrees;
      var highestUnwrappedDegrees = unwrappedAngleDegrees;
      _run(
        simulator,
        10,
        onStep: (telemetry) {
          var change = telemetry.rodAngleDegrees - previousAngleDegrees;
          if (change > 180) change -= 360;
          if (change < -180) change += 360;
          previousAngleDegrees = telemetry.rodAngleDegrees;
          unwrappedAngleDegrees += change;
          lowestUnwrappedDegrees = math.min(
            lowestUnwrappedDegrees,
            unwrappedAngleDegrees,
          );
          highestUnwrappedDegrees = math.max(
            highestUnwrappedDegrees,
            unwrappedAngleDegrees,
          );
          peakSpeedMetersPerSecond = math.max(
            peakSpeedMetersPerSecond,
            telemetry.cartVelocityNormalizedPerSecond.abs() *
                railHalfTravelMeters,
          );
          peakTravelMeters = math.max(
            peakTravelMeters,
            telemetry.cartPositionNormalized.abs() * railHalfTravelMeters,
          );
          expect(
            telemetry.fault,
            isNull,
            reason: 'no limit hit or other fault',
          );
          if (reachedStabilizeAt < 0) {
            // A swing ends where the rod's direction of rotation flips (30 deg/s hysteresis).
            final rate = telemetry.rodAngularVelocityDegreesPerSecond;
            if (rate.abs() > 30) {
              final direction = rate > 0 ? 1 : -1;
              if (lastDirection != 0 && direction != lastDirection) {
                reversals++;
              }
              lastDirection = direction;
            }
            if (telemetry.mode == PendulumMode.stabilize) {
              reachedStabilizeAt = telemetry.timeMilliseconds / 1000;
              expect(telemetry.rodAngleDegrees.abs(), lessThan(20));
            }
          }
        },
      );
      expect(
        reachedStabilizeAt,
        greaterThan(0),
        reason: 'never reached stabilize',
      );
      expect(reachedStabilizeAt, inInclusiveRange(3, 6));
      // The run includes the 4 s after the catch, so the catch itself is gentle too.
      expect(peakSpeedMetersPerSecond, lessThanOrEqualTo(1.0));
      expect(peakTravelMeters, lessThanOrEqualTo(0.3));
      final swings = reversals / 2;
      expect(swings, inInclusiveRange(3, 5));
      final fullRotations =
          (highestUnwrappedDegrees - lowestUnwrappedDegrees) / 360;
      expect(fullRotations, lessThanOrEqualTo(1), reason: 'no spinning');
      // Caught and then balanced for the rest of the run.
      expect(simulator.telemetry.mode, PendulumMode.stabilize);
      expect(simulator.telemetry.rodAngleDegrees.abs(), lessThan(5));
    });

    test('catches within 8 s without a limit hit from every start', () {
      const starts = [
        (cart: 0.0, angle: 178.0),
        (cart: 0.4, angle: 170.0),
        (cart: -0.3, angle: 150.0),
        (cart: -0.3, angle: -175.0),
        (cart: 0.3, angle: 160.0),
        (cart: 0.0, angle: -178.0),
      ];
      for (final start in starts) {
        final simulator = CartPoleSimulator(
          initialCartPositionNormalized: start.cart,
          initialRodAngleDegrees: start.angle,
        );
        simulator.handleCommand(const Command.swingUp(1));
        var caughtAt = -1.0;
        var peakSpeedMetersPerSecond = 0.0;
        _run(
          simulator,
          8,
          onStep: (telemetry) {
            expect(telemetry.fault, isNull, reason: 'start $start');
            peakSpeedMetersPerSecond = math.max(
              peakSpeedMetersPerSecond,
              telemetry.cartVelocityNormalizedPerSecond.abs() *
                  railHalfTravelMeters,
            );
            if (caughtAt < 0 && telemetry.mode == PendulumMode.stabilize) {
              caughtAt = simulator.elapsedSeconds;
            }
          },
        );
        expect(caughtAt, greaterThan(0), reason: 'start $start never caught');
        expect(simulator.mode, PendulumMode.stabilize, reason: 'start $start');
        expect(simulator.telemetry.fault, isNull);
        expect(peakSpeedMetersPerSecond, lessThanOrEqualTo(1.0));
      }
    });
  });

  group('stabilized at rest', () {
    test('a caught cart sits still: low velocity noise, no hunting', () {
      final simulator = CartPoleSimulator();
      simulator.handleCommand(const Command.swingUp(1));
      _run(simulator, 8);
      expect(simulator.mode, PendulumMode.stabilize);
      // Let the catch transient die out, then watch 5 s at target 0.
      _run(simulator, 4);
      var count = 0;
      var velocitySquares = 0.0;
      var rateSquares = 0.0;
      var lowestPosition = double.infinity;
      var highestPosition = -double.infinity;
      _run(
        simulator,
        5,
        onStep: (telemetry) {
          count++;
          velocitySquares +=
              telemetry.cartVelocityNormalizedPerSecond *
              telemetry.cartVelocityNormalizedPerSecond;
          rateSquares +=
              telemetry.rodAngularVelocityDegreesPerSecond *
              telemetry.rodAngularVelocityDegreesPerSecond;
          lowestPosition = math.min(
            lowestPosition,
            telemetry.cartPositionNormalized,
          );
          highestPosition = math.max(
            highestPosition,
            telemetry.cartPositionNormalized,
          );
        },
      );
      expect(math.sqrt(velocitySquares / count), lessThan(0.05));
      expect(math.sqrt(rateSquares / count), lessThan(5));
      expect(highestPosition - lowestPosition, lessThan(0.01));
      expect(simulator.mode, PendulumMode.stabilize);
    });
  });

  group('stabilize after swing-up', () {
    test('holds through a target step to 0.5 with |angle| < 10 degrees', () {
      final simulator = CartPoleSimulator();
      simulator.handleCommand(const Command.swingUp(1));
      _run(simulator, 8);
      expect(simulator.mode, PendulumMode.stabilize);
      expect(
        simulator.handleCommand(const Command.setTarget(2, 0.5)).accepted,
        isTrue,
      );
      var worstAngleDegrees = 0.0;
      final last = _run(
        simulator,
        12,
        onStep: (telemetry) {
          worstAngleDegrees = math.max(
            worstAngleDegrees,
            telemetry.rodAngleDegrees.abs(),
          );
        },
      );
      expect(worstAngleDegrees, lessThan(10));
      expect(last.mode, PendulumMode.stabilize);
      expect(last.cartPositionNormalized, closeTo(0.5, 0.05));
    });
  });

  group('rig model', () {
    test('simulated time tracks the elapsed time despite irregular steps', () {
      final simulator = CartPoleSimulator();
      var wallSeconds = 0.0;
      for (var index = 0; index < 400; index++) {
        final delta = 0.011 + 0.017 * ((index * 7) % 5) / 4;
        wallSeconds += delta;
        simulator.step(delta);
      }
      expect(simulator.elapsedSeconds, closeTo(wallSeconds, 0.001));
      expect(
        simulator.telemetry.timeMilliseconds,
        closeTo(wallSeconds * 1000, 1.5),
      );
    });

    test('reported angle is quantised to 2400 counts per revolution', () {
      final simulator = CartPoleSimulator(initialRodAngleDegrees: 90.3);
      _run(simulator, 0.5);
      const degreesPerCount = 360 / 2400;
      final counts = simulator.telemetry.rodAngleDegrees / degreesPerCount;
      expect(counts, closeTo(counts.roundToDouble(), 1e-6));
    });

    test(
      'hitting the rail end stops the cart and reports the limit switch',
      () {
        final simulator = CartPoleSimulator(
          initialCartPositionNormalized: 0.99,
          initialRodAngleDegrees: -60,
        );
        Telemetry? atFirstFault;
        _run(
          simulator,
          4,
          onStep: (telemetry) {
            if (atFirstFault == null && telemetry.mode == PendulumMode.fault) {
              atFirstFault = telemetry;
            }
          },
        );
        expect(atFirstFault, isNotNull);
        expect(atFirstFault!.fault, 'limit_switch_right');
        expect(atFirstFault!.cartPositionNormalized, closeTo(1, 0.0015));
        expect(atFirstFault!.cartVelocityNormalizedPerSecond, 0);
        expect(simulator.mode, PendulumMode.fault);
      },
    );

    test('rod and cart parameters match the rig', () {
      expect(rodMassKilograms, closeTo(0.143, 0.001));
      expect(tipDiscMassKilograms, closeTo(0.06, 0.005));
      expect(cartMassKilograms, inInclusiveRange(0.8, 1.0));
      expect(maximumDriveForceNewtons, closeTo(1.45 / 0.0064, 1e-9));
    });
  });

  group('modes and acks', () {
    test(
      'hold_upright is rejected while hanging and accepted near upright',
      () {
        final hanging = CartPoleSimulator();
        final rejected = hanging.handleCommand(const Command.holdUpright(1));
        expect(rejected.accepted, isFalse);
        expect(rejected.reason, 'rod_not_upright');
        expect(rejected.id, 1);

        final upright = CartPoleSimulator(initialRodAngleDegrees: 3);
        expect(
          upright.handleCommand(const Command.holdUpright(2)).accepted,
          isTrue,
        );
        expect(upright.mode, PendulumMode.stabilize);
      },
    );

    test('set_target is rejected outside stabilize', () {
      final simulator = CartPoleSimulator();
      final ack = simulator.handleCommand(const Command.setTarget(5, 0.2));
      expect(ack.accepted, isFalse);
      expect(ack.reason, 'not_stabilizing');
    });

    test('emergency_stop holds until idle is sent', () {
      final simulator = CartPoleSimulator(
        initialRodAngleDegrees: 2,
        initialMode: PendulumMode.stabilize,
      );
      simulator.handleCommand(const Command.emergencyStop(1));
      expect(simulator.mode, PendulumMode.emergencyStop);
      expect(
        simulator.handleCommand(const Command.swingUp(2)).accepted,
        isFalse,
      );
      _run(simulator, 1);
      expect(simulator.mode, PendulumMode.emergencyStop);
      expect(simulator.handleCommand(const Command.idle(3)).accepted, isTrue);
      expect(simulator.mode, PendulumMode.idle);
    });

    test(
      'telemetry produced by the simulator passes the protocol validation',
      () {
        final simulator = CartPoleSimulator(
          initialRodAngleDegrees: 5,
          initialMode: PendulumMode.stabilize,
        );
        _run(simulator, 1);
        expect(Telemetry.tryDecode(simulator.telemetry.encode()), isNotNull);
      },
    );

    test('ignores non-finite and negative time steps', () {
      final simulator = CartPoleSimulator(
        initialRodAngleDegrees: 5,
        initialMode: PendulumMode.stabilize,
      );
      simulator.step(double.nan);
      simulator.step(double.infinity);
      simulator.step(-1);
      expect(simulator.elapsedSeconds, 0);
      _run(simulator, 1);
      expect(simulator.elapsedSeconds, closeTo(1, 0.0015));
      expect(simulator.telemetry.rodAngleDegrees.isFinite, isTrue);
    });
  });
}
