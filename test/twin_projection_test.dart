import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/ui/twin_projection.dart';

const Size _canvas = Size(400, 500);
const WorldPoint _railEnd = WorldPoint(0.4, 0.47, 0);
const WorldPoint _rodTip = WorldPoint(0, 0.85, 0.09);

void main() {
  test('the default view centres the fitted rig', () {
    const camera = TwinCamera(canvasSize: _canvas);
    final points = [
      for (final p in TwinCamera.fitPoints) camera.project(p).offset,
    ];
    final left = points.map((p) => p.dx).reduce((a, b) => a < b ? a : b);
    final right = points.map((p) => p.dx).reduce((a, b) => a > b ? a : b);
    final top = points.map((p) => p.dy).reduce((a, b) => a < b ? a : b);
    final bottom = points.map((p) => p.dy).reduce((a, b) => a > b ? a : b);
    expect((left + right) / 2, closeTo(200, 1e-6));
    expect((top + bottom) / 2, closeTo(250, 1e-6));
  });

  for (final size in const [Size(359, 280), Size(600, 300), Size(400, 500)]) {
    test('the default camera fits the whole rig in $size', () {
      final camera = TwinCamera(canvasSize: size);
      final view = Offset.zero & size;
      const rodTipUp = WorldPoint(0, 0.47 + 0.024 + 0.006 + 0.33, 0.09);
      const rodTipDown = WorldPoint(0, 0.47 + 0.024 + 0.006 - 0.33, 0.09);
      final keyPoints = [
        const WorldPoint(-0.5, 0.47, 0),
        const WorldPoint(0.5, 0.47, 0),
        for (final x in [-0.385, -0.335, 0.335, 0.385])
          for (final z in [-0.12, 0.12]) WorldPoint(x, 0, z),
        rodTipUp,
        rodTipDown,
      ];
      for (final point in keyPoints) {
        final offset = camera.project(point).offset;
        expect(view.contains(offset), isTrue, reason: '$offset not in $view');
      }
    });
  }

  test('yaw moves the projected points and a full turn comes back', () {
    const front = TwinCamera(canvasSize: _canvas, yawDegrees: 0);
    const turned = TwinCamera(canvasSize: _canvas, yawDegrees: 70);
    expect(
      (front.project(_railEnd).offset - turned.project(_railEnd).offset)
          .distance,
      greaterThan(20),
    );

    final full = front.orbitedBy(deltaYawDegrees: 360);
    expect(
      (front.project(_railEnd).offset - full.project(_railEnd).offset).distance,
      lessThan(1e-6),
    );
  });

  test(
    'yaw covers the whole circle: from behind the rail runs the other way',
    () {
      const front = TwinCamera(canvasSize: _canvas, yawDegrees: 0);
      const behind = TwinCamera(canvasSize: _canvas, yawDegrees: 180);
      final frontX = front.project(_railEnd).offset.dx - 200;
      final behindX = behind.project(_railEnd).offset.dx - 200;
      expect(frontX, greaterThan(0));
      expect(behindX, lessThan(0));
    },
  );

  test('pitch moves the projected points', () {
    const low = TwinCamera(canvasSize: _canvas, pitchDegrees: 5);
    const high = TwinCamera(canvasSize: _canvas, pitchDegrees: 60);
    // Looking more from above pushes the raised rod tip up the screen less.
    expect(
      (low.project(_rodTip).offset.dy - high.project(_rodTip).offset.dy).abs(),
      greaterThan(20),
    );
  });

  test('pitch is clamped to -10..80 degrees', () {
    const camera = TwinCamera(canvasSize: _canvas);
    expect(camera.orbitedBy(deltaPitchDegrees: 500).pitchDegrees, 80);
    expect(camera.orbitedBy(deltaPitchDegrees: -500).pitchDegrees, -10);
    expect(
      camera.orbitedBy(deltaPitchDegrees: 10).pitchDegrees,
      closeTo(28, 1e-9),
    );
  });

  test('yaw wraps into [-180, 180)', () {
    const camera = TwinCamera(canvasSize: _canvas, yawDegrees: 170);
    expect(
      camera.orbitedBy(deltaYawDegrees: 30).yawDegrees,
      closeTo(-160, 1e-9),
    );
    expect(
      camera.orbitedBy(deltaYawDegrees: -400).yawDegrees,
      closeTo(-230 + 360, 1e-9),
    );
  });

  test('zoom is clamped and scales the picture about the centre', () {
    const camera = TwinCamera(canvasSize: _canvas);
    expect(camera.withZoom(100).zoom, TwinCamera.maximumZoom);
    expect(camera.withZoom(0.01).zoom, TwinCamera.minimumZoom);

    final normal = camera.project(_railEnd).offset - const Offset(200, 250);
    final zoomed =
        camera.withZoom(2).project(_railEnd).offset - const Offset(200, 250);
    expect(zoomed.distance, closeTo(normal.distance * 2, 1e-6));
  });

  test('nearer points have a smaller depth', () {
    const camera = TwinCamera(
      canvasSize: _canvas,
      yawDegrees: 0,
      pitchDegrees: 0,
    );
    final near = camera.project(const WorldPoint(0, 0.46, 0.5));
    final far = camera.project(const WorldPoint(0, 0.46, -0.5));
    expect(near.depth, lessThan(far.depth));
  });

  test('the default view is the reset view', () {
    final moved = const TwinCamera(canvasSize: _canvas)
        .orbitedBy(deltaYawDegrees: 123, deltaPitchDegrees: 40)
        .withZoom(2);
    const reset = TwinCamera(canvasSize: _canvas);
    expect(moved.yawDegrees, isNot(reset.yawDegrees));
    expect(reset.yawDegrees, TwinCamera.defaultYawDegrees);
    expect(reset.pitchDegrees, TwinCamera.defaultPitchDegrees);
    expect(reset.zoom, 1);
  });

  test('the per-paint basis projects exactly like the camera', () {
    for (final yaw in [-170.0, -28.0, 0.0, 95.0]) {
      for (final pitch in [-10.0, 18.0, 80.0]) {
        final camera = TwinCamera(
          canvasSize: _canvas,
          yawDegrees: yaw,
          pitchDegrees: pitch,
          zoom: 1.7,
        );
        final basis = camera.basis();
        for (final point in [
          _railEnd,
          _rodTip,
          const WorldPoint(-0.3, 0, 0.1),
        ]) {
          final direct = camera.project(point);
          final fast = basis.project(point);
          expect((direct.offset - fast.offset).distance, lessThan(1e-9));
          expect(fast.depth, closeTo(direct.depth, 1e-12));
          expect(basis.depthOf(point), closeTo(direct.depth, 1e-12));
          // A ray through the projected pixel passes through the point.
          final ray = basis.rayThrough(fast.offset);
          final t = fast.depth;
          expect(basis.position.x + ray.x * t, closeTo(point.x, 1e-9));
          expect(basis.position.y + ray.y * t, closeTo(point.y, 1e-9));
          expect(basis.position.z + ray.z * t, closeTo(point.z, 1e-9));
        }
      }
    }
  });

  group('screen tilt', () {
    const level = TwinCamera(
      canvasSize: _canvas,
      yawDegrees: 0,
      pitchDegrees: 0,
    );
    const leftEnd = WorldPoint(-0.4, 0.47, 0);

    test('zero tilt leaves every point where it was', () {
      final tilted = level.withScreenTilt(0);
      for (final point in TwinCamera.fitPoints) {
        final a = level.project(point).offset;
        final b = tilted.project(point).offset;
        expect((a - b).distance, closeTo(0, 1e-9));
      }
    });

    test('positive tilt lowers the right end of the rail on screen', () {
      final tilted = level.withScreenTilt(15);
      final right = tilted.project(_railEnd).offset;
      final left = tilted.project(leftEnd).offset;
      expect(right.dy, greaterThan(left.dy));
      final measured = (right - left).direction * 180 / 3.141592653589793;
      expect(measured, closeTo(15, 0.5));
    });

    test('negative tilt lowers the left end', () {
      final tilted = level.withScreenTilt(-15);
      expect(
        tilted.project(leftEnd).offset.dy,
        greaterThan(tilted.project(_railEnd).offset.dy),
      );
    });

    test('tilt keeps depths and is clamped', () {
      final tilted = level.withScreenTilt(90);
      expect(tilted.screenTiltDegrees, TwinCamera.maximumScreenTiltDegrees);
      expect(
        tilted.project(_rodTip).depth,
        closeTo(level.project(_rodTip).depth, 1e-9),
      );
    });

    test('orbit, zoom and resize keep the tilt', () {
      final tilted = level.withScreenTilt(10);
      expect(tilted.orbitedBy(deltaYawDegrees: 5).screenTiltDegrees, 10);
      expect(tilted.withZoom(2).screenTiltDegrees, 10);
      expect(tilted.withSize(const Size(10, 10)).screenTiltDegrees, 10);
    });

    for (final size in const [Size(359, 280), Size(600, 300), Size(400, 500)]) {
      test('the whole rig still fits at full tilt in $size', () {
        final view = Offset.zero & size;
        for (final degrees in [
          TwinCamera.maximumScreenTiltDegrees,
          -TwinCamera.maximumScreenTiltDegrees,
        ]) {
          final camera = TwinCamera(
            canvasSize: size,
            screenTiltDegrees: degrees,
          );
          for (final point in TwinCamera.fitPoints) {
            final offset = camera.project(point).offset;
            expect(
              view.contains(offset),
              isTrue,
              reason: '$offset not in $view',
            );
          }
        }
      });
    }
  });

  group('the rod keeps to gravity (upright frame at the pivot)', () {
    // Plate centre on the cart (rail top + wheels + half the plate), where the rod pivots.
    const pivotY = 0.47 + 0.024 + 0.003;
    WorldPoint pivotAt(double cart) => WorldPoint(cart, pivotY, 0.09);
    WorldPoint tipOf(WorldPoint pivot, double angle) => WorldPoint(
      pivot.x + 0.33 * math.sin(angle),
      pivot.y + 0.33 * math.cos(angle),
      pivot.z,
    );
    double degrees(Offset vector) => vector.direction * 180 / math.pi;
    double between(double a, double b) {
      final difference = (a - b) % 360;
      return math.min(difference, 360 - difference);
    }

    // Screen direction of the rod (pivot to tip) through the upright frame of [camera].
    double rodDirection(TwinCamera camera, double cart, double angle) {
      final pivot = pivotAt(cart);
      final upright = camera.basis().uprightAbout(pivot);
      return degrees(
        upright.project(tipOf(pivot, angle)).offset -
            upright.project(pivot).offset,
      );
    }

    // The default view and two other orbits; screen y points down, so straight up is -90.
    const orbits = [
      (TwinCamera.defaultYawDegrees, TwinCamera.defaultPitchDegrees),
      (40.0, 10.0),
      (150.0, 25.0),
    ];

    test('a balanced rod points straight up at +-20 degrees of tilt', () {
      for (final (yaw, pitch) in orbits) {
        for (final tilt in [20.0, -20.0]) {
          final camera = TwinCamera(
            canvasSize: _canvas,
            yawDegrees: yaw,
            pitchDegrees: pitch,
            screenTiltDegrees: tilt,
          );
          expect(
            between(rodDirection(camera, 0, 0), -90),
            lessThan(0.5),
            reason: 'yaw $yaw pitch $pitch tilt $tilt',
          );
          // Drawn with the rig, the same rod would lean by the whole tilt.
          final rig = camera.basis();
          final pivot = pivotAt(0);
          final leaning = degrees(
            rig.project(tipOf(pivot, 0)).offset - rig.project(pivot).offset,
          );
          expect(between(leaning, -90), closeTo(20, 0.5));
        }
      }
    });

    test('a hanging rod points straight down at +-20 degrees of tilt', () {
      for (final (yaw, pitch) in orbits) {
        for (final tilt in [20.0, -20.0]) {
          final camera = TwinCamera(
            canvasSize: _canvas,
            yawDegrees: yaw,
            pitchDegrees: pitch,
            screenTiltDegrees: tilt,
          );
          expect(
            between(rodDirection(camera, 0, math.pi), 90),
            lessThan(0.5),
            reason: 'yaw $yaw pitch $pitch tilt $tilt',
          );
        }
      }
    });

    test('any rod keeps its untilted screen direction and image', () {
      for (final (yaw, pitch) in [...orbits, (-90.0, 30.0), (60.0, 40.0)]) {
        final level = TwinCamera(
          canvasSize: _canvas,
          yawDegrees: yaw,
          pitchDegrees: pitch,
        );
        for (final cart in [-0.42, 0.13, 0.42]) {
          for (final angle in [0.0, 0.7, math.pi / 2, 2.4, math.pi, -1.2]) {
            final untilted = rodDirection(level, cart, angle);
            for (final tilt in [-25.0, -20.0, 7.3, 20.0, 25.0]) {
              final camera = level.withScreenTilt(tilt);
              expect(
                between(rodDirection(camera, cart, angle), untilted),
                lessThan(1e-9),
                reason: 'yaw $yaw cart $cart rod $angle tilt $tilt',
              );
              // The whole rod image is the untilted one, scaled to the tilted fit and
              // moved with the pivot: its midpoint too, so it stays straight.
              final pivot = pivotAt(cart);
              final tip = tipOf(pivot, angle);
              final middle = WorldPoint(
                (pivot.x + tip.x) / 2,
                (pivot.y + tip.y) / 2,
                pivot.z,
              );
              final levelBasis = level.basis();
              final upright = camera.basis().uprightAbout(pivot);
              final scale =
                  upright.focalLengthPixels / levelBasis.focalLengthPixels;
              Offset fromPivot(TwinCameraBasis frame, WorldPoint point) =>
                  frame.project(point).offset - frame.project(pivot).offset;
              for (final point in [tip, middle]) {
                final expected = fromPivot(levelBasis, point) * scale;
                expect(
                  (fromPivot(upright, point) - expected).distance,
                  lessThan(1e-9),
                );
                expect(
                  upright.project(point).depth,
                  closeTo(levelBasis.project(point).depth, 1e-12),
                );
              }
            }
          }
        }
      }
    });

    test('the rod pivots where the leaning cart puts it', () {
      for (final tilt in [-25.0, 20.0]) {
        final basis = TwinCamera(
          canvasSize: _canvas,
          screenTiltDegrees: tilt,
        ).basis();
        for (final cart in [-0.42, 0.0, 0.42]) {
          final pivot = pivotAt(cart);
          final upright = basis.uprightAbout(pivot);
          expect(
            (upright.project(pivot).offset - basis.project(pivot).offset)
                .distance,
            lessThan(1e-9),
          );
        }
      }
    });

    test('pointAt undoes project', () {
      final basis = const TwinCamera(
        canvasSize: _canvas,
        yawDegrees: 70,
        pitchDegrees: 35,
        screenTiltDegrees: -18,
      ).basis();
      for (final point in [
        pivotAt(0.3),
        const WorldPoint(-0.5, 0.1, -0.2),
        const WorldPoint(0.4, 0.8, 0.3),
      ]) {
        final projected = basis.project(point);
        final back = basis.pointAt(projected.offset, projected.depth);
        expect((back - point).dot(back - point), lessThan(1e-24));
      }
    });

    // The paint order places the tilted rod at the segment from the pivot to gravityPoint:
    // it must lie exactly under the drawn rod with the real rod's depth at every pixel, and
    // stay about one rod long, at every orbit and tilt.
    test('the gravity rod lies under the drawn rod with the real depths', () {
      var worstStretch = 0.0;
      for (var yaw = -180.0; yaw < 180; yaw += 15) {
        for (var pitch = -10.0; pitch <= 80; pitch += 15) {
          for (final tilt in [-25.0, -9.0, 14.0, 25.0]) {
            final basis = TwinCamera(
              canvasSize: _canvas,
              yawDegrees: yaw,
              pitchDegrees: pitch,
              screenTiltDegrees: tilt,
            ).basis();
            for (final cart in [-0.42, 0.42]) {
              final pivot = pivotAt(cart);
              final upright = basis.uprightAbout(pivot);
              for (final angle in [0.0, -1.4, 2.4, math.pi]) {
                final tip = tipOf(pivot, angle);
                final placed = basis.gravityPoint(pivot, tip);
                final reason = 'yaw $yaw pitch $pitch tilt $tilt rod $angle';
                final drawnTip = upright.project(tip);
                final seenTip = basis.project(placed);
                expect(
                  (seenTip.offset - drawnTip.offset).distance,
                  lessThan(1e-9),
                  reason: reason,
                );
                expect(seenTip.depth, closeTo(drawnTip.depth, 1e-12));
                // Every point along it: where the rig camera sees it, the drawn rod has a
                // point of the same depth.
                final pivotDepth = basis.depthOf(pivot);
                for (final along in [0.2, 0.5, 0.8]) {
                  final point = WorldPoint(
                    pivot.x + (placed.x - pivot.x) * along,
                    pivot.y + (placed.y - pivot.y) * along,
                    pivot.z + (placed.z - pivot.z) * along,
                  );
                  final seen = basis.project(point);
                  final onRod =
                      (seen.depth - pivotDepth) / (drawnTip.depth - pivotDepth);
                  final drawn = upright.project(
                    WorldPoint(
                      pivot.x + (tip.x - pivot.x) * onRod,
                      pivot.y + (tip.y - pivot.y) * onRod,
                      pivot.z,
                    ),
                  );
                  expect(
                    (seen.offset - drawn.offset).distance,
                    lessThan(1e-6),
                    reason: '$reason at $along',
                  );
                }
                final reach = placed - pivot;
                final stretch = (math.sqrt(reach.dot(reach)) / 0.33 - 1).abs();
                worstStretch = math.max(worstStretch, stretch);
              }
            }
          }
        }
      }
      // A turn about the view axis keeps the length; perspective changes it a little.
      expect(worstStretch, lessThan(0.15));
    });

    test('with no tilt the gravity rod is the rod itself', () {
      final basis = const TwinCamera(canvasSize: _canvas).basis();
      final pivot = pivotAt(0.2);
      final tip = tipOf(pivot, 0.9);
      expect(identical(basis.gravityPoint(pivot, tip), tip), isTrue);
    });

    test('with no tilt the upright frame is the rig frame itself', () {
      final basis = const TwinCamera(canvasSize: _canvas).basis();
      expect(identical(basis.uprightAbout(pivotAt(0.2)), basis), isTrue);
      final eased = const TwinCamera(canvasSize: _canvas)
          .withScreenTilt(0)
          .basis();
      expect(identical(eased.uprightAbout(pivotAt(-0.3)), eased), isTrue);
    });
  });
}
