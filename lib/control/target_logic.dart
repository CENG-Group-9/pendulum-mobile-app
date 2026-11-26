import 'dart:math' as math;

import '../protocol/physical_constants.dart';

/// Direction of a held left/right button.
enum HoldDirection {
  none(0),
  left(-1),
  right(1);

  const HoldDirection(this.sign);

  final int sign;
}

const double holdTargetSpeedNormalizedPerSecond = 0.4;
const double tiltDeadZoneDegrees = 4;
const double tiltFullScaleDegrees = 25;

double clampTarget(double targetNormalized) => targetNormalized
    .clamp(-targetLimitNormalized, targetLimitNormalized)
    .toDouble();

/// Moves the target at a fixed speed while a left/right button is held.
class HoldTargetController {
  HoldTargetController({double initialTargetNormalized = 0})
    : _targetNormalized = clampTarget(initialTargetNormalized);

  double _targetNormalized;
  HoldDirection _direction = HoldDirection.none;

  double get targetNormalized => _targetNormalized;
  HoldDirection get direction => _direction;
  bool get isHolding => _direction != HoldDirection.none;

  /// Starts holding from [startTargetNormalized] (usually the target reported by the ESP32).
  void startHold(HoldDirection direction, double startTargetNormalized) {
    _direction = direction;
    _targetNormalized = clampTarget(startTargetNormalized);
  }

  void stopHold() => _direction = HoldDirection.none;

  void setTarget(double targetNormalized) {
    _targetNormalized = clampTarget(targetNormalized);
  }

  /// Advances the target by one tick; returns the new target.
  double advance(double deltaSeconds) {
    _targetNormalized = clampTarget(
      _targetNormalized +
          _direction.sign * holdTargetSpeedNormalizedPerSecond * deltaSeconds,
    );
    return _targetNormalized;
  }
}

/// Phone roll in degrees from accelerometer axes (portrait, screen up).
/// Positive when the right edge is lower, which asks the cart to go right.
double rollDegreesFromAcceleration({
  required double accelerationX,
  required double accelerationY,
  required double accelerationZ,
}) {
  final horizontalMagnitude = math.sqrt(
    accelerationY * accelerationY + accelerationZ * accelerationZ,
  );
  return math.atan2(-accelerationX, horizontalMagnitude) * 180 / math.pi;
}

/// Maps roll to a target: dead zone around level, linear up to full scale, clamped to +-0.9.
double targetFromRollDegrees(double rollDegrees) {
  final magnitude = rollDegrees.abs();
  if (magnitude <= tiltDeadZoneDegrees) return 0;
  final scaled =
      (magnitude - tiltDeadZoneDegrees) /
      (tiltFullScaleDegrees - tiltDeadZoneDegrees) *
      targetLimitNormalized;
  return clampTarget(scaled * rollDegrees.sign);
}
