import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../protocol/protocol.dart';
import 'twin_projection.dart';

/// Draws the real rig (stand, rail, motor, belt, end stops, cart, rod) with an orbit camera.
///
/// Every face and line goes into one list that is sorted far to near (painter's algorithm),
/// so the drawing stays correct from any viewing angle. Long parts are split into short
/// pieces so their sort depth is local.
class TwinPainter extends CustomPainter {
  TwinPainter({
    required this.cartPositionNormalized,
    required this.rodAngleDegrees,
    required this.targetCartPositionNormalized,
    required this.isDimmed,
    this.yawDegrees = TwinCamera.defaultYawDegrees,
    this.pitchDegrees = TwinCamera.defaultPitchDegrees,
    this.zoom = 1,
  });

  final double cartPositionNormalized;
  final double rodAngleDegrees;
  final double targetCartPositionNormalized;
  final bool isDimmed;
  final double yawDegrees;
  final double pitchDegrees;
  final double zoom;

  // Rig dimensions in metres (mechanical drawings; stand and motor sizes are approximate).
  static const double _railHalfLengthMeters = railTotalLengthMeters / 2;
  static const double _railProfileHeightMeters = 0.02;
  static const double _railProfileDepthMeters = 0.04;
  static const double _beamHeightMeters = 0.03;
  static const double _beamDepthMeters = 0.06;
  static const double _legSizeMeters = 0.04;
  static const double _legCentreXMeters = 0.36;
  static const double _footHeightMeters = 0.02;
  static const double _footDepthMeters = 0.24;
  static const double _cartWidthMeters = 0.09;
  static const double _cartHeightMeters = 0.04;
  static const double _cartDepthMeters = 0.08;
  static const double _beltHeightMeters = 0.478;
  static const double _pulleyRadiusMeters = 0.0064;
  static const double _tipDiscThicknessMeters = 0.0025;
  static const int _railSegmentCount = 8;
  static const int _beltSegmentCount = 20;
  static const WorldPoint _lightDirection = WorldPoint(-0.35, 0.8, 0.5);

  static const Color _steelColor = Color(0xFF8A96A3);
  static const Color _standColor = Color(0xFF5D6872);
  static const Color _motorColor = Color(0xFF30363C);
  static const Color _cartColor = Color(0xFF2F7DD1);
  static const Color _brassColor = Color(0xFFC9A24A);
  static const Color _discColor = Color(0xFFB8862F);
  static const Color _endStopColor = Color(0xFFC0392B);
  static const Color _bumperColor = Color(0xFF1E1E1E);
  static const Color _targetColor = Color(0xFFF1C40F);

  @override
  void paint(Canvas canvas, Size size) {
    final camera = TwinCamera(
      canvasSize: size,
      yawDegrees: yawDegrees,
      pitchDegrees: pitchDegrees,
      zoom: zoom,
    );
    final cameraPosition = camera.position;
    final opacity = isDimmed ? 0.45 : 1.0;
    final items = <_DrawItem>[];

    void addFace(List<WorldPoint> corners, WorldPoint normal, Color color) {
      var centre = const WorldPoint(0, 0, 0);
      for (final corner in corners) {
        centre = WorldPoint(
          centre.x + corner.x,
          centre.y + corner.y,
          centre.z + corner.z,
        );
      }
      centre = WorldPoint(
        centre.x / corners.length,
        centre.y / corners.length,
        centre.z / corners.length,
      );
      if (normal.dot(cameraPosition - centre) <= 0) return;
      final projected = corners.map(camera.project).toList();
      final depth =
          projected.fold<double>(0, (sum, point) => sum + point.depth) /
          projected.length;
      final shaded = _shade(color, normal);
      items.add(
        _DrawItem(depth, (canvas) {
          final path = Path()
            ..moveTo(projected.first.offset.dx, projected.first.offset.dy);
          for (final point in projected.skip(1)) {
            path.lineTo(point.offset.dx, point.offset.dy);
          }
          path.close();
          canvas.drawPath(path, Paint()..color = shaded);
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.7
              ..color = const Color(0x40000000),
          );
        }),
      );
    }

