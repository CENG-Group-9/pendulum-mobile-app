import 'package:material_ui/material_ui.dart';

import '../app/pendulum_session.dart';
import '../protocol/protocol.dart';
import 'command_status_line.dart';
import 'control_panel.dart';
import 'status_bar.dart';
import 'twin_view.dart';

String? emergencyBannerText(EmergencyStopState state, bool isConnected) {
  switch (state) {
    case EmergencyStopState.none:
      return null;
    case EmergencyStopState.pending:
      return isConnected
          ? 'ACİL DUR gönderiliyor...'
          : 'ACİL DUR gönderilemedi — bağlantı yok, bağlanınca gönderilecek';
    case EmergencyStopState.acknowledged:
      return "ACİL DUR onaylandı. Devam etmek için Durdur'a basın.";
    case EmergencyStopState.failed:
      return 'ACİL DUR için onay alınamadı! Cihazı fiziksel olarak durdurun.';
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
          appBar: AppBar(title: const Text('Ters Sarkaç')),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<LinkKind>(
                      segments: const [
                        ButtonSegment(
                          value: LinkKind.simulation,
                          label: Text('Simülasyon'),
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
                  StatusBar(
                    connectionState: session.connectionState,
                    telemetry: telemetry,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).dividerColor,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: TwinView(
                          cartPositionNormalized:
                              telemetry?.cartPositionNormalized ?? 0,
                          rodAngleDegrees: telemetry?.rodAngleDegrees ?? 180,
                          targetCartPositionNormalized:
                              telemetry?.targetCartPositionNormalized ?? 0,
                          isDimmed:
                              !isLive || telemetry.mode == PendulumMode.fault,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  CommandStatusLine(feedback: session.feedback),
                  if (emergencyBannerText(
                        session.emergencyStopState,
                        session.isLinkConnected,
                      )
                      case final bannerText?) ...[
                    const SizedBox(height: 8),
                    Container(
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
                  ControlPanel(session: session),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
