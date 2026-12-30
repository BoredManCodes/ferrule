import 'package:ferrule/features/assets/asset_model.dart';
import 'package:ferrule/features/assets/asset_repository.dart';
import 'package:ferrule/features/assets/assets_screen.dart';
import 'package:ferrule/features/contacts/contact_model.dart';
import 'package:ferrule/features/contacts/contact_repository.dart';
import 'package:ferrule/features/contacts/contacts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _gone = '2026-01-02 03:04:05';

void main() {
  Asset asset(int id, String name, [String? archived]) => Asset.fromRow(
      {'asset_id': id, 'asset_name': name, 'asset_archived_at': archived});
  Contact contact(int id, String name, [String? archived]) => Contact.fromRow({
        'contact_id': id,
        'contact_name': name,
        'contact_archived_at': archived,
      });

  Future<void> show(WidgetTester t, Widget screen, List<String?> archived) =>
      t.pumpWidget(ProviderScope(
        overrides: [
          assetsProvider.overrideWith((ref) async => [
                for (final (i, a) in archived.indexed) asset(i + 1, 'Row $i', a)
              ]),
          contactsProvider.overrideWith((ref) async => [
                for (final (i, a) in archived.indexed)
                  contact(i + 1, 'Row $i', a)
              ]),
        ],
        child: MaterialApp(home: screen),
      ));

  for (final (name, screen) in [
    ('assets', const AssetsScreen()),
    ('contacts', const ContactsScreen()),
  ]) {
    testWidgets('$name hide archived ones until asked', (t) async {
      await show(t, screen, [null, _gone]);
      await t.pumpAndSettle();
      expect(find.text('Row 0'), findsOneWidget);
      expect(find.text('Row 1'), findsNothing);

      await t.tap(find.text('Show archived'));
      await t.pumpAndSettle();
      expect(find.text('Row 0'), findsOneWidget);
      expect(find.text('Row 1'), findsOneWidget);
      expect(find.text('Archived'), findsOneWidget);
    });

    testWidgets('$name offer no archived switch when there are none',
        (t) async {
      await show(t, screen, [null, null]);
      await t.pumpAndSettle();
      expect(find.text('Row 1'), findsOneWidget);
      expect(find.text('Show archived'), findsNothing);
    });
  }
}
