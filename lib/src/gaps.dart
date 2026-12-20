/// The rules of Window Gaps, with no widgets in them.
///
/// Denial already has one setting for the space around tiled windows:
/// `layout.maximizePadding`. It is the space between windows and between the
/// windows and the screen edges, one number for every side. Window Gaps only
/// changes that one number and remembers the number it found, so turning it
/// off puts it back exactly.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/foundation.dart';

/// The three sizes of the first version, in pixels. They are the marks on
/// the slider now, and the value of a user who never moved the slider.
enum GapsSize {
  small(8),
  medium(16),
  large(28);

  const GapsSize(this.pixels);

  final double pixels;

  static GapsSize parse(String value) => GapsSize.values.firstWhere(
    (size) => size.name == value,
    orElse: () => GapsSize.medium,
  );
}

/// The values Window Gaps keeps in Denial's settings.
abstract final class GapsOptions {
  /// The on/off switch.
  static const enabled = SwitchOption('denial_gaps.enabled');

  /// Which [GapsSize] to use while it is on. Kept from the first version:
  /// it is still read, never removed, and only used while [gapPx] is unset.
  static const size = ChoiceOption('denial_gaps.size', initial: 'medium');

  /// The space while it is on, in pixels, set with the panel's slider.
  static const gapPx = SliderOption(
    'denial_gaps.gapPx',
    initial: 16,
    min: 0,
    max: 64,
    step: 2,
    unit: 'px',
  );

  /// The space the user had before Window Gaps was turned on, or -1 when
  /// nothing is saved. It is never shown.
  static const saved = SliderOption(
    'denial_gaps.savedPadding',
    initial: nothingSaved,
    min: nothingSaved,
    max: 64,
  );

  static const double nothingSaved = -1;

  /// True once the default key was offered, so a key the user removes or
  /// changes is never put back. It is never shown.
  static const shortcutOffered = SwitchOption('denial_gaps.shortcutOffered');
}

/// True when the user has a slider value of their own.
bool hasGapPx(ShellSettings settings) =>
    GapsOptions.gapPx.accept(settings.plugins.values[GapsOptions.gapPx.id]) !=
    null;

/// The space to use while it is on: the slider's value, or, until the
/// slider is moved, the size picked in the first version (8, 16 or 28).
double gapPixels(ShellSettings settings) => hasGapPx(settings)
    ? GapsOptions.gapPx.read(settings)
    : GapsSize.parse(GapsOptions.size.read(settings)).pixels;

/// A size picked in the first version becomes the slider's value once, so
/// the panel shows the space really in use. The old key is left in place.
double? gapPxToCarryOver(ShellSettings settings) {
  if (hasGapPx(settings)) return null;
  if (!settings.plugins.values.containsKey(GapsOptions.size.id)) return null;
  return gapPixels(settings);
}

/// The action's ID, shared by the action and the default key.
const String gapsActionId = 'denial_gaps.toggle';

/// The default key, in Denial's own spelling.
const String defaultShortcut = 'Ctrl+T';

/// What to do about the default key.
enum ShortcutPlan {
  /// Denial has not listed the action yet; look again later.
  wait,

  /// Bind [defaultShortcut] to the action.
  add,

  /// Nothing to add: already offered, already bound, or the key is taken.
  done,
}

/// One existing key: its text and, for a plugin action, the action's ID.
typedef KeyBinding = ({String shortcut, String? pluginActionId});

/// Ctrl+T is offered once, only when it is free and the action has no key.
ShortcutPlan planDefaultShortcut({
  required bool offered,
  required Iterable<KeyBinding> bindings,
  required bool actionListed,
}) {
  if (offered) return ShortcutPlan.done;
  for (final binding in bindings) {
    if (binding.pluginActionId == gapsActionId) return ShortcutPlan.done;
    if (binding.shortcut == defaultShortcut) return ShortcutPlan.done;
  }
  return actionListed ? ShortcutPlan.add : ShortcutPlan.wait;
}

/// Why the shortcut did nothing.
enum GapsBlock { none, fullscreen, maximized }

/// What the active window looks like, the only facts the guard needs.
typedef ActiveWindow = ({bool fullscreen, bool maximized});

/// The shortcut does nothing while the window in use fills the screen.
GapsBlock blockFor(
  Iterable<ActiveWindow> activeWindows, {
  bool screenFullscreen = false,
}) {
  if (screenFullscreen) return GapsBlock.fullscreen;
  for (final window in activeWindows) {
    if (window.fullscreen) return GapsBlock.fullscreen;
  }
  for (final window in activeWindows) {
    if (window.maximized) return GapsBlock.maximized;
  }
  return GapsBlock.none;
}

/// What to write so the space matches the switch. A null field is left alone.
@immutable
final class GapsChange {
  const GapsChange({this.padding, this.saved});

