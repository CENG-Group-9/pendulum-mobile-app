import 'package:material_ui/material_ui.dart';

import '../app/command_feedback.dart';

/// Reason for a rejected command (`ack.reason` from the firmware), without a prefix.
String? rejectionReasonText(String? reason) {
  switch (reason) {
    case 'rod_not_upright':
      return 'rod not upright';
    case 'not_stabilizing':
      return 'switch to balancing first (Hold upright or Swing-up)';
    case 'not_idle':
      return 'press Stop first to go idle';
    case null:
      return null;
    default:
      return reason;
  }
}

const String emergencyStopUnconfirmedText =
    'Emergency stop sent, device does not confirm — check the rig';

/// One line under the twin: what was sent last and what the ESP32 answered.
class CommandStatusLine extends StatelessWidget {
  const CommandStatusLine({super.key, required this.feedback});

  final CommandFeedback? feedback;

  static const double _fontSize = 14;
  static const double _lineHeightFactor = 1.3;
  static const StrutStyle _strut = StrutStyle(
    fontSize: _fontSize,
    height: _lineHeightFactor,
    forceStrutHeight: true,
  );

  @override
  Widget build(BuildContext context) {
    final current = feedback;
    final colors = Theme.of(context).colorScheme;
    String text;
    Color color;
    String? trailing;
    switch (current?.status) {
      case null:
        text = 'No command sent yet';
        color = colors.onSurfaceVariant;
      case CommandFeedbackStatus.sent:
        text = 'Sent: ${current!.label}';
        color = colors.onSurface;
      case CommandFeedbackStatus.unconfirmed:
        text = current!.label == emergencyStopLabel
            ? emergencyStopUnconfirmedText
            : 'Sent: ${current.label} (no confirmation)';
        color = current.label == emergencyStopLabel
            ? Colors.red.shade700
            : colors.onSurfaceVariant;
      case CommandFeedbackStatus.accepted:
        text = '✓ Accepted';
        color = Colors.green.shade700;
        trailing = current!.label;
      case CommandFeedbackStatus.rejected:
        final reason = rejectionReasonText(current!.message);
        text = reason == null ? '✗ Rejected' : '✗ Rejected: $reason';
        color = Colors.red.shade700;
        trailing = current.label;
      case CommandFeedbackStatus.blocked:
        text = current!.message ?? 'Not available right now';
        color = Colors.orange.shade800;
    }
    // Fixed height for two lines at the current text scale, whatever the message, so the
    // twin above never resizes.
    final lineHeight = MediaQuery.textScalerOf(context)
        .scale(_fontSize * _lineHeightFactor);
    return Container(
      key: const ValueKey('command-status-line'),
      width: double.infinity,
      height: 2 * lineHeight + 12,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              strutStyle: _strut,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: _fontSize,
                height: _lineHeightFactor,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            Text(
              trailing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: _fontSize,
                height: _lineHeightFactor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
