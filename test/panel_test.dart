import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_gaps/denial_gaps.dart';
import 'package:denial_gaps/src/notice.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  late ProviderContainer container;
  late List<double> paddingWrites;
  late List<double> sizeWrites;

  Future<void> show(
    WidgetTester t, {
    List<DenialWindow>? windows,
    bool screenFullscreen = false,
    Map<String, Object> plugins = const {},
    double textScale = 1,
  }) async {
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(
          MemoryStore(settingsWith(6, plugins)),
        ),
        shellControllerProvider.overrideWith(
          () => FakeShell(windows ?? [window(1)], focused: 1),
        ),
        shortcutConfigurationProvider.overrideWith(
          () => FakeShortcuts([binding('Super+A')]),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(shellSettingsProvider);
    await t.pump();
    await t.pump();
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Localizations(
            locale: const Locale('pt'),
            delegates: const [DefaultWidgetsLocalizations.delegate],
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: GapsNoticeView(
                surface: ShellSurfaceContext(
                  environment: environment(fullscreen: screenFullscreen),
                  events: const Stream.empty(),
                  services: NoServices(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    // Every write from here on: the windows' space and the saved size.
    paddingWrites = [];
    sizeWrites = [];
    container.listen(
      shellSettingsProvider.select((s) => s.layout.maximizePadding),
      (_, next) => paddingWrites.add(next),
    );
    container.listen(
      shellSettingsProvider.select(
        (s) => s.plugins.values[GapsOptions.gapPx.id],
      ),
      (_, next) => sizeWrites.add((next as num).toDouble()),
    );
  }

  ShellSettings read() => container.read(shellSettingsProvider);
  double padding() => read().layout.maximizePadding;
  bool on() => GapsOptions.enabled.read(read());
  ShellInteractionSnapshot regions() =>
      container.read(shellInteractionRegistryProvider);

  final panel = find.byKey(const ValueKey('denial_gaps.panel'));
  final pill = find.byKey(const ValueKey('denial_gaps.notice'));
  final slider = find.byKey(const ValueKey('denial_gaps.panel.slider'));
  Finder part(String name) => find.byKey(ValueKey('denial_gaps.panel.$name'));
  String shown(WidgetTester t) => t.widget<Text>(part('value')).data ?? '';

  /// The shortcut, as Denial runs it.
  Future<void> shortcut(WidgetTester t, {bool wait = true}) async {
    const GapsToggleAction().invoke(ShellActionContext(services: NoServices()));
    await t.pump();
    await t.pump(
      wait
          ? bounceGuard + const Duration(milliseconds: 50)
          : const Duration(milliseconds: 50),
    );
  }

  Future<void> gone(WidgetTester t) async {
    await t.pump();
    await t.pump(leaveTime);
    await t.pump();
  }

  group('Ctrl+T', () {
    testWidgets('off: turns on and opens the panel, with input', (t) async {
      await show(t);
      expect(regions().capturesKeyboard, isFalse);
      await shortcut(t);
      expect(on(), isTrue);
      expect(padding(), 16);
      expect(panel, findsOneWidget);
      expect(pill, findsNothing);
      expect(t.getSize(panel).width, panelWidth);
      expect(t.getCenter(panel), const Offset(400, 300));
      expect(regions().capturesKeyboard, isTrue);
      expect(regions().observesClientPointerPresses, isTrue);
      expect(regions().childRegionsAboveWindows.single, t.getRect(panel));
      expect(regions().capturesFullScene, isFalse);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'denial_gaps.panel.slider',
        reason: 'the slider has the keyboard first',
      );
    });

    testWidgets('panel open: only closes', (t) async {
      await show(t);
      await shortcut(t);
      await shortcut(t);
      await gone(t);
      expect(panel, findsNothing);
      expect(pill, findsNothing);
      expect(on(), isTrue);
      expect(padding(), 16);
      expect(regions().capturesKeyboard, isFalse);
      expect(regions().childRegionsAboveWindows, isEmpty);
    });

    testWidgets('on with the panel closed: turns off, short notice', (t) async {
      await show(t, plugins: {GapsOptions.enabled.id: true});
      expect(padding(), 16);
      await shortcut(t);
      expect(on(), isFalse);
      expect(padding(), 6);
      expect(panel, findsNothing);
      expect(find.text('Espaço desligado'), findsOneWidget);
      expect(regions().capturesKeyboard, isFalse);
      await t.pump(noticeTime);
    });

    testWidgets('one press seen twice right after opening is ignored', (
      t,
    ) async {
      await show(t);
      await shortcut(t, wait: false);
      await shortcut(t, wait: false);
      expect(panel, findsOneWidget);
      expect(on(), isTrue);
      await t.pump(bounceGuard);
      await shortcut(t);
      await gone(t);
      expect(panel, findsNothing);
    });

    testWidgets('its key inside the panel closes once, not twice', (t) async {
      await show(t);
      await shortcut(t);
      // Denial let the key through to the panel instead of running the
      // action, then runs the action for the same press as well.
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.keyT);
      await t.sendKeyUpEvent(LogicalKeyboardKey.keyT);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await shortcut(t, wait: false);
      await gone(t);
      expect(panel, findsNothing);
      expect(pill, findsNothing, reason: 'it did not also turn off');
      expect(on(), isTrue);
      expect(padding(), 16);
      await t.pump(bounceGuard);
      await shortcut(t);
      expect(on(), isFalse, reason: 'a later press works as usual');
      await t.pump(noticeTime);
    });

    testWidgets('maximized: only the paused notice, no input taken', (t) async {
      await show(t, windows: [window(1, maximized: true)]);
      await shortcut(t);
      expect(panel, findsNothing);
      expect(on(), isFalse);
      expect(regions().capturesKeyboard, isFalse);
      expect(regions().childRegionsAboveWindows, isEmpty);
      expect(find.text('Espaço em pausa'), findsOneWidget);
      await t.pump(noticeTime);
    });

    testWidgets('full screen: only the paused notice, no input taken', (
      t,
    ) async {
      await show(t, windows: const [], screenFullscreen: true);
      await shortcut(t);
      expect(panel, findsNothing);
      expect(regions().capturesKeyboard, isFalse);
      expect(find.text('Espaço em pausa'), findsOneWidget);
      await t.pump(noticeTime);
    });
  });

  group('changes', () {
    testWidgets('a drag moves the preview live and writes once', (t) async {
      await show(t);
      await shortcut(t);
      paddingWrites.clear();
      sizeWrites.clear();
      final rect = t.getRect(slider);
      final drag = await t.startGesture(rect.centerLeft + const Offset(10, 0));
      await t.pump();
      for (var i = 1; i <= 10; i++) {
        await drag.moveBy(Offset(rect.width * .07, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      final during = shown(t);
      expect(int.parse(during), greaterThan(30), reason: 'the preview moved');
      expect(paddingWrites, isEmpty, reason: 'nothing written while dragging');
      expect(sizeWrites, isEmpty);
      await drag.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(sizeWrites, hasLength(1));
      expect(paddingWrites, hasLength(1));
      final pixels = GapsOptions.gapPx.read(read());
      expect(pixels % 2, 0);
      expect(pixels, double.parse(during));
      expect(padding(), pixels);
      expect(GapsOptions.saved.read(read()), 6, reason: 'the old space kept');
    });

    testWidgets('arrows: 2 px, Shift 8 px, written 150 ms after the last', (
      t,
    ) async {
      await show(t);
      await shortcut(t);
      paddingWrites.clear();
      for (var i = 0; i < 4; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(shown(t), '24');
      expect(padding(), 16);
      await t.pump(const Duration(milliseconds: 89));
      expect(paddingWrites, isEmpty);
      await t.pump(const Duration(milliseconds: 1));
      expect(paddingWrites, [24]);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump(keyQuiet);
      expect(paddingWrites, [24, 16]);
      await t.sendKeyEvent(LogicalKeyboardKey.end);
      await t.pump(keyQuiet);
      expect(padding(), 64);
      await t.sendKeyEvent(LogicalKeyboardKey.home);
      await t.pump(keyQuiet);
      expect(padding(), 0);
      expect(GapsOptions.gapPx.read(read()), 0);
    });

    testWidgets('the − and + buttons, and Restore goes back to 16', (t) async {
      await show(t, plugins: {GapsOptions.gapPx.id: 40});
      await shortcut(t);
      expect(padding(), 40);
      await t.tap(part('plus'));
      await t.tap(part('plus'));
      await t.pump(keyQuiet);
      expect(padding(), 44);
      await t.tap(part('minus'));
      await t.pump(keyQuiet);
      expect(padding(), 42);
      await t.tap(part('reset'));
      await t.pump();
      expect(padding(), 16);
      expect(GapsOptions.gapPx.read(read()), 16);
      expect(panel, findsOneWidget, reason: 'it stays open');
    });

    testWidgets('closing right after a key writes it at once', (t) async {
      await show(t);
      await shortcut(t);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(padding(), 18);
      await gone(t);
      expect(panel, findsNothing);
    });

    testWidgets('Space and the switch turn it off and on, panel open', (
      t,
    ) async {
      await show(t);
      await shortcut(t);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(on(), isFalse);
      expect(padding(), 6);
      expect(panel, findsOneWidget);
      expect(
        find.text('Desligado · seu espaço de antes voltou'),
        findsOneWidget,
      );
      expect(find.text('quando ligar'), findsOneWidget);

      // While off, a new size is kept for later and the windows stay.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump(keyQuiet);
      expect(GapsOptions.gapPx.read(read()), 18);
      expect(padding(), 6);

      await t.tap(part('switch'));
      await t.pump();
      expect(on(), isTrue);
      expect(padding(), 18);
      expect(panel, findsOneWidget);
    });
  });

  group('closing', () {
    testWidgets('Esc and Enter close it and give the keyboard back', (t) async {
      await show(t);
      await shortcut(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await gone(t);
      expect(panel, findsNothing);
      expect(regions().capturesKeyboard, isFalse);
      expect(regions().childRegionsAboveWindows, isEmpty);
      expect(padding(), 16, reason: 'it stays on');

      // Off and on again opens it again.
      await shortcut(t);
      await t.pump(noticeTime + leaveTime);
      await shortcut(t);
      expect(panel, findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await gone(t);
      expect(panel, findsNothing);
    });

    testWidgets('a press outside closes it; the Close button too', (t) async {
      await show(t);
      await shortcut(t);
      await t.tapAt(const Offset(10, 10));
      await gone(t);
      expect(panel, findsNothing);
      expect(regions().capturesKeyboard, isFalse);

      await shortcut(t);
      await t.pump(noticeTime + leaveTime);
      await shortcut(t);
      await t.tap(part('close'));
      await gone(t);
      expect(panel, findsNothing);
    });

    testWidgets('it closes alone after 4 s with nothing done', (t) async {
      await show(t);
      await shortcut(t);
      await t.pump(panelIdle - const Duration(seconds: 1));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump(panelIdle - const Duration(milliseconds: 100));
      expect(panel, findsOneWidget, reason: 'a key starts the time again');
      await t.pump(const Duration(milliseconds: 100));
      await gone(t);
      expect(panel, findsNothing);
      expect(padding(), 18);
    });

    testWidgets('not while the pointer is over it', (t) async {
      await show(t);
      await shortcut(t);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(5, 5));
      await mouse.moveTo(t.getCenter(panel));
      await t.pump(panelIdle * 2);
      expect(panel, findsOneWidget);
      await mouse.moveTo(const Offset(5, 5));
      await t.pump(panelIdle);
      await gone(t);
      expect(panel, findsNothing);
    });

    testWidgets('not while the slider is held', (t) async {
      await show(t);
      await shortcut(t);
      final drag = await t.startGesture(t.getCenter(slider));
      await drag.moveBy(const Offset(20, 0));
      await t.pump(panelIdle * 2);
      expect(panel, findsOneWidget);
      await drag.up();
      await t.pump(panelIdle);
      await gone(t);
      expect(panel, findsNothing);
    });
  });

  group('layout and reading', () {
    testWidgets('Tab goes switch, −, slider, +, Restore, Close', (t) async {
      await show(t);
      await shortcut(t);
      String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
      expect(focused(), 'denial_gaps.panel.slider');
      final order = <String?>[];
      for (var i = 0; i < 6; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        order.add(focused());
      }
      expect(order, [
        'denial_gaps.panel.plus',
        'denial_gaps.panel.reset',
        'denial_gaps.panel.close',
        'denial_gaps.panel.switch',
        'denial_gaps.panel.minus',
        'denial_gaps.panel.slider',
      ]);
      expect(panel, findsOneWidget, reason: 'Tab stays inside');
    });

    testWidgets('the marks under the slider and the size name', (t) async {
      await show(t);
      await shortcut(t);
      for (final mark in ['0', 'P', 'M', 'G', '64']) {
        expect(find.text(mark), findsOneWidget);
      }
      expect(find.text('Médio'), findsOneWidget);
      final m = t.getCenter(find.text('M')).dx;
      final p = t.getCenter(find.text('P')).dx;
      final g = t.getCenter(find.text('G')).dx;
      expect(p < m && m < g, isTrue);
      expect(find.text('px'), findsOneWidget);
    });

    testWidgets('at 200% text the drawing goes above, nothing breaks', (
      t,
    ) async {
      await show(t, textScale: 2);
      await shortcut(t);
      expect(t.takeException(), isNull);
      final cross = find.descendant(
        of: panel,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is GapsCrossPainter,
        ),
      );
      expect(t.getRect(cross).bottom, lessThan(t.getRect(slider).top));
      expect(t.getSize(panel).width, panelWidth);
    });

    testWidgets('the slider reads as a slider with its value', (t) async {
      final handle = t.ensureSemantics();
      await show(t);
      await shortcut(t);
      final node = t.getSemantics(slider);
      expect(node.value, '16 px');
      expect(node.label, 'Tamanho do espaço');
      expect(node.increasedValue, '18 px');
      expect(node.decreasedValue, '14 px');
      handle.dispose();
    });
  });
}
