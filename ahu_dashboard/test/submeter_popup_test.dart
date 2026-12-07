import 'dart:io';

import 'package:ahu_dashboard/theme/app_theme.dart';
import 'package:ahu_dashboard/widgets/submeter_bubble.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> reading() {
  final now = DateTime.now().millisecondsSinceEpoch / 1000;
  Map<String, dynamic> v(double x) => {'v': x, 't': now - 3};
  return {
    'success': true,
    'assigned': true,
    'mac': '78:21:84:6C:B4:08',
    'now': now,
    'savings': {'tariff_rs': 13, 'ducted_factor': 1.727, 'note': 'These savings are speculative.'},
    'meter': {
      'name': 'EM4M',
      'last_reading': now - 3,
      'filled': 57,
      'expected': 57,
      'values': {
        'VLN1': v(239.4), 'VLN2': v(0), 'VLN3': v(0), 'I1': v(0.042), 'I2': v(0), 'I3': v(0),
        'Total_Kw': v(0.004), 'Avg_PF': v(1.0), 'HZ': v(49.9), 'Total_Kwh_Imp': v(0.22),
      },
      'history': [
        for (var t = now - 3600; t <= now; t += 5)
          if (!(t > now - 2400 && t < now - 2300)) [t, 1.8 + (t > now - 1800 && t < now - 1300 ? 2.4 : 0)],
      ],
    },
    'catalogue': [
      {'name': 'VLN1', 'register': 30000, 'label': 'Voltage R-N', 'unit': 'V', 'group': 'Voltage'},
      {'name': 'Total_Kwh_Imp', 'register': 30088, 'label': 'Total active energy imported', 'unit': 'kWh', 'group': 'Active energy'},
    ],
  };
}

void main() {
  test('whole-number figures pick a readable unit', () {
    expect(submeterWhole(0.042, 'A', 'mA'), (value: '42', unit: 'mA'));
    expect(submeterWhole(3.2, 'kW', 'W'), (value: '3', unit: 'kW'));
    expect(submeterWhole(null, 'kW', 'W'), (value: '-', unit: ''));
  });

  test('speculative saving uses the server\'s factor and tariff', () {
    final now = DateTime.now().millisecondsSinceEpoch / 1000;
    final d = SubmeterData.fromJson({
      'success': true, 'assigned': true, 'mac': 'x', 'now': now,
      'savings': {'tariff_rs': 13, 'ducted_factor': 1.727, 'note': 'These savings are speculative.'},
      'meter': {
        'last_reading': now,
        'values': {'Total_Kwh_Imp': {'v': 1250.0, 't': now}},
        'history': [for (var t = now - 3600; t <= now; t += 5) [t, 6.6]],
      },
    })!;
    expect(d.totalKwh! * (d.ductedFactor - 1) * d.tariffRs, closeTo(11814, 1));
    expect(d.lastHour!.kwh, closeTo(6.6, 0.05));
    expect(submeterRupees(546419), '₹ 5,46,419');
    expect(submeterRupees(62.38), '₹ 62.38');
  });

  test('a device with no linked meter parses as not assigned', () {
    expect(SubmeterData.fromJson({'success': true, 'assigned': false})!.assigned, isFalse);
    expect(SubmeterData.fromJson({'success': false}), isNull);
  });

  const radxa = Size(1024, 600); // the kiosk screen
  final shots = Platform.environment['SUBMETER_SHOTS'];

  Future<void> loadFonts() async {
    final dir = Platform.environment['MATERIAL_FONTS'];
    if (dir == null) return;
    final roboto = FontLoader('Roboto');
    for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
      roboto.addFont(File('$dir/$f').readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await roboto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(File('$dir/MaterialIcons-Regular.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
    await icons.load();
  }

  for (final dark in [true, false]) {
    final name = dark ? 'dark' : 'light';
    testWidgets('popup fits the Radxa screen, Basic then Advanced ($name)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(loadFonts);
      final json = reading();
      final data = SubmeterData.fromJson(json)!;
      expect(data.live, isTrue);

      await tester.binding.setSurfaceSize(radxa);
      tester.view.physicalSize = radxa;
      tester.view.devicePixelRatio = 1;
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: Scaffold(
            body: SubmeterSheet(fetch: ({bool full = false}) async => json, initial: data),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('LIVE'), findsOneWidget);
      expect(find.textContaining('via website'), findsOneWidget);
      expect(find.textContaining('42'), findsWidgets); // 42 mA
      expect(find.textContaining('239'), findsWidgets);
      expect(find.text('EACH PHASE'), findsNothing);
      expect(tester.takeException(), isNull);
      if (shots != null) {
        await expectLater(find.byKey(key), matchesGoldenFile('$shots/radxa_${name}_basic.png'));
      }

      await tester.tap(find.text('Advanced'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('EACH PHASE'), findsOneWidget);
      if (shots != null) {
        await expectLater(find.byKey(key), matchesGoldenFile('$shots/radxa_${name}_advanced.png'));
      }
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('TOTAL LOAD'), 150, scrollable: list);
      await tester.scrollUntilVisible(find.textContaining('1 break'), 150, scrollable: list);
      if (shots != null) {
        await expectLater(find.byKey(key), matchesGoldenFile('$shots/radxa_${name}_chart.png'));
      }
      await tester.scrollUntilVisible(find.text('ESTIMATED SAVING AGAINST A DUCTED SYSTEM*'), 150, scrollable: list);
      await tester.scrollUntilVisible(find.textContaining('All parameters'), 150, scrollable: list);
      expect(find.textContaining('speculative'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox()); // stops the popup's timers
      await tester.binding.setSurfaceSize(null);
    });
  }

  testWidgets('bolt button shows only when a meter is linked, and opens the popup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(radxa);
    Map<String, dynamic>? reply = {'success': true, 'assigned': false};
    Widget app() => MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Row(children: [SubmeterBubble(fetch: ({bool full = false}) async => reply)]),
          ),
        );
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.bolt_rounded), findsNothing);

    await tester.pumpWidget(const SizedBox());
    reply = null; // not signed in, or the website cannot be reached
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.bolt_rounded), findsNothing);

    await tester.pumpWidget(const SizedBox());
    reply = reading();
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.bolt_rounded));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Sub-meter'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  });
}
