import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';

import '../app/command_feedback.dart';
import '../app/pendulum_session.dart';
import '../control/target_logic.dart';
import '../protocol/protocol.dart';

/// Fallback and mode buttons that drive the pendulum through [PendulumSession].
class ControlPanel extends StatelessWidget {
  const ControlPanel({
    super.key,
    required this.session,
    this.includeEmergencyStop = true,
    this.compact = false,
  });

  final PendulumSession session;

  /// Shorter button rows (44 px) and a tighter selector, for the landscape layout.
  final bool compact;

  /// False when the page shows [EmergencyStopButton] itself, pinned outside a scroll area.
  final bool includeEmergencyStop;

  @override
  Widget build(BuildContext context) {
    final mode = session.isLinkConnected ? session.telemetry?.mode : null;
    final gap = compact ? 3.0 : Space.x2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DriveSpeedSelector(session: session, compact: compact),
        SizedBox(height: compact ? 3.0 : 4.0),
        Row(
          children: [
            Expanded(
              child: _holdButton('Left', Icons.arrow_back, HoldDirection.left),
            ),
            SizedBox(width: gap),
            Expanded(
              child: ControlButton(
                label: 'Center',
                icon: Icons.adjust,
                style: ControlButtonStyle.center,
                height: _buttonHeight,
                blockedReason: session.blockedReason(
                  ControlAction.centerTarget,
                ),
                onBlockedTap: (reason) =>
                    session.reportBlocked('Center', reason),
                onPressed: session.centerTarget,
              ),
            ),
            SizedBox(width: gap),
            Expanded(
              child: _holdButton(
                'Right',
                Icons.arrow_forward,
                HoldDirection.right,
              ),
            ),
          ],
        ),
        SizedBox(height: gap),
        Row(
          children: [
            Expanded(
              child: ControlButton(
                label: 'Hold upright',
                icon: Icons.vertical_align_center,
                style: ControlButtonStyle.primary,
                height: _buttonHeight,
                isActive: session.isHoldingUpright,
                blockedReason: session.blockedReason(ControlAction.holdUpright),
                onBlockedTap: (reason) =>
                    session.reportBlocked('Hold upright', reason),
                onPressed: session.holdUpright,
              ),
            ),
            SizedBox(width: gap),
            Expanded(
              child: ControlButton(
                label: 'Swing-up',
                icon: Icons.sync,
                style: ControlButtonStyle.swing,
                height: _buttonHeight,
                isActive: mode == PendulumMode.swingUp,
                blockedReason: session.blockedReason(ControlAction.swingUp),
                onBlockedTap: (reason) =>
                    session.reportBlocked('Swing-up', reason),
                onPressed: session.swingUp,
              ),
            ),
            SizedBox(width: gap),
            Expanded(
              child: ControlButton(
                label: 'Stop',
                icon: Icons.pause_circle_outline,
                height: _buttonHeight,
                style: ControlButtonStyle.stop,
                blockedReason: session.blockedReason(ControlAction.stop),
                onBlockedTap: (reason) => session.reportBlocked('Stop', reason),
                onPressed: session.stop,
              ),
            ),
          ],
        ),
        if (includeEmergencyStop) ...[
          SizedBox(height: gap),
          EmergencyStopButton(session: session),
        ],
      ],
    );
  }

  double get _buttonHeight => compact ? 44 : 48;

  Widget _holdButton(String label, IconData icon, HoldDirection direction) {
    return ControlButton(
      label: label,
      icon: icon,
      style: ControlButtonStyle.move,
      height: _buttonHeight,
      isActive: session.holdDirection == direction,
      blockedReason: session.blockedReason(ControlAction.holdMove),
      onBlockedTap: (reason) => session.reportBlocked(label, reason),
      onPressed: () => session.startHold(direction),
      onReleased: session.stopHold,
    );
  }
}

/// Speed of the direct drive in idle (Left / Right and full tilt); always shown so the layout
/// does not jump when the mode changes, and only usable while the belt is driven directly.
class DriveSpeedSelector extends StatelessWidget {
  const DriveSpeedSelector({
    super.key,
    required this.session,
    this.compact = false,
  });

  final PendulumSession session;

