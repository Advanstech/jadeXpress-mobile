import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/management/product_photo_studio.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

/// A signed-in session for the role guard tests. The studio never touches the
/// network before a photo is chosen, so the stub client only answers storage
/// housekeeping calls.
Future<SessionController> _session(String role) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': 'token',
    'jx_refresh_token': 'refresh',
    'jx_staff': jsonEncode({
      'id': 's1',
      'firstName': 'Ama',
      'lastName': 'Mensah',
      'role': role,
      'storeId': _storeId,
    }),
    'jx_active_store_id': _storeId,
  });
  final session = SessionController(
    httpClient: MockClient(
      (_) async => http.Response(
        jsonEncode({
          'success': true,
          'data': const <String, dynamic>{},
          'timestamp': '2026-12-23',
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    ),
  );
  await session.bootstrap();
  return session;
}

/// A 4×2 PNG: red left half, blue right half — enough colour to prove which
/// way a quarter turn went.
Future<Uint8List> _splitPng() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 2, 2),
    ui.Paint()..color = const Color(0xFFFF0000),
  );
  canvas.drawRect(
    const Rect.fromLTWH(2, 0, 2, 2),
    ui.Paint()..color = const Color(0xFF0000FF),
  );
  final image = await recorder.endRecording().toImage(4, 2);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Color _pixel(ByteData rgba, int width, int x, int y) {
  final offset = (y * width + x) * 4;
  return Color.fromARGB(
    rgba.getUint8(offset + 3),
    rgba.getUint8(offset),
    rgba.getUint8(offset + 1),
    rgba.getUint8(offset + 2),
  );
}

