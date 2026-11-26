import 'dart:convert';

import 'json_fields.dart';

enum PendulumMode {
  idle('idle'),
  swingUp('swing_up'),
  stabilize('stabilize'),
  emergencyStop('emergency_stop'),
  fault('fault');

  const PendulumMode(this.wireName);

  final String wireName;

  static PendulumMode? fromWireName(String? wireName) {
    for (final mode in values) {
      if (mode.wireName == wireName) return mode;
    }
    return null;
  }
}

enum ControllerKind {
  lqr('lqr'),
  rl('rl');

  const ControllerKind(this.wireName);

  final String wireName;

  static ControllerKind? fromWireName(String? wireName) {
    for (final kind in values) {
      if (kind.wireName == wireName) return kind;
    }
    return null;
  }
}

/// One `telemetry` frame, field names and units exactly as in docs/protocol.md.
class Telemetry {
  const Telemetry({
    required this.timeMilliseconds,
    required this.cartPositionNormalized,
    required this.cartVelocityNormalizedPerSecond,
    required this.rodAngleDegrees,
    required this.rodAngularVelocityDegreesPerSecond,
    required this.targetCartPositionNormalized,
    required this.mode,
    required this.controller,
    required this.fault,
  });

  final int timeMilliseconds;
  final double cartPositionNormalized;
  final double cartVelocityNormalizedPerSecond;
  final double rodAngleDegrees;
  final double rodAngularVelocityDegreesPerSecond;
  final double targetCartPositionNormalized;
  final PendulumMode mode;
  final ControllerKind controller;
  final String? fault;

  /// Returns null for any invalid frame; never throws.
  static Telemetry? tryDecode(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, Object?>) return null;
      return fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  static Telemetry? fromJson(Map<String, Object?> json) {
    if (json['type'] != 'telemetry') return null;
    final timeMilliseconds = readInt(json, 'time_ms');
    final cartPosition = readDouble(json, 'cart_position_normalized');
    final cartVelocity = readDouble(
      json,
      'cart_velocity_normalized_per_second',
    );
    final rodAngle = readDouble(json, 'rod_angle_degrees');
    final rodAngularVelocity = readDouble(
      json,
      'rod_angular_velocity_degrees_per_second',
    );
    final target = readDouble(json, 'target_cart_position_normalized');
    final mode = PendulumMode.fromWireName(readString(json, 'mode'));
    final controller = ControllerKind.fromWireName(
      readString(json, 'controller'),
    );
    if (timeMilliseconds == null ||
        cartPosition == null ||
        cartVelocity == null ||
        rodAngle == null ||
        rodAngularVelocity == null ||
        target == null ||
        mode == null ||
        controller == null) {
      return null;
    }
    // A missing `fault` key means no fault; a present one must be null or a string.
    final faultValue = json['fault'];
    if (faultValue != null && faultValue is! String) return null;

    // Out-of-range values are clamped / wrapped instead of dropped, so fault frames still arrive.
    return Telemetry(
      timeMilliseconds: timeMilliseconds,
      cartPositionNormalized: cartPosition.clamp(-1.0, 1.0).toDouble(),
      cartVelocityNormalizedPerSecond: cartVelocity,
      rodAngleDegrees: _wrapDegrees(rodAngle),
      rodAngularVelocityDegreesPerSecond: rodAngularVelocity,
      targetCartPositionNormalized: target.clamp(-1.0, 1.0).toDouble(),
      mode: mode,
      controller: controller,
      fault: faultValue as String?,
    );
  }

  /// Wraps an angle to (-180, 180].
  static double _wrapDegrees(double degrees) {
    var wrapped = degrees % 360;
    if (wrapped > 180) wrapped -= 360;
    return wrapped;
  }

  Map<String, Object?> toJson() => {
    'type': 'telemetry',
    'time_ms': timeMilliseconds,
    'cart_position_normalized': cartPositionNormalized,
    'cart_velocity_normalized_per_second': cartVelocityNormalizedPerSecond,
    'rod_angle_degrees': rodAngleDegrees,
    'rod_angular_velocity_degrees_per_second':
        rodAngularVelocityDegreesPerSecond,
    'target_cart_position_normalized': targetCartPositionNormalized,
    'mode': mode.wireName,
    'controller': controller.wireName,
    'fault': fault,
  };

  String encode() => jsonEncode(toJson());
}
