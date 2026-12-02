import 'dart:math' as math;
import 'dart:ui';

import '../protocol/protocol.dart';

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
/// Screen tilt turns the whole image around the rail centre: positive turns it clockwise on
/// screen, so the right end of the rail goes down (phone tilt, like a steering lean). The rod
/// keeps to gravity instead: see [TwinCameraBasis.uprightAbout].
class TwinCamera {
  const TwinCamera({
    required this.canvasSize,
    this.yawDegrees = defaultYawDegrees,
    this.pitchDegrees = defaultPitchDegrees,
    this.zoom = 1,
    this.screenTiltDegrees = 0,
  });

  /// Largest screen tilt drawn, either way.
  static const double maximumScreenTiltDegrees = 25;

  static const double defaultYawDegrees = -28;
  static const double defaultPitchDegrees = 18;
  static const double minimumPitchDegrees = -10;
  static const double maximumPitchDegrees = 80;
  static const double minimumZoom = 0.6;
  static const double maximumZoom = 3;

  static const WorldPoint lookAtPoint = WorldPoint(0, 0.46, 0.03);
  static const double distanceMeters = 2.6;

  /// Empty border kept around the fitted rig, as a fraction of the view size.
  static const double fitMarginFraction = 0.04;

  /// Plate centre height, where the rod pivot sits (rail top + wheels + plate).
  static const double _pivotHeightMeters =
      railTopHeightMeters + 2 * 0.012 + 0.006 / 2;

  /// Points the default view must show: rail ends (with the drive pulley), foot bottoms and
  /// the tip of an upright and of a hanging rod.
  static const List<WorldPoint> fitPoints = [
    WorldPoint(-railTotalLengthMeters / 2, railTopHeightMeters, 0),
    WorldPoint(railTotalLengthMeters / 2, railTopHeightMeters, 0),
    WorldPoint(-0.545, 0.4805, 0),
    WorldPoint(0.545, 0.4805, 0),
    WorldPoint(-0.385, 0, -0.12),
    WorldPoint(-0.385, 0, 0.12),
    WorldPoint(-0.335, 0, -0.12),
    WorldPoint(-0.335, 0, 0.12),
    WorldPoint(0.385, 0, -0.12),
    WorldPoint(0.385, 0, 0.12),
    WorldPoint(0.335, 0, -0.12),
    WorldPoint(0.335, 0, 0.12),
    WorldPoint(
      0,
      _pivotHeightMeters + rodLengthMeters,
      pivotOffsetFromRailMeters,
    ),
    WorldPoint(
      0,
      _pivotHeightMeters - rodLengthMeters,
      pivotOffsetFromRailMeters,
    ),
  ];

  /// Extent of [fitPoints] at the default orientation with a focal length of 1:
  /// (left, top, right, bottom) of the image plane, y pointing down. Computed once.
  static final Rect _fitBounds = _computeFitBounds();

