import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vee_live/open_beta/operator_queue.dart';

void main() {
  const report = 'f047ba7e-ede1-439a-943c-9d5d14af385b';
  const removal = '5ae94e4b-bc0e-433f-a35c-eeeb127bb11d';
  final fixture = {
    'report_queue': [
      {'case_id': report, 'category': 'harassment'},
    ],
    'removal_queue': [
      {'case_id': removal},
    ],
  };

  testWidgets('default queue does not offer erasure or remove-from-room', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: OpenBetaOperatorQueue(
          load: () async => fixture,
          mark: (_) async => true,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byTooltip('حذف الحساب المطلوب'), findsNothing);
    expect(find.byTooltip('منع الرجوع للغرفة'), findsNothing);
    expect(find.text('طلب $removal'), findsOneWidget);
  });

  testWidgets(
    'same case needs confirmation and refused erasure is not success',
    (t) async {
      String? attempted;
      await t.pumpWidget(
        MaterialApp(
          home: OpenBetaOperatorQueue(
            load: () async => fixture,
            mark: (_) async => true,
            erase: (id) async {
              attempted = id;
              return false;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('حذف الحساب المطلوب'));
      await t.pumpAndSettle();
      expect(attempted, isNull);
      await t.tap(find.text('إلغاء'));
      await t.pumpAndSettle();
      expect(attempted, isNull);
      await t.tap(find.byTooltip('حذف الحساب المطلوب'));
      await t.pumpAndSettle();
      await t.tap(find.text('احذف الحساب'));
      await t.pumpAndSettle();
      expect(attempted, removal);
      expect(find.text('ما قدرناش نأكد اكتمال الإجراء.'), findsOneWidget);
      expect(find.text('اتأكد حذف حساب Vee من النظام النشط.'), findsNothing);
    },
  );
}