  /// A 36 px tall selector, for the landscape layout.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final site = BalerionColors.of(context);
    final isEnabled = session.usesDirectDrive;
    return Row(
      children: [
        Flexible(
          child: Text(
            'Speed (m/s)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: displayFont,
              fontWeight: FontWeight.w600,
              fontSize: 12,
              letterSpacing: 0.6,
              color: site.muted,
            ),
          ),
        ),
        const SizedBox(width: Space.x2),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: SegmentedButton<double>(
              key: const ValueKey('drive-speed'),
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                minimumSize: WidgetStatePropertyAll(
                  Size(44, compact ? 36 : 44),
                ),
              ),
              segments: [
                for (final speed in driveSpeedChoicesMetersPerSecond)
                  ButtonSegment(
                    value: speed,
                    label: Text(speed.toStringAsFixed(1)),
                  ),
              ],
              selected: {session.driveSpeedMetersPerSecond},
              onSelectionChanged: isEnabled
                  ? (selection) => session.setDriveSpeed(selection.first)
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// The big red button; never blocked.
class EmergencyStopButton extends StatelessWidget {
  const EmergencyStopButton({
    super.key,
    required this.session,
    this.height = 64,
  });

  final PendulumSession session;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ControlButton(
      label: emergencyStopLabel,
      icon: Icons.warning_amber_rounded,
      style: ControlButtonStyle.danger,
      height: height,
      heavyHaptic: true,
      onPressed: session.emergencyStop,
    );
  }
}

/// Colour role of a button. `primary` is the site's gradient button (red > purple > blue),
/// `swing` its purple > blue sibling, `move` (blue) and `center` (purple) are tinted, `stop` is a
/// neutral button with red text, `normal` is the site's plain `.btn`, `danger` is solid red.
enum ControlButtonStyle { primary, swing, move, center, stop, normal, danger }

/// A button with a visible pressed state (stronger fill and glow, slightly smaller, ripple),
/// haptic feedback, an active look for the current mode, and a desaturated look that still
/// explains itself when tapped.
///
/// With [onReleased] it is a hold button: [onPressed] runs on finger down, [onReleased] on finger up.
class ControlButton extends StatefulWidget {
  const ControlButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.onReleased,
    this.onBlockedTap,
    this.blockedReason,
    this.icon,
    this.style = ControlButtonStyle.normal,
    this.isActive = false,
    this.heavyHaptic = false,
    this.height = 48,
    this.fontSize = 15,
  });

  final String label;
  final VoidCallback onPressed;
  final VoidCallback? onReleased;

  /// Called with [blockedReason] when the button is tapped while blocked.
  final void Function(String reason)? onBlockedTap;

  /// Non-null means the button is currently not usable; it is shown greyed, not removed.
  final String? blockedReason;
  final IconData? icon;
  final ControlButtonStyle style;
  final bool isActive;
  final bool heavyHaptic;
  final double height;
  final double fontSize;

  /// Scale while the finger is down.
  static const double pressedScale = 0.94;

  @override
  State<ControlButton> createState() => _ControlButtonState();
}

class _ControlButtonState extends State<ControlButton> {
  bool _isPressed = false;
  bool _pressStartedBlocked = false;

  bool get _isHold => widget.onReleased != null;

  void _haptic() {
    final feedback = widget.heavyHaptic
        ? HapticFeedback.heavyImpact()
        : HapticFeedback.lightImpact();
    // Devices or tests without a vibration channel just ignore it.
    unawaited(feedback.catchError((Object _) {}));
  }

  void _handlePointerDown(PointerDownEvent event) {
    setState(() => _isPressed = true);
    final reason = widget.blockedReason;
    _pressStartedBlocked = reason != null;
    if (reason != null) {
      widget.onBlockedTap?.call(reason);
      return;
    }
    _haptic();
    if (_isHold) widget.onPressed();
  }

  void _handlePointerEnd(PointerEvent event) {
    if (_isPressed) setState(() => _isPressed = false);
    if (_isHold && !_pressStartedBlocked) widget.onReleased?.call();
    _pressStartedBlocked = false;
  }

  /// Tap completed on the button (not for hold buttons, which act on finger down).
  void _handleTap() {
    if (!_isHold && widget.blockedReason == null) widget.onPressed();
  }

