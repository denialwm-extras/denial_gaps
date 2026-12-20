import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_gaps/src/gaps.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  group('sizes', () {
    test('small, medium and large are 8, 16 and 28', () {
      expect(GapsSize.values.map((size) => size.pixels), [8, 16, 28]);
    });

    test('medium is the default and unknown names fall back to it', () {
      expect(GapsOptions.size.initial, 'medium');
      expect(GapsSize.parse('large'), GapsSize.large);
      expect(GapsSize.parse('huge'), GapsSize.medium);
    });

    test('every size fits what Denial accepts', () {
      for (final size in GapsSize.values) {
        expect(size.pixels, inInclusiveRange(0, 64));
      }
    });
  });

  group('free size', () {
    test('the slider runs 0 to 64 px in steps of 2 from 16', () {
      const slider = GapsOptions.gapPx;
      expect(slider.id, 'denial_gaps.gapPx');
      expect((slider.min, slider.max, slider.step), (0, 64, 2));
      expect(slider.initial, 16);
      expect(slider.unit, 'px');
    });

    test('with no slider value the old size still decides', () {
      expect(gapPixels(settingsWith(0)), 16);
      for (final size in GapsSize.values) {
        final settings = settingsWith(0, {GapsOptions.size.id: size.name});
        expect(gapPixels(settings), size.pixels);
      }
    });

    test('the slider value wins over the old size', () {
      final settings = settingsWith(0, {
        GapsOptions.size.id: 'large',
        GapsOptions.gapPx.id: 22,
      });
      expect(hasGapPx(settings), isTrue);
      expect(gapPixels(settings), 22);
      expect(gapPixels(settingsWith(0, {GapsOptions.gapPx.id: 0})), 0);
    });

    test('a broken slider value falls back to the old size', () {
      for (final broken in <Object>[70, -2, 'wide']) {
        final settings = settingsWith(0, {
          GapsOptions.size.id: 'small',
          GapsOptions.gapPx.id: broken,
        });
        expect(hasGapPx(settings), isFalse);
        expect(gapPixels(settings), 8);
      }
    });

    test('only a stored old size is carried over to the slider', () {
      expect(gapPxToCarryOver(settingsWith(0)), isNull);
      expect(
        gapPxToCarryOver(settingsWith(0, {GapsOptions.size.id: 'large'})),
        28,
      );
      expect(
        gapPxToCarryOver(
          settingsWith(0, {
            GapsOptions.size.id: 'large',
            GapsOptions.gapPx.id: 10,
          }),
        ),
        isNull,
      );
    });

    test('turning on uses the slider value', () {
      final settings = settingsWith(5, {
        GapsOptions.enabled.id: true,
        GapsOptions.gapPx.id: 22,
      });
      expect(reconcile(settings), const GapsChange(padding: 22, saved: 5));
    });
  });

  group('debounce', () {
    testWidgets('writes once, 150 ms after the last push', (t) async {
      var writes = 0;
      final debounce = GapsDebounce(() => writes++);
      addTearDown(debounce.dispose);
      for (var i = 0; i < 6; i++) {
        debounce.push();
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(writes, 0);
      expect(debounce.pending, isTrue);
      await t.pump(const Duration(milliseconds: 49));
      expect(writes, 0);
      await t.pump(const Duration(milliseconds: 1));
      expect(writes, 1);
      expect(debounce.pending, isFalse);
      await t.pump(const Duration(milliseconds: 500));
      expect(writes, 1);
    });

    testWidgets('flush writes now, only when something waits', (t) async {
      var writes = 0;
      final debounce = GapsDebounce(() => writes++);
      addTearDown(debounce.dispose);
      debounce.flush();
      expect(writes, 0);
      debounce
        ..push()
        ..push()
        ..flush();
      expect(writes, 1);
      expect(debounce.pending, isFalse);
      await t.pump(const Duration(milliseconds: 300));
      expect(writes, 1);
    });

    testWidgets('dispose drops the waiting write', (t) async {
      var writes = 0;
      final debounce = GapsDebounce(() => writes++)..push();
      debounce.dispose();
      await t.pump(const Duration(milliseconds: 300));
      expect(writes, 0);
    });
  });

  group('shortcut key', () {
    bool matches(
      String? shortcut,
      String key, {
      bool ctrl = false,
      bool shift = false,
      bool alt = false,
      bool meta = false,
    }) => shortcutMatches(
      shortcut,
      key: key,
      ctrl: ctrl,
      shift: shift,
      alt: alt,
      meta: meta,
    );

    test('Ctrl+T matches only Ctrl and T', () {
      expect(matches('Ctrl+T', 'T', ctrl: true), isTrue);
      expect(matches('ctrl + t', 't', ctrl: true), isTrue);
      expect(matches('Control+T', 'T', ctrl: true), isTrue);
      expect(matches('Ctrl+T', 'T'), isFalse);
      expect(matches('Ctrl+T', 'T', ctrl: true, shift: true), isFalse);
      expect(matches('Ctrl+T', 'R', ctrl: true), isFalse);
    });

    test('other modifiers and no key', () {
      expect(matches('Super+Shift+G', 'G', meta: true, shift: true), isTrue);
      expect(matches('Alt+G', 'G', alt: true), isTrue);
      expect(matches(null, 'T', ctrl: true), isFalse);
      expect(matches('', 'T', ctrl: true), isFalse);
      expect(matches('Ctrl+T', '', ctrl: true), isFalse);
    });
  });

  group('reconcile', () {
    test('off with nothing saved changes nothing', () {
      expect(reconcile(settingsWith(8)), isNull);
    });

    test('turning on saves the user space and uses the chosen size', () {
      final settings = settingsWith(5, {GapsOptions.enabled.id: true});
      expect(reconcile(settings), const GapsChange(padding: 16, saved: 5));
    });

    test('on and already right changes nothing', () {
      final settings = settingsWith(28, {
        GapsOptions.enabled.id: true,
        GapsOptions.size.id: 'large',
        GapsOptions.saved.id: 3,
      });
      expect(reconcile(settings), isNull);
    });

    test('a new size while on keeps the first saved space', () {
      final settings = settingsWith(16, {
        GapsOptions.enabled.id: true,
        GapsOptions.size.id: 'small',
        GapsOptions.saved.id: 3,
      });
      expect(reconcile(settings), const GapsChange(padding: 8));
    });

    test('turning off puts the saved space back and forgets it', () {
      final settings = settingsWith(16, {GapsOptions.saved.id: 3.5});
      expect(
        reconcile(settings),
        const GapsChange(padding: 3.5, saved: GapsOptions.nothingSaved),
      );
    });

    test('a user space equal to the size is still saved', () {
      final settings = settingsWith(16, {GapsOptions.enabled.id: true});
      expect(reconcile(settings), const GapsChange(saved: 16));
    });
  });

  group('guard', () {
    test('a normal window lets the shortcut work', () {
      expect(blockFor([(fullscreen: false, maximized: false)]), GapsBlock.none);
      expect(blockFor(const []), GapsBlock.none);
    });

    test('full screen and maximized windows block it', () {
      expect(
        blockFor([(fullscreen: true, maximized: false)]),
        GapsBlock.fullscreen,
      );
      expect(
        blockFor([(fullscreen: false, maximized: true)]),
        GapsBlock.maximized,
      );
      expect(
        blockFor([(fullscreen: true, maximized: true)]),
        GapsBlock.fullscreen,
      );
    });

    test('a full screen output blocks it with no window facts', () {
      expect(blockFor(const [], screenFullscreen: true), GapsBlock.fullscreen);
    });
  });

  group('default key', () {
    const free = <KeyBinding>[(shortcut: 'Super+A', pluginActionId: null)];

    test('offered when Ctrl+T is free and the action is listed', () {
      expect(
        planDefaultShortcut(offered: false, bindings: free, actionListed: true),
        ShortcutPlan.add,
      );
    });

    test('waits while Denial has not listed the action', () {
      expect(
        planDefaultShortcut(
          offered: false,
          bindings: free,
          actionListed: false,
        ),
        ShortcutPlan.wait,
      );
    });

    test('never twice, never over another key, never a second key', () {
      expect(
        planDefaultShortcut(offered: true, bindings: free, actionListed: true),
        ShortcutPlan.done,
      );
      expect(
        planDefaultShortcut(
          offered: false,
          bindings: const [(shortcut: 'Ctrl+T', pluginActionId: null)],
          actionListed: true,
        ),
        ShortcutPlan.done,
      );
      expect(
        planDefaultShortcut(
          offered: false,
          bindings: const [
            (shortcut: 'Ctrl+Alt+G', pluginActionId: 'denial_gaps.toggle'),
          ],
          actionListed: true,
        ),
        ShortcutPlan.done,
      );
    });
  });

  group('toggle through the real settings controller', () {
    late ProviderContainer container;
    late MemoryStore store;

    Future<void> start(WidgetTester t, double padding) async {
      store = MemoryStore(settingsWith(padding));
      container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      container.read(shellSettingsProvider);
      await t.pump();
      await t.pump();
    }

    ShellSettings read() => container.read(shellSettingsProvider);
    ShellSettingsController controller() =>
        container.read(shellSettingsProvider.notifier);

    testWidgets('on, off: the original space comes back exactly', (t) async {
      await start(t, 5.5);
      expect(toggle(read, controller(), GapsBlock.none), GapsToggle.turnedOn);
      expect(read().layout.maximizePadding, 16);
      expect(GapsOptions.saved.read(read()), 5.5);

      expect(toggle(read, controller(), GapsBlock.none), GapsToggle.turnedOff);
      expect(read().layout.maximizePadding, 5.5);
      expect(GapsOptions.saved.read(read()), GapsOptions.nothingSaved);
      expect(GapsOptions.enabled.read(read()), isFalse);
    });

    testWidgets('the slider value is used and the restore stays exact', (
      t,
    ) async {
      await start(t, 5.5);
      controller().setPluginOption(GapsOptions.gapPx.id, 40);
      toggle(read, controller(), GapsBlock.none);
      expect(read().layout.maximizePadding, 40);
      for (final pixels in [0.0, 64.0, 30.0]) {
        controller().setPluginOption(GapsOptions.gapPx.id, pixels);
        applyChange(controller(), reconcile(read())!);
        expect(read().layout.maximizePadding, pixels);
        expect(GapsOptions.saved.read(read()), 5.5);
      }
      toggle(read, controller(), GapsBlock.none);
      expect(read().layout.maximizePadding, 5.5);
      expect(GapsOptions.saved.read(read()), GapsOptions.nothingSaved);
    });

    testWidgets('many rounds never drift from the original', (t) async {
      await start(t, 0);
      controller().setPluginOption(GapsOptions.size.id, 'large');
      for (var i = 0; i < 5; i++) {
        toggle(read, controller(), GapsBlock.none);
        expect(read().layout.maximizePadding, 28);
        toggle(read, controller(), GapsBlock.none);
        expect(read().layout.maximizePadding, 0);
      }
    });

    testWidgets('the saved space survives a save and a reload', (t) async {
      await start(t, 12);
      toggle(read, controller(), GapsBlock.none);
      await controller().flush();
      container.dispose();
      container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      container.read(shellSettingsProvider);
      await t.pump();
      await t.pump();
      expect(read().layout.maximizePadding, 16);
      toggle(read, controller(), GapsBlock.none);
      expect(read().layout.maximizePadding, 12);
    });

    testWidgets('blocked does nothing at all', (t) async {
      await start(t, 8);
      final before = read();
      for (final block in [GapsBlock.fullscreen, GapsBlock.maximized]) {
        expect(toggle(read, controller(), block), GapsToggle.blocked);
      }
      expect(read(), before);
    });
  });

  group('which screen answers', () {
    const both = {1, 2};

    test('the focused window\'s screen, else the main one', () {
      expect(routeMonitor(shown: both, focused: 2, main: 1), 2);
      expect(routeMonitor(shown: both, main: 1), 1);
      // A screen with no notice, such as one kept for input, falls back.
      expect(routeMonitor(shown: both, focused: 3, main: 1), 1);
    });

    test('a screen Denial names comes before the focused window', () {
      expect(routeMonitor(shown: both, requested: 2, focused: 1, main: 1), 2);
      expect(routeMonitor(shown: both, requested: 9, focused: 2, main: 1), 2);
    });

    test('an open panel keeps the shortcut on its screen', () {
      expect(routeMonitor(shown: both, holder: 1, requested: 2, focused: 2), 1);
      expect(routeMonitor(shown: both, holder: 5, focused: 2, main: 1), 2);
    });

    test('nothing shown, no one answers', () {
      expect(routeMonitor(shown: const {}, focused: 1, main: 1), isNull);
      expect(routeMonitor(shown: both), isNull);
    });
  });
}
