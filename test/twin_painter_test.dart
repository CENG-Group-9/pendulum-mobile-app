import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';
import 'package:pendulum_mobile_app/ui/twin_painter.dart';
import 'package:pendulum_mobile_app/ui/twin_projection.dart';

const Size _canvas = Size(400, 300);

TwinScene _scene({
  double yaw = TwinCamera.defaultYawDegrees,
  double pitch = TwinCamera.defaultPitchDegrees,
  double zoom = 1,
  double cart = 0,
  double angle = math.pi,
  double? target = 0.1,
  bool neon = false,
  Size size = _canvas,
}) => buildTwinScene(
  camera: TwinCamera(
    canvasSize: size,
    yawDegrees: yaw,
    pitchDegrees: pitch,
    zoom: zoom,
  ),
  cartPositionMeters: cart,
  rodAngleRadians: angle,
  targetCartPositionMeters: target,
  neon: neon,
);

/// Rays through the drawn rod and another part checked by [_expectRodFarToNear] so far.
var _rodRaysChecked = 0;

/// Checks that every pair of parts overlapping on screen is painted far to near: a ray from
/// the camera through their overlap must hit the part painted later first. Returns the number
/// of rays checked. The rod is checked along its drawn line instead ([_expectRodFarToNear]):
/// with the screen tilted it is drawn in another frame than the rig, so its bounds are not
/// what is drawn.
int _expectFarToNear({
  required double yaw,
  required double pitch,
  required double cart,
  required double angle,
  double zoom = 1,
  double tilt = 0,
}) {
  final camera = TwinCamera(
    canvasSize: _canvas,
    yawDegrees: yaw,
    pitchDegrees: pitch,
    zoom: zoom,
    screenTiltDegrees: tilt,
  );
  final basis = camera.basis();
  final scene = buildTwinScene(
    camera: camera,
    cartPositionMeters: cart,
    rodAngleRadians: angle,
    targetCartPositionMeters: -cart / 2,
  );
  final reason =
      '(yaw $yaw, pitch $pitch, cart $cart, rod $angle, zoom $zoom, tilt $tilt)';
  final objects = scene.objects;
  var checked = 0;
  for (var i = 0; i < objects.length; i++) {
    for (var j = i + 1; j < objects.length; j++) {
      final earlier = objects[i];
      final later = objects[j];
      if (earlier.id == 'rod' || later.id == 'rod') continue;
      final overlap = earlier.screenRect.intersect(later.screenRect);
      if (overlap.width <= 0 || overlap.height <= 0) continue;
      for (final fx in [0.25, 0.5, 0.75]) {
        for (final fy in [0.25, 0.5, 0.75]) {
          final pixel = Offset(
            overlap.left + overlap.width * fx,
            overlap.top + overlap.height * fy,
          );
          final ray = basis.rayThrough(pixel);
          final hitEarlier = earlier.bounds.rayEntry(basis.position, ray);
          final hitLater = later.bounds.rayEntry(basis.position, ray);
          if (hitEarlier == null || hitLater == null) continue;
          checked++;
          expect(
            hitLater,
            lessThanOrEqualTo(hitEarlier + 1e-9),
            reason:
                '${later.id} is painted after ${earlier.id} but is behind it '
                '$reason',
          );
        }
      }
    }
  }
  return checked + _expectRodFarToNear(camera, scene, angle, reason);
}

/// How the parts of [scene] lie against the drawn rod: for each part whose bounds rays
/// through drawn rod pixels meet, how many of those rays meet it nearer and how many farther
/// than the rod there (by more than [tolerance] metres). A drawn rod pixel has the depth of
/// the real rod point drawn there, found through the frame the rod is drawn in, not through
/// the paint-order rod.
Map<String, (int, int)> _partsAgainstDrawnRod(
  TwinCamera camera,
  TwinScene scene,
  double angle, {
  double tolerance = 0.01,
}) {
  final basis = camera.basis();
  final pivot = scene.byId('hub').bounds.centre;
  final tip = WorldPoint(
    pivot.x + rodLengthMeters * math.sin(angle),
    pivot.y + rodLengthMeters * math.cos(angle),
    pivot.z,
  );
  final upright = basis.uprightAbout(pivot);
  // From just past the pivot hub to the tip.
  final drawn = [
    for (var step = 3; step <= 40; step++)
      upright.project(
        WorldPoint(
          pivot.x + (tip.x - pivot.x) * step / 40,
          pivot.y + (tip.y - pivot.y) * step / 40,
          pivot.z,
        ),
      ),
  ];
  final rod = scene.byId('rod');
  final result = <String, (int, int)>{};
  for (final part in scene.objects) {
    if (part.id == 'rod' || part.id == 'hub') continue;
    var nearer = 0;
    var farther = 0;
    for (final pixel in drawn) {
      final ray = basis.rayThrough(pixel.offset);
      expect(
        rod.bounds.rayEntry(basis.position, ray),
        isNotNull,
        reason: 'a drawn rod pixel lies outside the rod bounds',
      );
      // The ray has length 1 along the view direction, so the entry is the depth.
      final entry = part.bounds.rayEntry(basis.position, ray);
      if (entry == null) continue;
      if (entry < pixel.depth - tolerance) nearer++;
      if (entry > pixel.depth + tolerance) farther++;
    }
    if (nearer + farther > 0) result[part.id] = (nearer, farther);
  }
  return result;
}

/// Parts the tilted rod was painted on the wrong side of by [_expectRodFarToNear] so far,
/// because their order was given up to break a cycle with the rig.
var _rodYields = 0;