    void addBox(
      WorldPoint centre,
      double width,
      double height,
      double depth,
      Color color, {
      int splitX = 1,
    }) {
      final pieceWidth = width / splitX;
      for (var piece = 0; piece < splitX; piece++) {
        final pieceCentreX = centre.x - width / 2 + pieceWidth * (piece + 0.5);
        _boxFaces(
          WorldPoint(pieceCentreX, centre.y, centre.z),
          pieceWidth,
          height,
          depth,
          color,
          addFace,
        );
      }
    }

    void addLine(
      WorldPoint start,
      WorldPoint end,
      double widthMeters,
      Color color, {
      double minimumPixels = 1.5,
    }) {
      final first = camera.project(start);
      final second = camera.project(end);
      final depth = (first.depth + second.depth) / 2;
      final pixels = math.max(
        minimumPixels,
        widthMeters * camera.pixelsPerMeterAt(depth),
      );
      items.add(
        _DrawItem(depth, (canvas) {
          canvas.drawLine(
            first.offset,
            second.offset,
            Paint()
              ..color = color
              ..strokeWidth = pixels
              ..strokeCap = StrokeCap.round,
          );
        }),
      );
    }

    void addDisc(
      WorldPoint centre,
      WorldPoint axis,
      double radius,
      double thickness,
      Color color,
    ) {
      _discFaces(centre, axis, radius, thickness, color, addFace);
    }

    _paintFloor(canvas, camera);
    _paintTargetStripe(canvas, camera);

    // Stand: two legs with feet, a beam and the rail on top.
    for (final side in [-1.0, 1.0]) {
      addBox(
        WorldPoint(
          side * _legCentreXMeters,
          (railTopHeightMeters - _railProfileHeightMeters) / 2,
          0,
        ),
        _legSizeMeters,
        railTopHeightMeters - _railProfileHeightMeters,
        _legSizeMeters,
        _standColor,
      );
      addBox(
        WorldPoint(side * _legCentreXMeters, _footHeightMeters / 2, 0),
        0.05,
        _footHeightMeters,
        _footDepthMeters,
        _standColor,
      );
    }
    final beamCentreY =
        railTopHeightMeters - _railProfileHeightMeters - _beamHeightMeters / 2;
    addBox(
      WorldPoint(0, beamCentreY, 0),
      0.9,
      _beamHeightMeters,
      _beamDepthMeters,
      _standColor,
      splitX: 6,
    );
    addBox(
      WorldPoint(0, railTopHeightMeters - _railProfileHeightMeters / 2, 0),
      railTotalLengthMeters,
      _railProfileHeightMeters,
      _railProfileDepthMeters,
      _steelColor,
      splitX: _railSegmentCount,
    );

    // End stops (red plate) with rubber bumpers, where the cart edge stops at +-420 mm.
    for (final side in [-1.0, 1.0]) {
      addBox(
        WorldPoint(
          side * (_railHalfLengthMeters - 0.0075),
          railTopHeightMeters + 0.025,
          0,
        ),
        0.015,
        0.05,
        0.05,
        _endStopColor,
      );
      addBox(
        WorldPoint(
          side * (railHalfTravelMeters + _cartWidthMeters / 2 + 0.01),
          railTopHeightMeters + 0.015,
          0,
        ),
        0.02,
        0.03,
        0.03,
        _bumperColor,
      );
    }

