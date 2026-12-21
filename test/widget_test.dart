import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/app.dart';

void main() {
  testWidgets('arranca y muestra la pantalla de inicio', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SoliciViajeMotoApp()));
    await tester.pumpAndSettle();

    expect(find.text('SoliciViajeMoto'), findsOneWidget);
    expect(find.text('Tu mototaxi más cercano'), findsOneWidget);
  });
}
