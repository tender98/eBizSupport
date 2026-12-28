import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hbb/desktop/widgets/support_about.dart';
import 'package:flutter_hbb/desktop/widgets/support_code_field.dart';
import 'package:flutter_hbb/desktop/widgets/support_controlled.dart';
import 'package:flutter_hbb/models/support_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('states from the native side', () {

    test('guest', () {
      final state = SupportGuestState.fromJson(
          '{"status":"controlled","error":null,"seconds":192}');
      expect(state.status, SupportGuestStatus.controlled);
      expect(state.error, isNull);
      expect(state.seconds, 192);
      expect(state.endsWithRemoteDesktop, isFalse);
      expect(state.connectionId, isNull);
      final byRemoteDesktop =
          SupportGuestState.fromJson('{"status":"controlled","connection_id":7,'
              '"ends_with_remote_desktop":true}');
      expect(byRemoteDesktop.endsWithRemoteDesktop, isTrue);
      expect(byRemoteDesktop.connectionId, 7);
    });

    test('a lost connection does not end the support', () {
      final state = SupportGuestState.fromJson(
          '{"status":"reconnecting","seconds":192,"connection_id":null}');
      expect(state.status, SupportGuestStatus.reconnecting);
      expect(
          SupportGuestStatus.values.where((status) => status.isSupported), [
        SupportGuestStatus.controlled,
        SupportGuestStatus.reconnecting,
      ]);
    });

    test('an empty object is harmless', () {
      expect(SupportGuestState.fromJson('{}').status, SupportGuestStatus.idle);
    });
  });

  test('codes and times are readable', () {
    expect(formatSupportCode('482715306'), '482 715 306');
    expect(formatSupportDuration(581), '9:41');
    expect(formatSupportDuration(3792), '1:03:12');
  });

  test('the poller reports changes only', () {
    var json = 'a';
    final changes = <String>[];
    final poller = SupportPoller(read: () => json, onChanged: changes.add);
    poller.poll();
    poller.poll();
    json = 'b';
    poller.poll();
    expect(changes, ['a', 'b']);
  });

  testWidgets('the code field keeps nine digits only', (tester) async {
    final controller = TextEditingController();
    var submitted = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SupportCodeField(
          controller: controller,
          color: Colors.blue,
          onSubmitted: () => submitted++,
        ),
      ),
    ));
    await tester.enterText(find.byType(TextField), '482-715 3069');
    await tester.pump();
    expect(controller.text, '482715306');
    expect(find.text('8'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(submitted, 1);
  });

  // The real texts, to see that they fit the window. The font of the tests is wider than ours.
  const texts = {
    'support-guest-controlled': '상담원이 제어 중',
    'support-guest-reconnecting': '다시 연결하는 중',
    'support-guest-end': '연결 종료',
    'support-guest-rdp-ask':
        '원격 데스크톱으로 접속한 PC입니다. 창을 닫아도 지원을 계속하려면 관리자 권한이 필요합니다.',
    'support-guest-rdp-allow': '권한 허용',
    'support-guest-rdp-decline': '허용 안 함',
    'support-guest-rdp-warning': '원격 데스크톱 창을 닫지 마세요. 창을 닫으면 지원이 중단됩니다.',
  };
  test('the texts of the control window are the ones of the program', () {
    final korean = File('../src/lang/ko.rs').readAsStringSync();
    texts.forEach((key, text) => expect(korean, contains('("$key", "$text")')));
  });

  for (final notice in SupportRdpNotice.values) {
    testWidgets('the control window, notice: ${notice.name}', (tester) async {
      final tapped = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: supportControlledSize(notice),
            child: Material(
              child: SupportControlled(
                icon: const SizedBox(width: 26),
                seconds: 192,
                notice: notice,
                translate: (key) => texts[key]!,
                onEnd: () => tapped.add('end'),
                onAllow: () => tapped.add('allow'),
                onDecline: () => tapped.add('decline'),
              ),
            ),
          ),
        ),
      ));
      expect(find.text('3:12'), findsOneWidget);

      Finder text(String key) => find.text(texts['support-guest-$key']!);
      final isAsking = notice == SupportRdpNotice.ask;
      final isWarning = notice == SupportRdpNotice.warning;
      expect(text('rdp-ask'), isAsking ? findsOneWidget : findsNothing);
      expect(text('rdp-allow'), isAsking ? findsOneWidget : findsNothing);
      expect(text('rdp-decline'), isAsking ? findsOneWidget : findsNothing);
      expect(text('rdp-warning'), isWarning ? findsOneWidget : findsNothing);
      for (final paragraph
          in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
        expect(paragraph.didExceedMaxLines, isFalse,
            reason: paragraph.text.toPlainText());
      }

      await tester.tap(text('end'));
      if (isAsking) {
        await tester.tap(text('rdp-allow'));
        await tester.tap(text('rdp-decline'));
      }
      expect(tapped, ['end', if (isAsking) 'allow', if (isAsking) 'decline']);
    });
  }

  testWidgets('a lost connection is shown and can still be ended',
      (tester) async {
    var ended = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox.fromSize(
          size: supportControlledSize(SupportRdpNotice.none),
          child: Material(
            child: SupportControlled(
              icon: const SizedBox(width: 26),
              seconds: 192,
              isReconnecting: true,
              notice: SupportRdpNotice.none,
              translate: (key) => texts[key]!,
              onEnd: () => ended++,
              onAllow: () {},
              onDecline: () {},
            ),
          ),
        ),
      ),
    ));
    expect(find.text(texts['support-guest-controlled']!), findsNothing);
    final title = find.text(texts['support-guest-reconnecting']!);
    final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
        of: title, matching: find.byType(RichText), matchRoot: true));
    expect(paragraph.didExceedMaxLines, isFalse);
    await tester.tap(find.text(texts['support-guest-end']!));
    expect(ended, 1);
  });

  testWidgets('the program shows its origin and license', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SupportAbout(
          appName: 'eBizSupport',
          version: '1.5.5.261225.001',
          translate: (key) =>
              key == 'support-about-origin' ? '{name} {version}, {name}' : key,
          onLicense: () => tapped.add('license'),
          onBack: () => tapped.add('back'),
        ),
      ),
    ));
    expect(find.text('eBizSupport 1.5.5.261225.001'), findsOneWidget);
    expect(find.text('RustDesk 1.5.5, RustDesk'), findsOneWidget);
    expect(find.textContaining('Purslane Tech Pte. Ltd.'), findsOneWidget);
    await tester.tap(find.text('support-about-license-text'));
    await tester.tap(find.text('support-about-back'));
    expect(tapped, ['license', 'back']);
  });

  test('the license text is complete', () {
    expect(unwrapLicense(' a\r\n  b\r\n\r\n\r\nc\n'), 'a b\n\nc');
    final license = File('../LICENCE').readAsStringSync();
    final shown = File(kSupportLicenseAsset).readAsStringSync();
    List<String> words(String text) => text.trim().split(RegExp(r'\s+'));
    expect(words(unwrapLicense(shown)), words(license));
  });

}
