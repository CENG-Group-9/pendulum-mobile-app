import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';

import '../app/pendulum_session.dart';
import '../control/target_logic.dart';
import '../protocol/physical_constants.dart';
import 'control_panel.dart';

const String tiltUnavailableText =
    'Tilt sensor not available — use the buttons';

/// Main control: switch, "Set level" button and a live bar of phone roll and the target it maps to.
class TiltCard extends StatelessWidget {
  const TiltCard({super.key, required this.session, this.compact = false});

  final PendulumSession session;

  /// One row (switch, Set level, short text) for the landscape layout.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final site = BalerionColors.of(context);
    final status = session.tiltSensorStatus;
    final isAvailable = status == TiltSensorStatus.available;
    final isOn = session.tiltEnabled;
    final rollDegrees = session.tiltRollDegrees;
    // In idle the roll sets a drive speed, otherwise a target position.
    final isDrive = session.usesDirectDrive;
    final targetMeters = session.tiltTargetMeters;
    final driveVelocity = session.tiltDriveVelocityMetersPerSecond;
    final outputValue = isDrive ? driveVelocity : targetMeters;
    final outputFraction = isDrive
        ? (driveVelocity == null
              ? null
              : driveVelocity / session.driveSpeedMetersPerSecond)
        : (targetMeters == null ? null : targetMeters / targetLimitMeters);

    final String detailText;
    if (status == TiltSensorStatus.unavailable) {
      detailText = tiltUnavailableText;
    } else if (!isAvailable || rollDegrees == null || outputValue == null) {
      detailText = 'Checking tilt sensor...';
    } else if (isDrive) {
      detailText =
          'Roll ${_signed(rollDegrees, 1)}°  →  Speed ${_signed(outputValue, 2)} m/s';
    } else {
      detailText =
          'Roll ${_signed(rollDegrees, 1)}°  →  Target ${_signed(outputValue, 3)} m';
    }

