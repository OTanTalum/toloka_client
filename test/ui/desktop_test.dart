import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:toloka_client/storage/subtitle_settings.dart';
import 'package:toloka_client/torrent/subtitle_tracks.dart';
import 'package:toloka_client/ui/desktop_player_controls.dart';
import 'package:toloka_client/ui/next_episode.dart';
import 'package:toloka_client/ui/player_controls.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/theme.dart';
import 'package:toloka_client/ui/title_page.dart';

import 'fake_player.dart';
import 'fake_subtitles.dart';
import 'pump_app.dart';

void main() {
  const window = Size(1000, 740);

  Future<TestGesture> mouse(WidgetTester tester, Offset position) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: position);
    addTearDown(gesture.removePointer);
    await tester.pumpAndSettle();
    return gesture;
  }

  group('застосунок', () {
    Future<void> openFirst(WidgetTester tester) async {
      await tester.tap(find.text('Докладніше'));
      await tester.pumpAndSettle();
      expect(find.byType(TitlePage), findsOne);
    }

    testWidgets('Esc і бокова кнопка миші повертають назад', (tester) async {
      await pumpApp(tester, desktop: true, size: window);
      await openFirst(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(TitlePage), findsNothing);

      await openFirst(tester);
      await tester.tapAt(const Offset(500, 700), buttons: kBackMouseButton);
      await tester.pumpAndSettle();
      expect(find.byType(TitlePage), findsNothing);
    });

    testWidgets('Ctrl+F відкриває пошук із готовим полем', (tester) async {
      await pumpApp(tester, desktop: true, size: window);
      Future<void> press() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      bool typing() => tester
          .widget<EditableText>(find.byType(EditableText))
          .focusNode
          .hasFocus;
      await press();
      expect(typing(), isTrue);
      // Повторно, коли розділ уже відкривали.
      await openTab(tester, 'Головна');
      await press();
      expect(typing(), isTrue);
    });

    testWidgets('стрілка гортає ряд під мишею', (tester) async {
      await pumpApp(tester, desktop: true, size: window);
      final rail = find
          .byWidgetPredicate(
            (w) => w is ListView && w.scrollDirection == Axis.horizontal,
          )
          .first;
      expect(find.byTooltip('Далі'), findsNothing);
      await tester.ensureVisible(rail);
      await tester.pumpAndSettle();
      await mouse(tester, tester.getCenter(rail));
      expect(find.byTooltip('Назад'), findsNothing);
      await tester.tap(find.byTooltip('Далі'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Назад'), findsOne);
    });

    testWidgets('на планшеті настільних елементів немає', (tester) async {
      await pumpApp(tester, size: window);
      expect(find.byIcon(Icons.refresh), findsNothing);
    });
  });

  group('плеєр', () {
    late Player player;

    // Плеєр має власні таймери, pumpAndSettle їх не дочекався б.
    Future<void> wait(WidgetTester tester, [int milliseconds = 300]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: milliseconds));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> show(WidgetTester tester) async {
      tester.view.physicalSize = window;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final database = memoryDatabase();
      addTearDown(database.close);
      final subtitles = PlayerSubtitles(
        FakeSubtitleEngine([subtitleTrack(1, lang: 'ukr', selected: true)]),
      );
      addTearDown(subtitles.dispose);
      await subtitles.refresh(const SubtitleSettings());
      final next = NextEpisode(onPlay: (_) {});
      addTearDown(next.dispose);
      final status = ValueNotifier('Завантажено 23%');
      addTearDown(status.dispose);
      player = fakePlayer();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: appTheme(),
            home: PlayerFrame(
              title: 'Фільм',
              status: status,
              desktop: true,
              child: DesktopPlayerControls(
                video: FakeVideo(player),
                subtitles: subtitles,
                next: next,
                title: 'Фільм',
                status: status,
              ),
            ),
          ),
        ),
      );
      await wait(tester);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }

    testWidgets('відео на все вікно, клавіші керують ним', (tester) async {
      await show(tester);
      expect(tester.getSize(find.byType(Video)), window);
      final start = player.state.position;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(player.state.position, start + const Duration(seconds: 10));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(player.state.playing, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(player.state.volume, 95);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(player.state.volume, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(player.state.volume, 95);
      await close(tester);
    });

    testWidgets('швидкість діє, хоча керування вже сховалося', (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('Швидкість'));
      await wait(tester, 4000);
      await wait(tester);
      expect(find.byTooltip('Швидкість'), findsNothing);
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<double>, '1,5×'),
      );
      await wait(tester);
      expect(player.state.rate, 1.5);
      expect(player.state.playing, isTrue);
      await close(tester);
    });
  });
}
