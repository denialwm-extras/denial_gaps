import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/widgets.dart';

/// Settings kept in memory, counting saves.
class MemoryStore implements SettingsStore {
  MemoryStore(this.saved);
  ShellSettings saved;
  int writes = 0;

  @override
  Future<ShellSettings?> read() async => saved;

  @override
  Future<void> write(ShellSettings settings) async {
    writes++;
    saved = settings;
  }
}

/// Settings with the user's own space set to [padding].
ShellSettings settingsWith(
  double padding, [
  Map<String, Object> plugins = const {},
]) => ShellSettings(
  layout: ShellLayoutSettings(maximizePadding: padding),
  plugins: ShellPluginSettings(values: plugins),
);

/// A window list the test decides, with [focused] in use.
class FakeShell extends ShellController {
  FakeShell(this.windows, {this.focused});
  final List<DenialWindow> windows;
  final int? focused;

  @override
  ShellState build() => ShellState(
    windows: windows,
    windowSnapshotSequence: 1,
    locked: false,
    foregroundObjectId: focused,
  );
}

DenialWindow window(
  int id, {
  bool fullscreen = false,
  bool maximized = false,
  bool minimized = false,
  int monitor = 1,
}) => DenialWindow(
  objectId: id,
  objectKind: 'window',
  surfaceId: id,
  windowId: id,
  textureId: id,
  title: 'Window $id',
  appId: 'app.$id',
  width: 800,
  height: 600,
  surfaceX: 0,
  surfaceY: 0,
  surfaceWidth: 800,
  surfaceHeight: 600,
  textureSourceX: 0,
  textureSourceY: 0,
  textureSourceWidth: 800,
  textureSourceHeight: 600,
  geometryX: 0,
  geometryY: 0,
  geometryWidth: 800,
  geometryHeight: 600,
  monitorId: monitor,
  transform: 0,
  scale120: 120,
  fullscreen: fullscreen,
  maximized: maximized,
  minimized: minimized,
);

/// No service may be used.
class NoServices implements ShellServices {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ShellSurfaceEnvironment environment({
  bool main = true,
  bool fullscreen = false,
  bool locked = false,
  Rect screen = const Rect.fromLTWH(0, 0, 1920, 1080),
  Rect? workArea,
  int? monitor,
  bool inputOnly = false,
}) => ShellSurfaceEnvironment(
  output: DisplayOutput(
    monitorId: monitor ?? (main ? 1 : 2),
    name: 'DP-${monitor ?? (main ? 1 : 2)}',
    logicalRect: screen,
    pixelSize: screen.size,
    scale: 1,
    refreshRate: 60,
    inputOnly: inputOnly,
  ),
  workArea: workArea ?? screen,
  isMainOutput: main,
  workspaceId: 1,
  fullscreen: fullscreen,
  overview: false,
  desktopVisible: false,
  wallpaperSelectorVisible: false,
  locked: locked,
  settings: const ShellSettings(),
  defaultOutputSelected: true,
);

/// Denial's shortcut list, kept in memory, counting what was added.
class FakeShortcuts extends ShortcutConfigurationController {
  FakeShortcuts(this.bindings, {this.listed = true});
  final List<DenialShortcutBinding> bindings;
  bool listed;
  final added = <DenialShortcutBinding>[];

  DenialShortcutConfiguration _configuration() => DenialShortcutConfiguration(
    revision: added.length,
    shortcuts: [...bindings, ...added],
    supportedActions: const [],
    supportedInputs: const [],
    pluginActions: [
      if (listed)
        const PluginActionDescriptor(
          id: 'denial_gaps.toggle',
          label: 'Window gaps',
          description: '',
          provider: 'Window Gaps',
        ),
    ],
    actionGeneration: listed ? 1 : 0,
  );

  @override
  ShortcutConfigurationState build() => ShortcutConfigurationState(
    configuration: _configuration(),
    loading: false,
  );

  /// Denial lists the plugin's actions a little after it starts.
  void listAction() {
    listed = true;
    state = ShortcutConfigurationState(
      configuration: _configuration(),
      loading: false,
    );
  }

  @override
  Future<bool> addShortcut(DenialShortcutBinding shortcut) async {
    added.add(shortcut);
    state = ShortcutConfigurationState(
      configuration: _configuration(),
      loading: false,
    );
    return true;
  }
}

DenialShortcutBinding binding(String shortcut, {String? pluginAction}) =>
    DenialShortcutBinding(
      shortcut: shortcut,
      target: pluginAction == null
          ? const DenialShortcutActionTarget(DenialShortcutAction.openOverview)
          : DenialShortcutPluginActionTarget(pluginAction),
    );
