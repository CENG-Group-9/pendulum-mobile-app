import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/ui/twin_projection.dart';

const Size _canvas = Size(400, 500);
const WorldPoint _railEnd = WorldPoint(0.4, 0.47, 0);
const WorldPoint _rodTip = WorldPoint(0, 0.85, 0.09);

void main() {
  test('the look-at point projects to the canvas centre', () {
    const camera = TwinCamera(canvasSize: _canvas);
    final projected = camera.project(TwinCamera.lookAtPoint);
    expect(projected.offset.dx, closeTo(200, 1e-6));
    expect(projected.offset.dy, closeTo(250, 1e-6));
    expect(projected.depth, closeTo(TwinCamera.distanceMeters, 1e-6));
  });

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
}
