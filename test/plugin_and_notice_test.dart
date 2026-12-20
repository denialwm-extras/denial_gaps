import 'dart:convert';

import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_gaps/denial_gaps.dart';
import 'package:denial_gaps/src/gaps.dart' show gapsActionMonitor;
import 'package:denial_gaps/src/notice.dart';
import 'package:denial_gaps/src/strings.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

// The rules Denial applies when it publishes plugin actions.
final _identity = RegExp(r'^[a-z0-9_]+\.[A-Za-z0-9_.-]+$');

bool _validText(String value, int limit) =>
    utf8.encode(value).length <= limit &&
    !value.runes.any((rune) => rune < 32 || (rune >= 127 && rune <= 159));

Widget _inLanguage(
  String code,
  Widget child, {
  bool reduceMotion = false,
  double textScale = 1,
}) => MediaQuery(
  data: MediaQueryData(
    size: const Size(800, 600),
    disableAnimations: reduceMotion,
    textScaler: TextScaler.linear(textScale),
  ),
  child: Localizations(
    locale: Locale(code),
    delegates: const [DefaultWidgetsLocalizations.delegate],
    child: Directionality(textDirection: TextDirection.ltr, child: child),
  ),
);

void main() {
  group('plugin parts', () {
    const ShellAction action = GapsToggleAction();

    testWidgets('the action has a valid ID and short texts', (t) async {
      expect(_identity.hasMatch(action.id), isTrue);
      expect(action.id, 'denial_gaps.toggle');
      for (final code in ['en', 'pt']) {
        late BuildContext context;
        await t.pumpWidget(
          _inLanguage(
            code,
            Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        );
        expect(_validText(action.label(context), 128), isTrue);
        expect(_validText(action.description(context), 512), isTrue);
      }
    });

    test('the action only rings the bell, with the screen if named', () {
      final before = gapsToggleRequests.value;
      action.invoke(ShellActionContext(services: NoServices(), monitorId: 2));
      expect(gapsToggleRequests.value, before + 1);
      expect(gapsActionMonitor, 2);
      action.invoke(ShellActionContext(services: NoServices()));
      expect(gapsActionMonitor, isNull);
      gapsActionMonitor = null;
    });

    test('the notice sits in the middle of each screen', () {
      const surface = GapsNoticeSurface();
      final placement = surface.place(environment())!;
      expect(placement.bounds.center, const Offset(960, 540));
      expect(placement.bounds.size, noticeBox);
      expect(placement.visible, isTrue);
      // Every screen has one, so the focused window's screen can answer;
      // a screen kept only for input has none.
      expect(
        surface.place(environment(main: false))!.bounds.center,
        const Offset(960, 540),
      );
      expect(surface.place(environment(inputOnly: true)), isNull);
      expect(surface.place(environment(locked: true))!.visible, isFalse);
      final small = surface.place(
        environment(screen: const Rect.fromLTWH(100, 0, 300, 100)),
      )!;
      expect(small.bounds.center, const Offset(250, 50));
      expect(small.bounds.width, 300);
      expect(surface.layer, ShellSurfaceLayer.aboveWindows);
    });

    test('it centers on the free area, without the bars', () {
      const surface = GapsNoticeSurface();
      final placement = surface.place(
        environment(workArea: const Rect.fromLTWH(0, 40, 1920, 1040)),
      )!;
      expect(placement.bounds.center, const Offset(960, 560));
      expect(placement.bounds.size, noticeBox);
      // A free area that is not on this screen falls back to the screen.
      final off = surface.place(
        environment(workArea: const Rect.fromLTWH(4000, 0, 100, 100)),
      )!;
      expect(off.bounds.center, const Offset(960, 540));
    });

    test('there is no Settings page; the action says what it does', () {
      final pt = GapsStrings.forLanguage('pt');
      expect(pt.actionDescription, contains('abre os controles'));
      // The plugin's parts: the action and the surface. Discovery checks
      // the same from outside (see R3_RESULT.md).
      const List<Object> parts = [GapsToggleAction(), GapsNoticeSurface()];
      expect(parts.whereType<ShellAction>(), hasLength(1));
      expect(parts.whereType<ShellSurface>(), hasLength(1));
    });
  });

  group('the shortcut on screen', () {
    late MemoryStore store;
    late ProviderContainer container;
    late FakeShortcuts keys;

    Future<void> show(
      WidgetTester t, {
      required List<DenialWindow> windows,
      int? focused,
      bool screenFullscreen = false,
      String language = 'pt',
      FakeShortcuts? shortcuts,
      Map<String, Object> plugins = const {},
      bool reduceMotion = false,
      double textScale = 1,
    }) async {
      store = MemoryStore(settingsWith(6, plugins));
      keys = shortcuts ?? FakeShortcuts([binding('Super+A')]);
      container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          shellControllerProvider.overrideWith(
            () => FakeShell(windows, focused: focused),
          ),
          shortcutConfigurationProvider.overrideWith(() => keys),
        ],
      );
      addTearDown(container.dispose);
      container.read(shellSettingsProvider);
      await t.pump();
      await t.pump();
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _inLanguage(
            language,
            reduceMotion: reduceMotion,
            textScale: textScale,
            GapsNoticeView(
              surface: ShellSurfaceContext(
                environment: environment(fullscreen: screenFullscreen),
                events: const Stream.empty(),
                services: NoServices(),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump();
    }

    double padding() =>
        container.read(shellSettingsProvider).layout.maximizePadding;

    // Waits past the guard against one press seen twice.
    Future<void> press(WidgetTester t) async {
      const GapsToggleAction().invoke(
        ShellActionContext(services: NoServices()),
      );
      await t.pump();
      await t.pump(bounceGuard + const Duration(milliseconds: 50));
    }

    bool on() =>
        GapsOptions.enabled.read(container.read(shellSettingsProvider));

    double opacity(WidgetTester t) =>
        t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

    final pill = find.byKey(const ValueKey('denial_gaps.notice'));
    final panel = find.byKey(const ValueKey('denial_gaps.panel'));

    Future<void> closePanel(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('denial_gaps.panel.close')));
      await t.pump();
      await t.pump(leaveTime);
      await t.pump();
      expect(panel, findsNothing);
    }

    testWidgets('a normal window: on opens the panel, off shows the notice', (
      t,
    ) async {
      await show(t, windows: [window(1)], focused: 1);
      expect(pill, findsNothing);
      expect(panel, findsNothing);

      await press(t);
      expect(padding(), 16);
      expect(panel, findsOneWidget);
      expect(pill, findsNothing, reason: 'turning on shows the panel only');
      expect(find.text('Ligado · vale para todos os lados'), findsOneWidget);
      await closePanel(t);
      expect(padding(), 16, reason: 'closing keeps it on');

      await press(t);
      expect(padding(), 6);
      expect(panel, findsNothing);
      expect(find.text('Espaço desligado'), findsOneWidget);
      expect(find.text('Seu espaço de antes voltou'), findsOneWidget);
      expect(opacity(t), 1);
      await t.pump(noticeTime);
      expect(opacity(t), 0);
    });

    testWidgets('a full screen window: nothing changes, short warning', (
      t,
    ) async {
      await show(t, windows: [window(1, fullscreen: true)], focused: 1);
      await press(t);
      expect(padding(), 6);
      expect(
        GapsOptions.enabled.read(container.read(shellSettingsProvider)),
        isFalse,
      );
      expect(find.text('Espaço em pausa'), findsOneWidget);
      expect(find.text('Saia da tela cheia para usar'), findsOneWidget);
      await t.pump(noticeTime);
    });

    testWidgets('a maximized window: nothing changes, short warning', (
      t,
    ) async {
      await show(
        t,
        windows: [window(1), window(2, maximized: true)],
        focused: 2,
        language: 'en',
      );
      await press(t);
      expect(padding(), 6);
      expect(find.text('Gaps paused'), findsOneWidget);
      expect(
        find.text('Restore the maximized window to use it'),
        findsOneWidget,
      );
      await t.pump(noticeTime);
    });

    testWidgets('a full screen output blocks it too', (t) async {
      await show(t, windows: const [], screenFullscreen: true);
      await press(t);
      expect(padding(), 6);
      await t.pump(noticeTime);
    });

    testWidgets('a maximized window in the background does not block', (
      t,
    ) async {
      await show(
        t,
        windows: [window(1), window(2, maximized: true)],
        focused: 1,
      );
      await press(t);
      expect(padding(), 16);
      await t.pump(noticeTime);
    });

    testWidgets('a change from elsewhere applies at once', (t) async {
      await show(t, windows: const []);
      final controller = container.read(shellSettingsProvider.notifier);
      controller.setPluginOption(GapsOptions.enabled.id, true);
      await t.pump();
      expect(padding(), 16);
      await t.pump(const Duration(milliseconds: 200));
      controller.setPluginOption(GapsOptions.gapPx.id, 28);
      await t.pump();
      expect(padding(), 28);
      controller.setPluginOption(GapsOptions.enabled.id, false);
      await t.pump();
      expect(padding(), 6);
      expect(pill, findsNothing);
      expect(panel, findsNothing);
    });

    testWidgets('Ctrl+T uses the saved size', (t) async {
      await show(
        t,
        windows: [window(1)],
        focused: 1,
        plugins: {GapsOptions.gapPx.id: 42},
      );
      await press(t);
      expect(padding(), 42);
      expect(
        find.byKey(const ValueKey('denial_gaps.panel.value')),
        findsOneWidget,
      );
      expect(find.text('42'), findsOneWidget);
      await closePanel(t);
    });

    testWidgets('an old size is carried to the slider once', (t) async {
      await show(t, windows: const [], plugins: {GapsOptions.size.id: 'large'});
      final now = container.read(shellSettingsProvider);
      expect(now.plugins.values[GapsOptions.gapPx.id], 28);
      expect(now.plugins.values[GapsOptions.size.id], 'large');
      expect(panel, findsNothing);
    });

    testWidgets('every saved key stays, with no Settings page', (t) async {
      await show(
        t,
        windows: const [],
        plugins: {
          GapsOptions.enabled.id: true,
          GapsOptions.size.id: 'small',
          GapsOptions.gapPx.id: 30,
          GapsOptions.saved.id: 6,
          GapsOptions.shortcutOffered.id: true,
        },
      );
      final values = container.read(shellSettingsProvider).plugins.values;
      expect(values[GapsOptions.enabled.id], true);
      expect(values[GapsOptions.size.id], 'small');
      expect(values[GapsOptions.gapPx.id], 30);
      expect(values[GapsOptions.saved.id], 6);
      expect(values[GapsOptions.shortcutOffered.id], true);
      expect(padding(), 30);
    });

    testWidgets('the off notice sits in the center and ignores clicks', (
      t,
    ) async {
      await show(
        t,
        windows: [window(1)],
        focused: 1,
        plugins: {GapsOptions.enabled.id: true},
      );
      await press(t);
      expect(on(), isFalse);
      expect(t.getCenter(pill), const Offset(400, 300));
      final ignore = t.widget<IgnorePointer>(
        find.ancestor(of: pill, matching: find.byType(IgnorePointer)).last,
      );
      expect(ignore.ignoring, isTrue);
      final open = t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(open.duration, enterTime);
      await t.pump(noticeTime);
      final leave = t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(leave.duration, leaveTime);
      await t.pump(leaveTime);
      expect(t.getCenter(pill).dy, greaterThan(300), reason: 'it drops away');
    });

    testWidgets('at 200% text the maximized hint gets two lines', (t) async {
      await show(
        t,
        windows: [window(1, maximized: true)],
        focused: 1,
        textScale: 2,
      );
      await press(t);
      expect(t.takeException(), isNull);
      final hint = find.text('Restaure a janela maximizada para usar');
      expect(hint, findsOneWidget);
      // The test font draws every letter as a wide square, so it needs more
      // room than a real font; here it only checks the pill grows to fit
      // two lines instead of cutting the first one.
      final paragraph = t.renderObject<RenderParagraph>(hint);
      expect(paragraph.size.height, greaterThan(24 * 1.5));
      expect(t.getSize(pill).width, lessThanOrEqualTo(420));
      expect(t.getSize(pill).height, greaterThan(64));
      await t.pump(noticeTime);
    });

    testWidgets('read aloud: the panel state line and the notice only', (
      t,
    ) async {
      await show(t, windows: [window(1)], focused: 1);
      bool live(Finder of) => t
          .widgetList<Semantics>(
            find.ancestor(of: of, matching: find.byType(Semantics)),
          )
          .any((semantics) => semantics.properties.liveRegion ?? false);
      await press(t);
      expect(live(find.text('Ligado · vale para todos os lados')), isTrue);
      expect(live(find.text('Espaço entre janelas')), isFalse);
      expect(live(find.text('16')), isFalse);
      expect(live(find.text('Restaurar padrão')), isFalse);
      final dialog = t
          .widgetList<Semantics>(
            find.ancestor(of: panel, matching: find.byType(Semantics)),
          )
          .where((semantics) => semantics.properties.scopesRoute ?? false)
          .single;
      expect(dialog.properties.namesRoute, isTrue);
      expect(dialog.properties.label, 'Espaço entre janelas');
      await closePanel(t);
      await press(t);
      expect(live(pill), isTrue);
      await t.pump(noticeTime);
    });

    testWidgets('reduced motion: fade only, nothing moves', (t) async {
      await show(t, windows: [window(1)], focused: 1, reduceMotion: true);
      const GapsToggleAction().invoke(
        ShellActionContext(services: NoServices()),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(t.getCenter(panel), const Offset(400, 300), reason: 'no rise');
      await t.pump(reducedFade);
      final fade = t.widget<Opacity>(
        find.ancestor(of: panel, matching: find.byType(Opacity)).first,
      );
      expect(fade.opacity, 1, reason: 'in after the short fade');
      await t.pump(bounceGuard);
      await t.tap(find.byKey(const ValueKey('denial_gaps.panel.close')));
      await t.pump();
      await t.pump(reducedFade);
      await t.pump();
      expect(panel, findsNothing);

      await press(t);
      final painter = t
          .widgetList<CustomPaint>(
            find.descendant(of: pill, matching: find.byType(CustomPaint)),
          )
          .map((paint) => paint.painter)
          .whereType<GapsWindowsPainter>()
          .single;
      expect(painter.drawing, GapsDrawing.closed);
      expect(painter.open, 1);
      expect(
        t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).duration,
        reducedFade,
      );
      expect(t.getCenter(pill), const Offset(400, 300));
      await t.pump(noticeTime);
      await t.pump(reducedFade);
      expect(opacity(t), 0);
      expect(t.getCenter(pill), const Offset(400, 300), reason: 'no movement');
    });

    bool offered() =>
        GapsOptions.shortcutOffered.read(container.read(shellSettingsProvider));

    testWidgets('Ctrl+T is added once when free', (t) async {
      await show(t, windows: const []);
      await t.pump();
      expect(keys.added.map((b) => b.shortcut), ['Ctrl+T']);
      final target = keys.added.single.target;
      expect(
        target is DenialShortcutPluginActionTarget &&
            target.id == 'denial_gaps.toggle',
        isTrue,
      );
      expect(offered(), isTrue);
    });

    testWidgets('Ctrl+T taken by something else is left alone', (t) async {
      await show(
        t,
        windows: const [],
        shortcuts: FakeShortcuts([binding('Ctrl+T')]),
      );
      await t.pump();
      expect(keys.added, isEmpty);
      expect(offered(), isTrue);
    });

    testWidgets('a key the user already chose is kept', (t) async {
      await show(
        t,
        windows: const [],
        shortcuts: FakeShortcuts([
          binding('Ctrl+Alt+G', pluginAction: 'denial_gaps.toggle'),
        ]),
      );
      await t.pump();
      expect(keys.added, isEmpty);
    });

    testWidgets('a removed key is never put back', (t) async {
      await show(
        t,
        windows: const [],
        plugins: {GapsOptions.shortcutOffered.id: true},
      );
      await t.pump();
      expect(keys.added, isEmpty);
    });

    testWidgets('it waits until Denial lists the action', (t) async {
      await show(
        t,
        windows: const [],
        shortcuts: FakeShortcuts(const [], listed: false),
      );
      await t.pump();
      expect(keys.added, isEmpty);
      expect(offered(), isFalse);
      keys.listAction();
      await t.pump();
      await t.pump();
      expect(keys.added.map((b) => b.shortcut), ['Ctrl+T']);
      expect(offered(), isTrue);
    });
  });
}
