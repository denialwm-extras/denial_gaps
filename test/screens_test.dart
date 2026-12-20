import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_gaps/denial_gaps.dart';
import 'package:denial_gaps/src/notice.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// Two screens, as Denial lays them out: one notice on each, in one tree.
void main() {
  late ProviderContainer container;
  late FakeShortcuts keys;

  Future<void> show(
    WidgetTester t, {
    required List<DenialWindow> windows,
    int? focused,
    Map<String, Object> plugins = const {},
  }) async {
    t.view.physicalSize = const Size(1200, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    keys = FakeShortcuts([binding('Super+A')]);
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(
          MemoryStore(settingsWith(6, plugins)),
        ),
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
    Widget screen(int monitor) => SizedBox(
      key: ValueKey('screen$monitor'),
      width: 560,
      height: 680,
      child: GapsNoticeView(
        surface: ShellSurfaceContext(
          environment: environment(main: monitor == 1, monitor: monitor),
          events: const Stream.empty(),
          services: NoServices(),
        ),
      ),
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(1200, 700)),
          child: Localizations(
            locale: const Locale('pt'),
            delegates: const [DefaultWidgetsLocalizations.delegate],
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [screen(1), screen(2)],
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
  }

  bool on() => GapsOptions.enabled.read(container.read(shellSettingsProvider));

  final panel = find.byKey(const ValueKey('denial_gaps.panel'));
  final pill = find.byKey(const ValueKey('denial_gaps.notice'));
  Finder under(int monitor, Finder what) => find.descendant(
    of: find.byKey(ValueKey('screen$monitor')),
    matching: what,
  );

  Future<void> shortcut(WidgetTester t, {int? monitor}) async {
    const GapsToggleAction().invoke(
      ShellActionContext(services: NoServices(), monitorId: monitor),
    );
    await t.pump();
    await t.pump(bounceGuard + const Duration(milliseconds: 50));
  }

  Future<void> gone(WidgetTester t) async {
    await t.pump();
    await t.pump(leaveTime);
    await t.pump();
  }

  testWidgets('the panel opens on the focused window\'s screen', (t) async {
    await show(t, windows: [window(1), window(2, monitor: 2)], focused: 2);
    await shortcut(t);
    expect(on(), isTrue);
    expect(panel, findsOneWidget);
    expect(under(2, panel), findsOneWidget);
    expect(under(1, panel), findsNothing);

    // The next press closes it there, and does not open one elsewhere.
    await shortcut(t);
    await gone(t);
    expect(panel, findsNothing);
    expect(on(), isTrue);
  });

  testWidgets('focus on the main screen: it opens there', (t) async {
    await show(t, windows: [window(1), window(2, monitor: 2)], focused: 1);
    await shortcut(t);
    expect(under(1, panel), findsOneWidget);
    expect(under(2, panel), findsNothing);
  });

  testWidgets('no focused window: the main screen', (t) async {
    await show(t, windows: [window(2, monitor: 2)]);
    await shortcut(t);
    expect(under(1, panel), findsOneWidget);
    expect(under(2, panel), findsNothing);
  });

  testWidgets('a window on a screen with no notice: the main screen', (
    t,
  ) async {
    await show(t, windows: [window(3, monitor: 3)], focused: 3);
    await shortcut(t);
    expect(under(1, panel), findsOneWidget);
    expect(panel, findsOneWidget);
  });

  testWidgets('a screen Denial names comes first', (t) async {
    await show(t, windows: [window(1)], focused: 1);
    await shortcut(t, monitor: 2);
    expect(under(2, panel), findsOneWidget);
    expect(under(1, panel), findsNothing);
  });

  testWidgets('an open panel answers, wherever the focus is', (t) async {
    await show(t, windows: [window(1)], focused: 1);
    await shortcut(t, monitor: 2);
    expect(under(2, panel), findsOneWidget);
    // The focus is on screen 1; the press still closes the panel on 2.
    await shortcut(t);
    await gone(t);
    expect(panel, findsNothing);
    expect(on(), isTrue);
    // Closed: the next one goes by the focus again, and turns it off there.
    await shortcut(t);
    expect(on(), isFalse);
    expect(under(1, pill), findsOneWidget);
    expect(under(2, pill), findsNothing);
  });

  testWidgets('the off notice shows on the focused window\'s screen', (
    t,
  ) async {
    await show(
      t,
      windows: [window(1), window(2, monitor: 2)],
      focused: 2,
      plugins: {GapsOptions.enabled.id: true, GapsOptions.gapPx.id: 16.0},
    );
    await shortcut(t);
    expect(on(), isFalse);
    expect(under(2, pill), findsOneWidget);
    expect(under(1, pill), findsNothing);
    expect(panel, findsNothing);
  });

  testWidgets('the default key is offered once, not once per screen', (
    t,
  ) async {
    await show(t, windows: [window(1)], focused: 1);
    await t.pump();
    expect(keys.added, hasLength(1));
    expect(keys.added.single.shortcut, defaultShortcut);
  });
}
