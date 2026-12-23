import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/privacy_shield.dart';
import 'package:jadexpress_mobile/core/ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'PrivacyShield covers sensitive content when inactive on Android/iOS',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: PrivacyShield(
              child: Scaffold(body: Center(child: Text('Sensitive KPI'))),
            ),
          ),
        );

        expect(find.byType(BrandLockup), findsNothing);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(find.byType(BrandLockup), findsOneWidget);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(find.byType(BrandLockup), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'PrivacyShield stays uncovered on desktop so DevTools focus never stalls',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: PrivacyShield(
              child: Scaffold(body: Center(child: Text('Workspace content'))),
            ),
          ),
        );

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(find.byType(BrandLockup), findsNothing);
        expect(find.text('Workspace content'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
