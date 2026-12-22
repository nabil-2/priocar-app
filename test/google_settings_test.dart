import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/google_messages.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/google');
  const device = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final sample = 'AIza${'x' * 33}_-';
  late Drive d;
  final calls = <String>[];
  final screen = <bool>[];
  String? failure;

  setUp(() {
    d = Drive();
    calls.clear();
    screen.clear();
    failure = null;
    messenger.setMockMethodCallHandler(device, (_) async => null);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'secure') {
        screen.add(call.arguments as bool);
        return null;
      }
      final data = call.arguments as Map?;
      calls.add(
        data == null
            ? call.method
            : data.length == 1 && data['key'] == sample
            ? '${call.method} with new key'
            : 'unexpected arguments',
      );
      return {
        'saved': call.method != 'delete' && failure != 'auth',
        'enabled': call.method == 'activate' && failure == null,
        'error': failure,
      };
    });
  });
  tearDown(() {
    d.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(device, null);
  });

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(d)));
    await tap(tester, find.text('Google Maps in PrioCar'));
    expect(screen, [true]);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(screen, [true, false]);
    await tester.pumpWidget(const SizedBox.shrink());
  }

  testWidgets(
    'large text on a narrow phone preserves all Google consent steps',
    (tester) async {
      tester.view.physicalSize = const Size(320, 570);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.65;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(theme: driveTheme(), home: SettingsPage(d)),
      );
      await tap(tester, find.text('Google Maps in PrioCar'));
      await tester.enterText(find.byType(TextField), sample);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tap(tester, find.byType(Checkbox));
      await tap(tester, find.text('Prüfen und aktivieren'));
      expect(calls, ['activate with new key']);
      await tap(tester, find.text('Schlüssel löschen'));
      await tap(tester, find.text('Abbrechen'));
      expect(d.googleSaved, isTrue);
      await close(tester);
    },
  );

  testWidgets(
    'activation requires consent and validates masked input locally',
    (tester) async {
      await open(tester);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.obscureText, isTrue);
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(
        find.textContaining('nur für kommerzielle Anwendungen'),
        findsOneWidget,
      );
      expect(
        find.textContaining('genauen Standort und das Ziel'),
        findsOneWidget,
      );
      expect(find.textContaining('Kosten entstehen'), findsOneWidget);
      final submit = find.text('Prüfen und aktivieren');
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tap(tester, find.byType(Checkbox));
      for (final invalid in [
        'wrong',
        '${sample}0',
        '${sample.substring(0, 38)}!',
      ]) {
        await tester.enterText(find.byType(TextField), invalid);
        await tap(tester, submit);
        expect(find.textContaining('39 Zeichen'), findsOneWidget);
        expect(calls, isEmpty);
      }
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': ' $sample '};
        return null;
      });
      await tap(tester, find.byTooltip('Schlüssel einfügen'));
      expect(field.controller!.text.length, 39);
      await tap(tester, submit);
      expect(calls, ['activate with new key']);
      expect(field.controller!.text, isEmpty);
      expect(find.byType(TextField), findsNothing);
      expect(d.googleMap, isTrue);
      expect(find.text('Google-Navigation aktiv'), findsOneWidget);
      await close(tester);
    },
  );

  testWidgets(
    'disable retains key, reactivation reuses it and delete asks first',
    (tester) async {
      d.googleEnabled = d.googleSaved = true;
      await open(tester);
      await tap(tester, find.text('Deaktivieren und Schlüssel behalten'));
      expect(calls, ['disable']);
      expect(d.googleMap, isFalse);
      expect(d.googleSaved, isTrue);
      expect(find.byType(TextField), findsNothing);
      await tap(tester, find.byType(Checkbox));
      await tap(tester, find.text('Prüfen und aktivieren'));
      expect(calls, ['disable', 'activate']);
      await tap(tester, find.text('Schlüssel löschen'));
      await tap(tester, find.text('Abbrechen'));
      expect(d.googleSaved, isTrue);
      await tap(tester, find.text('Schlüssel löschen'));
      await tap(tester, find.text('Löschen'));
      expect(calls, ['disable', 'activate', 'delete']);
      expect(d.googleMap || d.googleSaved, isFalse);
      expect(find.byType(TextField), findsOneWidget);
      await close(tester);
    },
  );

  testWidgets('a failed attempt clears the key and resets consent', (
    tester,
  ) async {
    failure = 'auth';
    await open(tester);
    await tester.enterText(find.byType(TextField), sample);
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('Prüfen und aktivieren'));
    expect(calls, ['activate with new key']);
    expect(find.text(googleMessage('auth')!), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect(d.googleMap, isFalse);
    await close(tester);
  });

  testWidgets('replacement shows Android app info when a restart is required', (
    tester,
  ) async {
    d.googleEnabled = d.googleSaved = true;
    failure = 'restart';
    await open(tester);
    await tap(tester, find.text('Schlüssel ersetzen'));
    await tester.enterText(find.byType(TextField), sample);
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('Prüfen und aktivieren'));
    expect(calls, ['activate with new key']);
    expect(find.text(googleMessage('restart')!), findsOneWidget);
    expect(find.text('Android-App-Infos öffnen'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(d.googleMap, isFalse);
    expect(d.googleSaved, isTrue);
    await close(tester);
  });

  testWidgets(
    'route prevents configuration and app restrictions are selectable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 570);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      d.destination = const Place('Test', hamburg);
      d.googleSaved = true;
      await open(tester);
      expect(find.textContaining('aktuelle Route beenden'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('Schlüssel löschen'), findsNothing);
      await tap(tester, find.text('Schlüssel in Google Cloud einrichten'));
      final restrictions = tester.widgetList<SelectableText>(
        find.byType(SelectableText),
      );
      expect(
        restrictions.map((text) => text.data),
        containsAll([
          'de.nabil.priocar',
          'A9:ED:38:95:27:98:56:4F:EA:72:97:3F:AC:B2:50:A3:00:A4:94:29',
        ]),
      );
      expect(calls, isEmpty);
      await close(tester);
    },
  );
}