  static Rect _computeFitBounds() {
    const reference = TwinCamera(canvasSize: Size(1, 1));
    final cameraPosition = reference.position;
    final forward = (lookAtPoint - cameraPosition).normalized();
    final right = forward.cross(const WorldPoint(0, 1, 0)).normalized();
    final up = right.cross(forward);
    var left = double.infinity;
    var top = double.infinity;
    var rightEdge = -double.infinity;
    var bottom = -double.infinity;
    for (final point in fitPoints) {
      final relative = point - cameraPosition;
      final depth = relative.dot(forward);
      final x = relative.dot(right) / depth;
      final y = -relative.dot(up) / depth;
      left = math.min(left, x);
      rightEdge = math.max(rightEdge, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
    return Rect.fromLTRB(left, top, rightEdge, bottom);
  }

  final Size canvasSize;
  final double yawDegrees;
  final double pitchDegrees;
  final double zoom;
  final double screenTiltDegrees;

  static double clampScreenTiltDegrees(double degrees) => degrees
      .clamp(-maximumScreenTiltDegrees, maximumScreenTiltDegrees)
      .toDouble();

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
    screenTiltDegrees: screenTiltDegrees,
  );

  TwinCamera withZoom(double newZoom) => TwinCamera(
    canvasSize: canvasSize,
    yawDegrees: yawDegrees,
    pitchDegrees: pitchDegrees,
    zoom: clampZoom(newZoom),
    screenTiltDegrees: screenTiltDegrees,
  );

  TwinCamera withSize(Size newSize) => TwinCamera(
    canvasSize: newSize,
    yawDegrees: yawDegrees,
    pitchDegrees: pitchDegrees,
    zoom: zoom,
    screenTiltDegrees: screenTiltDegrees,
  );

  TwinCamera withScreenTilt(double degrees) => TwinCamera(
    canvasSize: canvasSize,
    yawDegrees: yawDegrees,
    pitchDegrees: pitchDegrees,
    zoom: zoom,
    screenTiltDegrees: clampScreenTiltDegrees(degrees),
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

  /// The camera frame for this orientation and canvas, computed once. Projecting many points
  /// through the basis skips the trigonometry that [project] repeats for every call.
  TwinCameraBasis basis() {
    final cameraPosition = position;
    final forward = (lookAtPoint - cameraPosition).normalized();
    final levelRight = forward.cross(const WorldPoint(0, 1, 0)).normalized();
    final levelUp = levelRight.cross(forward);
    // Turning the image clockwise on screen (y down) by the tilt turns the view axes the other way.
    final tilt = clampScreenTiltDegrees(screenTiltDegrees) * math.pi / 180;
    final cosine = math.cos(tilt);
    final sine = math.sin(tilt);
    final right = WorldPoint(
      levelRight.x * cosine + levelUp.x * sine,
      levelRight.y * cosine + levelUp.y * sine,
      levelRight.z * cosine + levelUp.z * sine,
    );
    final up = WorldPoint(
      levelUp.x * cosine - levelRight.x * sine,
      levelUp.y * cosine - levelRight.y * sine,
      levelUp.z * cosine - levelRight.z * sine,
    );
    final usable = 1 - 2 * fitMarginFraction;
    final fitBounds = _tiltedFitBounds(cosine, sine);
    final focal =
        math.min(
          canvasSize.width * usable / fitBounds.width,
          canvasSize.height * usable / fitBounds.height,
        ) *
        zoom;
    return TwinCameraBasis._(
      position: cameraPosition,
      forward: forward,
      right: right,
      up: up,
      levelRight: levelRight,
      levelUp: levelUp,
      screenTiltRadians: tilt,
      focalLengthPixels: focal,
      originX: canvasSize.width / 2 - fitBounds.center.dx * focal,
      originY: canvasSize.height / 2 - fitBounds.center.dy * focal,
    );
  }

  /// The fitted extent turned with the screen tilt, so the tilted rig still fits the view.
  static Rect _tiltedFitBounds(double cosine, double sine) {
    if (sine == 0) return _fitBounds;
    final corners = [
      _fitBounds.topLeft,
      _fitBounds.topRight,
      _fitBounds.bottomLeft,
      _fitBounds.bottomRight,
    ];
    final turned = [
      for (final corner in corners)
        Offset(
          corner.dx * cosine - corner.dy * sine,
          corner.dx * sine + corner.dy * cosine,
        ),
    ];
    return Rect.fromLTRB(
      turned.map((point) => point.dx).reduce(math.min),
      turned.map((point) => point.dy).reduce(math.min),
      turned.map((point) => point.dx).reduce(math.max),
      turned.map((point) => point.dy).reduce(math.max),
    );
  }

  /// Pixels covered by one metre at the given depth.
  double pixelsPerMeterAt(double depth) => basis().pixelsPerMeterAt(depth);

  ProjectedPoint project(WorldPoint point) => basis().project(point);
}

/// One frame of a [TwinCamera]: position, view axes and focal length.
class TwinCameraBasis {
  const TwinCameraBasis._({
    required this.position,
    required this.forward,
    required this.right,
    required this.up,
    required this.levelRight,
    required this.levelUp,
    required this.screenTiltRadians,
    required this.focalLengthPixels,
    required this.originX,
    required this.originY,
  });

  final WorldPoint position;
  final WorldPoint forward;
  final WorldPoint right;
  final WorldPoint up;

  /// The view axes with no screen tilt: [right] and [up] turned back by [screenTiltRadians]
  /// about [forward].
  final WorldPoint levelRight;
  final WorldPoint levelUp;

  /// Screen tilt of this frame (clamped), in radians; positive turns the image clockwise.
  final double screenTiltRadians;

  /// Focal length (pixels) at which the fitted rig fills the view with a margin; zoom scales it.
  final double focalLengthPixels;

  /// Where a point straight ahead of the camera lands on the canvas.
  final double originX;
  final double originY;

  /// Pixels covered by one metre at the given depth.
  double pixelsPerMeterAt(double depth) => focalLengthPixels / depth;

  /// Distance of [point] along the view direction (larger = farther).
  double depthOf(WorldPoint point) =>
      (point.x - position.x) * forward.x +
      (point.y - position.y) * forward.y +
      (point.z - position.z) * forward.z;

  ProjectedPoint project(WorldPoint point) {
    final x = point.x - position.x;
    final y = point.y - position.y;
    final z = point.z - position.z;
    final depth = x * forward.x + y * forward.y + z * forward.z;
    final scale = focalLengthPixels / depth;
    return ProjectedPoint(
      Offset(
        originX + (x * right.x + y * right.y + z * right.z) * scale,
        originY - (x * up.x + y * up.y + z * up.z) * scale,
      ),
      depth,
    );
  }

  /// The frame for a part that hangs from [anchor] and keeps to gravity, not to the tilted
  /// rig: the pendulum rod. The screen tilt turns the rig image, but gravity on the phone does
  /// not turn, so the rod must look exactly as it would with no tilt, only carried along with
  /// its pivot.
  ///
  /// It is this frame with the level view axes and its image origin moved so that [anchor]
  /// lands where this frame draws it. The camera position, view direction and focal length
  /// stay, so every point keeps its depth and size, and the image of any part through it is
  /// its untilted image, scaled to this frame's fit and shifted by one constant offset:
  /// directions on screen are those at tilt 0, and the anchor (the pivot) stays on the leaning
  /// cart. With no tilt it is this frame itself.
  TwinCameraBasis uprightAbout(WorldPoint anchor) {
    if (screenTiltRadians == 0) return this;
    final pinned = project(anchor);
    final x = anchor.x - position.x;
    final y = anchor.y - position.y;
    final z = anchor.z - position.z;
    final scale = focalLengthPixels / pinned.depth;
    return TwinCameraBasis._(
      position: position,
      forward: forward,
      right: levelRight,
      up: levelUp,
      levelRight: levelRight,
      levelUp: levelUp,
      screenTiltRadians: 0,
      focalLengthPixels: focalLengthPixels,
      originX:
          pinned.offset.dx -
          (x * levelRight.x + y * levelRight.y + z * levelRight.z) * scale,
      originY:
          pinned.offset.dy +
          (x * levelUp.x + y * levelUp.y + z * levelUp.z) * scale,
    );
  }

  /// The point this frame draws at [pixel] with view depth [depth]: [project] undone.
  WorldPoint pointAt(Offset pixel, double depth) {
    // The ray's component along [forward] is 1, so `depth` steps along it reach that depth.
    final ray = rayThrough(pixel);
    return WorldPoint(
      position.x + ray.x * depth,
      position.y + ray.y * depth,
      position.z + ray.z * depth,
    );
  }

  /// Where a point that keeps to gravity about [anchor] sits for this (tilted) frame: the
  /// point at the depth of [point] that this frame draws exactly where
  /// [uprightAbout] ([anchor]) draws [point]. A straight part from [anchor] to [point] drawn
  /// upright is, seen through this frame, the part from [anchor] to this point, with the
  /// same depth at every pixel (a straight segment's image and depths are fixed by those of
  /// its ends). With no tilt it is [point].
  WorldPoint gravityPoint(WorldPoint anchor, WorldPoint point) {
    if (screenTiltRadians == 0) return point;
    final upright = uprightAbout(anchor).project(point);
    return pointAt(upright.offset, upright.depth);
  }

  /// Direction (not normalised) of the ray from the camera through a canvas pixel.
  WorldPoint rayThrough(Offset pixel) {
    final u = (pixel.dx - originX) / focalLengthPixels;
    final v = (originY - pixel.dy) / focalLengthPixels;
    return WorldPoint(
      forward.x + right.x * u + up.x * v,
      forward.y + right.y * u + up.y * v,
      forward.z + right.z * u + up.z * v,
    );
  }
}