/// Checks that every part the drawn rod overlaps is painted after the rod when it is nearer
/// there and before it when it is farther. Where the rod passes through a part (some drawn
/// pixels in front of it, some behind) no paint order is right everywhere, so it is skipped.
/// A part the rod yielded to ([TwinScene.yieldedToRod]) may be on the wrong side; it is
/// counted in [_rodYields].
int _expectRodFarToNear(
  TwinCamera camera,
  TwinScene scene,
  double angle,
  String reason,
) {
  final rodIndex = scene.indexOf('rod');
  var checked = 0;
  for (final MapEntry(key: id, value: (nearer, farther))
      in _partsAgainstDrawnRod(camera, scene, angle).entries) {
    checked += nearer + farther;
    if (nearer > 0 && farther > 0) continue;
    final wrongSide = nearer > 0
        ? scene.indexOf(id) < rodIndex
        : scene.indexOf(id) > rodIndex;
    if (wrongSide && scene.yieldedToRod.contains(id)) {
      _rodYields++;
      continue;
    }
    if (nearer > 0) {
      expect(
        scene.indexOf(id),
        greaterThan(rodIndex),
        reason: '$id is nearer than the rod but painted before it $reason',
      );
    } else {
      expect(
        scene.indexOf(id),
        lessThan(rodIndex),
        reason: '$id is behind the rod but painted after it $reason',
      );
    }
  }
  _rodRaysChecked += checked;
  return checked;
}

bool _overlapsInside(TwinBounds a, TwinBounds b) {
  for (var axis = 0; axis < 3; axis++) {
    if (a.maxOn(axis) <= b.minOn(axis) + 1e-6 ||
        b.maxOn(axis) <= a.minOn(axis) + 1e-6) {
      return false;
    }
  }
  return true;
}

String _fixed(double value) => value.toStringAsFixed(3);

/// Records every draw call of a painter as text (geometry rounded to 1/1000 px, every paint
/// setting the twin uses), so two paintings can be compared call by call.
class _RecordingCanvas implements Canvas {
  final List<String> calls = [];
  final List<(Offset, Offset, Paint)> lines = [];

  static String _paint(Paint paint) =>
      'c${paint.color.toARGB32()} w${_fixed(paint.strokeWidth)} '
      's${paint.style.index} k${paint.strokeCap.index} m${paint.maskFilter} '
      'g${paint.shader != null}';

  @override
  void drawPath(Path path, Paint paint) {
    final box = path.getBounds();
    final lengths = [
      for (final metric in path.computeMetrics()) _fixed(metric.length),
    ];
    calls.add(
      'path ${_fixed(box.left)} ${_fixed(box.top)} ${_fixed(box.right)} '
      '${_fixed(box.bottom)} $lengths ${_paint(paint)}',
    );
  }

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((p1, p2, Paint()..color = paint.color));
    calls.add(
      'line ${_fixed(p1.dx)} ${_fixed(p1.dy)} ${_fixed(p2.dx)} '
      '${_fixed(p2.dy)} ${_paint(paint)}',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add('other ${invocation.memberName}');
    return null;
  }
}

/// FNV-1a hash of the recorded calls in paint order, one per line.
String _hash(Iterable<String> calls) =>
    _fnv(calls.map((call) => '$call\n').join());

String _fnv(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16);
}

_RecordingCanvas _record(TwinPainter painter, [Size size = _canvas]) {
  final canvas = _RecordingCanvas();
  painter.paint(canvas, size);
  return canvas;
}

/// The painted rod centre line (pivot first) in the light theme.
(Offset, Offset) _paintedRod(_RecordingCanvas canvas) {
  final rod = canvas.lines.where(
    (line) => line.$3.color.toARGB32() == TwinPalette.light.rod.toARGB32(),
  );
  expect(rod.length, 1);
  return (rod.single.$1, rod.single.$2);
}

double _degrees(Offset vector) => vector.direction * 180 / math.pi;

/// Smallest difference between two screen directions, in degrees.
double _angleBetween(double a, double b) {
  final difference = (a - b) % 360;
  return math.min(difference, 360 - difference);
}

