import 'package:ferrule/features/assets/asset_detail_screen.dart';
import 'package:ferrule/features/assets/asset_model.dart';
import 'package:ferrule/features/assets/asset_repository.dart';
import 'package:ferrule/features/banners/agent_banners.dart';
import 'package:ferrule/features/banners/banner_screens.dart';
import 'package:ferrule/features/clients/client_detail_screen.dart';
import 'package:ferrule/features/clients/client_model.dart';
import 'package:ferrule/features/clients/client_repository.dart';
import 'package:ferrule/features/contacts/contact_repository.dart';
import 'package:ferrule/features/credentials/credential_repository.dart';
import 'package:ferrule/features/tickets/ticket_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Assets implements AssetRepository {
  final List<String> calls;
  _Assets(this.calls);

  @override
  Future<({bool ok, String? error})> delete(int id) async {
    calls.add('delete $id');
    return (ok: true, error: null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Clients implements ClientRepository {
  final List<String> calls;
  _Clients(this.calls);

  @override
  Future<bool> archive(int id) async {
    calls.add('archive $id');
    return true;
  }

  @override
  Future<bool> unarchive(int id) async {
    calls.add('unarchive $id');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Banners implements AgentBannerRepository {
  final List<String> calls;
  _Banners(this.calls);

  @override
  Future<BannerForm> loadForm({int? id, int? clientId}) async =>
      parseBannerForm('<form></form>');

  @override
  Future<void> delete(int id) async => calls.add('delete $id');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoCredentials extends CredentialsListNotifier {
  @override
  Future<CredentialsListState> build() async => throw 'not needed here';
}

typedef _Case = ({
  String name,
  Widget screen,
  bool archived,
  Future<void> Function(WidgetTester) open,
  String title,
  String confirm,
  String call,
});

final List<_Case> _cases = [
  (
    name: 'delete asset',
    screen: const AssetDetailScreen(id: 1),
    archived: false,
    open: (t) => t.tap(find.byTooltip('Delete')),
    title: 'Delete asset?',
    confirm: 'Delete',
    call: 'delete 1',
  ),
  (
    name: 'archive client',
    screen: const ClientDetailScreen(id: 1),
    archived: false,
    open: (t) => t.tap(find.byTooltip('Archive')),
    title: 'Archive client?',
    confirm: 'Archive',
    call: 'archive 1',
  ),
  (
    name: 'unarchive client',
    screen: const ClientDetailScreen(id: 1),
    archived: true,
    open: (t) => t.tap(find.byTooltip('Unarchive')),
    title: 'Unarchive client?',
    confirm: 'Unarchive',
    call: 'unarchive 1',
  ),
  (
    name: 'delete banner',
    screen: const BannerFormScreen(id: 1),
    archived: false,
    open: (t) async {
      await t.tap(find.byType(PopupMenuButton<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
    },
    title: 'Delete this banner?',
    confirm: 'Delete',
    call: 'delete 1',
  ),
];

/// Opens the case's dialog with the screen inside a shell route, as in the
/// app: the dialog sits on the root navigator, the screen on the shell's.
Future<List<String>> _openDialog(WidgetTester t, _Case c) async {
  final calls = <String>[];
  final router = GoRouter(initialLocation: '/list', routes: [
    ShellRoute(builder: (_, __, child) => Scaffold(body: child), routes: [
      GoRoute(path: '/list', builder: (_, __) => const Text('List')),
      GoRoute(path: '/detail', builder: (_, __) => c.screen),
    ]),
  ]);
  addTearDown(router.dispose);
  await t.pumpWidget(ProviderScope(
    retry: (_, __) => null,
    overrides: [
      assetRepositoryProvider.overrideWithValue(_Assets(calls)),
      clientRepositoryProvider.overrideWithValue(_Clients(calls)),
      agentBannerRepositoryProvider.overrideWithValue(_Banners(calls)),
      assetProvider
          .overrideWith((ref, id) async => Asset(id: id, name: 'Laptop')),
      clientProvider.overrideWith((ref, id) async => Client(
          id: id, name: 'Acme', archivedAt: c.archived ? DateTime(2026) : null)),
      assetsProvider.overrideWith((ref) async => []),
      clientAssetsProvider.overrideWith((ref, id) async => []),
      clientsProvider.overrideWith((ref) async => []),
      clientLocationsProvider.overrideWith((ref, id) async => []),
      clientBannersProvider
          .overrideWith((ref, id) async => const ClientBannerState()),
      contactsProvider.overrideWith((ref) async => []),
      ticketsProvider.overrideWith((ref) async => []),
      credentialsListProvider.overrideWith(_NoCredentials.new),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await t.pumpAndSettle();
  router.push('/detail');
  await t.pumpAndSettle();
  await c.open(t);
  await t.pumpAndSettle();
  expect(find.text(c.title), findsOneWidget);
  return calls;
}

void main() {
  for (final c in _cases) {
    testWidgets('${c.name}: Cancel closes only the dialog', (t) async {
      final calls = await _openDialog(t, c);
      await t.tap(find.widgetWithText(TextButton, 'Cancel'));
      await t.pumpAndSettle();
      expect(find.text(c.title), findsNothing);
      expect(find.byWidget(c.screen), findsOneWidget);
      expect(calls, isEmpty);
    });

    testWidgets('${c.name}: ${c.confirm} closes the dialog and does it',
        (t) async {
      final calls = await _openDialog(t, c);
      await t.tap(find.widgetWithText(FilledButton, c.confirm));
      await t.pumpAndSettle();
      expect(find.text(c.title), findsNothing);
      expect(calls, [c.call]);
    });
  }
}
