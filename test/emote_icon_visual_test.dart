import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/emotes.dart';
import 'package:stone_and_banner/ui/emote_icon.dart';

const _names = {
  '👋': 'wave',
  '😄': 'laugh',
  '😤': 'angry',
  '😏': 'smirk',
  '👏': 'clap',
  '🤝': 'handshake',
  '😎': 'cool',
  '👉⌚': 'hurry-up',
  '🙄': 'eye-roll',
  '😂': 'tears',
  '🤔': 'thinking',
  '😈': 'devil',
};

void main() {
  test(
    'every reaction has complete antialiased assets at each resolution',
    () async {
      expect(_names.keys.toSet(), {...gameEmotes, '😄', '😈'});
      for (final name in _names.values) {
        for (final height in [24, 48, 96, 192, 384]) {
          final data = await rootBundle.load(
            'assets/icons/emotes/$name-$height.png',
          );
          final codec = await ui.instantiateImageCodec(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
          final image = (await codec.getNextFrame()).image;
          expect(image.height, height, reason: name);
          expect(
            image.width,
            name == 'hurry-up' ? (height * 1.35).round() : height,
          );
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          var transparent = 0;
          var opaque = 0;
          var partial = 0;
          for (var i = 3; i < bytes.lengthInBytes; i += 4) {
            final alpha = bytes.getUint8(i);
            if (alpha == 0) {
              transparent++;
            } else if (alpha == 255) {
              opaque++;
            } else {
              partial++;
            }
          }
          expect(
            transparent,
            greaterThan(0),
            reason: '$name-$height background',
          );
          expect(opaque, greaterThan(0), reason: '$name-$height foreground');
          expect(partial, greaterThan(0), reason: '$name-$height antialiasing');
          image.dispose();
          codec.dispose();
        }
      }
    },
  );

  for (final dpr in [1.0, 2.0, 3.0]) {
    for (final brightness in [Brightness.dark, Brightness.light]) {
      testWidgets('complete emote gallery at ${dpr}x in ${brightness.name}', (
        tester,
      ) async {
        tester.view.physicalSize = Size(900 * dpr, 370 * dpr);
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final background = brightness == Brightness.dark
            ? const Color(0xff101e25)
            : const Color(0xfff9f6ee);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(brightness: brightness),
            home: ColoredBox(
              color: background,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final size in [94.0, 38.0, 24.0, 17.0])
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 4,
                      runSpacing: 2,
                      children: [
                        for (final emoji in _names.keys)
                          SizedBox(
                            width: size * 1.4,
                            height: size + 8,
                            child: Center(
                              child: GameEmoteIcon(
                                emoji,
                                key: ValueKey('$emoji-$size'),
                                size: size,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
        final images = find.byType(Image);
        expect(images, findsNWidgets(48));
        // Golden tests must wait for actual decoded pixels, not just a frame.
        await tester.runAsync(() async {
          await Future.wait([
            for (final element in images.evaluate())
              precacheImage((element.widget as Image).image, element),
          ]);
        });
        await tester.pumpAndSettle();
        for (final size in [94.0, 38.0, 24.0, 17.0]) {
          for (final emoji in _names.keys) {
            final icon = find.byKey(ValueKey('$emoji-$size'));
            final actual = tester.getSize(icon);
            expect(actual.height, size);
            expect(actual.width, emoji == '👉⌚' ? size * 1.35 : size);
          }
        }
        for (final label in [
          'Laughing face',
          'Cheeky face',
          'Cheeky devil emoji',
          'Sunglasses face',
          'Hurry up – pointing at a watch',
        ]) {
          expect(find.bySemanticsLabel(label), findsNWidgets(4));
        }
        expect(tester.takeException(), isNull);
        if (dpr <= 2) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              'goldens/emote_set_${dpr.toInt()}x_${brightness.name}.png',
            ),
          );
        }
      });
    }
  }
}
