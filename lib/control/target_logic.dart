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
const double tiltSmoothingTimeConstantSeconds = 0.15;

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

/// Moves [currentNormalized] toward [desiredNormalized] by at most [maxStepNormalized].
double moveTowardTarget(
  double currentNormalized,
  double desiredNormalized,
  double maxStepNormalized,
) {
  final difference = desiredNormalized - currentNormalized;
  if (difference.abs() <= maxStepNormalized) return desiredNormalized;
  return currentNormalized + maxStepNormalized * difference.sign;
}

/// Smooths the phone roll with a short low-pass and keeps the "set level" zero offset.
class TiltController {
  double? _smoothedRollDegrees;
  double _zeroOffsetDegrees = 0;

  bool get hasSample => _smoothedRollDegrees != null;
  double get zeroOffsetDegrees => _zeroOffsetDegrees;

  /// Smoothed roll relative to the zero offset, or null before the first sample.
  double? get levelRollDegrees {
    final smoothed = _smoothedRollDegrees;
    return smoothed == null ? null : smoothed - _zeroOffsetDegrees;
  }

  /// Target for the current roll, or null before the first sample.
  double? get targetNormalized {
    final roll = levelRollDegrees;
    return roll == null ? null : targetFromRollDegrees(roll);
  }

  /// Adds a raw roll sample; [deltaSeconds] is the time since the previous sample.
  void addSample(double rollDegrees, double deltaSeconds) {
    final previous = _smoothedRollDegrees;
    if (previous == null) {
      _smoothedRollDegrees = rollDegrees;
      return;
    }
    final weight =
        1 -
        math.exp(-math.max(deltaSeconds, 0) / tiltSmoothingTimeConstantSeconds);
    _smoothedRollDegrees = previous + weight * (rollDegrees - previous);
  }

  /// Drops the filter history and takes [rollDegrees] as the smoothed value.
  void resetFilter(double rollDegrees) => _smoothedRollDegrees = rollDegrees;

  /// Takes the current smoothed roll as level; false when there is no sample yet.
  bool setLevel() {
    final smoothed = _smoothedRollDegrees;
    if (smoothed == null) return false;
    _zeroOffsetDegrees = smoothed;
    return true;
  }
}
