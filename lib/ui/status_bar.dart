import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';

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
      return '—';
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

/// Colour of a mode: Idle muted, Swing-up purple, Balancing green, Emergency / Fault red.
Color modeColor(BalerionColors site, PendulumMode? mode) {
  switch (mode) {
    case null:
    case PendulumMode.idle:
      return site.muted;
    case PendulumMode.swingUp:
      return site.purple;
    case PendulumMode.stabilize:
      return site.good;
    case PendulumMode.emergencyStop:
    case PendulumMode.fault:
      return site.red;
  }
}

/// Fixed-width number: always a sign, fixed decimals (a value that rounds to zero is "+").
String signedFixed(double value, int decimals) {
  if (value.isNaN) {
    return 'NaN';
  }
  if (value.isInfinite) {
    return value < 0 ? '-∞' : '+∞';
  }
  final digits = value.abs().toStringAsFixed(decimals);
  final isZero = double.parse(digits) == 0;
  return '${value < 0 && !isZero ? '-' : '+'}$digits';
}

const double _statusFontSize = 13;
const double _statusLineHeightFactor = 1.3;
const TextStyle _tabularStyle = TextStyle(
  fontFamily: displayFont,
  fontWeight: FontWeight.w500,
  fontSize: _statusFontSize,
  height: _statusLineHeightFactor,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// Connection, mode, controller, fault and numeric telemetry. The layout is fixed: its height
/// depends only on the text scale, never on the values.
class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.connectionState,
    required this.telemetry,
    this.compact = false,
  });

  final LinkConnectionState connectionState;
  final Telemetry? telemetry;

  /// Two rows (connection, mode, fault / position, speed, angle) for the landscape layout.
  final bool compact;

  /// One line of fixed height; the text shrinks to fit instead of wrapping.
  Widget _cell(BuildContext context, String text, {int flex = 1, Color? chip}) {
    final site = BalerionColors.of(context);
    final lineHeight = MediaQuery.textScalerOf(context)
        .scale(_statusFontSize * _statusLineHeightFactor);
    return Expanded(
      flex: flex,
      child: SizedBox(
        height: lineHeight,
        child: DecoratedBox(
          decoration: chip == null
              ? const BoxDecoration()
              : BoxDecoration(
                  color: chip.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(lineHeight / 2),
                  border: Border.all(color: chip.withValues(alpha: 0.6)),
                ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: chip == null ? 0 : 8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                text,
                maxLines: 1,
                softWrap: false,
                style: _tabularStyle.copyWith(
                  color: chip ?? site.text,
                  fontWeight: chip == null ? null : FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = telemetry;
    final fault = current?.fault;
    final target = current?.targetCartPositionMeters;
    final site = BalerionColors.of(context);
    final connectionColor = switch (connectionState) {
      LinkConnectionState.connected => site.good,
      LinkConnectionState.connecting => Colors.orange,
      LinkConnectionState.disconnected => site.red,
    };
    String value(double? v, int decimals, String unit) =>
        v == null ? '—' : '${signedFixed(v, decimals)} $unit';
    final lineHeight = MediaQuery.textScalerOf(context)
        .scale(_statusFontSize * _statusLineHeightFactor);
    if (compact) {
      return DecoratedBox(
        decoration: site.card(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: lineHeight,
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 10, color: connectionColor),
                    const SizedBox(width: 4),
                    _cell(context, connectionLabel(connectionState), flex: 4),
                    const SizedBox(width: 6),
                    _cell(
                      context,
                      'Mode: ${modeLabel(current?.mode)}',
                      flex: 5,
                      chip: modeColor(site, current?.mode),
                    ),
                    const SizedBox(width: 6),
                    _cell(context, 'Fault: ${fault ?? '—'}', flex: 4),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  _cell(
                    context,
                    'Pos ${value(current?.cartPositionMeters, 3, 'm')}',
                    flex: 4,
                  ),
                  const SizedBox(width: 6),
                  _cell(
                    context,
                    'Spd ${value(current?.cartVelocityMetersPerSecond, 3, 'm/s')}',
                    flex: 5,
                  ),
                  const SizedBox(width: 6),
                  _cell(
                    context,
                    'Ang ${value(current?.rodAngleRadians, 3, 'rad')}',
                    flex: 4,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: site.card(),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: lineHeight,
              child: Row(
                children: [
                  Icon(Icons.circle, size: 12, color: connectionColor),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 4,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        connectionLabel(connectionState),
                        maxLines: 1,
                        softWrap: false,
                        style: _tabularStyle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _cell(
                    context,
                    'Mode: ${modeLabel(current?.mode)}',
                    flex: 6,
                    chip: modeColor(site, current?.mode),
                  ),
                  const SizedBox(width: 8),
                  _cell(
                    context,
                    'Controller: ${current?.controller?.wireName.toUpperCase() ?? '—'}',
                    flex: 5,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 5,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Fault: ${fault ?? '—'}',
                        maxLines: 1,
                        softWrap: false,
                        style: _tabularStyle.copyWith(
                          color: fault == null ? null : site.bad,
                          fontWeight: fault == null ? null : FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _cell(
                  context,
                  'Position ${value(current?.cartPositionMeters, 3, 'm')}',
                ),
                const SizedBox(width: 8),
                _cell(
                  context,
                  'Speed ${value(current?.cartVelocityMetersPerSecond, 3, 'm/s')}',
                ),
                const SizedBox(width: 8),
                _cell(context, 'Target ${value(target, 3, 'm')}'),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                _cell(
                  context,
                  'Angle ${value(current?.rodAngleRadians, 3, 'rad')}',
                ),
                const SizedBox(width: 8),
                _cell(
                  context,
                  'Angular speed ${value(current?.rodAngularVelocityRadiansPerSecond, 2, 'rad/s')}',
                  flex: 2,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
