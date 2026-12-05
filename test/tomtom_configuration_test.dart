import 'dart:convert';

import 'package:anotara/features/itinerary/data/tomtom_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ConfigurationBundle extends CachingAssetBundle {
  _ConfigurationBundle(this.contents);
  final String? contents;

  @override
  Future<ByteData> load(String key) async {
    expect(key, TomTomService.configurationAsset);
    if (contents == null) throw FlutterError('Configuration asset is absent');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(contents!)));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const buildKey = String.fromEnvironment('TOMTOM_API_KEY');

  tearDown(
    () => TomTomService.loadLocalConfiguration(
      bundle: _ConfigurationBundle(null),
    ),
  );

  test(
    'startup asset supplies the client key without build flags; explicit defines retain precedence',
    () async {
      await TomTomService.loadLocalConfiguration(
        bundle: _ConfigurationBundle(
          '{"TOMTOM_API_KEY":"  client-test-key  "}',
        ),
      );
      final service = TomTomService.fromEnvironment();
      // Keep even a CI-provided key out of failure messages.
      expect(
        service.apiKey == (buildKey.isEmpty ? 'client-test-key' : buildKey),
        isTrue,
      );
      service.dispose();
    },
  );

  test(
    'missing, malformed and placeholder configuration do not block app startup',
    () async {
      for (final contents in [
        null,
        '{',
        '[]',
        '{}',
        '{"TOMTOM_API_KEY":123}',
        '{"TOMTOM_API_KEY":"YOUR_TOMTOM_API_KEY"}',
      ]) {
        await TomTomService.loadLocalConfiguration(
          bundle: _ConfigurationBundle(contents),
        );
        final service = TomTomService.fromEnvironment();
        expect(service.apiKey == buildKey, isTrue);
        service.dispose();
      }
    },
  );

  test(
    'a failed configuration reload clears the previous local value',
    () async {
      await TomTomService.loadLocalConfiguration(
        bundle: _ConfigurationBundle('{"TOMTOM_API_KEY":"old-test-key"}'),
      );
      await TomTomService.loadLocalConfiguration(
        bundle: _ConfigurationBundle(null),
      );
      final service = TomTomService.fromEnvironment();
      expect(service.apiKey == buildKey, isTrue);
      service.dispose();
    },
  );

  test(
    'normal Flutter commands bundle the configuration directory and any local key',
    () async {
      final template = jsonDecode(
        await rootBundle.loadString('assets/config/tomtom.example.json'),
      );
      expect(template['TOMTOM_API_KEY'], 'YOUR_TOMTOM_API_KEY');
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      if (manifest.listAssets().contains(TomTomService.configurationAsset)) {
        await TomTomService.loadLocalConfiguration();
        final service = TomTomService.fromEnvironment();
        expect(service.apiKey.isNotEmpty, isTrue);
        service.dispose();
      }
    },
  );
}
