import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../link/simulation_constants.dart';
import '../protocol/protocol.dart';
import 'twin_projection.dart';

/// Draws the real rig (stand, V-slot rail, DC gear motor, belt, end stops, plate cart on V-wheels,
/// angle encoder, aluminium rod) with an orbit camera.
///
/// Every face and line goes into one list that is sorted far to near (painter's algorithm),
/// so the drawing stays correct from any viewing angle. Long parts are split into short
/// pieces so their sort depth is local.
class TwinPainter extends CustomPainter {
  TwinPainter({
    required this.cartPositionMeters,
    required this.rodAngleRadians,
    this.targetCartPositionMeters,
    required this.isDimmed,
    this.neon = false,
    this.yawDegrees = TwinCamera.defaultYawDegrees,
    this.pitchDegrees = TwinCamera.defaultPitchDegrees,
    this.zoom = 1,
  });

  final double cartPositionMeters;
  final double rodAngleRadians;

  /// Null when the device does not report a target: no target marker is drawn.
  final double? targetCartPositionMeters;
  final bool isDimmed;

  /// Dark theme: the cart, the target and the floor take the site's neon colours.
  final bool neon;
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
  static const double _cartPlateThicknessMeters = 0.006;
  static const double _cartPlateDepthMeters = 0.075;
  static const double _wheelRadiusMeters = 0.012;
  static const double _wheelThicknessMeters = 0.008;
  static const double _wheelOffsetXMeters = 0.03;
  static const double _wheelOffsetZMeters = 0.022;
  // Plate centre: on top of the four wheels that ride on the rail.
  static const double _cartPlateCentreYMeters =
      railTopHeightMeters +
      2 * _wheelRadiusMeters +
      _cartPlateThicknessMeters / 2;
  static const double _encoderRadiusMeters = 0.02;
  static const double _encoderBodyLengthMeters = 0.035;
  static const double _encoderShaftRadiusMeters = 0.003;
  static const double _encoderShaftLengthMeters = 0.011;
  static const double _beltHeightMeters = 0.478;
  // JGB37-520 gear motor: 37 mm diameter, gearbox 25 mm, motor can 50 mm, encoder cap 15 mm.
  static const double _motorRadiusMeters = 0.0185;
  static const int _railSegmentCount = 8;
  static const double _lineDepthBiasMeters = 0.01;
  static const int _beltSegmentCount = 20;
  static const WorldPoint _lightDirection = WorldPoint(-0.35, 0.8, 0.5);

  static const Color _steelColor = Color(0xFF8A96A3);
  static const Color _standColor = Color(0xFF5D6872);
  static const Color _motorColor = Color(0xFF30363C);
  static const Color _cartColor = Color(0xFF2F7DD1);
  static const Color _aluminiumColor = Color(0xFFD3DAE1);
  // Dark edge so the thin rod reads on light and dark backgrounds.
  static const Color _rodOutlineColor = Color(0xFF2C333A);
  static const Color _slotColor = Color(0xFF3A4048);
  static const Color _wheelColor = Color(0xFF1F2328);
  static const Color _encoderColor = Color(0xFF9A8F6A);
  static const Color _endStopColor = Color(0xFFC0392B);
  static const Color _bumperColor = Color(0xFF1E1E1E);
  static const Color _targetColor = Color(0xFFF1C40F);

  // Dark theme: lighter steels with rim shading so every part separates from the dark backdrop.
  /// GT2 belt in the dark theme (light steel, thin darker edge).
  static const Color darkBeltColor = Color(0xFFC9CED6);
  static const Color darkBeltEdgeColor = Color(0xFF39404B);
  static const Color darkSteelColor = Color(0xFFB7C0CC);
  static const Color darkStandColor = Color(0xFF8E99A6);
  static const Color darkMotorColor = Color(0xFF7A8594);
  static const Color darkSlotColor = Color(0xFF39404B);
  static const Color darkWheelColor = Color(0xFF6B7380);
  static const Color darkBumperColor = Color(0xFF59606B);
  static const Color darkEncoderColor = Color(0xFFC2B27A);

  /// Backdrop of the twin panel in the dark theme: surface at the top, a purple-tinged floor below.
  static const Color darkBackdropTopColor = Color(0xFF16131A);
  static const Color darkBackdropBottomColor = Color(0xFF2A2333);

