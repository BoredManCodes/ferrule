// Replying from a ticket's own screen.
import 'dart:convert';

import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/features/files/ticket_attachments.dart';
import 'package:ferrule/features/tickets/reply_model.dart';
import 'package:ferrule/features/tickets/ticket_detail_screen.dart';
import 'package:ferrule/features/tickets/ticket_model.dart';
import 'package:ferrule/features/tickets/ticket_repository.dart';
import 'package:ferrule/features/timer/log_reply_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _ticket = Ticket(
  id: 5,
  number: 5,
  subject: 'Printer',
  details: [for (var i = 0; i < 40; i++) 'Line $i'].join('<br>'),
  statusId: 2,
  clientId: 0,
);

class _FakeTickets implements TicketRepository {
  @override
  Future<Ticket?> get(int id) async => _ticket;

  @override
  Future<({bool ok, String? error})> addReply({
    required int ticketId,
    int clientId = 0,
    required String body,
    int replyType = 0,
    int status = 0,
    Duration timeWorked = Duration.zero,
  }) async =>
      (ok: true, error: null);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget _app(Widget home) => ProviderScope(
      retry: (_, _) => null,
      overrides: [
        itflowWebClientProvider.overrideWithValue(null),
        ticketRepositoryProvider.overrideWithValue(_FakeTickets()),
        ticketReplyStatusesProvider.overrideWith((ref, id) async => const []),
        ticketAttachmentsProvider.overrideWith((ref, id) async => const []),
        ticketProvider.overrideWith((ref, id) async => _ticket),
        ticketRepliesProvider
            .overrideWith((ref, id) async => const <TicketReply>[]),
      ],
      child: MaterialApp(home: home),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'active_timer': jsonEncode({
        'ticketId': 9,
        'startedAt': DateTime.now().toIso8601String(),
        'accumulatedMs': 0,
        'running': true,
      }),
    });
  });

  Future<String?> savedTimer() =>
      const FlutterSecureStorage().read(key: 'active_timer');

  Future<void> post(WidgetTester t, Widget sheet, String button) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(Scaffold(body: sheet)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Done');
    await t.ensureVisible(find.text(button));
    await t.tap(find.text(button));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('a reply leaves the running timer alone', (t) async {
    await post(
        t,
        const LogReplySheet(
            ticketId: 5, duration: Duration.zero, replyOnly: true),
        'Post reply');
    expect(await savedTimer(), isNotNull);
  });

  testWidgets('logging the time finishes it', (t) async {
    await post(
        t,
        const LogReplySheet(ticketId: 9, duration: Duration(minutes: 5)),
        'Save Locally');
    expect(await savedTimer(), isNull);
  });

  testWidgets('closing the reply after the keyboard pushed Reply off screen',
      (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const TicketDetailScreen(id: 5)));
    await t.pumpAndSettle();
    final reply = find.widgetWithText(FilledButton, 'Reply');
    // Only just on screen, at the bottom.
    while (reply.hitTestable().evaluate().isEmpty) {
      await t.drag(find.byType(ListView), const Offset(0, -40));
      await t.pumpAndSettle();
    }
    await t.tap(reply);
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 1200);
    await t.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Reply', skipOffstage: false),
        findsNothing);
    Navigator.of(t.element(find.byType(LogReplySheet))).pop();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
