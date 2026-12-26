import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:toloka_client/storage/subtitle_settings.dart';
import 'package:toloka_client/torrent/subtitle_tracks.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/player/desktop_player_controls.dart';
import 'package:toloka_client/ui/player/mini_window.dart';
import 'package:toloka_client/ui/player/next_episode.dart';
import 'package:toloka_client/ui/player/player_controls.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/together/player_room.dart';
import 'package:toloka_client/ui/title/title_page.dart';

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

    testWidgets('клік спрацьовує, хоча миша трохи зсунулася', (tester) async {
      await pumpApp(tester, desktop: true, size: window);
      final gesture = await mouse(tester, Offset.zero);
      for (final label in ['Фільми', 'Серіали', 'Усе']) {
        final chip = find.widgetWithText(ChoiceChip, label);
        await gesture.down(tester.getCenter(chip));
        await gesture.moveBy(const Offset(0, 3));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      }
    });

    testWidgets('ряд можна тягнути мишею', (tester) async {
      await pumpApp(tester, desktop: true, size: window);
      final rail = find
          .byWidgetPredicate(
            (w) => w is ListView && w.scrollDirection == Axis.horizontal,
          )
          .first;
      await tester.ensureVisible(rail);
      await tester.pumpAndSettle();
      await tester.drag(
        rail,
        const Offset(-200, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<ListView>(rail).controller!.offset, greaterThan(0));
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
      final room = PlayerRoom(isAway: () => false);
      addTearDown(room.dispose);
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
                room: room,
                onStartRoom: () async => null,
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

    group('маленьке вікно', () {
      const mini = Size(480, 270);
      late List<(String, Object?)> calls;

      // Вікно зменшує Windows, тут це робить заглушка.
      void mockWindow(WidgetTester tester) {
        calls = [];
        const channel = MethodChannel('toloka_client/window');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add((call.method, call.arguments));
          // Відповідь Windows надходить згодом, а не посеред побудови кадру.
          await Future<void>.delayed(Duration.zero);
          if (call.method == 'openMini') tester.view.physicalSize = mini;
          if (call.method == 'closeMini') tester.view.physicalSize = window;
          return null;
        });
        // Без відповіді media_kit не закінчив би перехід на весь екран.
        const video = MethodChannel('com.alexmercerind/media_kit_video');
        messenger.setMockMethodCallHandler(video, (_) async => null);
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          messenger.setMockMethodCallHandler(video, null);
        });
      }

      testWidgets('кнопка відкриває, Esc повертає у плеєр', (tester) async {
        mockWindow(tester);
        await show(tester);
        await tester.tap(find.byTooltip('Поверх усіх вікон'));
        await wait(tester);
        expect(calls, [('openMini', 1920 / 1080)]);
        expect(tester.getSize(find.byType(Video)), mini);
        expect(find.byType(MiniControls), findsOne);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(player.state.playing, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await wait(tester);
        expect(calls.last.$1, 'closeMini');
        expect(find.byType(MiniControls), findsNothing);
        expect(find.byType(DesktopPlayerControls), findsOne);

        // Клавіші діють і після повернення.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(player.state.playing, isTrue);
        await close(tester);
      });

      testWidgets('з повного екрана і назад', (tester) async {
        mockWindow(tester);
        await show(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await wait(tester);
        expect(find.byType(Video), findsOne);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await wait(tester);
        expect(find.byType(MiniControls), findsOne);
        expect(
          tester.state<VideoState>(find.byType(Video)).isFullscreen(),
          isFalse,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await wait(tester);
        expect(find.byType(MiniControls), findsNothing);
        expect(
          tester.state<VideoState>(find.byType(Video)).isFullscreen(),
          isTrue,
        );
        await close(tester);
      });

      testWidgets('відео тягне вікно, а краї змінюють розмір', (tester) async {
        mockWindow(tester);
        await show(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await wait(tester);
        calls.clear();
        await tester.dragFrom(
          const Offset(100, 100),
          const Offset(40, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.tapAt(
          const Offset(478, 268),
          kind: PointerDeviceKind.mouse,
        );
        await wait(tester);
        expect(calls, [
          ('dragMini', WindowHit.caption.code),
          ('dragMini', WindowHit.bottomRight.code),
        ]);
        expect(player.state.playing, isTrue);
        await close(tester);
      });

      testWidgets('кнопки ховаються, клік ставить паузу', (tester) async {
        mockWindow(tester);
        await show(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await wait(tester);
        expect(find.byTooltip('Повернути вікно'), findsOne);
        await wait(tester, 3000);
        expect(find.byTooltip('Повернути вікно'), findsNothing);
        await tester.tapAt(const Offset(100, 100));
        await wait(tester);
        expect(player.state.playing, isFalse);
        await tester.tap(find.byTooltip('Повернути вікно'));
        await wait(tester);
        expect(find.byType(MiniControls), findsNothing);
        await close(tester);
      });

      testWidgets('закритий плеєр повертає звичайне вікно', (tester) async {
        mockWindow(tester);
        await show(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await wait(tester);
        await close(tester);
        expect(calls.last.$1, 'closeMini');
      });
    });
  });
}
