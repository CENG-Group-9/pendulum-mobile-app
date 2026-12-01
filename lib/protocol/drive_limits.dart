import 'physical_constants.dart';

/// Largest cart speed a `drive` command can ask for; the device clamps to it.
const double driveMaxSpeedMetersPerSecond = 0.3;

/// Acceleration limit of the direct drive, gentle enough for a hanging rod.
const double driveAccelerationLimitMetersPerSecondSquared = 0.6;

/// Extra distance kept before the soft limit on top of the braking distance.
const double driveEndFadeMarginMeters = 0.01;

/// Speed toward a rail end fades to 0 over this distance before the soft limit: the braking
/// distance at the acceleration limit plus a margin (about 85 mm at 0.3 m/s).
double driveEndFadeDistanceMeters(double speedMetersPerSecond) =>
    speedMetersPerSecond *
        speedMetersPerSecond /
        (2 * driveAccelerationLimitMetersPerSecondSquared) +
    driveEndFadeMarginMeters;

/// The device stops the cart when no `drive` line arrives for this long.
const Duration driveDeadManTimeout = Duration(milliseconds: 300);

/// Clamps [velocityMetersPerSecond] to the drive range and fades the part toward a rail end.
double driveVelocityWithEndFade(
  double velocityMetersPerSecond,
  double cartPositionMeters,
) {
  final clamped = velocityMetersPerSecond
      .clamp(-driveMaxSpeedMetersPerSecond, driveMaxSpeedMetersPerSecond)
      .toDouble();
  if (clamped == 0) return 0;
  final metersToSoftLimit = clamped > 0
      ? targetLimitMeters - cartPositionMeters
      : cartPositionMeters + targetLimitMeters;
  final fade = (metersToSoftLimit / driveEndFadeDistanceMeters(clamped.abs()))
      .clamp(0.0, 1.0);
  return clamped * fade;
}
