import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'twin_painter.dart';
import 'twin_projection.dart';

/// The 3D twin with touch camera control: drag orbits, pinch zooms, double-tap resets.
class TwinView extends StatefulWidget {
  const TwinView({
    super.key,
    required this.cartPositionNormalized,
    required this.rodAngleDegrees,
    required this.targetCartPositionNormalized,
    required this.isDimmed,
  });

  final double cartPositionNormalized;
  final double rodAngleDegrees;
  final double targetCartPositionNormalized;
  final bool isDimmed;

  @override
  State<TwinView> createState() => _TwinViewState();
}

class _TwinViewState extends State<TwinView> {
  static const double _degreesPerPixelYaw = 0.45;
  static const double _degreesPerPixelPitch = 0.3;

  // Only yaw, pitch and zoom are used; the canvas size comes from the painter.
  TwinCamera _camera = const TwinCamera(canvasSize: Size.zero);
  double _zoomAtGestureStart = 1;

  // Double-tap detection works on raw pointer events: a double-tap recognizer would lose the
  // gesture arena to the scale recognizer on touch and with a mouse.
  static const Duration _doubleTapWindow = Duration(milliseconds: 300);
  static const double _tapSlopPixels = 18;
  final Map<int, Offset> _pointerDownPositions = {};
  final Set<int> _movedPointers = {};
  Timer? _doubleTapTimer;
  Offset? _firstTapPosition;

  @override
  void dispose() {
    _doubleTapTimer?.cancel();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointerDownPositions.isNotEmpty) {
      // A second finger: this is a pinch, not a tap.
      _movedPointers.addAll(_pointerDownPositions.keys);
      _movedPointers.add(event.pointer);
    }
    _pointerDownPositions[event.pointer] = event.position;
  }

  void _onPointerMove(PointerMoveEvent event) {
    final start = _pointerDownPositions[event.pointer];
    if (start != null && (event.position - start).distance > _tapSlopPixels) {
      _movedPointers.add(event.pointer);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointerDownPositions.remove(event.pointer);
    _movedPointers.remove(event.pointer);
  }

  void _onPointerUp(PointerUpEvent event) {
    final wasTap =
        _pointerDownPositions.remove(event.pointer) != null &&
        !_movedPointers.remove(event.pointer);
    if (!wasTap) return;
    final first = _firstTapPosition;
    if (_doubleTapTimer?.isActive == true &&
        first != null &&
        (event.position - first).distance <= _tapSlopPixels * 3) {
      _doubleTapTimer!.cancel();
      _firstTapPosition = null;
      _resetView();
      return;
    }
    _firstTapPosition = event.position;
    _doubleTapTimer?.cancel();
    _doubleTapTimer = Timer(_doubleTapWindow, () => _firstTapPosition = null);
  }

  void _onScaleStart(ScaleStartDetails details) {
    _zoomAtGestureStart = _camera.zoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      // Dragging right swings the view right, so the camera moves left.
      _camera = _camera.orbitedBy(
        deltaYawDegrees: -details.focalPointDelta.dx * _degreesPerPixelYaw,
        deltaPitchDegrees: details.focalPointDelta.dy * _degreesPerPixelPitch,
      );
      if (details.pointerCount >= 2) {
        _camera = _camera.withZoom(_zoomAtGestureStart * details.scale);
      }
    });
  }

  void _resetView() =>
      setState(() => _camera = const TwinCamera(canvasSize: Size.zero));

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: GestureDetector(
        key: const ValueKey('twin-view'),
        behavior: HitTestBehavior.opaque,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              size: Size.infinite,
              painter: TwinPainter(
                cartPositionNormalized: widget.cartPositionNormalized,
                rodAngleDegrees: widget.rodAngleDegrees,
                targetCartPositionNormalized:
                    widget.targetCartPositionNormalized,
                isDimmed: widget.isDimmed,
                yawDegrees: _camera.yawDegrees,
                pitchDegrees: _camera.pitchDegrees,
                zoom: _camera.zoom,
              ),
            ),
            Positioned(
              left: 8,
              bottom: 6,
              child: Text(
                'Sürükle: döndür · Sıkıştır: yakınlaştır · Çift dokun: sıfırla',
                style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
