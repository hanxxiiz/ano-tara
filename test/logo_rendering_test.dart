import 'dart:ui' as ui;

import 'package:anotara/components/organisms/app_main_top_bar.dart';
import 'package:anotara/widgets/auth_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the navigation and auth logos load the orange image', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(appBar: AppMainTopBar(), body: LogoBadge()),
      ),
    );
    await tester.pumpAndSettle();

    final logos = tester
        .widgetList<Image>(find.byType(Image))
        .where(
          (image) =>
              image.image is AssetImage &&
              (image.image as AssetImage).assetName == 'assets/icons/logo.png',
        );
    expect(logos.length, 2);
    expect(tester.takeException(), isNull);

    final hasOrange = await tester.runAsync(() async {
      final bytes = await rootBundle.load('assets/icons/logo.png');
      final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      final pixels = (await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final rgba = pixels.buffer.asUint8List();
      var found = false;
      for (var i = 0; i < rgba.length; i += 4) {
        if (rgba[i] > 180 &&
            rgba[i + 1] < 130 &&
            rgba[i + 2] < 90 &&
            rgba[i + 3] > 0) {
          found = true;
          break;
        }
      }
      frame.image.dispose();
      codec.dispose();
      return found;
    });
    expect(hasOrange, isTrue);
  });
}