/// The framing square the manager drags is the only thing standing between a
/// phone photo and the catalogue card — the crop it maps to has to be exact,
/// because the API cuts the pixels at those coordinates.
void main() {
  group('framingCrop', () {
    test('a square photo with no zoom is the whole frame', () {
      final crop = framingCrop(
        boxSize: 300,
        imageWidth: 1000,
        imageHeight: 1000,
        scale: 1,
        offset: Offset.zero,
      );
      expect(crop.x, closeTo(0, 0.001));
      expect(crop.y, closeTo(0, 0.001));
      expect(crop.width, closeTo(1, 0.001));
      expect(crop.height, closeTo(1, 0.001));
    });

    test('a landscape photo is cut to a centred square', () {
      final crop = framingCrop(
        boxSize: 300,
        imageWidth: 1200,
        imageHeight: 800,
        scale: 1,
        offset: Offset.zero,
      );
      // Cover fit: the height fills the box, so 800px of width stay visible.
      expect(crop.height, closeTo(1, 0.001));
      expect(crop.width, closeTo(800 / 1200, 0.001));
      expect(crop.x, closeTo((1200 - 800) / 2 / 1200, 0.001));
      expect(crop.y, closeTo(0, 0.001));
    });

    test('a portrait photo keeps its middle band', () {
      final crop = framingCrop(
        boxSize: 300,
        imageWidth: 800,
        imageHeight: 1200,
        scale: 1,
        offset: Offset.zero,
      );
      expect(crop.width, closeTo(1, 0.001));
      expect(crop.height, closeTo(800 / 1200, 0.001));
      expect(crop.y, closeTo((1200 - 800) / 2 / 1200, 0.001));
    });

    test('dragging the photo moves the window the other way', () {
      final still = framingCrop(
        boxSize: 300,
        imageWidth: 1200,
        imageHeight: 800,
        scale: 1,
        offset: Offset.zero,
      );
      final dragged = framingCrop(
        boxSize: 300,
        imageWidth: 1200,
        imageHeight: 800,
        scale: 1,
        // The photo slides left, so the crop reads further right.
        offset: const Offset(-60, 0),
      );
      // 60 logical px at a 0.375 cover scale is 160 image px.
      expect(dragged.x, closeTo(still.x + 160 / 1200, 0.001));
      expect(dragged.width, closeTo(still.width, 0.001));
    });

    test('zooming shrinks the crop around the same centre', () {
      final crop = framingCrop(
        boxSize: 300,
        imageWidth: 1200,
        imageHeight: 800,
        scale: 2,
        offset: Offset.zero,
      );
      expect(crop.width, closeTo(400 / 1200, 0.001));
      expect(crop.x, closeTo((1200 - 400) / 2 / 1200, 0.001));
    });

    test('never leaves the image, however hard it is pushed', () {
      final crop = framingCrop(
        boxSize: 300,
        imageWidth: 1200,
        imageHeight: 800,
        scale: 1,
        offset: const Offset(-900, 900),
      );
      expect(crop.x, greaterThanOrEqualTo(0));
      expect(crop.y, greaterThanOrEqualTo(0));
      expect(crop.x + crop.width, lessThanOrEqualTo(1.0001));
      expect(crop.y + crop.height, lessThanOrEqualTo(1.0001));
    });

    test('serialises for the API body', () {
      const crop = FramingCrop(0.1, 0.2, 0.3, 0.4);
      expect(crop.toJson(), {'x': 0.1, 'y': 0.2, 'width': 0.3, 'height': 0.4});
    });
  });

  group('updateFramingOffset', () {
    const box = Size(300, 300);

    test('zoom keeps the photo point under the fingers fixed', () {
      // Focal 75px right of centre on a square 1000px photo.
      final offset = updateFramingOffset(
        offset: Offset.zero,
        focalFromCenter: const Offset(75, 0),
        previousScale: 1,
        nextScale: 2,
        panDelta: Offset.zero,
        boxSize: box,
        imageSize: const Size(1000, 1000),
      );
      expect(offset.dx, closeTo(-75, 0.001));
      expect(offset.dy, closeTo(0, 0.001));
    });

    test('a square photo has no slack at 1×, so a drag does not move it', () {
      final offset = updateFramingOffset(
        offset: Offset.zero,
        focalFromCenter: Offset.zero,
        previousScale: 1,
        nextScale: 1,
        panDelta: const Offset(40, -60),
        boxSize: box,
        imageSize: const Size(1000, 1000),
      );
      expect(offset, Offset.zero);
    });

    test('zoom opens room to pan, and the pan is clamped to the photo', () {
      final offset = updateFramingOffset(
        offset: Offset.zero,
        focalFromCenter: Offset.zero,
        previousScale: 1,
        nextScale: 2,
        panDelta: const Offset(500, -40),
        boxSize: box,
        imageSize: const Size(1000, 1000),
      );
      // At 2× the 1000px photo covers 600px of a 300px box → 150px slack.
      expect(offset.dx, closeTo(150, 0.001));
      expect(offset.dy, closeTo(-40, 0.001));
    });

    test('a landscape photo can slide sideways but not vertically at 1×', () {
      final offset = updateFramingOffset(
        offset: Offset.zero,
        focalFromCenter: Offset.zero,
        previousScale: 1,
        nextScale: 1,
        panDelta: const Offset(200, 50),
        boxSize: box,
        imageSize: const Size(1200, 800),
      );
      // Cover scale 0.375: 450 × 300 against a 300 × 300 box → 75px of slack.
      expect(offset.dx, closeTo(75, 0.001));
      expect(offset.dy, closeTo(0, 0.001));
    });
  });

  group('rotateProductPhoto', () {
    testWidgets('a clockwise turn puts the left side on top', (tester) async {
      await tester.runAsync(() async {
        final source = await _splitPng();
        final rotated = await rotateProductPhoto(source, clockwise: true);
        final image = await decodeImageFromList(rotated);
        expect(image.width, 2);
        expect(image.height, 4);
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        // Left (red) lands on top; right (blue) lands at the bottom.
        expect(_pixel(rgba!, 2, 0, 0), const Color(0xFFFF0000));
        expect(_pixel(rgba, 2, 1, 3), const Color(0xFF0000FF));
        image.dispose();
      });
    });

    testWidgets('a counter-clockwise turn puts the right side on top', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final source = await _splitPng();
        final rotated = await rotateProductPhoto(source, clockwise: false);
        final image = await decodeImageFromList(rotated);
        expect(image.width, 2);
        expect(image.height, 4);
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        expect(_pixel(rgba!, 2, 0, 0), const Color(0xFF0000FF));
        expect(_pixel(rgba, 2, 1, 3), const Color(0xFFFF0000));
        image.dispose();
      });
    });

    testWidgets('four quarter turns return the original shape', (tester) async {
      await tester.runAsync(() async {
        var bytes = await _splitPng();
        for (var i = 0; i < 4; i++) {
          bytes = await rotateProductPhoto(bytes, clockwise: true);
        }
        final image = await decodeImageFromList(bytes);
        expect(image.width, 4);
        expect(image.height, 2);
        image.dispose();
      });
    });
  });

  group('photo studio role guard', () {
    Future<void> openStudio(
      WidgetTester tester,
      SessionController session,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => openProductPhotoStudio(context, session),
                  child: const Text('Open studio'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open studio'));
      await tester.pump();
    }

    testWidgets('a cashier is told why the studio did not open', (
      tester,
    ) async {
      final session = await _session('cashier');
      addTearDown(session.dispose);
      await openStudio(tester, session);

      expect(find.text('Your role cannot change product photos.'), findsOne);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Take a picture'), findsNothing);
    });

    testWidgets('a stock officer gets the studio sheet', (tester) async {
      final session = await _session('stock_officer');
      addTearDown(session.dispose);
      await openStudio(tester, session);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(BottomSheet), findsOne);
      expect(find.text('Take a picture'), findsOne);
      expect(find.text('Upload from the phone'), findsOne);
    });
  });
}