    if (compact) {
      return Container(
        key: const ValueKey('tilt-card'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
        decoration: site.card(
          borderColor: isOn ? site.purple.withValues(alpha: 0.7) : null,
        ),
        child: Row(
          children: [
            _GradientSwitch(
              value: isOn,
              onChanged: isAvailable ? session.setTiltControl : null,
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: 92,
              child: ControlButton(
                label: 'Set level',
                style: ControlButtonStyle.normal,
                fontSize: 14,
                height: 44,
                blockedReason: session.blockedReason(ControlAction.setLevel),
                onBlockedTap: (reason) =>
                    session.reportBlocked('Set level', reason),
                onPressed: session.setLevel,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  detailText,
                  key: const ValueKey('tilt-detail'),
                  maxLines: 1,
                  softWrap: false,
                  style: _detailStyle(isAvailable ? site.text : colors.error),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('tilt-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
      decoration: site.card(
        borderColor: isOn ? site.purple.withValues(alpha: 0.7) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tilt control',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              SizedBox(
                width: 112,
                child: ControlButton(
                  label: 'Set level',
                  style: ControlButtonStyle.normal,
                  fontSize: 15,
                  blockedReason: session.blockedReason(ControlAction.setLevel),
                  onBlockedTap: (reason) =>
                      session.reportBlocked('Set level', reason),
                  onPressed: session.setLevel,
                ),
              ),
              const SizedBox(width: 4),
              _GradientSwitch(
                value: isOn,
                onChanged: isAvailable ? session.setTiltControl : null,
              ),
            ],
          ),
          if (status != TiltSensorStatus.unavailable)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: SizedBox(
                height: 26,
                width: double.infinity,
                child: CustomPaint(
                  key: const ValueKey('tilt-bar'),
                  painter: TiltBarPainter(
                    rollDegrees: rollDegrees,
                    targetFraction: outputFraction,
                    isActive: isOn,
                    trackColor: site.line,
                    deadZoneColor: site.muted.withValues(alpha: 0.35),
                    rollColor: site.blue,
                    targetColor: site.red,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            detailText,
            key: const ValueKey('tilt-detail'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _detailStyle(isAvailable ? site.text : colors.error),
          ),
        ],
      ),
    );
  }
}

TextStyle _detailStyle(Color color) => TextStyle(
  fontFamily: displayFont,
  fontSize: 14,
  fontWeight: FontWeight.w600,
  color: color,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// The tilt switch; when on, its track is the site's red > purple > blue gradient.
class _GradientSwitch extends StatelessWidget {
  const _GradientSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final site = BalerionColors.of(context);
    return SizedBox(
      height: 44,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: value ? site.gradient : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Switch(
            key: const ValueKey('tilt-switch'),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            value: value,
            onChanged: onChanged,
            trackColor: value
                ? const WidgetStatePropertyAll(Colors.transparent)
                : null,
            trackOutlineColor: value
                ? const WidgetStatePropertyAll(Colors.transparent)
                : null,
          ),
        ),
      ),
    );
  }
}

String _signed(double value, int digits) =>
    '${value >= 0 ? '+' : '-'}${value.abs().toStringAsFixed(digits)}';

/// Two thin tracks: phone roll (dead zone shaded) on top, the mapped target below.
class TiltBarPainter extends CustomPainter {
  TiltBarPainter({
    required this.rollDegrees,
    required this.targetFraction,
    required this.isActive,
    required this.trackColor,
    required this.deadZoneColor,
    required this.rollColor,
    required this.targetColor,
  });

  final double? rollDegrees;

  /// Position of the output marker on its track, -1 (full left) to 1 (full right).
  final double? targetFraction;
  final bool isActive;
  final Color trackColor;
  final Color deadZoneColor;
  final Color rollColor;
  final Color targetColor;

  @override
  void paint(Canvas canvas, Size size) {
    const trackHeight = 8.0;
    const markerRadius = 6.0;
    final left = markerRadius;
    final width = size.width - 2 * markerRadius;
    final centerX = left + width / 2;
    final rollRowY = size.height * 0.28;
    final targetRowY = size.height * 0.78;

    double xFromFraction(double fraction) => centerX + fraction * width / 2;

    final trackPaint = Paint()..color = trackColor;
    final deadZonePaint = Paint()..color = deadZoneColor;
    final deadFraction = tiltDeadZoneDegrees / tiltFullScaleDegrees;
    for (final rowY in [rollRowY, targetRowY]) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          rowY - trackHeight / 2,
          left + width,
          rowY + trackHeight / 2,
          const Radius.circular(4),
        ),
        trackPaint,
      );
    }
    // Dead zone: the roll range that keeps the target at zero.
    canvas.drawRect(
      Rect.fromLTRB(
        xFromFraction(-deadFraction),
        rollRowY - trackHeight / 2,
        xFromFraction(deadFraction),
        rollRowY + trackHeight / 2,
      ),
      deadZonePaint,
    );
    canvas.drawLine(
      Offset(centerX, 0),
      Offset(centerX, size.height),
      Paint()
        ..color = deadZoneColor
        ..strokeWidth = 1.5,
    );

    final roll = rollDegrees;
    if (roll != null) {
      final fraction = (roll / tiltFullScaleDegrees).clamp(-1.0, 1.0);
      canvas.drawCircle(
        Offset(xFromFraction(fraction), rollRowY),
        markerRadius,
        Paint()
          ..color = isActive ? rollColor : rollColor.withValues(alpha: 0.5),
      );
    }
    final target = targetFraction;
    if (target != null) {
      final fraction = target.clamp(-1.0, 1.0);
      canvas.drawCircle(
        Offset(xFromFraction(fraction), targetRowY),
        markerRadius,
        Paint()
          ..color = isActive ? targetColor : targetColor.withValues(alpha: 0.5),
      );
    }
  }

  @override
  bool shouldRepaint(TiltBarPainter oldDelegate) =>
      oldDelegate.rollDegrees != rollDegrees ||
      oldDelegate.targetFraction != targetFraction ||
      oldDelegate.isActive != isActive ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.deadZoneColor != deadZoneColor ||
      oldDelegate.rollColor != rollColor ||
      oldDelegate.targetColor != targetColor;
}
