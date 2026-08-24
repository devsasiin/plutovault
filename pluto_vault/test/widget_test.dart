import 'package:flutter_test/flutter_test.dart';

import 'package:pluto_vault/main.dart';

void main() {
  testWidgets('Pluto Vault dashboard loads', (WidgetTester tester) async {
    await tester.pumpWidget(const PlutoVaultApp());

    expect(find.text('Pluto Vault'), findsOneWidget);

    expect(
      find.text('Your Investments. Your Control.'),
      findsOneWidget,
    );

    expect(
      find.text('Create / Save Vault'),
      findsOneWidget,
    );

    expect(
      find.text('Load / Decrypt Vault'),
      findsOneWidget,
    );

    expect(
      find.text('Check Vault File'),
      findsOneWidget,
    );

    expect(
      find.text('Portfolio'),
      findsOneWidget,
    );
  });
}