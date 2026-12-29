import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/app_title.dart';
import 'package:flutter_test/flutter_test.dart';

const _name = 'Program';
const _version = '1.5.5.261230.002';

Future<void> _pump(WidgetTester tester,
    {required String version, double width = 400}) {
  return tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: AppTitle(name: _name, version: version, fontSize: 12),
        ),
      ),
    ),
  ));
}

void main() {
  testWidgets('the version follows the name and is less prominent',
      (tester) async {
    await _pump(tester, version: _version);
    expect(tester.getTopLeft(find.text(_version)).dx,
        greaterThan(tester.getTopRight(find.text(_name)).dx));
    final name = tester.widget<Text>(find.text(_name)).style!;
    final version = tester.widget<Text>(find.text(_version)).style!;
    expect(version.fontSize, lessThan(name.fontSize!));
    expect(version.color!.opacity, lessThan(1));
  });

  testWidgets('only the name is shown while the version is not known',
      (tester) async {
    await _pump(tester, version: '');
    expect(find.byType(Text), findsOneWidget);
    expect(find.text(_name), findsOneWidget);
  });

  testWidgets('a narrow window shortens the version', (tester) async {
    await _pump(tester, version: _version, width: 130);
    expect(tester.takeException(), isNull);
    expect(tester.getTopRight(find.text(_version)).dx, lessThanOrEqualTo(130));
  });
}
