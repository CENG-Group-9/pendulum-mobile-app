import 'package:material_ui/material_ui.dart';

import '../app/command_feedback.dart';

/// Turkish reason for a rejected command (`ack.reason` from the firmware), without a prefix.
String? rejectionReasonText(String? reason) {
  switch (reason) {
    case 'rod_not_upright':
      return 'çubuk dik değil';
    case 'not_stabilizing':
      return 'önce dengeye geçin (Dik tut veya Swing-up)';
    case 'not_idle':
      return 'önce Durdur ile boşta konuma geçin';
    case null:
      return null;
    default:
      return reason;
  }
}

/// One line under the twin: what was sent last and what the ESP32 answered.
class CommandStatusLine extends StatelessWidget {
  const CommandStatusLine({super.key, required this.feedback});

  final CommandFeedback? feedback;

  @override
  Widget build(BuildContext context) {
    final current = feedback;
    final colors = Theme.of(context).colorScheme;
    String text;
    Color color;
    String? trailing;
    switch (current?.status) {
      case null:
        text = 'Henüz komut gönderilmedi';
        color = colors.onSurfaceVariant;
      case CommandFeedbackStatus.sent:
        text = 'Gönderildi: ${current!.label}';
        color = colors.onSurface;
      case CommandFeedbackStatus.accepted:
        text = '✓ Kabul edildi';
        color = Colors.green.shade700;
        trailing = current!.label;
      case CommandFeedbackStatus.rejected:
        final reason = rejectionReasonText(current!.message);
        text = reason == null ? '✗ Reddedildi' : '✗ Reddedildi: $reason';
        color = Colors.red.shade700;
        trailing = current.label;
      case CommandFeedbackStatus.blocked:
        text = current!.message ?? 'Şu an kullanılamaz';
        color = Colors.orange.shade800;
    }
    return Container(
      key: const ValueKey('command-status-line'),
      width: double.infinity,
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            Text(trailing, style: TextStyle(color: colors.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}
