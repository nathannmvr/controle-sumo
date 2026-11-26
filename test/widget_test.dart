import 'package:controle_sumo/core/protocol.dart';
import 'package:controle_sumo/ui/theme.dart';
import 'package:controle_sumo/ui/widgets/brand.dart';
import 'package:controle_sumo/ui/widgets/joystick.dart';
import 'package:controle_sumo/ui/widgets/sensor_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('temas claro e escuro constroem sem erro', (tester) async {
    for (final b in Brightness.values) {
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(b),
        home: const Scaffold(body: Text('ok')),
      ));
      expect(find.text('ok'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('cabeçalho Vulkaris mostra nome e logo', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: const Scaffold(body: VulkarisHero()),
    ));
    expect(find.text('VULKARIS'), findsOneWidget);
    expect(find.text('Controle Sumô'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Orbitron não é usado em texto com til', () {
    expect(VulkarisFonts.forText('PARADO (STOP)'), VulkarisFonts.display);
    expect(VulkarisFonts.forText('ATUALIZAÇÃO OTA'), VulkarisFonts.body);
    expect(VulkarisFonts.forText('Radar de conexão'), VulkarisFonts.body);
  });

  testWidgets('SharpPanel mostra distâncias e sem alvo', (tester) async {
    final sensors = RobotSensorModel.fromRawString('045,120,999,0000');
    await tester.pumpWidget(_wrap(SharpPanel(sensors: sensors, rangeCm: 95)));
    expect(find.text('45 cm'), findsOneWidget);
    expect(find.text('120 cm'), findsOneWidget);
    expect(find.text('---'), findsOneWidget);
    expect(find.text('ALVO'), findsOneWidget);
    expect(find.text('fora do RANGE'), findsOneWidget);
    expect(find.text('sem alvo'), findsOneWidget);
  });

  testWidgets('EdgeChassis marca linha branca', (tester) async {
    await tester.pumpWidget(_wrap(const EdgeChassis(borders: [false, true, false, false])));
    expect(find.text('FE:OK'), findsOneWidget);
    expect(find.text('FD:LIN'), findsOneWidget);
    expect(find.text('TE:OK'), findsOneWidget);
    expect(find.text('TD:OK'), findsOneWidget);
  });

  testWidgets('Joystick emite frente e volta ao centro', (tester) async {
    final values = <Offset>[];
    await tester.pumpWidget(_wrap(SizedBox(
      width: 200,
      height: 200,
      child: Joystick(onChanged: values.add),
    )));
    final center = tester.getCenter(find.byType(Joystick));
    final gesture = await tester.startGesture(center);
    await gesture.moveTo(center.translate(0, -200));
    await tester.pump();
    expect(values.last.dy, closeTo(1.0, 0.01));
    expect(values.last.dx, closeTo(0.0, 0.01));
    await gesture.up();
    await tester.pump();
    expect(values.last, Offset.zero);
  });

  testWidgets('Joystick desabilitado não emite', (tester) async {
    final values = <Offset>[];
    await tester.pumpWidget(_wrap(SizedBox(
      width: 200,
      height: 200,
      child: Joystick(onChanged: values.add, enabled: false),
    )));
    await tester.tap(find.byType(Joystick));
    expect(values, isEmpty);
  });
}
