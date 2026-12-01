import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../app/pendulum_session.dart';
import '../protocol/protocol.dart';
import 'command_status_line.dart';
import 'control_panel.dart';
import 'status_bar.dart';
import 'tilt_card.dart';
import 'twin_painter.dart';
import 'twin_view.dart';

/// The twin never gets smaller than this; the page scrolls instead.
const double minTwinHeight = 120;

/// Share of the width (percent) the twin takes in landscape.
const int landscapeTwinFlex = 58;

String? emergencyBannerText(EmergencyStopState state, bool isConnected) {
  switch (state) {
    case EmergencyStopState.none:
      return null;
    case EmergencyStopState.pending:
      return isConnected
          ? 'Sending emergency stop...'
          : 'Emergency stop not sent: not connected, will be sent when connected';
    case EmergencyStopState.acknowledged:
      return 'Emergency stop confirmed. Press Stop to continue.';
    case EmergencyStopState.failed:
      return 'No confirmation for the emergency stop! Stop the device physically.';
  }
}

Future<void> _systemOrientationSetter(List<DeviceOrientation> orientations) =>
    SystemChrome.setPreferredOrientations(orientations);

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.session, this.setOrientations});

  final PendulumSession session;

  /// Applies an orientation lock; defaults to [SystemChrome]. Tests inject a recorder.
  final OrientationSetter? setOrientations;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  PendulumSession get _session => widget.session;

  Orientation _reportedOrientation = Orientation.portrait;

  /// True while the rotate button holds a portrait or landscape lock (memory only).
  bool _orientationLocked = false;
  Orientation _currentOrientation = Orientation.portrait;

  void _applyOrientations(List<DeviceOrientation> orientations) {
    final setter = widget.setOrientations ?? _systemOrientationSetter;
    // Platforms that cannot lock the orientation (web) must not break the button.
    try {
      unawaited(setter(orientations).catchError((Object _) {}));
    } catch (_) {}
  }

  /// Rotates at once: portrait locks landscape, landscape locks portrait.
  void _rotate() {
    setState(() => _orientationLocked = true);
    _applyOrientations(
      _currentOrientation == Orientation.portrait
          ? landscapeOrientations
          : portraitOrientations,
    );
  }

  void _autoRotate() {
    setState(() => _orientationLocked = false);
    _applyOrientations(autoOrientations);
  }

  Widget _rotateButton() => RotateButton(
    locked: _orientationLocked,
    onRotate: _rotate,
    onAuto: _autoRotate,
  );

  /// Tells the session about a rotation after the frame, so the tilt restarts from the new orientation.
  void _reportOrientation(Orientation orientation) {
    if (orientation == _reportedOrientation) return;
    _reportedOrientation = orientation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _session.setScreenOrientation(orientation);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The layout follows the real size of the page, not the window metrics.
    return OrientationBuilder(
      builder: (context, orientation) {
        _reportOrientation(orientation);
        _currentOrientation = orientation;
        final isLandscape = orientation == Orientation.landscape;
        return ListenableBuilder(
          listenable: _session,
          builder: (context, _) {
            return Scaffold(
              appBar: isLandscape
                  ? null
                  : AppBar(
                      toolbarHeight: 56,
                      title: _appBarTitle(context),
                      actions: [
                        _rotateButton(),
                        const SizedBox(width: Space.x2),
                        const ThemeToggleButton(),
                        const SizedBox(width: Space.x3),
                      ],
                    ),
              body: SafeArea(
                child: Padding(
                  // Landscape is short: less vertical margin keeps everything on screen.
                  padding: isLandscape
                      ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                      : const EdgeInsets.all(8),
                  child: isLandscape
                      ? _buildLandscape(context)
                      : _buildPortrait(context),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _appBarTitle(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GradientTitle(
          'Balerion',
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            height: 1.1,
            letterSpacing: 1,
          ),
        ),
        Text(
          'Inverted Pendulum',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: bodyFont,
            fontSize: 12,
            height: 1.2,
            color: BalerionColors.of(context).muted,
          ),
        ),
      ],
    );
  }

  Widget _linkSelector({bool compact = false}) {
    final selector = SegmentedButton<LinkKind>(
      style: compact
          ? const ButtonStyle(
              visualDensity: VisualDensity.compact,
              minimumSize: WidgetStatePropertyAll(Size(44, 36)),
            )
          : null,
      segments: const [
        ButtonSegment(
          value: LinkKind.simulation,
          label: Text('Simulation'),
          icon: Icon(Icons.computer),
        ),
        ButtonSegment(
          value: LinkKind.esp32,
          label: Text('ESP32'),
          icon: Icon(Icons.wifi),
        ),
      ],
      selected: {_session.linkKind},
      onSelectionChanged: (selection) => _session.selectLink(selection.first),
    );
    // Landscape shares the row with two icon buttons: the selector shrinks to fit.
    return compact
        ? FittedBox(fit: BoxFit.scaleDown, child: selector)
        : SizedBox(width: double.infinity, child: selector);
  }

  Widget _twinPanel(BuildContext context) {
    final telemetry = _session.telemetry;
    final isLive = telemetry != null;
    final site = BalerionColors.of(context);
    final mode = telemetry?.mode;
    final chipColor = modeColor(site, mode);
    final chipText = telemetry == null
        ? 'NO DATA'
        : modeLabel(mode).toUpperCase();
    // A framed card: a thin purple > blue gradient border in the dark theme, the line in light.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: site.neon
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  site.purple.withValues(alpha: 0.7),
                  site.blue.withValues(alpha: 0.55),
                ],
              )
            : null,
        color: site.neon ? null : site.line,
        borderRadius: BorderRadius.circular(cardRadius),
        boxShadow: site.glow(site.purple, blur: 26, alpha: 0.22),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(cardRadius - 1),
            gradient: site.neon
                ? const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      TwinPainter.darkBackdropTopColor,
                      TwinPainter.darkBackdropBottomColor,
                    ],
                  )
                : null,
            color: site.neon ? null : site.surface,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(cardRadius - 1),
            child: Stack(
              fit: StackFit.expand,
              children: [
                TwinView(
                  cartPositionMeters: telemetry?.cartPositionMeters ?? 0,
                  rodAngleRadians: telemetry?.rodAngleRadians ?? math.pi,
                  targetCartPositionMeters: telemetry?.targetCartPositionMeters,
                  isDimmed: !isLive || telemetry.mode == PendulumMode.fault,
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: IgnorePointer(
                    child: Container(
                      key: const ValueKey('twin-mode-chip'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: chipColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: chipColor.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Text(
                        chipText,
                        style: TextStyle(
                          fontFamily: displayFont,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: chipColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The emergency banner (when there is one) and the EMERGENCY STOP button, pinned at the bottom.
  List<Widget> _emergencyArea({double buttonHeight = 64, double gap = 8}) {
    return [
      if (emergencyBannerText(
            _session.emergencyStopState,
            _session.isLinkConnected,
          )
          case final bannerText?) ...[
        SizedBox(height: gap),
        Container(
          key: const ValueKey('emergency-banner'),
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color:
                _session.emergencyStopState == EmergencyStopState.acknowledged
                ? (BalerionColors.of(context).neon
                      ? const Color(0xFF178A5A)
                      : Colors.green.shade700)
                : (BalerionColors.of(context).neon
                      ? const Color(0xFFC81E2E)
                      : Colors.red.shade700),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            bannerText,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
      SizedBox(height: gap),
      EmergencyStopButton(session: _session, height: buttonHeight),
    ];
  }

  Widget _statusLine({bool compact = false}) {
    return CommandStatusLine(
      feedback: _session.feedback,
      drivingVelocityMetersPerSecond: _session.drivingVelocityMetersPerSecond,
      driveJustStopped: _session.driveJustStopped,
      compact: compact,
    );
  }

  Widget _buildPortrait(BuildContext context) {
    final telemetry = _session.telemetry;
    return Column(
      children: [
        _linkSelector(),
        const SizedBox(height: 8),
        // Only this middle part scrolls; the banner and EMERGENCY STOP stay pinned below.
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // The twin takes whatever height the other parts leave over; the page
              // scrolls only when even the minimum twin height does not fit.
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        StatusBar(
                          connectionState: _session.connectionState,
                          telemetry: telemetry,
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: minTwinHeight,
                            ),
                            child: SizedBox(
                              width: double.infinity,
                              child: _twinPanel(context),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _statusLine(),
                        const SizedBox(height: 8),
                        TiltCard(session: _session),
                        const SizedBox(height: 8),
                        ControlPanel(
                          session: _session,
                          includeEmergencyStop: false,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        ..._emergencyArea(),
      ],
    );
  }

  /// Two panes: the twin on the left at full height, everything else in a column on the right.
  /// Only the middle of the right column scrolls; EMERGENCY STOP stays pinned at its bottom.
  Widget _buildLandscape(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: landscapeTwinFlex, child: _twinPanel(context)),
        const SizedBox(width: 8),
        Expanded(
          flex: 100 - landscapeTwinFlex,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: _linkSelector(compact: true)),
                          const SizedBox(width: 4),
                          _rotateButton(),
                          const SizedBox(width: 4),
                          const ThemeToggleButton(),
                        ],
                      ),
                      const SizedBox(height: 3),
                      StatusBar(
                        connectionState: _session.connectionState,
                        telemetry: _session.telemetry,
                        compact: true,
                      ),
                      const SizedBox(height: 3),
                      _statusLine(compact: true),
                      const SizedBox(height: 3),
                      TiltCard(session: _session, compact: true),
                      const SizedBox(height: 3),
                      ControlPanel(
                        session: _session,
                        includeEmergencyStop: false,
                        compact: true,
                      ),
                    ],
                  ),
                ),
              ),
              ..._emergencyArea(buttonHeight: 48, gap: 3),
            ],
          ),
        ),
      ],
    );
  }
}