  @override
  void dispose() {
    // A hold button that disappears while pressed must not leave the target moving.
    if (_isPressed && _isHold && !_pressStartedBlocked) {
      widget.onReleased?.call();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final site = BalerionColors.of(context);
    final isBlocked = widget.blockedReason != null;
    final style = widget.style;
    final isDanger = style == ControlButtonStyle.danger;
    final lit = !isBlocked && (_isPressed || widget.isActive);

    Color? fill;
    Gradient? gradient;
    Color foreground;
    Color borderColor = site.line;
    double borderWidth = 1;
    List<BoxShadow> glow = const [];

    if (isBlocked) {
      // Desaturated: muted text, line border, no glow.
      fill = scheme.onSurface.withValues(alpha: 0.05);
      foreground = site.muted.withValues(alpha: 0.7);
    } else {
      switch (style) {
        case ControlButtonStyle.primary:
        case ControlButtonStyle.swing:
          final isPrimary = style == ControlButtonStyle.primary;
          final colors = isPrimary
              ? [site.red, site.purple, site.blue]
              : [site.purple, site.blue];
          final darken = Colors.black.withValues(
            alpha: _isPressed ? 0.25 : 0.0,
          );
          gradient = LinearGradient(
            colors: [for (final c in colors) Color.alphaBlend(darken, c)],
            stops: isPrimary ? const [0.08, 0.5, 0.92] : null,
          );
          foreground = Colors.white;
          borderColor = Colors.transparent;
          if (site.neon) {
            glow = [
              BoxShadow(
                color: site.purple.withValues(
                  alpha: widget.isActive ? 0.95 : 0.8,
                ),
                blurRadius: 28,
                offset: const Offset(0, 8),
                spreadRadius: -10,
              ),
              if (widget.isActive)
                BoxShadow(
                  color: site.purple.withValues(alpha: 0.9),
                  blurRadius: 20,
                  spreadRadius: 1,
                ),
            ];
          }
          if (widget.isActive) {
            borderColor = site.neon ? Colors.white : site.text;
            borderWidth = site.neon ? 1.5 : 2.5;
          }
        case ControlButtonStyle.move:
        case ControlButtonStyle.center:
          final accent = style == ControlButtonStyle.move
              ? site.blue
              : site.purple;
          fill = accent.withValues(alpha: lit ? 0.38 : 0.15);
          foreground = site.neon
              ? Color.alphaBlend(Colors.white.withValues(alpha: 0.2), accent)
              : accent;
          borderColor = accent.withValues(alpha: lit ? 1 : 0.7);
          borderWidth = lit ? 1.5 : 1;
          if (lit) glow = site.glow(accent, blur: 20, alpha: 0.6);
        case ControlButtonStyle.stop:
          fill = site.surface;
          foreground = site.neon ? site.bad : site.red;
          if (_isPressed) {
            borderColor = site.red;
            borderWidth = 1.5;
            fill = site.red.withValues(alpha: 0.14);
          }
        case ControlButtonStyle.normal:
          fill = site.surface;
          foreground = site.text;
          if (_isPressed) {
            fill = Color.alphaBlend(site.text.withValues(alpha: 0.1), fill);
          }
        case ControlButtonStyle.danger:
          fill = site.red;
          foreground = Colors.white;
          borderColor = Colors.transparent;
          if (_isPressed) {
            fill = Color.alphaBlend(Colors.black.withValues(alpha: 0.22), fill);
          }
          glow = site.glow(site.red, blur: 28, alpha: 0.7);
      }
    }

    final textStyle = TextStyle(
      fontFamily: displayFont,
      fontSize: isDanger ? 22 : widget.fontSize,
      fontWeight: isDanger || widget.isActive
          ? FontWeight.w700
          : FontWeight.w600,
      letterSpacing: isDanger ? 1.5 : 0.3,
      color: foreground,
    );
    final radius = BorderRadius.circular(12);
    final showCheck = widget.isActive && !isDanger && !isBlocked;
    final iconSize = widget.fontSize + 5;
    return Semantics(
      button: true,
      selected: widget.isActive,
      enabled: !isBlocked,
      label: widget.label,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: _isPressed ? ControlButton.pressedScale : 1,
        duration: const Duration(milliseconds: 80),
        child: DecoratedBox(
          key: const ValueKey('control-surface'),
          decoration: BoxDecoration(
            color: fill,
            gradient: gradient,
            borderRadius: radius,
            border: Border.all(color: borderColor, width: borderWidth),
            boxShadow: glow,
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: Listener(
              onPointerDown: _handlePointerDown,
              onPointerUp: _handlePointerEnd,
              onPointerCancel: _handlePointerEnd,
              child: InkWell(
                onTap: _handleTap,
                borderRadius: radius,
                child: SizedBox(
                  height: widget.height,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showCheck) ...[
                              Icon(
                                Icons.check_circle,
                                size: iconSize,
                                color: foreground,
                              ),
                              const SizedBox(width: 6),
                            ] else if (widget.icon != null) ...[
                              Icon(
                                widget.icon,
                                size: iconSize,
                                color: foreground,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Text(widget.label, style: textStyle),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
