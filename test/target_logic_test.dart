import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/control/target_logic.dart';

void main() {
  group('HoldTargetController', () {
    test('moves right at the fixed speed while held', () {
      final controller = HoldTargetController();
      controller.startHold(HoldDirection.right, 0);
      for (var index = 0; index < 20; index++) {
        controller.advance(0.05);
      }
      expect(
        controller.targetNormalized,
        closeTo(holdTargetSpeedNormalizedPerSecond, 1e-9),
      );
    });

    test('moves left from the given start target', () {
      final controller = HoldTargetController();
      controller.startHold(HoldDirection.left, 0.2);
      controller.advance(0.5);
      expect(
        controller.targetNormalized,
        closeTo(0.2 - 0.5 * holdTargetSpeedNormalizedPerSecond, 1e-9),
      );
    });

    test('stops moving after release', () {
      final controller = HoldTargetController();
      controller.startHold(HoldDirection.right, 0);
      controller.advance(0.5);
      controller.stopHold();
      final held = controller.targetNormalized;
      controller.advance(1);
      expect(controller.targetNormalized, held);
      expect(controller.isHolding, isFalse);
    });

    test('clamps to +-0.9', () {
      final controller = HoldTargetController();
      controller.startHold(HoldDirection.right, 0);
      for (var index = 0; index < 100; index++) {
        controller.advance(0.1);
      }
      expect(controller.targetNormalized, 0.9);
      controller.startHold(HoldDirection.left, 0);
      for (var index = 0; index < 100; index++) {
        controller.advance(0.1);
      }
      expect(controller.targetNormalized, -0.9);
      controller.setTarget(5);
      expect(controller.targetNormalized, 0.9);
    });
  });

  group('tilt', () {
    test('dead zone gives zero target', () {
      expect(targetFromRollDegrees(0), 0);
      expect(targetFromRollDegrees(tiltDeadZoneDegrees), 0);
      expect(targetFromRollDegrees(-tiltDeadZoneDegrees + 0.5), 0);
    });

    test('is linear after the dead zone and symmetric', () {
      final halfWay = (tiltDeadZoneDegrees + tiltFullScaleDegrees) / 2;
      expect(targetFromRollDegrees(halfWay), closeTo(0.45, 1e-9));
      expect(targetFromRollDegrees(-halfWay), closeTo(-0.45, 1e-9));
    });

    test('clamps at +-0.9 for large tilt', () {
      expect(targetFromRollDegrees(tiltFullScaleDegrees), closeTo(0.9, 1e-9));
      expect(targetFromRollDegrees(80), 0.9);
      expect(targetFromRollDegrees(-80), -0.9);
    });

    test(
      'roll from accelerometer: level is zero, right edge down is positive',
      () {
        expect(
          rollDegreesFromAcceleration(
            accelerationX: 0,
            accelerationY: 0,
            accelerationZ: 9.81,
          ),
          closeTo(0, 1e-9),
        );
        // Right edge down: the measured "up" vector leans toward -x.
        final rightDown = rollDegreesFromAcceleration(
          accelerationX: -4.905,
          accelerationY: 0,
          accelerationZ: 8.5,
        );
        expect(rightDown, closeTo(30, 0.1));
        final leftDown = rollDegreesFromAcceleration(
          accelerationX: 4.905,
          accelerationY: 0,
          accelerationZ: 8.5,
        );
        expect(leftDown, closeTo(-30, 0.1));
      },
    );
  });
}
