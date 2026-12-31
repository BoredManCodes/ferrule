import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/core/settings/app_settings.dart';
import 'package:ferrule/core/settings/branding.dart';
import 'package:ferrule/core/storage/secure_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Result = ({String? accent, String? name, bool refused});

class _FakeWeb extends ItflowWebClient {
  final List<_Result> results;
  int calls = 0;
  _FakeWeb(this.results)
      : super(baseUrl: 'https://itflow.example', email: 'a', password: 'b');

  @override
  Future<_Result> fetchInstanceBranding() async =>
      results[calls++ < results.length ? calls - 1 : results.length - 1];
}

const _found = (accent: 'teal', name: 'Example', refused: false);
const _nothing = (accent: null, name: 'Example', refused: false);
const _refused = (accent: null, name: 'Example', refused: true);

/// Signs in and detects from the credentials listener, as the app does.
Future<(ProviderContainer, _FakeWeb)> _signIn(
    WidgetTester tester, List<_Result> results) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final web = _FakeWeb(results);
  final c = ProviderContainer(overrides: [
    itflowWebClientProvider.overrideWith((ref) =>
        ref.watch(credentialsProvider).value?.hasWebCreds ?? false
            ? web
            : null),
  ]);
  addTearDown(c.dispose);
  c.listen(credentialsProvider, (_, next) {
    if (next.value != null) c.read(brandingProvider.notifier).detect();
  });
  await c.read(credentialsProvider.future);
  expect(c.read(itflowWebClientProvider), isNull);
  await c.read(credentialsProvider.notifier).save(const Credentials(
        instanceUrl: 'https://itflow.example',
        apiKey: 'k',
        webEmail: 'a',
        webPassword: 'b',
      ));
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 30));
  await tester.pump(const Duration(seconds: 30));
  return (c, web);
}

void main() {
  testWidgets('signing in picks up the accent with the new login',
      (tester) async {
    final (c, web) = await _signIn(tester, [_found]);
    expect(web.calls, 1);
    expect(c.read(appSettingsProvider).value!.cachedInstanceAccent, 'teal');
    expect(c.read(brandingProvider), BrandingStatus.idle);
  });

  testWidgets('tries again when the first go finds nothing', (tester) async {
    final (c, web) = await _signIn(tester, [_nothing, _found]);
    expect(web.calls, 2);
    expect(c.read(appSettingsProvider).value!.cachedInstanceAccent, 'teal');
  });

  testWidgets('gives up and says so', (tester) async {
    final (c, web) = await _signIn(tester, [_nothing]);
    expect(web.calls, 3);
    expect(c.read(brandingProvider), BrandingStatus.failed);
  });

  testWidgets('does not repeat a refused login', (tester) async {
    final (c, web) = await _signIn(tester, [_refused]);
    expect(web.calls, 1);
    expect(c.read(brandingProvider), BrandingStatus.failed);
  });
}
