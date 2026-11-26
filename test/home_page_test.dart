import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pendulum_mobile_app/app/pendulum_session.dart';
import 'package:pendulum_mobile_app/main.dart';

void main() {
  testWidgets(
    'shows controls in Turkish and reacts to Swing-up in simulation',
    (tester) async {
      await tester.pumpWidget(
        PendulumApp(
          sessionFactory: () => PendulumSession(useAccelerometer: false),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      for (final label in [
        'Simülasyon',
        'ESP32',
        'Sola',
        'Sağa',
        'Dik tut',
        'Swing-up',
        'Merkeze al',
        'Eğim modu',
        'Durdur',
        'ACİL DUR',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Bağlı'), findsOneWidget);
      expect(find.text('Mod: Boşta'), findsOneWidget);

      await tester.tap(find.text('Swing-up'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Mod: Swing-up'), findsOneWidget);

      await tester.tap(find.text('ACİL DUR'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Mod: ACİL DUR'), findsOneWidget);

      // Dispose the app so the periodic timers are cancelled.
      await tester.pumpWidget(const SizedBox());
    },
  );
}
