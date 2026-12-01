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
    final gap = compact ? 3.0 : 8.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DriveSpeedSelector(session: session),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: _holdButton('Left', Icons.arrow_back, HoldDirection.left),
            ),
            SizedBox(width: gap),
            Expanded(
              child: ControlButton(
                label: 'Center',
                style: ControlButtonStyle.tonal,
                fontSize: 18,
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
                height: _buttonHeight,
                style: ControlButtonStyle.outlined,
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
      style: ControlButtonStyle.tonal,
      fontSize: 18,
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
  const DriveSpeedSelector({super.key, required this.session});

  final PendulumSession session;

  @override
  Widget build(BuildContext context) {
    final isEnabled = session.usesDirectDrive;
    return Row(
      children: [
        const Flexible(
          child: Text(
            'Speed (m/s)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: SegmentedButton<double>(
              key: const ValueKey('drive-speed'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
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
      style: ControlButtonStyle.danger,
      height: height,
      heavyHaptic: true,
      onPressed: session.emergencyStop,
    );
  }
}

enum ControlButtonStyle { filled, tonal, outlined, danger }

/// A button with a visible pressed state (darker, slightly smaller, ripple), haptic feedback,
/// an active look for the current mode, and a greyed look that still explains itself when tapped.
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
    this.style = ControlButtonStyle.filled,
    this.isActive = false,
    this.heavyHaptic = false,
    this.height = 48,
    this.fontSize = 16,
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
    final colors = Theme.of(context).colorScheme;
    final site = BalerionColors.of(context);
    final isBlocked = widget.blockedReason != null;

    Color background;
    Color foreground;
    BorderSide? border;
    switch (widget.style) {
      case ControlButtonStyle.filled:
        background = colors.primaryContainer;
        foreground = colors.onPrimaryContainer;
      case ControlButtonStyle.tonal:
        background = colors.secondaryContainer;
        foreground = colors.onSecondaryContainer;
      case ControlButtonStyle.outlined:
        background = colors.surface;
        foreground = colors.primary;
        border = BorderSide(color: colors.outline);
      case ControlButtonStyle.danger:
        background = site.neon ? SiteDark.red : Colors.red.shade700;
        foreground = Colors.white;
    }
    if (widget.isActive && widget.style != ControlButtonStyle.danger) {
      // Current mode: strong fill, a check mark and a ring.
      background = colors.primary;
      foreground = colors.onPrimary;
      border = BorderSide(
        color: site.neon ? Colors.white : colors.onSurface,
        width: site.neon ? 1.5 : 3,
      );
    }
    // In the dark theme the stop button and the active mode glow, like the site's neon.
    final glow = isBlocked
        ? const <BoxShadow>[]
        : widget.style == ControlButtonStyle.danger
        ? site.glow(site.red, blur: 24, alpha: 0.55)
        : widget.isActive
        ? site.glow(site.purple, blur: 18, alpha: 0.5)
        : const <BoxShadow>[];
    if (isBlocked) {
      background = colors.onSurface.withValues(alpha: 0.08);
      foreground = colors.onSurface.withValues(alpha: 0.38);
      border = null;
    }
    if (_isPressed) {
      background = Color.alphaBlend(
        Colors.black.withValues(alpha: 0.22),
        background,
      );
    }

    final textStyle = TextStyle(
      fontSize: widget.style == ControlButtonStyle.danger
          ? 24
          : widget.fontSize,
      fontWeight: widget.style == ControlButtonStyle.danger || widget.isActive
          ? FontWeight.bold
          : FontWeight.w600,
      letterSpacing: widget.style == ControlButtonStyle.danger ? 1.5 : null,
      color: foreground,
    );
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
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: glow,
          ),
          child: Material(
            color: background,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: border ?? BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: Listener(
              onPointerDown: _handlePointerDown,
              onPointerUp: _handlePointerEnd,
              onPointerCancel: _handlePointerEnd,
              child: InkWell(
                onTap: _handleTap,
                child: SizedBox(
                  height: widget.height,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.isActive &&
                              widget.style != ControlButtonStyle.danger) ...[
                            Icon(
                              Icons.check_circle,
                              size: widget.fontSize + 2,
                              color: foreground,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (widget.icon != null) ...[
                            Icon(widget.icon, color: foreground),
                            const SizedBox(width: 8),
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
    );
  }
}
