import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/core/ui.dart';
import 'package:jadexpress_mobile/features/management/purchase_order_forms.dart';
import 'package:jadexpress_mobile/features/management/sheet_kit.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

String _read(String path) => File(path).readAsStringSync();

Future<SessionController> _session() async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': 'token',
    'jx_refresh_token': 'refresh',
    'jx_staff': jsonEncode({
      'id': 's1',
      'firstName': 'Hannah',
      'lastName': 'Aseidu',
      'role': 'manager',
      'storeId': _storeId,
    }),
    'jx_active_store_id': _storeId,
  });
  final session = SessionController(
    httpClient: MockClient(
      (request) async => http.Response(
        jsonEncode({
          'success': true,
          'data': const <dynamic>[],
          'timestamp': '2026-12-17',
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    ),
  );
  await session.bootstrap();
  return session;
}

Future<void> _openSheet(
  WidgetTester tester, {
  required Size size,
  required double keyboard,
  required double textScale,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => SheetScaffold(
                      eyebrow: 'SUPPLIER PAYMENT',
                      title: 'Record a payment',
                      icon: Icons.payments_outlined,
                      maxHeightFactor: 0.92,
                      children: [
                        const TextField(
                          decoration: InputDecoration(
                            labelText: 'Amount (GH₵)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        const TextField(
                          decoration: InputDecoration(
                            labelText: 'Reference (optional)',
                          ),
                        ),
                        const SizedBox(height: 18),
                        FilledButton(
                          onPressed: () {},
                          child: const Text('Record payment'),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Open sheet'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open sheet'));
  await tester.pumpAndSettle();
}

void main() {
  group('Android native configuration', () {
    final manifest = _read('android/app/src/main/AndroidManifest.xml');

    test('manifest supports RTL, resizable windows and IME resize', () {
      expect(manifest, contains('android:supportsRtl="true"'));
      expect(manifest, contains('android:resizeableActivity="true"'));
      expect(
        manifest,
        contains('android:windowSoftInputMode="adjustResize|stateHidden"'),
      );
      expect(manifest, contains('android:enableOnBackInvokedCallback="true"'));
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android.permission.INTERNET'));
    });

    test('manifest adapts to rotation, density, font scale and locale', () {
      expect(
        manifest,
        contains(
          'android:configChanges="orientation|keyboardHidden|keyboard|'
          'screenSize|smallestScreenSize|locale|layoutDirection|fontScale|'
          'screenLayout|density|uiMode"',
        ),
      );
    });

    for (final themeFile in const [
      'values/styles.xml',
      'values-night/styles.xml',
      'values-v31/styles.xml',
      'values-night-v31/styles.xml',
    ]) {
      test('$themeFile draws into short-edge cutouts in both themes', () {
        final xml = _read('android/app/src/main/res/$themeFile');
        for (final themeName in const ['LaunchTheme', 'NormalTheme']) {
          final block = RegExp('<style name="$themeName"[\\s\\S]*?</style>')
              .firstMatch(xml);
          expect(block, isNotNull, reason: '$themeName missing in $themeFile');
          expect(
            block!.group(0),
            contains('android:windowLayoutInDisplayCutoutMode">shortEdges<'),
            reason: '$themeName in $themeFile',
          );
        }
      });
    }
  });

  group('Keyboard-safe sheets', () {
    testWidgets('SheetScaffold rises above the keyboard on every board', (
      tester,
    ) async {
      for (final (label, size, keyboard) in [
        ('360x640', const Size(360, 640), 280.0),
        ('320x568', const Size(320, 568), 240.0),
        ('412x915', const Size(412, 915), 340.0),
        ('780x360 landscape', const Size(780, 360), 180.0),
      ]) {
        for (final scale in const [1.0, 1.3]) {
          await _openSheet(
            tester,
            size: size,
            keyboard: keyboard,
            textScale: scale,
          );
          final reason = '$label @${scale}x';
          expect(tester.takeException(), isNull, reason: reason);
          expect(find.text('Record a payment'), findsOneWidget, reason: reason);

          final scroll = tester.getRect(
            find.byType(SingleChildScrollView).last,
          );
          expect(
            scroll.bottom,
            lessThanOrEqualTo(size.height - keyboard + 0.5),
            reason: '$reason: sheet sits under the keyboard',
          );
          expect(
            scroll.top,
            greaterThanOrEqualTo(0),
            reason: '$reason: sheet pushed off the top',
          );
          final view = tester.widget<SingleChildScrollView>(
            find.byType(SingleChildScrollView).last,
          );
          expect(
            view.keyboardDismissBehavior,
            ScrollViewKeyboardDismissBehavior.onDrag,
            reason: reason,
          );
        }
      }
    });

    testWidgets(
      'ProductPickerSheet keeps its search field above the keyboard',
      (tester) async {
        final session = await _session();
        addTearDown(session.dispose);

        for (final (label, size, keyboard) in [
          ('360x640', const Size(360, 640), 280.0),
          ('412x915', const Size(412, 915), 320.0),
          ('780x360 landscape', const Size(780, 360), 160.0),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: JadeTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: FilledButton(
                      onPressed: () => showModalBottomSheet<Json>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => ProductPickerSheet(session: session),
                      ),
                      child: const Text('Pick product'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Pick product'));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull, reason: label);
          expect(find.text('Add a product'), findsOneWidget, reason: label);
          final search = tester.getRect(find.byType(JadeSearchField));
          expect(
            search.bottom,
            lessThanOrEqualTo(size.height - keyboard + 0.5),
            reason: '$label: search field sits under the keyboard',
          );
          expect(search.top, greaterThanOrEqualTo(0), reason: label);
          final sheet = tester.getRect(find.byType(ProductPickerSheet));
          expect(
            sheet.top,
            greaterThanOrEqualTo(0),
            reason: '$label: picker pushed off the top',
          );
        }
      },
    );
  });

  group('Display cutouts', () {
    testWidgets('page gutters clear landscape cutouts and stay symmetric', (
      tester,
    ) async {
      Future<EdgeInsets> paddingAt(Size size, EdgeInsets safe) async {
        late EdgeInsets result;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size, padding: safe),
              child: Builder(
                builder: (context) {
                  result = ResponsiveLayout.listPadding(
                    context,
                    includeBottomSafeArea: false,
                  );
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        return result;
      }

      final phone = await paddingAt(const Size(360, 640), EdgeInsets.zero);
      expect(phone.left, 18);
      expect(phone.right, 18);

      // Portrait cutout on the top edge never narrows the side gutter.
      final portraitNotch = await paddingAt(
        const Size(412, 915),
        const EdgeInsets.only(top: 34),
      );
      expect(portraitNotch.left, 18);
      expect(portraitNotch.right, 18);

      // Landscape cutout on the left: base for 620dp is 24, cutout is 48.
      final landscapeNotch = await paddingAt(
        const Size(620, 360),
        const EdgeInsets.only(left: 48),
      );
      expect(landscapeNotch.left, 60);
      expect(landscapeNotch.right, 60);

      // On a wide tablet the centred gutter already clears the cutout.
      final tablet = await paddingAt(
        const Size(800, 1280),
        const EdgeInsets.only(left: 40),
      );
      expect(tablet.left, 90);
      expect(tablet.right, 90);
    });
  });

  group('Predictive back', () {
    testWidgets(
      'Android back gesture scrubs the jade route and honours cancel and commit',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        await tester.pumpWidget(
          MaterialApp(
            theme: JadeTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(
                          body: Center(child: Text('Detail screen')),
                        ),
                      ),
                    ),
                    child: const Text('Open detail'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open detail'));
        await tester.pumpAndSettle();
        expect(find.text('Detail screen'), findsOneWidget);

        Future<void> backGesture(
          String method, [
          Map<String, Object?>? args,
        ]) async {
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter/backgesture',
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, args),
            ),
            (ByteData? _) {},
          );
          await tester.pump();
        }

        final route = ModalRoute.of(
          tester.element(find.text('Detail screen')),
        )!;

        // Drag half-way: the route stays, partially faded with the finger.
        await backGesture('startBackGesture', {
          'touchOffset': <double>[4.0, 200.0],
          'progress': 0.5,
          'swipeEdge': 0,
        });
        expect(find.text('Detail screen'), findsOneWidget);
        expect(route.popGestureInProgress, isTrue);
        expect(route.animation!.value, closeTo(0.5, 0.01));
        final fades = tester
            .widgetList<FadeTransition>(
              find.ancestor(
                of: find.text('Detail screen'),
                matching: find.byType(FadeTransition),
              ),
            )
            .toList();
        expect(fades.any((f) => f.opacity.value < 0.99), isTrue);

        // Pulling back cancels the gesture; the detail screen stays.
        await backGesture('updateBackGestureProgress', {
          'touchOffset': <double>[2.0, 200.0],
          'progress': 0.15,
          'swipeEdge': 0,
        });
        await backGesture('cancelBackGesture');
        await tester.pumpAndSettle();
        expect(find.text('Detail screen'), findsOneWidget);
        expect(route.animation!.value, 1.0);

        // Dragging past the threshold and releasing pops the route.
        await backGesture('startBackGesture', {
          'touchOffset': <double>[4.0, 200.0],
          'progress': 0.4,
          'swipeEdge': 0,
        });
        await backGesture('updateBackGestureProgress', {
          'touchOffset': <double>[300.0, 200.0],
          'progress': 0.9,
          'swipeEdge': 0,
        });
        await backGesture('commitBackGesture');
        await tester.pumpAndSettle();
        expect(find.text('Detail screen'), findsNothing);
        expect(find.text('Open detail'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
