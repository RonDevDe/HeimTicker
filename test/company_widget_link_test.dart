import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/store.dart';
import 'package:tvlight/ui/company_page.dart';
import 'package:tvlight/ui/widget_editor.dart';

void main() {
  testWidgets('Firmenbereich als Widget mit aktuellem Unternehmen öffnen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    addTearDown(() async {
      appStore.instruments.clear();
      await tester.binding.setSurfaceSize(null);
    });
    appStore.instruments['company'] = Instrument(id: 'company', name: 'Test AG', symbol: 'TEST');
    await tester.pumpWidget(const MaterialApp(home: CompanyPage(instrumentId: 'company')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kennzahlen').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Als Widget übernehmen'));
    await tester.pumpAndSettle();
    final editor = tester.widget<WidgetEditorPage>(find.byType(WidgetEditorPage));
    expect(editor.preset!.instrumentId, 'company');
    expect(editor.preset!.type, 'FIRMA');
    expect(editor.preset!.toJson()['module'], 'KENNZAHLEN');
    expect(appStore.tiles, isEmpty);
  });
}
