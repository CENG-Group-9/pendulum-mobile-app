import 'dart:math' as math;
import 'dart:ui';

/// A point in world metres: x right along the rail, y up from the table, z toward the viewer
/// (front view).
class WorldPoint {
  const WorldPoint(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  WorldPoint operator -(WorldPoint other) =>
      WorldPoint(x - other.x, y - other.y, z - other.z);

  double dot(WorldPoint other) => x * other.x + y * other.y + z * other.z;

  WorldPoint cross(WorldPoint other) => WorldPoint(
    y * other.z - z * other.y,
    z * other.x - x * other.z,
    x * other.y - y * other.x,
  );

  WorldPoint normalized() {
    final length = math.sqrt(dot(this));
    return length == 0 ? this : WorldPoint(x / length, y / length, z / length);
  }
}

/// A projected point plus its depth along the view direction (larger = farther).
class ProjectedPoint {
  const ProjectedPoint(this.offset, this.depth);

  final Offset offset;
  final double depth;
}

/// Orbit camera looking at a fixed point of the rig. Yaw turns around the vertical axis
/// (0 = front view), pitch looks down from above (negative = from below), zoom scales the image.
class TwinCamera {
  const TwinCamera({
    required this.canvasSize,
    this.yawDegrees = defaultYawDegrees,
    this.pitchDegrees = defaultPitchDegrees,
    this.zoom = 1,
  });

  static const double defaultYawDegrees = -28;
  static const double defaultPitchDegrees = 18;
  static const double minimumPitchDegrees = -10;
  static const double maximumPitchDegrees = 80;
  static const double minimumZoom = 0.6;
  static const double maximumZoom = 3;

  static const WorldPoint lookAtPoint = WorldPoint(0, 0.46, 0.03);
  static const double distanceMeters = 2.6;
  static const double visibleWidthMeters = 1.25;

  final Size canvasSize;
  final double yawDegrees;
  final double pitchDegrees;
  final double zoom;

  /// Wraps yaw to [-180, 180).
  static double wrapYawDegrees(double degrees) {
    final wrapped = (degrees + 180) % 360;
    return (wrapped < 0 ? wrapped + 360 : wrapped) - 180;
  }

  static double clampPitchDegrees(double degrees) =>
      degrees.clamp(minimumPitchDegrees, maximumPitchDegrees).toDouble();

  static double clampZoom(double zoom) =>
      zoom.clamp(minimumZoom, maximumZoom).toDouble();

  /// A camera turned by the given angles; yaw wraps around, pitch stays clamped.
  TwinCamera orbitedBy({
    double deltaYawDegrees = 0,
    double deltaPitchDegrees = 0,
  }) => TwinCamera(
    canvasSize: canvasSize,
    yawDegrees: wrapYawDegrees(yawDegrees + deltaYawDegrees),
    pitchDegrees: clampPitchDegrees(pitchDegrees + deltaPitchDegrees),
    zoom: zoom,
  );

  TwinCamera withZoom(double newZoom) => TwinCamera(
    canvasSize: canvasSize,
    yawDegrees: yawDegrees,
    pitchDegrees: pitchDegrees,
    zoom: clampZoom(newZoom),
  );

  TwinCamera withSize(Size newSize) => TwinCamera(
    canvasSize: newSize,
    yawDegrees: yawDegrees,
    pitchDegrees: pitchDegrees,
    zoom: zoom,
  );

  WorldPoint get position {
    final yaw = yawDegrees * math.pi / 180;
    final pitch = pitchDegrees * math.pi / 180;
    return WorldPoint(
      lookAtPoint.x + distanceMeters * math.cos(pitch) * math.sin(yaw),
      lookAtPoint.y + distanceMeters * math.sin(pitch),
      lookAtPoint.z + distanceMeters * math.cos(pitch) * math.cos(yaw),
    );
  }

  WorldPoint get _forward => (lookAtPoint - position).normalized();

  WorldPoint get _right =>
      _forward.cross(const WorldPoint(0, 1, 0)).normalized();

  double get _focalLengthPixels =>
      canvasSize.width * distanceMeters / visibleWidthMeters * zoom;

  /// Pixels covered by one metre at the given depth.
  double pixelsPerMeterAt(double depth) => _focalLengthPixels / depth;

  ProjectedPoint project(WorldPoint point) {
    final forward = _forward;
    final right = _right;
    final up = right.cross(forward);
    final relative = point - position;
    final depth = relative.dot(forward);
    final scale = _focalLengthPixels / depth;
    return ProjectedPoint(
      Offset(
        canvasSize.width / 2 + relative.dot(right) * scale,
        canvasSize.height / 2 - relative.dot(up) * scale,
      ),
      depth,
    );
  }
}
