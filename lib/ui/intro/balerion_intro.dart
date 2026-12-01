import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'intro_painter.dart';
import 'intro_particles.dart';
import 'intro_scene.dart';

/// Shows the Balerion intro over [child] (the app) on every start. The app builds underneath;
/// when the intro ends it fades out and is removed from the tree.
/// With system animations disabled the intro is skipped entirely.
class BalerionIntroOverlay extends StatefulWidget {
  const BalerionIntroOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<BalerionIntroOverlay> createState() => _BalerionIntroOverlayState();
}

class _BalerionIntroOverlayState extends State<BalerionIntroOverlay> {
  bool _active = true;
  bool _checked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_checked) {
      _checked = true;
      if (MediaQuery.of(context).disableAnimations) _active = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_active)
          BalerionIntro(onFinished: () => setState(() => _active = false)),
      ],
    );
  }
}

/// The intro itself: a Ticker advances [IntroScene], which is the repaint Listenable of
/// [IntroPainter]; no setState per frame.
class BalerionIntro extends StatefulWidget {
  const BalerionIntro({super.key, required this.onFinished});

  /// Called once the fade-out has completed.
  final VoidCallback onFinished;

  @override
  State<BalerionIntro> createState() => _BalerionIntroState();
}

class _BalerionIntroState extends State<BalerionIntro>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const double _fadeSeconds = 0.4;
  static const SystemUiOverlayStyle _bars = SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: kIntroBackground,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  final IntroScene _scene = IntroScene();
  late final IntroPainter _painter = IntroPainter(_scene);
  Ticker? _ticker;
  double _now = 0;
  double _fadeStart = -1;
  bool _fading = false;
  bool _finished = false;

  // Sound cues would be scheduled on this clock (see intro.js CUES): ambience 0, wing kPass0, roar 1.5,
  // breath kFire0, ignite kIgnite, impact kSlam, wildfire kWild. This port has no audio.

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _skip();
    }
  }

  void _onTick(Duration elapsed) {
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (_fadeStart < 0) {
      _scene.step(_now);
      if (_now > kEnd) _skip();
    } else {
      final p = (_now - _fadeStart) / _fadeSeconds;
      if (p >= 1) {
        _scene.setFade(0);
        _ticker?.stop();
        if (!_finished) {
          _finished = true;
          widget.onFinished();
        }
      } else {
        _scene.setFade(1 - p);
      }
    }
  }

  /// Ends the intro (at the end of the timeline, or when the app is sent to the background).
  void _skip() {
    if (_fading || !mounted) return;
    setState(() => _fading = true);
    _fadeStart = _now;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _bars,
      // nothing skips the intro: it blocks touches to the app underneath until it has faded out
      child: AbsorbPointer(
        absorbing: !_fading,
        child: LayoutBuilder(
          // The scene is configured (art painted once) before the clock starts, so the first
          // frame already shows the night sky: nothing flashes before it.
          builder: (context, constraints) {
            _scene.configure(constraints.biggest);
            _ticker ??= createTicker(_onTick)..start();
            return RepaintBoundary(
              child: CustomPaint(painter: _painter, size: Size.infinite),
            );
          },
        ),
      ),
    );
  }
}
