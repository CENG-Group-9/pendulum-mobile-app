import 'package:material_ui/material_ui.dart';

import '../app/pendulum_session.dart';
import '../control/target_logic.dart';
import '../protocol/physical_constants.dart';
import 'control_panel.dart';

const String tiltUnavailableText =
    'Tilt sensor not available — use the buttons';

/// Main control: switch, "Set level" button and a live bar of phone roll and the target it maps to.
class TiltCard extends StatelessWidget {
  const TiltCard({super.key, required this.session});

  final PendulumSession session;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final status = session.tiltSensorStatus;
    final isAvailable = status == TiltSensorStatus.available;
    final isOn = session.tiltEnabled;
    final rollDegrees = session.tiltRollDegrees;
    final targetNormalized = session.tiltTargetNormalized;

    final String detailText;
    if (status == TiltSensorStatus.unavailable) {
      detailText = tiltUnavailableText;
    } else if (!isAvailable ||
        rollDegrees == null ||
        targetNormalized == null) {
      detailText = 'Checking tilt sensor...';
    } else {
      detailText =
          'Roll ${_signed(rollDegrees, 1)}°  →  Target ${_signed(targetNormalized, 2)}';
    }

    return Container(
      key: const ValueKey('tilt-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
      decoration: BoxDecoration(
        color: isOn ? colors.primaryContainer : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: isOn ? Border.all(color: colors.primary, width: 2) : null,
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
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              SizedBox(
                width: 112,
                child: ControlButton(
                  label: 'Set level',
                  style: ControlButtonStyle.tonal,
                  fontSize: 15,
                  blockedReason: session.blockedReason(ControlAction.setLevel),
                  onBlockedTap: (reason) =>
                      session.reportBlocked('Set level', reason),
                  onPressed: session.setLevel,
                ),
              ),
              const SizedBox(width: 4),
              Switch(
                key: const ValueKey('tilt-switch'),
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
                    targetNormalized: targetNormalized,
                    isActive: isOn,
                    trackColor: colors.outlineVariant,
                    deadZoneColor: colors.outline.withValues(alpha: 0.35),
                    rollColor: colors.primary,
                    targetColor: Colors.amber.shade700,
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
            style: TextStyle(
              color: isAvailable ? colors.onSurface : colors.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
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
    required this.targetNormalized,
    required this.isActive,
    required this.trackColor,
    required this.deadZoneColor,
    required this.rollColor,
    required this.targetColor,
  });

  final double? rollDegrees;
  final double? targetNormalized;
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
    final target = targetNormalized;
    if (target != null) {
      final fraction = (target / targetLimitNormalized).clamp(-1.0, 1.0);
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
      oldDelegate.targetNormalized != targetNormalized ||
      oldDelegate.isActive != isActive ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.deadZoneColor != deadZoneColor ||
      oldDelegate.rollColor != rollColor ||
      oldDelegate.targetColor != targetColor;
}