    // Motor block at the right end (NEMA 23), idler at the left end, GT2 belt between them.
    const pulleyCentreXMeters = _railHalfLengthMeters + 0.025;
    addBox(
      const WorldPoint(pulleyCentreXMeters, _beltHeightMeters, -0.045),
      0.056,
      0.056,
      0.076,
      _motorColor,
    );
    addDisc(
      const WorldPoint(pulleyCentreXMeters, _beltHeightMeters, 0),
      const WorldPoint(0, 0, 1),
      _pulleyRadiusMeters * 1.4,
      0.012,
      _steelColor,
    );
    addBox(
      const WorldPoint(-pulleyCentreXMeters, _beltHeightMeters, -0.015),
      0.03,
      0.04,
      0.03,
      _standColor,
    );
    addDisc(
      const WorldPoint(-pulleyCentreXMeters, _beltHeightMeters, 0),
      const WorldPoint(0, 0, 1),
      _pulleyRadiusMeters * 1.4,
      0.012,
      _steelColor,
    );
    for (final runSide in [-1.0, 1.0]) {
      final runHeight = _beltHeightMeters + runSide * _pulleyRadiusMeters;
      for (var piece = 0; piece < _beltSegmentCount; piece++) {
        final startX =
            -pulleyCentreXMeters +
            2 * pulleyCentreXMeters * piece / _beltSegmentCount;
        final endX =
            -pulleyCentreXMeters +
            2 * pulleyCentreXMeters * (piece + 1) / _beltSegmentCount;
        addLine(
          WorldPoint(startX, runHeight, 0),
          WorldPoint(endX, runHeight, 0),
          0.006,
          const Color(0xFF111111),
        );
      }
    }

    // Target pointer under the rail.
    final targetX = targetCartPositionNormalized * railHalfTravelMeters;
    addBox(
      WorldPoint(targetX, beamCentreY, _beamDepthMeters / 2 + 0.004),
      0.012,
      0.05,
      0.008,
      _targetColor,
    );

    // Cart, pivot arm, bearing hub.
    final cartX = cartPositionNormalized * railHalfTravelMeters;
    final cartCentreY = railTopHeightMeters + _cartHeightMeters / 2;
    final cartColor = _cartColor.withValues(alpha: opacity);
    addBox(
      WorldPoint(cartX, cartCentreY, 0),
      _cartWidthMeters,
      _cartHeightMeters,
      _cartDepthMeters,
      cartColor,
    );
    final armColor = _standColor.withValues(alpha: opacity);
    addBox(WorldPoint(cartX, cartCentreY, 0.0525), 0.02, 0.02, 0.045, armColor);
    addBox(
      WorldPoint(cartX, cartCentreY, pivotOffsetFromRailMeters - 0.015),
      0.032,
      0.032,
      0.03,
      armColor,
    );

    // Brass rod and tip disc.
    final angleRadians = rodAngleDegrees * math.pi / 180;
    final pivot = WorldPoint(cartX, cartCentreY, pivotOffsetFromRailMeters);
    final rodAxis = WorldPoint(
      math.sin(angleRadians),
      math.cos(angleRadians),
      0,
    );
    final tip = WorldPoint(
      pivot.x + rodLengthMeters * rodAxis.x,
      pivot.y + rodLengthMeters * rodAxis.y,
      pivot.z,
    );
    _paintShadows(canvas, camera, cartX, pivot, tip, rodAxis);
    addLine(
      pivot,
      tip,
      rodDiameterMeters,
      _brassColor.withValues(alpha: opacity),
      minimumPixels: 2,
    );
    addDisc(
      tip,
      rodAxis,
      tipDiscDiameterMeters / 2,
      _tipDiscThicknessMeters,
      _discColor.withValues(alpha: opacity),
    );
    addDisc(
      pivot,
      const WorldPoint(0, 0, 1),
      0.009,
      0.012,
      const Color(0xFF34495E),
    );

