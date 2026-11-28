import 'package:material_ui/material_ui.dart';

import '../link/pendulum_link.dart';
import '../protocol/protocol.dart';

String connectionLabel(LinkConnectionState state) {
  switch (state) {
    case LinkConnectionState.disconnected:
      return 'Not connected';
    case LinkConnectionState.connecting:
      return 'Connecting...';
    case LinkConnectionState.connected:
      return 'Connected';
  }
}

String modeLabel(PendulumMode? mode) {
  switch (mode) {
    case null:
      return '-';
    case PendulumMode.idle:
      return 'Idle';
    case PendulumMode.swingUp:
      return 'Swing-up';
    case PendulumMode.stabilize:
      return 'Balancing';
    case PendulumMode.emergencyStop:
      return 'Emergency stop';
    case PendulumMode.fault:
      return 'Fault';
  }
}

/// Connection, mode, controller, fault and numeric telemetry.
class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.connectionState,
    required this.telemetry,
  });

  final LinkConnectionState connectionState;
  final Telemetry? telemetry;

  @override
  Widget build(BuildContext context) {
    final current = telemetry;
    final fault = current?.fault;
    final connectionColor = switch (connectionState) {
      LinkConnectionState.connected => Colors.green,
      LinkConnectionState.connecting => Colors.orange,
      LinkConnectionState.disconnected => Colors.red,
    };
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 12, color: connectionColor),
                    const SizedBox(width: 6),
                    Text(connectionLabel(connectionState)),
                  ],
                ),
                Text('Mode: ${modeLabel(current?.mode)}'),
                Text(
                  'Controller: ${current?.controller.wireName.toUpperCase() ?? '-'}',
                ),
                Text(
                  'Fault: ${fault ?? 'none'}',
                  style: TextStyle(
                    color: fault == null ? null : Colors.red,
                    fontWeight: fault == null ? null : FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              current == null
                  ? 'Waiting for data...'
                  : 'Position ${current.cartPositionNormalized.toStringAsFixed(2)}'
                        '   Target ${current.targetCartPositionNormalized.toStringAsFixed(2)}'
                        '   Speed ${current.cartVelocityNormalizedPerSecond.toStringAsFixed(2)} /s\n'
                        'Angle ${current.rodAngleDegrees.toStringAsFixed(1)}°'
                        '   Angular speed ${current.rodAngularVelocityDegreesPerSecond.toStringAsFixed(0)} °/s',
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