  final double? padding;
  final double? saved;

  @override
  bool operator ==(Object other) =>
      other is GapsChange && other.padding == padding && other.saved == saved;

  @override
  int get hashCode => Object.hash(padding, saved);

  @override
  String toString() => 'GapsChange(padding: $padding, saved: $saved)';
}

/// The change that makes [settings] agree with the switch, or null.
///
/// On: save the user's own space the first time, then use [gapPixels].
/// Off: put the saved space back and forget it.
GapsChange? reconcile(ShellSettings settings) {
  final enabled = GapsOptions.enabled.read(settings);
  final saved = GapsOptions.saved.read(settings);
  final current = settings.layout.maximizePadding;
  final hasSaved = saved >= 0;
  if (enabled) {
    final target = gapPixels(settings);
    if (hasSaved && current == target) return null;
    return GapsChange(
      padding: current == target ? null : target,
      saved: hasSaved ? null : current,
    );
  }
  if (!hasSaved) return null;
  return GapsChange(
    padding: current == saved ? null : saved,
    saved: GapsOptions.nothingSaved,
  );
}

/// Writes [change] through Denial's own settings controller.
void applyChange(ShellSettingsController controller, GapsChange change) {
  if (change.saved case final saved?) {
    controller.setPluginOption(GapsOptions.saved.id, saved);
  }
  if (change.padding case final padding?) {
    controller.setMaximizePadding(padding);
  }
}

/// What the shortcut did.
enum GapsToggle { turnedOn, turnedOff, blocked }

/// Flips the switch unless [block] says not to, then makes the space match.
GapsToggle toggle(
  ShellSettings Function() read,
  ShellSettingsController controller,
  GapsBlock block,
) {
  if (block != GapsBlock.none) return GapsToggle.blocked;
  final on = !GapsOptions.enabled.read(read());
  controller.setPluginOption(GapsOptions.enabled.id, on);
  final change = reconcile(read());
  if (change != null) applyChange(controller, change);
  return on ? GapsToggle.turnedOn : GapsToggle.turnedOff;
}

/// Waits until the keys stop, then writes once: holding an arrow key moves
/// the preview at once but lays the windows out again only after [wait]
/// without a new press. Every write makes Denial lay out all windows again.
class GapsDebounce {
  GapsDebounce(this._write, {this.wait = const Duration(milliseconds: 150)});

  final void Function() _write;
  final Duration wait;
  Timer? _timer;

  /// True while a write waits for the keys to stop.
  bool get pending => _timer?.isActive ?? false;

  /// Starts the wait again.
  void push() {
    _timer?.cancel();
    _timer = Timer(wait, _fire);
  }

  /// Writes now if a write was waiting.
  void flush() {
    if (!pending) return;
    _timer!.cancel();
    _fire();
  }

  void _fire() {
    _timer = null;
    _write();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Whether a key press is [shortcut], as Denial writes it ("Ctrl+T",
/// "Ctrl+Alt+G"). Used only inside the open panel, in case Denial lets the
/// key through to it instead of running the action.
bool shortcutMatches(
  String? shortcut, {
  required String key,
  required bool ctrl,
  required bool shift,
  required bool alt,
  required bool meta,
}) {
  if (shortcut == null || shortcut.isEmpty || key.isEmpty) return false;
  final parts = [
    for (final part in shortcut.split('+'))
      if (part.trim().isNotEmpty) part.trim().toLowerCase(),
  ];
  if (parts.isEmpty) return false;
  final modifiers = parts.sublist(0, parts.length - 1).toSet();
  bool has(Set<String> names) => modifiers.any(names.contains);
  return parts.last == key.toLowerCase() &&
      has(const {'ctrl', 'control'}) == ctrl &&
      has(const {'shift'}) == shift &&
      has(const {'alt'}) == alt &&
      has(const {'super', 'meta', 'logo', 'win'}) == meta;
}

/// The shortcut runs outside any widget, so it rings this bell and the
/// on-screen panel, which can reach the settings, does the work.
final ValueNotifier<int> gapsToggleRequests = ValueNotifier<int>(0);

/// The screen Denial named for the last shortcut, if it named one. The
/// action sets it just before it rings [gapsToggleRequests]. Denial does not
/// name one for a key press today, so the focused window decides then.
int? gapsActionMonitor;

/// Which screen answers the shortcut. The first of these that is [shown]:
/// the screen whose panel is open or just closed ([holder]), the one Denial
/// named ([requested]), the focused window's ([focused]), the main one.
/// Null when none is shown.
int? routeMonitor({
  required Set<int> shown,
  int? holder,
  int? requested,
  int? focused,
  int? main,
}) {
  for (final monitor in [holder, requested, focused, main]) {
    if (monitor != null && shown.contains(monitor)) return monitor;
  }
  return null;
}
