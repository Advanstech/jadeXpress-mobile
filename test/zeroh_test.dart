import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/main.dart';

void main() {
  testWidgets('onboarding survives a zero-height first frame', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    // Zero-height viewport — reproduces the transient first-frame measurement
    // that used to crash the onboarding page with a negative minHeight.
    tester.view.physicalSize = const Size(400, 0);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = SessionController();
    await session.bootstrap();
    await tester.pumpWidget(JadeXpressApp(session: session));
    await tester.pump(const Duration(milliseconds: 1300));
    expect(tester.takeException(), isNull);

    // Now grow to a real viewport — onboarding should lay out fine.
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
