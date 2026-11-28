import 'package:material_ui/material_ui.dart';

import '../app/pendulum_session.dart';
import '../protocol/protocol.dart';
import 'command_status_line.dart';
import 'control_panel.dart';
import 'status_bar.dart';
import 'tilt_card.dart';
import 'twin_view.dart';

/// The twin never gets smaller than this; the page scrolls instead.
const double minTwinHeight = 120;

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

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.session});

  final PendulumSession session;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final telemetry = session.telemetry;
        final isLive = telemetry != null;
        return Scaffold(
          appBar: AppBar(title: const Text('Inverted Pendulum')),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<LinkKind>(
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
                      selected: {session.linkKind},
                      onSelectionChanged: (selection) =>
                          session.selectLink(selection.first),
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Only this middle part scrolls; the banner and EMERGENCY STOP stay pinned below.
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // The twin takes whatever height the other parts leave over; the page
                        // scrolls only when even the minimum twin height does not fit.
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: IntrinsicHeight(
                              child: Column(
                                children: [
                                  StatusBar(
                                    connectionState: session.connectionState,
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
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: Theme.of(context)
                                                  .dividerColor,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            child: TwinView(
                                              cartPositionNormalized:
                                                  telemetry
                                                      ?.cartPositionNormalized ??
                                                  0,
                                              rodAngleDegrees:
                                                  telemetry?.rodAngleDegrees ??
                                                  180,
                                              targetCartPositionNormalized:
                                                  telemetry
                                                      ?.targetCartPositionNormalized ??
                                                  0,
                                              isDimmed:
                                                  !isLive ||
                                                  telemetry.mode ==
                                                      PendulumMode.fault,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  CommandStatusLine(feedback: session.feedback),
                                  const SizedBox(height: 8),
                                  TiltCard(session: session),
                                  const SizedBox(height: 8),
                                  ControlPanel(
                                    session: session,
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
                  if (emergencyBannerText(
                        session.emergencyStopState,
                        session.isLinkConnected,
                      )
                      case final bannerText?) ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const ValueKey('emergency-banner'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color:
                            session.emergencyStopState ==
                                EmergencyStopState.acknowledged
                            ? Colors.green.shade700
                            : Colors.red.shade700,
                        borderRadius: BorderRadius.circular(8),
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
                  const SizedBox(height: 8),
                  EmergencyStopButton(session: session),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