  Color get _steel => neon ? darkSteelColor : _steelColor;
  Color get _stand => neon ? darkStandColor : _standColor;
  Color get _motor => neon ? darkMotorColor : _motorColor;
  Color get _wheel => neon ? darkWheelColor : _wheelColor;
  Color get _slot => neon ? darkSlotColor : _slotColor;
  Color get _bumper => neon ? darkBumperColor : _bumperColor;
  Color get _encoder => neon ? darkEncoderColor : _encoderColor;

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
      double depthBias = 0,
      Color? outlineColor,
      double outlinePixels = 1.5,
    }) {
      final first = camera.project(start);
      final second = camera.project(end);
      final depth = (first.depth + second.depth) / 2 - depthBias;
      final pixels = math.max(
        minimumPixels,
        widthMeters * camera.pixelsPerMeterAt(depth),
      );
      items.add(
        _DrawItem(depth, (canvas) {
          if (outlineColor != null) {
            canvas.drawLine(
              first.offset,
              second.offset,
              Paint()
                ..color = outlineColor
                ..strokeWidth = pixels + 2 * outlinePixels
                ..strokeCap = StrokeCap.round,
            );
          }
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
        _stand,
      );
      addBox(
        WorldPoint(side * _legCentreXMeters, _footHeightMeters / 2, 0),
        0.05,
        _footHeightMeters,
        _footDepthMeters,
        _stand,
      );
    }
    final beamCentreY =
        railTopHeightMeters - _railProfileHeightMeters - _beamHeightMeters / 2;
    addBox(
      WorldPoint(0, beamCentreY, 0),
      0.9,
      _beamHeightMeters,
      _beamDepthMeters,
      _stand,
      splitX: 6,
    );
    addBox(
      WorldPoint(0, railTopHeightMeters - _railProfileHeightMeters / 2, 0),
      railTotalLengthMeters,
      _railProfileHeightMeters,
      _railProfileDepthMeters,
      _steel,
      splitX: _railSegmentCount,
    );
    // V-slot lines: one slot on the front face, two on the top face (20x40 profile).
    const railTopY = railTopHeightMeters + 0.0005;
    const railFrontZ = _railProfileDepthMeters / 2 + 0.0005;
    for (var piece = 0; piece < _railSegmentCount; piece++) {
      final startX =
          -_railHalfLengthMeters +
          railTotalLengthMeters * piece / _railSegmentCount;
      final endX =
          -_railHalfLengthMeters +
          railTotalLengthMeters * (piece + 1) / _railSegmentCount;
      addLine(
        WorldPoint(
          startX,
          railTopHeightMeters - _railProfileHeightMeters / 2,
          railFrontZ,
        ),
        WorldPoint(
          endX,
          railTopHeightMeters - _railProfileHeightMeters / 2,
          railFrontZ,
        ),
        0.006,
        _slot,
        depthBias: _lineDepthBiasMeters,
      );
      for (final slotZ in [-0.01, 0.01]) {
        addLine(
          WorldPoint(startX, railTopY, slotZ),
          WorldPoint(endX, railTopY, slotZ),
          0.006,
          _slot,
          depthBias: _lineDepthBiasMeters,
        );
      }
    }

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
        _bumper,
      );
    }

    // DC gear motor at the right end (gearbox, motor can, Hall encoder cap behind the pulley),
    // idler at the left end, GT2 belt between them.
    const pulleyCentreXMeters = _railHalfLengthMeters + 0.025;
    const motorCentre = WorldPoint(pulleyCentreXMeters, _beltHeightMeters, 0);
    const motorAxis = WorldPoint(0, 0, 1);
    addDisc(
      WorldPoint(motorCentre.x, motorCentre.y, -0.02),
      motorAxis,
      _motorRadiusMeters,
      0.025,
      _steel,
    );
    addDisc(
      WorldPoint(motorCentre.x, motorCentre.y, -0.0575),
      motorAxis,
      _motorRadiusMeters,
      0.05,
      _motor,
    );
    addDisc(
      WorldPoint(motorCentre.x, motorCentre.y, -0.0925),
      motorAxis,
      _motorRadiusMeters * 0.9,
      0.015,
      _stand,
    );
    addBox(
      WorldPoint(motorCentre.x, motorCentre.y, -0.0345),
      0.05,
      0.05,
      0.003,
      _stand,
    );
    addDisc(
      const WorldPoint(pulleyCentreXMeters, _beltHeightMeters, 0),
      const WorldPoint(0, 0, 1),
      pulleyRadiusMeters * 1.4,
      0.012,
      _steel,
    );
    addBox(
      const WorldPoint(-pulleyCentreXMeters, _beltHeightMeters, -0.015),
      0.03,
      0.04,
      0.03,
      _stand,
    );
    addDisc(
      const WorldPoint(-pulleyCentreXMeters, _beltHeightMeters, 0),
      const WorldPoint(0, 0, 1),
      pulleyRadiusMeters * 1.4,
      0.012,
      _steel,
    );
    for (final runSide in [-1.0, 1.0]) {
      final runHeight = _beltHeightMeters + runSide * pulleyRadiusMeters;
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
          neon ? darkBeltColor : const Color(0xFF111111),
          outlineColor: neon ? darkBeltEdgeColor : null,
          outlinePixels: 1,
        );
      }
    }

    // Target pointer under the rail.
    final targetMeters = targetCartPositionMeters;
    if (targetMeters != null) {
      addBox(
        WorldPoint(
          _onRail(targetMeters),
          beamCentreY,
          _beamDepthMeters / 2 + 0.004,
        ),
        0.012,
        0.05,
        0.008,
        neon ? const Color(0xFF4F8CFF) : _targetColor,
      );
    }

    // 3D-printed gantry plate on four V-wheels, belt clamp, angle encoder at the pivot.
    final cartX = _onRail(cartPositionMeters);
    final cartCentreY = _cartPlateCentreYMeters;
    final cartColor = (neon ? const Color(0xFFB026FF) : _cartColor).withValues(
      alpha: opacity,
    );
    final wheelColor = _wheel.withValues(alpha: opacity);
    addBox(
      WorldPoint(cartX, cartCentreY, 0),
      _cartWidthMeters,
      _cartPlateThicknessMeters,
      _cartPlateDepthMeters,
      cartColor,
    );
    for (final sideX in [-1.0, 1.0]) {
      for (final sideZ in [-1.0, 1.0]) {
        addDisc(
          WorldPoint(
            cartX + sideX * _wheelOffsetXMeters,
            railTopHeightMeters + _wheelRadiusMeters,
            sideZ * _wheelOffsetZMeters,
          ),
          const WorldPoint(0, 0, 1),
          _wheelRadiusMeters,
          _wheelThicknessMeters,
          wheelColor,
        );
      }
    }
    addBox(
      WorldPoint(cartX, _beltHeightMeters, 0),
      0.03,
      0.02,
      0.012,
      _stand.withValues(alpha: opacity),
    );
    final armColor = _stand.withValues(alpha: opacity);
    addBox(
      WorldPoint(cartX, cartCentreY - 0.012, 0.045),
      0.03,
      0.016,
      0.02,
      armColor,
    );
    addDisc(
      WorldPoint(
        cartX,
        cartCentreY,
        pivotOffsetFromRailMeters - 0.015 - _encoderBodyLengthMeters / 2,
      ),
      const WorldPoint(0, 0, 1),
      _encoderRadiusMeters,
      _encoderBodyLengthMeters,
      _encoder.withValues(alpha: opacity),
    );
    // Short shaft from the encoder body to the pivot hub.
    addDisc(
      WorldPoint(
        cartX,
        cartCentreY,
        pivotOffsetFromRailMeters -
            0.015 +
            _encoderShaftLengthMeters / 2 -
            0.001,
      ),
      const WorldPoint(0, 0, 1),
      _encoderShaftRadiusMeters,
      _encoderShaftLengthMeters,
      _steel.withValues(alpha: opacity),
    );

    // Uniform aluminium rod (no tip disc).
    final angleRadians = rodAngleRadians;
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
      _aluminiumColor.withValues(alpha: opacity),
      minimumPixels: 3,
      outlineColor: _rodOutlineColor.withValues(alpha: opacity),
    );
    addDisc(
      pivot,
      const WorldPoint(0, 0, 1),
      0.009,
      0.012,
      neon ? const Color(0xFFFF2D3D) : const Color(0xFF34495E),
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
      Paint()..color = neon ? const Color(0x26B026FF) : const Color(0x1F808080),
    );
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = neon ? const Color(0x55B026FF) : const Color(0x33808080);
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

  /// Keeps a drawn position on the rail, whatever the device reports.
  double _onRail(double positionMeters) => positionMeters
      .clamp(-railHalfTravelMeters, railHalfTravelMeters)
      .toDouble();

  /// Yellow stripe on the table at the target position.
  void _paintTargetStripe(Canvas canvas, TwinCamera camera) {
    final targetMeters = targetCartPositionMeters;
    if (targetMeters == null) return;
    final targetX = _onRail(targetMeters);
    canvas.drawPath(
      _floorPath(camera, [
        WorldPoint(targetX - 0.006, 0.001, -0.14),
        WorldPoint(targetX + 0.006, 0.001, -0.14),
        WorldPoint(targetX + 0.006, 0.001, 0.14),
        WorldPoint(targetX - 0.006, 0.001, 0.14),
      ]),
      Paint()
        ..color = (neon ? const Color(0xFF4F8CFF) : _targetColor).withValues(
          alpha: 0.85,
        ),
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
    final cartShadow = onFloor(WorldPoint(cartX, _cartPlateCentreYMeters, 0));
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
      oldDelegate.cartPositionMeters != cartPositionMeters ||
      oldDelegate.rodAngleRadians != rodAngleRadians ||
      oldDelegate.targetCartPositionMeters != targetCartPositionMeters ||
      oldDelegate.isDimmed != isDimmed ||
      oldDelegate.neon != neon ||
      oldDelegate.yawDegrees != yawDegrees ||
      oldDelegate.pitchDegrees != pitchDegrees ||
      oldDelegate.zoom != zoom;
}

class _DrawItem {
  const _DrawItem(this.depth, this.paint);

  final double depth;
  final void Function(Canvas canvas) paint;
}