void main() {
  group('geometry', () {
    for (final cart in [-0.42, -0.2, 0.0, 0.31, 0.42]) {
      for (final angle in [0.0, 0.6, math.pi / 2, 2.4, math.pi, -1.2]) {
        test('no two parts overlap (cart $cart, rod $angle)', () {
          final objects = _scene(
            cart: cart,
            angle: angle,
            target: cart,
          ).objects;
          for (var i = 0; i < objects.length; i++) {
            for (var j = i + 1; j < objects.length; j++) {
              final a = objects[i];
              final b = objects[j];
              final pair = {a.id, b.id};
              // The rod end sits inside its pivot hub; the hub is always painted after it.
              if (pair.containsAll(['rod', 'hub'])) continue;
              expect(
                _overlapsInside(a.bounds, b.bounds),
                isFalse,
                reason: '${a.id} ${a.bounds} overlaps ${b.id} ${b.bounds}',
              );
            }
          }
        });
      }
    }

    test('the legs end under the beam and the belt clears the rail', () {
      final scene = _scene();
      final beam = scene.byId('beam').bounds;
      final rail = scene.byId('rail').bounds;
      for (final id in ['leg-left', 'leg-right']) {
        expect(scene.byId(id).bounds.max.y, lessThanOrEqualTo(beam.min.y));
      }
      for (final object in scene.objects) {
        if (!object.id.startsWith('belt-bottom')) continue;
        expect(object.bounds.min.y, greaterThanOrEqualTo(rail.max.y));
      }
    });
  });

  group('paint order', () {
    test('a hanging rod is painted over the beam behind it', () {
      final scene = _scene(angle: math.pi);
      expect(scene.indexOf('rod'), greaterThan(scene.indexOf('beam')));
      expect(scene.indexOf('rod'), greaterThan(scene.indexOf('rail')));
    });

    test('from behind, the encoder and the plate cover the upright rod', () {
      final scene = _scene(yaw: 180, pitch: 18, angle: 0);
      expect(scene.indexOf('encoder'), greaterThan(scene.indexOf('rod')));
      expect(scene.indexOf('plate'), greaterThan(scene.indexOf('rod')));
    });

    test('the pivot hub is painted after the rod from every angle', () {
      for (var yaw = -180.0; yaw < 180; yaw += 30) {
        for (final pitch in [-10.0, 18.0, 80.0]) {
          for (final angle in [0.0, math.pi / 2, math.pi]) {
            final scene = _scene(yaw: yaw, pitch: pitch, angle: angle);
            expect(
              scene.indexOf('hub'),
              greaterThan(scene.indexOf('rod')),
              reason: 'yaw $yaw pitch $pitch rod $angle',
            );
          }
        }
      }
    });

    test('from above, the belt is painted over the rail', () {
      for (final yaw in [-150.0, -28.0, 0.0, 60.0, 120.0]) {
        final scene = _scene(yaw: yaw, pitch: 18);
        final rail = scene.byId('rail');
        final belts = [
          for (final object in scene.objects)
            if (object.id.startsWith('belt-')) object,
        ];
        expect(belts.length, greaterThanOrEqualTo(10));
        var covering = 0;
        for (final belt in belts) {
          // Pieces past the rail ends never lie over the rail.
          final overRail =
              belt.bounds.min.x >= rail.bounds.min.x &&
              belt.bounds.max.x <= rail.bounds.max.x;
          if (!overRail || !belt.overlapsOnScreen(rail)) continue;
          covering++;
          expect(
            scene.indexOf(belt.id),
            greaterThan(scene.indexOf('rail')),
            reason: '${belt.id} at yaw $yaw',
          );
        }
        expect(covering, greaterThanOrEqualTo(5));
      }
    });

    test('the beam covers the leg tops from above and the legs cover the '
        'beam from below', () {
      final above = _scene(yaw: 0, pitch: 18);
      final below = _scene(yaw: 0, pitch: -10);
      for (final id in ['leg-left', 'leg-right']) {
        expect(above.indexOf('beam'), greaterThan(above.indexOf(id)));
        expect(below.indexOf(id), greaterThan(below.indexOf('beam')));
      }
    });

    test('the wheels cover the rail slots: slots belong to the rail', () {
      final scene = _scene(yaw: 20, pitch: 5);
      expect(scene.byId('rail').decals, contains('slot-front'));
      for (final id in ['wheel-left-front', 'wheel-right-front']) {
        expect(scene.indexOf(id), greaterThan(scene.indexOf('rail')));
      }
    });

    test('slots are only painted on rail faces the camera can see', () {
      expect(_scene(yaw: 0, pitch: 18).byId('rail').decals, [
        'slot-front',
        'slot-top-back',
        'slot-top-front',
      ]);
      expect(_scene(yaw: 180, pitch: 18).byId('rail').decals, [
        'slot-back',
        'slot-top-back',
        'slot-top-front',
      ]);
      expect(_scene(yaw: 0, pitch: -10).byId('rail').decals, [
        'slot-front',
        'slot-bottom-back',
        'slot-bottom-front',
      ]);
    });

    // For every pair of parts that overlap on screen, a ray from the camera through the
    // overlap must hit the part painted later first. This is the bug the user saw while
    // orbiting (one part drawn inside or over another).
    test('every overlapping pair is painted far to near across the orbit', () {
      var checkedPairs = 0;
      final yieldsBefore = _rodYields;
      for (var yaw = -180.0; yaw < 180; yaw += 10) {
        for (var pitch = -10.0; pitch <= 80; pitch += 10) {
          for (final cart in [-0.42, 0.0, 0.42]) {
            for (final angle in [0.0, math.pi / 2, math.pi]) {
              checkedPairs += _expectFarToNear(
                yaw: yaw,
                pitch: pitch,
                cart: cart,
                angle: angle,
              );
            }
          }
        }
      }
      expect(checkedPairs, greaterThan(10000));
      // With no tilt the rod lies in its hinge plane and never yields.
      expect(_rodYields, yieldsBefore);
    });

    // Dragging the view down to the rail: the camera passes the heights of the belt, the
    // wheel tops and the plate, where parts are seen edge-on and a wrong order once slipped
    // through a cycle.
    test('the order stays far to near with the camera level with the rail', () {
      var checkedPairs = 0;
      for (var yaw = -180.0; yaw < 180; yaw += 15) {
        for (var step = 0; step <= 50; step++) {
          for (final cart in [-0.3, 0.09, 0.42]) {
            for (final angle in [-1.57, math.pi]) {
              checkedPairs += _expectFarToNear(
                yaw: yaw,
                pitch: step * 0.02,
                cart: cart,
                angle: angle,
              );
            }
          }
        }
      }
      expect(checkedPairs, greaterThan(10000));
    });

    test(
      'a known edge-on view paints the plate before the wheels under it',
      () {
        _expectFarToNear(yaw: 22.4, pitch: 0.7, cart: 0.09, angle: -1.57);
        _expectFarToNear(
          yaw: -73.97967141491054,
          pitch: 0.22037525303813155,
          cart: -0.0296,
          angle: -1.157,
          zoom: 2.2159158169855484,
        );
      },
    );
  });

  group('screen tilt: the rig leans, the rod keeps to gravity', () {
    // Draw-call hashes recorded from the painter at commit ebe85c9 (PR #5), before the rod
    // kept to gravity.
    final level = <(TwinPainter, String)>[
      (
        TwinPainter(
          cartPositionMeters: 0.2,
          rodAngleRadians: 0.4,
          targetCartPositionMeters: -0.1,
          isDimmed: false,
        ),
        'fc850f97',
      ),
      (
        TwinPainter(
          cartPositionMeters: -0.3,
          rodAngleRadians: math.pi,
          targetCartPositionMeters: 0.25,
          isDimmed: true,
          neon: true,
          yawDegrees: 60,
          pitchDegrees: 40,
          zoom: 1.5,
        ),
        '2245e127',
      ),
      (
        TwinPainter(
          cartPositionMeters: 0,
          rodAngleRadians: -1.2,
          isDimmed: false,
          yawDegrees: 150,
          pitchDegrees: -5,
        ),
        'f052da35',
      ),
      (
        TwinPainter(
          cartPositionMeters: 0.42,
          rodAngleRadians: 0,
          targetCartPositionMeters: 0,
          isDimmed: false,
          neon: true,
        ),
        'e8d41364',
      ),
      (
        TwinPainter(
          cartPositionMeters: -0.42,
          rodAngleRadians: 2.4,
          isDimmed: true,
          yawDegrees: -100,
          pitchDegrees: 70,
          zoom: 0.8,
        ),
        '61ffe0d6',
      ),
    ];

    test('with no tilt every draw call is the same as before', () {
      for (final (painter, expected) in level) {
        expect(_hash(_record(painter).calls), expected);
      }
    });

    test(
      'tilted, every part but the rod and its shadow is drawn as before',
      () {
        // Hashes of the sorted draw calls without the rod lines and the rod shadow, recorded
        // at ebe85c9 (light, dark and from behind; tilt +20 then -20).
        final expected = {
          20.0: ['a39958d0', '93e708e2', 'a5df36bf'],
          -20.0: ['180b17c0', '8f38769e', 'd2c61f4f'],
        };
        final rodColours = [
          TwinPalette.light.rod,
          TwinPalette.light.rodOutline,
          TwinPalette.dark.rod,
          TwinPalette.dark.rodOutline,
        ].map((colour) => 'c${colour.toARGB32()} ');
        for (final MapEntry(key: tilt, value: hashes) in expected.entries) {
          final painters = [
            TwinPainter(
              cartPositionMeters: 0.2,
              rodAngleRadians: 0.4,
              targetCartPositionMeters: -0.1,
              isDimmed: false,
              screenTiltDegrees: tilt,
            ),
            TwinPainter(
              cartPositionMeters: -0.3,
              rodAngleRadians: math.pi,
              targetCartPositionMeters: 0.25,
              isDimmed: false,
              neon: true,
              yawDegrees: 60,
              pitchDegrees: 40,
              zoom: 1.5,
              screenTiltDegrees: tilt,
            ),
            TwinPainter(
              cartPositionMeters: 0,
              rodAngleRadians: -1.2,
              isDimmed: false,
              yawDegrees: 150,
              pitchDegrees: -5,
              screenTiltDegrees: tilt,
            ),
          ];
          for (var index = 0; index < painters.length; index++) {
            final calls = _record(painters[index]).calls;
            final rig = [
              for (final call in calls)
                if (!rodColours.any(call.contains) &&
                    !call.contains(' w4.000 '))
                  call,
            ]..sort();
            expect(rig.length, calls.length - 3, reason: 'tilt $tilt #$index');
            expect(
              _fnv(rig.join('\n')),
              hashes[index],
              reason: 'tilt $tilt #$index',
            );
          }
        }
      },
    );

    test('the rail still leans by the tilt', () {
      const leftEnd = WorldPoint(-0.5, railTopHeightMeters, 0);
      const rightEnd = WorldPoint(0.5, railTopHeightMeters, 0);
      for (final (yaw, pitch) in [
        (TwinCamera.defaultYawDegrees, TwinCamera.defaultPitchDegrees),
        (40.0, 10.0),
        (150.0, 25.0),
      ]) {
        final camera = TwinCamera(
          canvasSize: _canvas,
          yawDegrees: yaw,
          pitchDegrees: pitch,
        );
        final levelRail =
            camera.project(rightEnd).offset - camera.project(leftEnd).offset;
        for (final tilt in [20.0, -20.0, 25.0]) {
          final tilted = camera.withScreenTilt(tilt);
          final rail =
              tilted.project(rightEnd).offset - tilted.project(leftEnd).offset;
          // Clockwise on screen (y down) is a larger direction angle.
          final turn = (_degrees(rail) - _degrees(levelRail) + 540) % 360 - 180;
          expect(
            turn,
            closeTo(tilt, 1e-9),
            reason: 'yaw $yaw pitch $pitch tilt $tilt',
          );
        }
      }
    });

    test(
      'the painted rod stands straight up, pivoting on the leaning cart',
      () {
        for (final tilt in [20.0, -20.0]) {
          final painter = TwinPainter(
            cartPositionMeters: 0,
            rodAngleRadians: 0,
            isDimmed: false,
            screenTiltDegrees: tilt,
          );
          final (pivot, tip) = _paintedRod(_record(painter));
          expect(
            _angleBetween(_degrees(tip - pivot), -90),
            lessThan(0.5),
            reason: 'tilt $tilt: ${_degrees(tip - pivot)}',
          );
          // It starts at the pivot hub, which leans with the cart.
          final scene = buildTwinScene(
            camera: TwinCamera(canvasSize: _canvas, screenTiltDegrees: tilt),
            cartPositionMeters: 0,
            rodAngleRadians: 0,
          );
          final hub = TwinCamera(
            canvasSize: _canvas,
            screenTiltDegrees: tilt,
          ).project(scene.byId('hub').bounds.centre).offset;
          expect((pivot - hub).distance, lessThan(1e-9));
          final levelHub = const TwinCamera(canvasSize: _canvas)
              .project(scene.byId('hub').bounds.centre)
              .offset;
          expect((hub - levelHub).distance, greaterThan(1));
        }
      },
    );

    test('the painted rod keeps its untilted direction at any angle', () {
      for (final angle in [0.0, 0.7, math.pi / 2, 2.4, math.pi, -1.2]) {
        for (final cart in [-0.42, 0.13, 0.42]) {
          final (levelPivot, levelTip) = _paintedRod(
            _record(
              TwinPainter(
                cartPositionMeters: cart,
                rodAngleRadians: angle,
                isDimmed: false,
                yawDegrees: 40,
                pitchDegrees: 10,
              ),
            ),
          );
          for (final tilt in [-25.0, -20.0, 7.3, 20.0]) {
            final (pivot, tip) = _paintedRod(
              _record(
                TwinPainter(
                  cartPositionMeters: cart,
                  rodAngleRadians: angle,
                  isDimmed: false,
                  yawDegrees: 40,
                  pitchDegrees: 10,
                  screenTiltDegrees: tilt,
                ),
              ),
            );
            expect(
              _angleBetween(
                _degrees(tip - pivot),
                _degrees(levelTip - levelPivot),
              ),
              lessThan(1e-6),
              reason: 'rod $angle cart $cart tilt $tilt',
            );
          }
        }
      }
    });

    test('the pivot hub is painted after the rod at every tilt', () {
      for (var yaw = -180.0; yaw < 180; yaw += 30) {
        for (final pitch in [-10.0, 18.0, 80.0]) {
          for (final angle in [0.0, math.pi / 2, math.pi]) {
            for (final tilt in [-25.0, 20.0]) {
              final scene = buildTwinScene(
                camera: TwinCamera(
                  canvasSize: _canvas,
                  yawDegrees: yaw,
                  pitchDegrees: pitch,
                  screenTiltDegrees: tilt,
                ),
                cartPositionMeters: 0.2,
                rodAngleRadians: angle,
              );
              expect(
                scene.indexOf('hub'),
                greaterThan(scene.indexOf('rod')),
                reason: 'yaw $yaw pitch $pitch rod $angle tilt $tilt',
              );
            }
          }
        }
      }
    });

    test(
      'a tilted hanging rod is still painted over the beam and the rail',
      () {
        for (final tilt in [-25.0, -20.0, 20.0, 25.0]) {
          final scene = buildTwinScene(
            camera: TwinCamera(canvasSize: _canvas, screenTiltDegrees: tilt),
            cartPositionMeters: 0,
            rodAngleRadians: math.pi,
          );
          expect(scene.indexOf('rod'), greaterThan(scene.indexOf('beam')));
          expect(scene.indexOf('rod'), greaterThan(scene.indexOf('rail')));
        }
      },
    );

    test('every overlapping pair is painted far to near across the orbit '
        'with the screen tilted', () {
      var checkedPairs = 0;
      final rodRaysBefore = _rodRaysChecked;
      final yieldsBefore = _rodYields;
      for (var yaw = -180.0; yaw < 180; yaw += 20) {
        for (var pitch = -10.0; pitch <= 80; pitch += 15) {
          for (final cart in [-0.42, 0.0, 0.42]) {
            for (final angle in [0.0, math.pi / 2, math.pi, -0.8]) {
              for (final tilt in [-25.0, -12.0, 20.0]) {
                checkedPairs += _expectFarToNear(
                  yaw: yaw,
                  pitch: pitch,
                  cart: cart,
                  angle: angle,
                  tilt: tilt,
                );
              }
            }
          }
        }
      }
      for (final tilt in [-25.0, 25.0]) {
        for (var yaw = -180.0; yaw < 180; yaw += 45) {
          checkedPairs += _expectFarToNear(
            yaw: yaw,
            pitch: 18,
            cart: 0.2,
            angle: math.pi,
            tilt: tilt,
            zoom: 2.5,
          );
        }
      }
      expect(checkedPairs, greaterThan(10000));
      expect(_rodRaysChecked - rodRaysBefore, greaterThan(100));
      // The rod gives up its order against a part only to break a rare cycle with the rig.
      expect(_rodYields - yieldsBefore, lessThan(4536 ~/ 200));
    });

    // From the side the rod's hinge plane is seen nearly edge-on: there the rod that keeps
    // to gravity leaves that plane the most, toward the cart and the stand.
    test(
      'the order stays far to near from the side with the screen tilted',
      () {
        var checkedPairs = 0;
        for (final yaw in [-92.0, -90.0, -88.0, 88.0, 90.0, 92.0]) {
          for (var pitch = -10.0; pitch <= 80; pitch += 30) {
            for (final cart in [-0.42, 0.42]) {
              for (final angle in [0.0, math.pi, -0.8, 2.0]) {
                for (final tilt in [-25.0, 25.0]) {
                  checkedPairs += _expectFarToNear(
                    yaw: yaw,
                    pitch: pitch,
                    cart: cart,
                    angle: angle,
                    tilt: tilt,
                  );
                }
              }
            }
          }
        }
        expect(checkedPairs, greaterThan(1000));
      },
    );

    // The paint order uses the rod the rig camera sees on the drawn line with the real rod's
    // depths. It must stay about one rod long: a stand-in reaching far past the real tip, or
    // down under the beam, was ordered against parts the drawn rod is in front of.
    test(
      'the tilted rod bounds hold the drawn rod and stay about one rod long',
      () {
        for (var yaw = -180.0; yaw < 180; yaw += 20) {
          for (final pitch in [-10.0, 5.0, 18.0, 50.0, 80.0]) {
            for (final angle in [0.0, -1.4, 2.4, math.pi]) {
              for (final tilt in [-25.0, -15.0, 22.5, 25.0]) {
                final camera = TwinCamera(
                  canvasSize: _canvas,
                  yawDegrees: yaw,
                  pitchDegrees: pitch,
                  screenTiltDegrees: tilt,
                );
                final scene = buildTwinScene(
                  camera: camera,
                  cartPositionMeters: 0,
                  rodAngleRadians: angle,
                );
                final reason = 'yaw $yaw pitch $pitch rod $angle tilt $tilt';
                final bounds = scene.byId('rod').bounds;
                final diagonal = bounds.max - bounds.min;
                expect(
                  math.sqrt(diagonal.dot(diagonal)),
                  lessThan(1.15 * rodLengthMeters + 2 * rodDiameterMeters),
                  reason: reason,
                );
                // A hanging rod never reaches much lower than its length below the pivot.
                expect(
                  bounds.min.y,
                  greaterThan(
                    scene.byId('hub').bounds.centre.y - 1.15 * rodLengthMeters,
                  ),
                  reason: reason,
                );
                // Every drawn rod pixel's ray meets the bounds (checked inside).
                _partsAgainstDrawnRod(camera, scene, angle);
              }
            }
          }
        }
      },
    );

    // Cases where a hinge-plane stand-in for the rod reached up to three rod lengths and the
    // rod was painted behind parts it is in front of.
    test('known tilted views paint the rod over the parts behind it', () {
      for (var tilt = 22.0; tilt <= 23.0; tilt += 0.25) {
        final scene = buildTwinScene(
          camera: TwinCamera(
            canvasSize: _canvas,
            yawDegrees: 100,
            pitchDegrees: 5,
            screenTiltDegrees: tilt,
          ),
          cartPositionMeters: 0,
          rodAngleRadians: math.pi,
        );
        expect(
          scene.indexOf('rod'),
          greaterThan(scene.indexOf('leg-left')),
          reason: 'tilt $tilt',
        );
      }
      for (var tilt = -16.0; tilt <= -14.0; tilt += 0.25) {
        final scene = buildTwinScene(
          camera: TwinCamera(
            canvasSize: _canvas,
            yawDegrees: 180,
            pitchDegrees: 80,
            screenTiltDegrees: tilt,
          ),
          cartPositionMeters: 0,
          rodAngleRadians: -1.4,
        );
        expect(
          scene.indexOf('rod'),
          greaterThan(scene.indexOf('beam')),
          reason: 'tilt $tilt',
        );
      }
      for (var yaw = 0.0; yaw <= 30; yaw += 10) {
        _expectFarToNear(
          yaw: yaw,
          pitch: 80,
          cart: -0.42,
          angle: 2.4,
          tilt: 25,
        );
      }
    });

    // The tilt eases continuously, so the rod must not pop in front of or behind a part it
    // overlaps from one small tilt step to the next, unless it passes through that part
    // there (then some of the drawn pixels are in front of it and some behind, and the order
    // goes with the larger share).
    test('the rod order changes smoothly while the tilt eases', () {
      var steps = 0;
      for (final (yaw, pitch, cart, angle) in [
        (180.0, 80.0, 0.0, -1.4),
        (100.0, 5.0, 0.0, math.pi),
        (
          TwinCamera.defaultYawDegrees,
          TwinCamera.defaultPitchDegrees,
          0.2,
          0.3,
        ),
        (150.0, 35.0, 0.42, -1.4),
        (-60.0, 50.0, -0.42, 2.4),
        (90.0, 20.0, 0.0, 0.0),
        (0.0, -10.0, 0.42, 1.2),
        (40.0, 35.0, -0.42, math.pi),
      ]) {
        Map<String, (bool, (int, int))>? previous;
        for (var tilt = -25.0; tilt <= 25; tilt += 0.25) {
          final camera = TwinCamera(
            canvasSize: _canvas,
            yawDegrees: yaw,
            pitchDegrees: pitch,
            screenTiltDegrees: tilt,
          );
          final scene = buildTwinScene(
            camera: camera,
            cartPositionMeters: cart,
            rodAngleRadians: angle,
          );
          final rodIndex = scene.indexOf('rod');
          // Within 5 mm of the rod counts as both sides: the rod touches the part there.
          final current = {
            for (final MapEntry(key: id, value: votes) in _partsAgainstDrawnRod(
              camera,
              scene,
              angle,
              tolerance: -0.005,
            ).entries)
              if (!scene.yieldedToRod.contains(id))
                id: (scene.indexOf(id) > rodIndex, votes),
          };
          if (previous != null) {
            for (final MapEntry(key: id, value: (after, votes))
                in current.entries) {
              final before = previous[id];
              if (before == null) continue;
              final (wasAfter, oldVotes) = before;
              // At least 3 of the 38 checked rod pixels over the part, in both steps.
              if (votes.$1 + votes.$2 < 3 || oldVotes.$1 + oldVotes.$2 < 3) {
                continue;
              }
              steps++;
              if (after == wasAfter) continue;
              final crossing =
                  (votes.$1 > 0 && votes.$2 > 0) ||
                  (oldVotes.$1 > 0 && oldVotes.$2 > 0);
              expect(
                crossing,
                isTrue,
                reason:
                    'the rod jumps ${after ? 'behind' : 'in front of'} $id at '
                    'tilt $tilt (yaw $yaw, pitch $pitch, cart $cart, rod $angle)',
              );
            }
          }
          previous = current;
        }
      }
      expect(steps, greaterThan(500));
    });

    // The rod shadow is cast by the same rod the paint order uses: the one the rig camera
    // sees on the drawn rod at the real rod's depth. From behind, the rig's right on screen
    // is the world's left, so the shadow must lean the other way in the world too.
    test(
      'the tilted rod shadow is cast by the rod as drawn, from every side',
      () {
        WorldPoint onFloor(WorldPoint point) =>
            WorldPoint(point.x + 0.3 * point.y, 0.001, point.z - 0.2 * point.y);
        (Offset, Offset) shadowOf(_RecordingCanvas recording) {
          final shadow = recording.lines.where(
            (line) =>
                line.$3.color.toARGB32() == TwinPalette.light.shadow.toARGB32(),
          );
          expect(shadow.length, 1);
          return (shadow.single.$1, shadow.single.$2);
        }

        for (final yaw in [
          0.0,
          TwinCamera.defaultYawDegrees,
          45.0,
          90.0,
          180.0,
        ]) {
          for (final pitch in [0.0, 18.0, 60.0]) {
            for (final angle in [0.0, 0.7, math.pi]) {
              for (final tilt in [-25.0, 20.0]) {
                final camera = TwinCamera(
                  canvasSize: _canvas,
                  yawDegrees: yaw,
                  pitchDegrees: pitch,
                  screenTiltDegrees: tilt,
                );
                final basis = camera.basis();
                final recording = _record(
                  TwinPainter(
                    cartPositionMeters: 0.1,
                    rodAngleRadians: angle,
                    isDimmed: false,
                    yawDegrees: yaw,
                    pitchDegrees: pitch,
                    screenTiltDegrees: tilt,
                  ),
                );
                final (_, paintedTip) = _paintedRod(recording);
                final (shadowStart, shadowEnd) = shadowOf(recording);
                final pivot = buildTwinScene(
                  camera: camera,
                  cartPositionMeters: 0.1,
                  rodAngleRadians: angle,
                ).byId('hub').bounds.centre;
                final tipDepth = basis.depthOf(
                  WorldPoint(
                    pivot.x + rodLengthMeters * math.sin(angle),
                    pivot.y + rodLengthMeters * math.cos(angle),
                    pivot.z,
                  ),
                );
                // The point the rig camera sees at the painted tip, at the real tip's depth.
                final ray = basis.rayThrough(paintedTip);
                final seenTip = WorldPoint(
                  basis.position.x + ray.x * tipDepth,
                  basis.position.y + ray.y * tipDepth,
                  basis.position.z + ray.z * tipDepth,
                );
                final reason = 'yaw $yaw pitch $pitch rod $angle tilt $tilt';
                expect(
                  (shadowStart - basis.project(onFloor(pivot)).offset).distance,
                  lessThan(1e-6),
                  reason: reason,
                );
                expect(
                  (shadowEnd - basis.project(onFloor(seenTip)).offset).distance,
                  lessThan(1e-6),
                  reason: reason,
                );
              }
            }
          }
        }

        // Head-on, a balanced rod leans against the leaning rig the opposite way to the
        // image turn: from the front a clockwise turn (right end down) leaves it leaning
        // toward the rig's left (world -x), from behind toward world +x. Its shadow follows.
        double shadowLeanX(double yaw, double tilt) {
          final basis = TwinCamera(
            canvasSize: _canvas,
            yawDegrees: yaw,
            pitchDegrees: 0,
            screenTiltDegrees: tilt,
          ).basis();
          final (start, end) = shadowOf(
            _record(
              TwinPainter(
                cartPositionMeters: 0,
                rodAngleRadians: 0,
                isDimmed: false,
                yawDegrees: yaw,
                pitchDegrees: 0,
                screenTiltDegrees: tilt,
              ),
            ),
          );
          double floorX(Offset pixel) {
            final ray = basis.rayThrough(pixel);
            return basis.position.x +
                ray.x * (0.001 - basis.position.y) / ray.y;
          }

          return floorX(end) - floorX(start);
        }

        final levelFront = shadowLeanX(0, 0);
        final levelBack = shadowLeanX(180, 0);
        expect(shadowLeanX(0, 20), lessThan(levelFront - 0.05));
        expect(shadowLeanX(0, -20), greaterThan(levelFront + 0.05));
        expect(shadowLeanX(180, 20), greaterThan(levelBack + 0.05));
        expect(shadowLeanX(180, -20), lessThan(levelBack - 0.05));
      },
    );
  });

  group('cost', () {
    test('the scene stays small enough for 60 fps while orbiting', () {
      var most = 0;
      var mostObjects = 0;
      for (var yaw = -180.0; yaw < 180; yaw += 15) {
        for (var pitch = -10.0; pitch <= 80; pitch += 15) {
          for (final neon in [false, true]) {
            final scene = _scene(yaw: yaw, pitch: pitch, neon: neon, zoom: 3);
            mostObjects = math.max(mostObjects, scene.objects.length);
            most = math.max(most, scene.faceCount);
          }
        }
      }
      // ignore: avoid_print
      print('most parts $mostObjects, most paths $most');
      expect(mostObjects, lessThanOrEqualTo(80));
      expect(most, lessThanOrEqualTo(320));
    });

    test('painting the scene in both themes does not throw', () {
      for (final neon in [false, true]) {
        for (final dimmed in [false, true]) {
          final recorder = PictureRecorder();
          TwinPainter(
            cartPositionMeters: 0.2,
            rodAngleRadians: 0.4,
            targetCartPositionMeters: -0.1,
            isDimmed: dimmed,
            neon: neon,
          ).paint(Canvas(recorder), _canvas);
          recorder.endRecording().dispose();
        }
      }
    });
  });

  group('palette', () {
    test('the light theme keeps the original colours of the app', () {
      const light = TwinPalette.light;
      expect(light.rail, const Color(0xFF8A96A3));
      expect(light.steel, const Color(0xFF8A96A3));
      expect(light.stand, const Color(0xFF5D6872));
      expect(light.motorCan, const Color(0xFF30363C));
      expect(light.motorCap, const Color(0xFF5D6872));
      expect(light.cart, const Color(0xFF2F7DD1));
      expect(light.rod, const Color(0xFFD3DAE1));
      expect(light.rodOutline, const Color(0xFF2C333A));
      expect(light.rodOutlinePixels, 1.5);
      expect(light.slot, const Color(0xFF3A4048));
      expect(light.wheel, const Color(0xFF1F2328));
      expect(light.encoder, const Color(0xFF9A8F6A));
      expect(light.endStop, const Color(0xFFC0392B));
      expect(light.bumper, const Color(0xFF1E1E1E));
      expect(light.target, const Color(0xFFF1C40F));
      expect(light.targetStripeAlpha, 0.85);
      expect(light.belt, const Color(0xFF111111));
      expect(light.beltHighlight, isNull);
      expect(light.hub, const Color(0xFF34495E));
      expect(light.floor, const Color(0x1F808080));
      expect(light.grid, const Color(0x33808080));
      expect(light.gridPixels, 0.6);
      expect(light.floorAccent, isNull);
      expect(light.floorPool, isNull);
      expect(light.shadow, const Color(0x24000000));
      expect(light.shadowBlurSigma, 0);
      expect(light.edge, const Color(0x40000000));
      expect(light.rim, isNull);
      expect(light.wrapPulleys, isFalse);
    });

    test('dark rig parts stand out from the dark backdrop, lit faces too', () {
      double luminance(Color color) {
        double linear(double channel) => channel <= 0.04045
            ? channel / 12.92
            : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
        return 0.2126 * linear(color.r) +
            0.7152 * linear(color.g) +
            0.0722 * linear(color.b);
      }

      double contrast(Color a, Color b) {
        final la = luminance(a);
        final lb = luminance(b);
        return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
      }

      Color lit(Color color, WorldPoint normal) {
        final brightness = twinDarkDiffuse(normal);
        return Color.from(
          alpha: 1,
          red: math.min(1, color.r * brightness),
          green: math.min(1, color.g * brightness),
          blue: math.min(1, color.b * brightness),
        );
      }

      const dark = TwinPalette.dark;
      for (final backdrop in [
        TwinPainter.darkBackdropTopColor,
        TwinPainter.darkBackdropBottomColor,
      ]) {
        // The rail is the bright focal part; the stand recedes but still reads.
        for (final (color, top, front) in [
          (dark.rail, 3.0, 3.0),
          (dark.stand, 2.5, 2.0),
        ]) {
          expect(
            contrast(lit(color, const WorldPoint(0, 1, 0)), backdrop),
            greaterThanOrEqualTo(top),
            reason: '$color top on $backdrop',
          );
          expect(
            contrast(lit(color, const WorldPoint(0, 0, 1)), backdrop),
            greaterThanOrEqualTo(front),
            reason: '$color front on $backdrop',
          );
        }
        // Dark materials (motor, belt, wheels, bumpers) read through their light edge.
        expect(
          contrast(dark.beltHighlight!, backdrop),
          greaterThanOrEqualTo(3),
        );
        expect(
          contrast(dark.rim!.withValues(alpha: 1), backdrop),
          greaterThanOrEqualTo(3),
        );
      }
      expect(contrast(dark.beltHighlight!, dark.belt), greaterThanOrEqualTo(3));
      // The stand is darker than the rail, so the rail and the cart draw the eye.
      const front = WorldPoint(0, 0, 1);
      expect(
        luminance(lit(dark.stand, front)),
        lessThan(luminance(lit(dark.rail, front)) * 0.6),
      );
      // Neighbouring box faces separate clearly under the key light.
      expect(
        twinDarkDiffuse(const WorldPoint(0, 1, 0)) -
            twinDarkDiffuse(const WorldPoint(0, 0, 1)),
        greaterThan(0.2),
      );
      expect(
        twinDarkDiffuse(const WorldPoint(-1, 0, 0)) -
            twinDarkDiffuse(const WorldPoint(1, 0, 0)),
        greaterThan(0.25),
      );
    });

    test('dimmed parts stay opaque in the dark theme, see-through in the light '
        'theme as originally', () {
      for (final color in [
        TwinPalette.dark.cart,
        TwinPalette.dark.wheel,
        TwinPalette.dark.encoder,
        TwinPalette.dark.rod,
      ]) {
        final dimmed = twinDimmedColor(color, neon: true, opacity: 0.45);
        // Opaque, so the belt and the rail never show through the cart parts.
        expect(dimmed.a, 1);
        expect(
          dimmed,
          Color.lerp(color, TwinPainter.darkBackdropBottomColor, 0.55),
        );
      }
      const light = Color(0xFF2F7DD1);
      expect(
        twinDimmedColor(light, neon: false, opacity: 0.45),
        light.withValues(alpha: 0.45),
      );
      expect(twinDimmedColor(light, neon: true, opacity: 1), light);
      expect(twinDimmedColor(light, neon: false, opacity: 1), light);
    });

    test(
      'the dark theme uses the site accents on the cart, pivot and target',
      () {
        const dark = TwinPalette.dark;
        expect(dark.cart, const Color(0xFFB026FF));
        expect(dark.hub, const Color(0xFFFF2D3D));
        expect(dark.target, const Color(0xFF4F8CFF));
        expect(dark.shadowBlurSigma, greaterThan(0));
      },
    );
  });
}
