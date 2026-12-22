import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vee_live/open_beta/main.dart';
import 'package:vee_live/open_beta/verification_notice.dart';

void main() {
  testWidgets('entry is visibly a fixture with no active sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(const VerificationApp());
    expect(find.text(veeBeforeSignInNotice), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
  });
}