    items.sort((first, second) => second.depth.compareTo(first.depth));
    for (final item in items) {
      item.paint(canvas);
    }
  }

  void _boxFaces(
    WorldPoint centre,
    double width,
    double height,
    double depth,
    Color color,
    void Function(List<WorldPoint>, WorldPoint, Color) addFace,
  ) {
    final halfWidth = width / 2;
    final halfHeight = height / 2;
    final halfDepth = depth / 2;
    WorldPoint corner(int signX, int signY, int signZ) => WorldPoint(
      centre.x + signX * halfWidth,
      centre.y + signY * halfHeight,
      centre.z + signZ * halfDepth,
    );
    addFace(
      [corner(-1, 1, -1), corner(1, 1, -1), corner(1, 1, 1), corner(-1, 1, 1)],
      const WorldPoint(0, 1, 0),
      color,
    );
    addFace(
      [
        corner(-1, -1, 1),
        corner(1, -1, 1),
        corner(1, -1, -1),
        corner(-1, -1, -1),
      ],
      const WorldPoint(0, -1, 0),
      color,
    );
    addFace(
      [corner(-1, -1, 1), corner(1, -1, 1), corner(1, 1, 1), corner(-1, 1, 1)],
      const WorldPoint(0, 0, 1),
      color,
    );
    addFace(
      [
        corner(1, -1, -1),
        corner(-1, -1, -1),
        corner(-1, 1, -1),
        corner(1, 1, -1),
      ],
      const WorldPoint(0, 0, -1),
      color,
    );
    addFace(
      [corner(1, -1, 1), corner(1, -1, -1), corner(1, 1, -1), corner(1, 1, 1)],
      const WorldPoint(1, 0, 0),
      color,
    );
    addFace(
      [
        corner(-1, -1, -1),
        corner(-1, -1, 1),
        corner(-1, 1, 1),
        corner(-1, 1, -1),
      ],
      const WorldPoint(-1, 0, 0),
      color,
    );
  }

  /// A thin cylinder as two caps and a ring of quads.
  void _discFaces(
    WorldPoint centre,
    WorldPoint axis,
    double radius,
    double thickness,
    Color color,
    void Function(List<WorldPoint>, WorldPoint, Color) addFace,
  ) {
    const sides = 16;
    final helper = axis.z.abs() < 0.9
        ? const WorldPoint(0, 0, 1)
        : const WorldPoint(1, 0, 0);
    final first = axis.cross(helper).normalized();
    final second = axis.cross(first).normalized();
    WorldPoint rim(int index, double along) {
      final angle = 2 * math.pi * index / sides;
      final radial = WorldPoint(
        first.x * math.cos(angle) + second.x * math.sin(angle),
        first.y * math.cos(angle) + second.y * math.sin(angle),
        first.z * math.cos(angle) + second.z * math.sin(angle),
      );
      return WorldPoint(
        centre.x + radial.x * radius + axis.x * along,
        centre.y + radial.y * radius + axis.y * along,
        centre.z + radial.z * radius + axis.z * along,
      );
    }

    final half = thickness / 2;
    addFace(
      [for (var index = 0; index < sides; index++) rim(index, half)],
      axis,
      color,
    );
    addFace(
      [for (var index = sides - 1; index >= 0; index--) rim(index, -half)],
      WorldPoint(-axis.x, -axis.y, -axis.z),
      color,
    );
    for (var index = 0; index < sides; index++) {
      final angle = 2 * math.pi * (index + 0.5) / sides;
      final normal = WorldPoint(
        first.x * math.cos(angle) + second.x * math.sin(angle),
        first.y * math.cos(angle) + second.y * math.sin(angle),
        first.z * math.cos(angle) + second.z * math.sin(angle),
      );
      addFace(
        [
          rim(index, -half),
          rim(index + 1, -half),
          rim(index + 1, half),
          rim(index, half),
        ],
        normal,
        color,
      );
    }
  }

  Path _floorPath(TwinCamera camera, List<WorldPoint> corners) {
    final projected = corners.map(camera.project).toList();
    final path = Path()
      ..moveTo(projected.first.offset.dx, projected.first.offset.dy);
    for (final point in projected.skip(1)) {
      path.lineTo(point.offset.dx, point.offset.dy);
    }
    return path..close();
  }

  void _paintFloor(Canvas canvas, TwinCamera camera) {
    const halfWidth = 0.7;
    const halfDepth = 0.4;
    canvas.drawPath(
      _floorPath(camera, const [
        WorldPoint(-halfWidth, 0, -halfDepth),
        WorldPoint(halfWidth, 0, -halfDepth),
        WorldPoint(halfWidth, 0, halfDepth),
        WorldPoint(-halfWidth, 0, halfDepth),
      ]),
      Paint()..color = const Color(0x1F808080),
    );
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = const Color(0x33808080);
    for (var index = -3; index <= 3; index++) {
      final x = index * 0.2;
      canvas.drawLine(
        camera.project(WorldPoint(x, 0, -halfDepth)).offset,
        camera.project(WorldPoint(x, 0, halfDepth)).offset,
        gridPaint,
      );
    }
    for (var index = -2; index <= 2; index++) {
      final z = index * 0.2;
      canvas.drawLine(
        camera.project(WorldPoint(-halfWidth, 0, z)).offset,
        camera.project(WorldPoint(halfWidth, 0, z)).offset,
        gridPaint,
      );
    }
  }

  /// Yellow stripe on the table at the target position.
  void _paintTargetStripe(Canvas canvas, TwinCamera camera) {
    final targetX = targetCartPositionNormalized * railHalfTravelMeters;
    canvas.drawPath(
      _floorPath(camera, [
        WorldPoint(targetX - 0.006, 0.001, -0.14),
        WorldPoint(targetX + 0.006, 0.001, -0.14),
        WorldPoint(targetX + 0.006, 0.001, 0.14),
        WorldPoint(targetX - 0.006, 0.001, 0.14),
      ]),
      Paint()..color = _targetColor.withValues(alpha: 0.85),
    );
  }

  /// Soft shadow on the table from a light above and slightly to the left and front.
  void _paintShadows(
    Canvas canvas,
    TwinCamera camera,
    double cartX,
    WorldPoint pivot,
    WorldPoint tip,
    WorldPoint rodAxis,
  ) {
    WorldPoint onFloor(WorldPoint point) =>
        WorldPoint(point.x + 0.3 * point.y, 0.001, point.z - 0.2 * point.y);
    final shadowPaint = Paint()..color = const Color(0x24000000);

    Path ellipse(WorldPoint centre, double radiusX, double radiusZ) =>
        _floorPath(camera, [
          for (var index = 0; index < 16; index++)
            WorldPoint(
              centre.x + radiusX * math.cos(2 * math.pi * index / 16),
              0.001,
              centre.z + radiusZ * math.sin(2 * math.pi * index / 16),
            ),
        ]);

    canvas.drawPath(
      _floorPath(camera, [
        onFloor(
          const WorldPoint(-_railHalfLengthMeters, railTopHeightMeters, -0.02),
        ),
        onFloor(
          const WorldPoint(_railHalfLengthMeters, railTopHeightMeters, -0.02),
        ),
        onFloor(
          const WorldPoint(_railHalfLengthMeters, railTopHeightMeters, 0.02),
        ),
        onFloor(
          const WorldPoint(-_railHalfLengthMeters, railTopHeightMeters, 0.02),
        ),
      ]),
      shadowPaint,
    );
    final cartShadow = onFloor(
      WorldPoint(cartX, railTopHeightMeters + _cartHeightMeters / 2, 0),
    );
    canvas.drawPath(ellipse(cartShadow, 0.05, 0.035), shadowPaint);
    final first = camera.project(onFloor(pivot)).offset;
    final second = camera.project(onFloor(tip)).offset;
    canvas.drawLine(
      first,
      second,
      Paint()
        ..color = const Color(0x24000000)
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      ellipse(
        onFloor(tip),
        tipDiscDiameterMeters / 2,
        tipDiscDiameterMeters / 3,
      ),
      shadowPaint,
    );
  }

  /// Fixed light in the world, so shading stays consistent while the camera orbits.
  Color _shade(Color color, WorldPoint normal) {
    final light = _lightDirection.normalized();
    final brightness = 0.55 + 0.6 * math.max(0, normal.normalized().dot(light));
    double scaled(double channel) => math.min(1, channel * brightness);
    return Color.from(
      alpha: color.a,
      red: scaled(color.r),
      green: scaled(color.g),
      blue: scaled(color.b),
    );
  }

  @override
  bool shouldRepaint(TwinPainter oldDelegate) =>
      oldDelegate.cartPositionNormalized != cartPositionNormalized ||
      oldDelegate.rodAngleDegrees != rodAngleDegrees ||
      oldDelegate.targetCartPositionNormalized !=
          targetCartPositionNormalized ||
      oldDelegate.isDimmed != isDimmed ||
      oldDelegate.yawDegrees != yawDegrees ||
      oldDelegate.pitchDegrees != pitchDegrees ||
      oldDelegate.zoom != zoom;
}

class _DrawItem {
  const _DrawItem(this.depth, this.paint);

  final double depth;
  final void Function(Canvas canvas) paint;
}
