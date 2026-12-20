/// What Window Gaps shows in the middle of the screen: the panel with its
/// controls after the shortcut turns it on, and a short notice otherwise. It
/// also does the shortcut's work, because it is the part of Window Gaps that
/// can reach the settings.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'gaps.dart';
import 'strings.dart';

/// Coming in: fade and a rise of 8 px.
const Duration enterTime = Duration(milliseconds: 200);

/// How long the notice stays once it is in.
const Duration holdTime = Duration(milliseconds: 1600);

/// Going out: fade and a drop of 4 px.
const Duration leaveTime = Duration(milliseconds: 160);

/// With reduced motion, only a fade of this length.
const Duration reducedFade = Duration(milliseconds: 100);

/// The space in the small drawing opens over this time, after coming in.
const Duration drawTime = Duration(milliseconds: 240);

/// From the shortcut until the notice starts to go.
const Duration noticeTime = Duration(milliseconds: 1800);

/// The panel closes by itself after this long with no touch, no key and the
/// pointer away from it.
const Duration panelIdle = Duration(seconds: 4);

/// Keys and the −/+ buttons write once they stop for this long.
const Duration keyQuiet = Duration(milliseconds: 150);

/// A second shortcut this soon after the panel opened, or after the panel
/// itself closed on the shortcut's key, is the same press seen twice.
const Duration bounceGuard = Duration(milliseconds: 400);

/// The surface's box, centered on the free area. The panel and the notice
/// are smaller and sit in its middle; only the panel's card takes input. It
/// is tall enough for the panel at twice the text size.
const Size noticeBox = Size(520, 640);

/// The panel's width, from the design.
const double panelWidth = 440;

/// The pill's height, and how far it rises when it comes in and drops when
/// it goes.
const double pillHeight = 64;
const double riseBy = 8;
const double dropBy = 4;

/// The value used by "Reset to default": the slider's starting value.
const double defaultGap = 16;

/// One shown notice.
typedef GapsNotice = ({
  GapsToggle result,
  GapsBlock block,
  double pixels,
  bool on,
  String? key,
});

enum _Panel { closed, open, leaving }

/// The notice on each screen, by the screen's number.
final Map<int, _GapsNoticeViewState> _views = {};

/// The screen whose panel is open, closing, or just closed: it answers the
/// next shortcut, so one press never opens a second panel elsewhere.
int? _holder;

/// Each shortcut is routed once, by the first notice that hears it, so all
/// of them agree on which one answers.
int _routedRequest = -1;
int? _routedMonitor;

class GapsNoticeView extends ConsumerStatefulWidget {
  const GapsNoticeView({required this.surface, super.key});

  final ShellSurfaceContext surface;

  @override
  ConsumerState<GapsNoticeView> createState() => _GapsNoticeViewState();
}

class _GapsNoticeViewState extends ConsumerState<GapsNoticeView> {
  GapsNotice? _notice;
  bool _shown = false;
  bool _leaving = false;
  int _entries = 0;
  Timer? _timer;
  Timer? _leaveTimer;
  late bool _screenFullscreen = widget.surface.environment.fullscreen;
  late double _durationScale =
      widget.surface.environment.settings.animations.durationScale;
  StreamSubscription<ShellSurfaceEnvironment>? _events;

  _Panel _panel = _Panel.closed;

  /// The value shown while the slider is dragged or keys are held, before
  /// it is written. Null shows the saved value.
  double? _draft;
  late final GapsDebounce _keys = GapsDebounce(_commitDraft, wait: keyQuiet);
  Timer? _idle;
  Timer? _panelLeave;
  Timer? _bounce;
  bool _hovering = false;
  bool _dragging = false;

  bool get _bouncing => _bounce?.isActive ?? false;

  late final int _monitor = widget.surface.environment.output.monitorId;
  late bool _main = widget.surface.environment.isMainOutput;

  @override
  void initState() {
    super.initState();
    _views[_monitor] = this;
    gapsToggleRequests.addListener(_onShortcut);
    _events = widget.surface.events.listen((environment) {
      _screenFullscreen = environment.fullscreen;
      _durationScale = environment.settings.animations.durationScale;
      _main = environment.isMainOutput;
    });
    // A restart, a size from the first version, or a change while the shell
    // was off.
    scheduleMicrotask(_start);
    ref.listenManual(
      shortcutConfigurationProvider,
      (_, next) => scheduleMicrotask(() => _offerDefaultKey(next)),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    gapsToggleRequests.removeListener(_onShortcut);
    if (identical(_views[_monitor], this)) _views.remove(_monitor);
    if (_holder == _monitor) _holder = null;
    _events?.cancel();
    _timer?.cancel();
    _leaveTimer?.cancel();
    _idle?.cancel();
    _panelLeave?.cancel();
    _bounce?.cancel();
    _keys.dispose();
    super.dispose();
  }

  /// The settings' upkeep is done once, by the main screen's notice.
  void _start() {
    if (!mounted || !_main) return;
    final carry = gapPxToCarryOver(ref.read(shellSettingsProvider));
    if (carry != null) {
      ref
          .read(shellSettingsProvider.notifier)
          .setPluginOption(GapsOptions.gapPx.id, carry);
    }
    _reconcile();
  }

  /// Safe from every screen: it changes nothing when all agree.
  void _reconcile() {
    if (!mounted) return;
    final change = reconcile(ref.read(shellSettingsProvider));
    if (change != null) {
      applyChange(ref.read(shellSettingsProvider.notifier), change);
    }
  }

  bool _offering = false;

  /// Adds Ctrl+T once, through Denial's own shortcut settings, when the key
  /// is free. The user can change or remove it there; it is never put back.
  Future<void> _offerDefaultKey(ShortcutConfigurationState shortcuts) async {
    final configuration = shortcuts.configuration;
    if (!mounted ||
        !_main ||
        _offering ||
        configuration == null ||
        shortcuts.busy) {
      return;
    }
    final settings = ref.read(shellSettingsProvider);
    final plan = planDefaultShortcut(
      offered: GapsOptions.shortcutOffered.read(settings),
      bindings: [
        for (final binding in configuration.shortcuts)
          (
            shortcut: binding.shortcut,
            pluginActionId: switch (binding.target) {
              DenialShortcutPluginActionTarget(:final id) => id,
              _ => null,
            },
          ),
      ],
      actionListed: configuration.pluginActions.any(
        (action) => action.id == gapsActionId,
      ),
    );
    final controller = ref.read(shellSettingsProvider.notifier);
    switch (plan) {
      case ShortcutPlan.wait:
        return;
      case ShortcutPlan.done:
        if (!GapsOptions.shortcutOffered.read(settings)) {
          controller.setPluginOption(GapsOptions.shortcutOffered.id, true);
        }
      case ShortcutPlan.add:
        _offering = true;
        final added = await ref
            .read(shortcutConfigurationProvider.notifier)
            .addShortcut(
              const DenialShortcutBinding(
                shortcut: defaultShortcut,
                target: DenialShortcutPluginActionTarget(gapsActionId),
              ),
            );
        // A failure is tried again at the next start, never in a loop.
        if (added && mounted) {
          controller.setPluginOption(GapsOptions.shortcutOffered.id, true);
          _offering = false;
        }
    }
  }

  /// The key the user has for the action now, as Denial writes it.
  String? _currentKey() {
    final configuration = ref.read(shortcutConfigurationProvider).configuration;
    if (configuration == null) return null;
    for (final binding in configuration.shortcuts) {
      if (binding.target case DenialShortcutPluginActionTarget(:final id)
          when id == gapsActionId) {
        return binding.shortcut;
      }
    }
    return null;
  }

  /// The window in use, the one with the keyboard focus.
  List<ActiveWindow> _activeWindows() {
    final shell = ref.read(shellControllerProvider);
    final focused = shell.foregroundObjectId;
    if (focused == null) return const [];
    return [
      for (final DenialWindow window in shell.windows)
        if (window.objectId == focused && !window.minimized)
          (fullscreen: window.fullscreen, maximized: window.maximized),
    ];
  }

  void _armBounce() {
    _bounce?.cancel();
    _bounce = Timer(bounceGuard, _hold);
    _hold();
  }

  /// Keeps the next shortcut here while the panel is up or just closed.
  void _hold() {
    if (_panel != _Panel.closed || _bouncing) {
      _holder = _monitor;
    } else if (_holder == _monitor) {
      _holder = null;
    }
  }

  /// The screen of the focused window, if it has one.
  int? _focusedMonitor() {
    final shell = ref.read(shellControllerProvider);
    final focused = shell.foregroundObjectId;
    if (focused == null) return null;
    for (final DenialWindow window in shell.windows) {
      if (window.objectId == focused && !window.minimized) {
        return window.monitorId;
      }
    }
    return null;
  }

  /// Whether this screen answers the shortcut now ringing.
  bool _answers() {
    final request = gapsToggleRequests.value;
    if (_routedRequest != request) {
      _routedRequest = request;
      _routedMonitor = routeMonitor(
        shown: _views.keys.toSet(),
        holder: _holder,
        requested: gapsActionMonitor,
        focused: _focusedMonitor(),
        main: [
          for (final view in _views.values)
            if (view._main) view._monitor,
        ].firstOrNull,
      );
      gapsActionMonitor = null;
    }
    return _routedMonitor == _monitor;
  }

  /// The shortcut: off turns it on and opens the panel; an open panel only
  /// closes; on with the panel closed turns it off with the short notice.
  void _onShortcut() {
    if (!mounted || !_answers() || _bouncing) return;
    if (_panel == _Panel.open) {
      _closePanel();
      return;
    }
    final block = blockFor(
      _activeWindows(),
      screenFullscreen: _screenFullscreen,
    );
    final result = toggle(
      () => ref.read(shellSettingsProvider),
      ref.read(shellSettingsProvider.notifier),
      block,
    );
    if (result == GapsToggle.turnedOn) {
      _openPanel();
      return;
    }
    final settings = ref.read(shellSettingsProvider);
    _show((
      result: result,
      block: block,
      pixels: gapPixels(settings),
      on: GapsOptions.enabled.read(settings),
      key: _currentKey(),
    ));
  }

  /// The panel saw the shortcut's key itself: Denial let it through instead
  /// of running the action. It closes, and the same press arriving as the
  /// action right after is ignored.
  void _onPanelShortcutKey() {
    if (_bouncing) return;
    _closePanel();
    _armBounce();
  }

  void _openPanel() {
    _timer?.cancel();
    _leaveTimer?.cancel();
    _panelLeave?.cancel();
    _armBounce();
    setState(() {
      _shown = false;
      _leaving = false;
      _notice = null;
      _panel = _Panel.open;
      _draft = null;
      _hovering = false;
      _dragging = false;
    });
    _hold();
    _touch();
  }

  void _closePanel() {
    if (!mounted || _panel != _Panel.open) return;
    _keys.flush();
    _commitDraft();
    _idle?.cancel();
    setState(() {
      _panel = _Panel.leaving;
      _hovering = false;
      _dragging = false;
    });
    _panelLeave = Timer(_fadeTime(leaving: true), () {
      if (!mounted) return;
      setState(() => _panel = _Panel.closed);
      _hold();
    });
  }

  /// Any touch, key or change restarts the time before it closes alone.
  void _touch() {
    _idle?.cancel();
    if (_panel != _Panel.open || _hovering || _dragging) return;
    _idle = Timer(panelIdle, _closePanel);
  }

  void _onHover(bool inside) {
    _hovering = inside;
    _touch();
  }

  /// The slider is dragged: the preview follows, nothing is written yet.
  void _onDragStart() {
    _dragging = true;
    _keys.flush();
    _touch();
  }

  void _onPreview(double pixels) {
    if (_draft == pixels) return;
    setState(() => _draft = pixels);
  }

  /// The slider is let go: one write.
  void _onDragEnd(double pixels) {
    _dragging = false;
    _write(pixels);
    _touch();
  }

  /// Keys, the wheel and the −/+ buttons: the preview moves at once, the
  /// write waits until they stop.
  void _onNudge(double delta) {
    final from = _draft ?? gapPixels(ref.read(shellSettingsProvider));
    final next = snapGap(from + delta);
    setState(() => _draft = next);
    _keys.push();
    _touch();
  }

  void _onSet(double pixels) {
    setState(() => _draft = snapGap(pixels));
    _keys.push();
    _touch();
  }

  void _onReset() {
    _keys.flush();
    _write(defaultGap);
    _touch();
  }

  void _onPanelToggle() {
    _keys.flush();
    _commitDraft();
    toggle(
      () => ref.read(shellSettingsProvider),
      ref.read(shellSettingsProvider.notifier),
      GapsBlock.none,
    );
    _touch();
  }

  void _commitDraft() {
    final draft = _draft;
    if (draft != null) _write(draft);
  }

  /// Saves the size and, while it is on, moves the windows: one layout.
  void _write(double pixels) {
    if (!mounted) return;
    final value = snapGap(pixels);
    final settings = ref.read(shellSettingsProvider);
    if (!hasGapPx(settings) || gapPixels(settings) != value) {
      ref
          .read(shellSettingsProvider.notifier)
          .setPluginOption(GapsOptions.gapPx.id, value);
    }
    _reconcile();
    if (_draft != null) setState(() => _draft = null);
  }

  /// A new notice while one is up only swaps the content and starts the
  /// time again.
  void _show(GapsNotice notice) {
    _timer?.cancel();
    _leaveTimer?.cancel();
    final entering = !_shown;
    setState(() {
      _notice = notice;
      _shown = true;
      _leaving = false;
      if (entering) _entries++;
    });
    _timer = Timer(noticeTime, () {
      if (!mounted) return;
      setState(() {
        _shown = false;
        _leaving = true;
      });
      _leaveTimer = Timer(_scaled(leaveTime), () {
        if (mounted) setState(() => _leaving = false);
      });
    });
  }

  Duration _scaled(Duration base) => base * math.max(_durationScale, 0);

  Duration _fadeTime({required bool leaving}) =>
      gapsMotionReduced(context, _durationScale)
      ? reducedFade
      : _scaled(leaving ? leaveTime : enterTime);

  @override
  Widget build(BuildContext context) {
    // A change made anywhere else takes effect at once.
    ref.listen(
      shellSettingsProvider.select(GapsOptions.enabled.read),
      (_, _) => scheduleMicrotask(_reconcile),
    );
    ref.listen(
      shellSettingsProvider.select(gapPixels),
      (_, _) => scheduleMicrotask(_reconcile),
    );
    final reduced = gapsMotionReduced(context, _durationScale);
    if (_panel != _Panel.closed) {
      final settings = ref.watch(shellSettingsProvider);
      final open = _panel == _Panel.open;
      final pixels = _draft ?? gapPixels(settings);
      return Center(
        child: SingleChildScrollView(
          child: _Appear(
            shown: open,
            reduced: reduced,
            enter: _scaled(enterTime),
            leave: _scaled(leaveTime),
            child: GapsPanel(
              pixels: pixels,
              on: GapsOptions.enabled.read(settings),
              interactive: open,
              shortcut: _currentKey(),
              onClose: _closePanel,
              onToggle: _onPanelToggle,
              onDragStart: _onDragStart,
              onPreview: _onPreview,
              onDragEnd: _onDragEnd,
              onNudge: _onNudge,
              onSet: _onSet,
              onReset: _onReset,
              onShortcutKey: _onPanelShortcutKey,
              onActivity: _touch,
              onHover: _onHover,
            ),
          ),
        ),
      );
    }
    final notice = _notice;
    final fade = reduced
        ? reducedFade
        : _scaled(_shown ? enterTime : leaveTime);
    final offset = reduced || _shown
        ? 0.0
        : _leaving
        ? dropBy
        : riseBy;
    return IgnorePointer(
      child: Center(
        child: AnimatedOpacity(
          opacity: _shown ? 1 : 0,
          duration: fade,
          curve: _shown ? Curves.easeOut : Curves.easeIn,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: offset),
            duration: fade,
            curve: _shown ? Curves.easeOut : Curves.easeIn,
            builder: (context, dy, child) =>
                Transform.translate(offset: Offset(0, dy), child: child),
            child: notice == null
                ? const SizedBox.shrink()
                : GapsNoticePill(
                    notice: notice,
                    entry: _entries,
                    reduced: reduced,
                    enter: _scaled(enterTime),
                    draw: _scaled(drawTime),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The size as the slider keeps it: 0 to 64, in steps of 2.
double snapGap(double pixels) =>
    ((pixels / 2).round() * 2).clamp(0, 64).toDouble();

/// Reduced motion: the system asks for it, liquid animations are off in
/// Appearance, or Denial's animation speed is zero.
bool gapsMotionReduced(BuildContext context, double durationScale) =>
    (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
    !context.shellTheme.liquidAnimations ||
    durationScale <= 0;

/// The panel comes in with a fade and a rise of 8 px and goes with a fade
/// and a drop of 4 px; with reduced motion, only a short fade.
class _Appear extends StatefulWidget {
  const _Appear({
    required this.shown,
    required this.reduced,
    required this.enter,
    required this.leave,
    required this.child,
  });

  final bool shown;
  final bool reduced;
  final Duration enter;
  final Duration leave;
  final Widget child;

  @override
  State<_Appear> createState() => _AppearState();
}

class _AppearState extends State<_Appear> {
  @override
  Widget build(BuildContext context) {
    final shown = widget.shown;
    final time = widget.reduced
        ? reducedFade
        : (shown ? widget.enter : widget.leave);
    // From 0 to 1 when it comes in, back to 0 when it goes.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: shown ? 1 : 0),
      duration: time,
      curve: shown ? Curves.easeOut : Curves.easeIn,
      builder: (context, progress, child) {
        final away = widget.reduced ? 0.0 : (shown ? riseBy : dropBy);
        return Opacity(
          opacity: progress.clamp(0, 1),
          child: Transform.translate(
            offset: Offset(0, (1 - progress) * away),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// The glass behind the notice, in the theme's colors.
class _Glass extends StatelessWidget {
  const _Glass({required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.shellColors;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: .22),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              // At least 90 %, so the text reads without the blur too.
              color: colors.surfaceContainerHigh.withValues(alpha: .92),
              borderRadius: shape,
              border: Border.all(color: colors.hairline),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The size in a small accent chip.
class _SizeChip extends StatelessWidget {
  const _SizeChip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final accent = context.shellTheme.accentPalette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: accent.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: accent.onPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// The notice after the shortcut: a glass pill with a small drawing and two
/// short lines.
class GapsNoticePill extends StatelessWidget {
  const GapsNoticePill({
    required this.notice,
    this.entry = 0,
    this.reduced = false,
    this.enter = enterTime,
    this.draw = drawTime,
    super.key,
  });

  final GapsNotice notice;

  /// Counts the times the notice came in, so the drawing opens each time.
  final int entry;
  final bool reduced;
  final Duration enter;
  final Duration draw;

  @override
  Widget build(BuildContext context) {
    final colors = context.shellColors;
    final strings = GapsStrings.of(context);
    final result = notice.result;
    final color = switch (result) {
      GapsToggle.turnedOn => context.shellTheme.accentPalette.primary,
      GapsToggle.turnedOff => colors.textSecondary,
      GapsToggle.blocked => colors.performanceWarning,
    };
    final drawing = switch (result) {
      GapsToggle.turnedOn => GapsDrawing.open,
      GapsToggle.turnedOff => GapsDrawing.closed,
      GapsToggle.blocked => GapsDrawing.filled,
    };
    final detail = strings.detail(result, notice.block, notice.key);
    final total = enter + draw;
    final opens =
        result == GapsToggle.turnedOn && !reduced && total > Duration.zero;
    return Semantics(
      liveRegion: true,
      child: ConstrainedBox(
        key: const ValueKey('denial_gaps.notice'),
        constraints: const BoxConstraints(
          minWidth: 240,
          maxWidth: 420,
          minHeight: pillHeight,
        ),
        child: _Glass(
          radius: pillHeight / 2,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 24, 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(entry),
                    tween: Tween(begin: opens ? 0 : 1, end: 1),
                    duration: opens ? total : Duration.zero,
                    curve: Interval(
                      opens ? enter.inMicroseconds / total.inMicroseconds : 0,
                      1,
                      curve: Curves.easeOut,
                    ),
                    builder: (context, open, _) => CustomPaint(
                      size: const Size(40, 28),
                      painter: GapsWindowsPainter(
                        drawing: drawing,
                        color: color,
                        frame: colors.textSecondary,
                        open: open,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              strings.headline(result),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (result == GapsToggle.turnedOn) ...[
                            const SizedBox(width: 8),
                            _SizeChip(strings.pixels(notice.pixels)),
                          ],
                        ],
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum GapsDrawing { open, closed, filled }

/// A small screen with two windows: apart when [GapsDrawing.open] (by
/// [open], from 0 to 1), touching when closed, one window over everything
/// when filled.
class GapsWindowsPainter extends CustomPainter {
  const GapsWindowsPainter({
    required this.drawing,
    required this.color,
    required this.frame,
    this.open = 1,
  });

  final GapsDrawing drawing;
  final Color color;
  final Color frame;
  final double open;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(screen.deflate(.75), const Radius.circular(4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        // Full outline, so "off" reads as clearly as the other two.
        ..color = frame,
    );
    final fill = Paint()..color = color;
    final gap = switch (drawing) {
      GapsDrawing.open => 1.5 + 3.5 * open.clamp(0, 1),
      _ => 1.5,
    };
    final inner = screen.deflate(gap);
    if (drawing == GapsDrawing.filled) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(inner, const Radius.circular(2.5)),
        fill,
      );
      return;
    }
    final between = drawing == GapsDrawing.open ? gap : 0.0;
    final width = (inner.width - between) / 2;
    for (final i in [0, 1]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            inner.left + i * (width + between),
            inner.top,
            width,
            inner.height,
          ),
          const Radius.circular(2.5),
        ),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(GapsWindowsPainter oldDelegate) =>
      oldDelegate.drawing != drawing ||
      oldDelegate.color != color ||
      oldDelegate.frame != frame ||
      oldDelegate.open != open;
}

/// The cross: the screen in the middle with two windows set [pixels] apart
/// (drawn at a small scale), and the four sides around it, locked to the
/// same value.
class GapsCrossPainter extends CustomPainter {
  const GapsCrossPainter({
    required this.pixels,
    required this.color,
    required this.arm,
  });

  static const Size size = Size(168, 128);
  static const Size _center = Size(104, 76);
  static const double _space = 4;

  final double pixels;
  final Color color;
  final Color arm;

  /// The drawn space: up to 8 px for 64 px, and never hidden when above 0.
  static double drawnGap(double pixels) =>
      pixels <= 0 ? 0 : math.max(1.5, pixels / 64 * 8);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: _center.width,
      height: _center.height,
    );
    final side = (size.width - _center.width) / 2 - _space;
    final tall = (size.height - _center.height) / 2 - _space;
    final arms = [
      Rect.fromLTWH(center.left, 0, center.width, tall),
      Rect.fromLTWH(center.left, center.bottom + _space, center.width, tall),
      Rect.fromLTWH(0, center.top, side, center.height),
      Rect.fromLTWH(center.right + _space, center.top, side, center.height),
    ];
    final armFill = Paint()..color = arm.withValues(alpha: .14);
    final armLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = arm;
    for (final rect in arms) {
      final shape = RRect.fromRectAndRadius(rect, const Radius.circular(6));
      canvas
        ..drawRRect(shape, armFill)
        ..drawRRect(shape, armLine);
      _lock(canvas, rect.center, arm);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(center.deflate(.75), const Radius.circular(6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = color,
    );
    final gap = drawnGap(pixels);
    final inner = center.deflate(1.5 + gap);
    final width = (inner.width - gap) / 2;
    final fill = Paint()..color = color.withValues(alpha: .85);
    for (final i in [0, 1]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            inner.left + i * (width + gap),
            inner.top,
            width,
            inner.height,
          ),
          const Radius.circular(3),
        ),
        fill,
      );
    }
  }

  /// A small padlock: this side follows the middle and cannot be set alone.
  static void _lock(Canvas canvas, Offset at, Color color) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final body = Rect.fromCenter(
      center: at.translate(0, 2),
      width: 9,
      height: 7,
    );
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(1.5)),
        Paint()..color = color,
      )
      ..drawArc(
        Rect.fromCenter(center: Offset(at.dx, body.top), width: 6, height: 8),
        math.pi,
        math.pi,
        false,
        paint,
      );
  }

  @override
  bool shouldRepaint(GapsCrossPainter oldDelegate) =>
      oldDelegate.pixels != pixels ||
      oldDelegate.color != color ||
      oldDelegate.arm != arm;
}

/// The controls in the middle of the screen, after the shortcut turns the
/// space on. Every change takes effect at once; there is no Save. It takes
/// the pointer only over the card and the keyboard while it is open, and
/// closes with Esc, Enter, "Close", or a press anywhere outside (that press
/// still reaches what it lands on).
class GapsPanel extends StatefulWidget {
  const GapsPanel({
    required this.pixels,
    required this.on,
    required this.onClose,
    required this.onToggle,
    required this.onDragStart,
    required this.onPreview,
    required this.onDragEnd,
    required this.onNudge,
    required this.onSet,
    required this.onReset,
    this.interactive = true,
    this.shortcut,
    this.onShortcutKey,
    this.onActivity,
    this.onHover,
    super.key,
  });

  /// The size shown: the one being dragged, or the saved one.
  final double pixels;
  final bool on;

  /// False while it fades out: it takes no input and lets the window have
  /// the keyboard back.
  final bool interactive;

  /// The action's key as Denial writes it, so the panel can tell it apart.
  final String? shortcut;

  final VoidCallback onClose;
  final VoidCallback onToggle;
  final VoidCallback onDragStart;
  final ValueChanged<double> onPreview;
  final ValueChanged<double> onDragEnd;
  final ValueChanged<double> onNudge;
  final ValueChanged<double> onSet;
  final VoidCallback onReset;
  final VoidCallback? onShortcutKey;
  final VoidCallback? onActivity;
  final ValueChanged<bool>? onHover;

  @override
  State<GapsPanel> createState() => _GapsPanelState();
}

class _GapsPanelState extends State<GapsPanel> {
  final FocusNode _root = FocusNode(
    debugLabel: 'denial_gaps.panel',
    skipTraversal: true,
  );
  final FocusNode _switch = FocusNode(debugLabel: 'denial_gaps.panel.switch');
  final FocusNode _minus = FocusNode(debugLabel: 'denial_gaps.panel.minus');
  final FocusNode _slider = FocusNode(debugLabel: 'denial_gaps.panel.slider');
  final FocusNode _plus = FocusNode(debugLabel: 'denial_gaps.panel.plus');
  final FocusNode _reset = FocusNode(debugLabel: 'denial_gaps.panel.reset');
  final FocusNode _close = FocusNode(debugLabel: 'denial_gaps.panel.close');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.interactive) _slider.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final node in [
      _root,
      _switch,
      _minus,
      _slider,
      _plus,
      _reset,
      _close,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (!widget.interactive) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    // The shortcut's own key reached the panel: Denial did not run the
    // action this time. Only the press counts; its repeat and release are
    // swallowed so nothing behind sees half a shortcut.
    if (shortcutMatches(
      widget.shortcut,
      key: key.keyLabel,
      ctrl: keyboard.isControlPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
      meta: keyboard.isMetaPressed,
    )) {
      if (event is KeyDownEvent) widget.onShortcutKey?.call();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    widget.onActivity?.call();
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) widget.onClose();
      return KeyEventResult.handled;
    }
    final step = keyboard.isShiftPressed ? 8.0 : 2.0;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp) {
      widget.onNudge(step);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      widget.onNudge(-step);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      widget.onSet(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      widget.onSet(64);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) widget.onToggle();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      if (keyboard.isShiftPressed) {
        FocusManager.instance.primaryFocus?.previousFocus();
      } else {
        FocusManager.instance.primaryFocus?.nextFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shellColors;
    final accent = context.shellTheme.accentPalette.primary;
    final strings = GapsStrings.of(context);
    final on = widget.on;
    final pixels = widget.pixels;
    // At large text sizes the drawing moves above the controls.
    final stacked = MediaQuery.textScalerOf(context).scale(14) / 14 > 1.3;
    final mark = [
      for (final size in GapsSize.values)
        if (size.pixels == pixels) size,
    ].firstOrNull;

    final top = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: CustomPaint(
            size: const Size(24, 17),
            painter: GapsWindowsPainter(
              drawing: on ? GapsDrawing.open : GapsDrawing.closed,
              color: on ? accent : colors.textSecondary,
              frame: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                strings.title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Semantics(
                key: const ValueKey('denial_gaps.panel.state'),
                liveRegion: true,
                child: Text(
                  strings.panelState(on: on),
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _GapSwitch(
          on: on,
          focusNode: _switch,
          label: strings.title,
          onToggle: () {
            widget.onActivity?.call();
            widget.onToggle();
          },
        ),
      ],
    );

    final cross = CustomPaint(
      size: GapsCrossPainter.size,
      painter: GapsCrossPainter(
        pixels: pixels,
        color: on ? accent : colors.textSecondary,
        arm: on ? accent : colors.textSecondary,
      ),
    );

    final value = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          '${pixels.round()}',
          key: const ValueKey('denial_gaps.panel.value'),
          style: TextStyle(
            color: on ? colors.textPrimary : colors.textSecondary,
            fontSize: 28,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        Text('px', style: TextStyle(color: colors.textSecondary, fontSize: 13)),
        const Spacer(),
        Flexible(
          flex: 4,
          child: Text(
            !on ? strings.whenOn : (mark == null ? '' : strings.sizeName(mark)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
        ),
      ],
    );

    final slider = Row(
      children: [
        _PanelButton(
          key: const ValueKey('denial_gaps.panel.minus'),
          focusNode: _minus,
          label: strings.less,
          kind: _ButtonKind.round,
          onPressed: () => widget.onNudge(-2),
          child: const Text('−'),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: _GapSlider(
            key: const ValueKey('denial_gaps.panel.slider'),
            focusNode: _slider,
            pixels: pixels,
            label: strings.sizeLabel,
            valueText: strings.pixels,
            on: on,
            onDragStart: widget.onDragStart,
            onPreview: widget.onPreview,
            onDragEnd: widget.onDragEnd,
            onNudge: widget.onNudge,
          ),
        ),
        const SizedBox(width: 4),
        _PanelButton(
          key: const ValueKey('denial_gaps.panel.plus'),
          focusNode: _plus,
          label: strings.more,
          kind: _ButtonKind.round,
          onPressed: () => widget.onNudge(2),
          child: const Text('+'),
        ),
      ],
    );

    final ticks = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 48 + _GapSlider.inset),
      child: SizedBox(
        height: 16,
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (at, text) in [
                (0.0, '0'),
                for (final size in GapsSize.values)
                  (size.pixels, strings.sizeMark(size)),
                (64.0, '64'),
              ])
                Positioned(
                  left: box.maxWidth * at / 64 - 12,
                  width: 24,
                  top: 0,
                  child: ExcludeSemantics(
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                      softWrap: false,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [value, const SizedBox(height: 8), slider, ticks],
    );

    final body = stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: cross),
              const SizedBox(height: 16),
              controls,
            ],
          )
        : Row(
            children: [
              cross,
              const SizedBox(width: 20),
              Expanded(child: controls),
            ],
          );

    final footer = Container(
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.hairlineSoft)),
      ),
      // One row; when the words do not fit (large text, long language) the
      // three parts go one under the other instead of being cut.
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 8,
        overflowSpacing: 8,
        children: [
          _PanelButton(
            key: const ValueKey('denial_gaps.panel.reset'),
            focusNode: _reset,
            label: strings.reset,
            kind: _ButtonKind.text,
            onPressed: widget.onReset,
            child: Text(strings.reset),
          ),
          if (!stacked)
            ExcludeSemantics(
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _Hint(keys: '← →', text: strings.hintAdjust),
                  if (on)
                    _Hint(keys: 'Esc', text: strings.hintClose)
                  else
                    _Hint(keys: strings.spaceKey, text: strings.hintTurnOn),
                ],
              ),
            ),
          _PanelButton(
            key: const ValueKey('denial_gaps.panel.close'),
            focusNode: _close,
            label: strings.close,
            kind: _ButtonKind.tonal,
            onPressed: widget.onClose,
            child: Text(strings.close),
          ),
        ],
      ),
    );

    final card = SizedBox(
      key: const ValueKey('denial_gaps.panel'),
      width: panelWidth,
      child: _Glass(
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              top,
              const SizedBox(height: 20),
              body,
              const SizedBox(height: 16),
              footer,
            ],
          ),
        ),
      ),
    );

    final active = widget.interactive;
    return ShellOutsidePressScope(
      debugLabel: 'denial_gaps.panel',
      onOutsidePress: widget.onClose,
      active: active,
      keyboardPolicy: ShellKeyboardPolicy.capture,
      child: ShellInputRegion(
        debugLabel: 'denial_gaps.panel',
        active: active,
        keyboardPolicy: ShellKeyboardPolicy.capture,
        child: IgnorePointer(
          ignoring: !active,
          child: MouseRegion(
            onEnter: (_) => widget.onHover?.call(true),
            onExit: (_) => widget.onHover?.call(false),
            child: Listener(
              onPointerDown: (_) => widget.onActivity?.call(),
              // Its own scope: Tab goes round the panel and never leaves it.
              child: FocusScope(
                child: Focus(
                  focusNode: _root,
                  onKeyEvent: _onKey,
                  child: Semantics(
                    scopesRoute: true,
                    namesRoute: true,
                    explicitChildNodes: true,
                    label: strings.title,
                    child: card,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A key name in a small box and what it does, in the footer.
class _Hint extends StatelessWidget {
  const _Hint({required this.keys, required this.text});

  final String keys;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.shellColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: colors.hairline),
          ),
          child: Text(
            keys,
            style: TextStyle(color: colors.textSecondary, fontSize: 11),
          ),
        ),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(color: colors.textSecondary, fontSize: 11)),
      ],
    );
  }
}

/// Focus, hover and press, shared by the panel's buttons and its switch.
class _Pressable extends StatefulWidget {
  const _Pressable({
    required this.focusNode,
    required this.onPressed,
    required this.builder,
    super.key,
  });

  final FocusNode focusNode;
  final VoidCallback onPressed;
  final Widget Function(
    BuildContext context, {
    required bool hovered,
    required bool pressed,
    required bool focused,
  })
  builder;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    onFocusChange: (focused) => setState(() => _focused = focused),
    onKeyEvent: (_, event) {
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.space) {
        if (event is KeyDownEvent) widget.onPressed();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          widget.focusNode.requestFocus();
          widget.onPressed();
        },
        child: widget.builder(
          context,
          hovered: _hovered,
          pressed: _pressed,
          focused: _focused,
        ),
      ),
    ),
  );
}

/// The 2 px focus ring, 2 px away from what it surrounds. It always takes
/// its room, so focus never moves anything.
class _FocusRing extends StatelessWidget {
  const _FocusRing({
    required this.focused,
    required this.radius,
    required this.child,
  });

  final bool focused;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius + 4),
      border: Border.all(
        width: 2,
        color: focused
            ? context.shellTheme.accentPalette.primary
            : const Color(0x00000000),
      ),
    ),
    child: child,
  );
}

enum _ButtonKind { round, text, tonal }

class _PanelButton extends StatelessWidget {
  const _PanelButton({
    required this.focusNode,
    required this.label,
    required this.kind,
    required this.onPressed,
    required this.child,
    super.key,
  });

  final FocusNode focusNode;
  final String label;
  final _ButtonKind kind;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.shellColors;
    final accent = context.shellTheme.accentPalette.primary;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: _Pressable(
        focusNode: focusNode,
        onPressed: onPressed,
        builder:
            (context, {required hovered, required pressed, required focused}) {
              final overlay = pressed
                  ? .16
                  : hovered
                  ? .08
                  : 0.0;
              final (Color background, Color text) = switch (kind) {
                _ButtonKind.tonal => (
                  Color.alphaBlend(
                    accent.withValues(alpha: overlay),
                    colors.surfaceContainerHighest,
                  ),
                  colors.textPrimary,
                ),
                _ => (
                  accent.withValues(alpha: overlay),
                  switch (kind) {
                    _ButtonKind.text => accent,
                    _ => colors.textPrimary,
                  },
                ),
              };
              final round = kind == _ButtonKind.round;
              return _FocusRing(
                focused: focused,
                radius: 20,
                child: Container(
                  width: round ? 32 : null,
                  height: 32,
                  alignment: Alignment.center,
                  padding: round
                      ? null
                      : const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(16),
                    border: round
                        ? Border.all(color: colors.textSecondary)
                        : null,
                  ),
                  child: DefaultTextStyle(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: text,
                      fontSize: round ? 18 : 13,
                      fontWeight: FontWeight.w600,
                    ),
                    child: child,
                  ),
                ),
              );
            },
      ),
    );
  }
}

/// On: accent track, knob of 24 on the right. Off: a 2 px outline, knob of
/// 16 on the left.
class _GapSwitch extends StatelessWidget {
  const _GapSwitch({
    required this.on,
    required this.focusNode,
    required this.label,
    required this.onToggle,
  });

  final bool on;
  final FocusNode focusNode;
  final String label;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.shellColors;
    final palette = context.shellTheme.accentPalette;
    return Semantics(
      toggled: on,
      label: label,
      excludeSemantics: true,
      onTap: onToggle,
      child: _Pressable(
        key: const ValueKey('denial_gaps.panel.switch'),
        focusNode: focusNode,
        onPressed: onToggle,
        builder:
            (context, {required hovered, required pressed, required focused}) {
              final knob = on ? 24.0 : 16.0;
              final halo = pressed
                  ? .16
                  : hovered
                  ? .08
                  : 0.0;
              return _FocusRing(
                focused: focused,
                radius: 16,
                child: Container(
                  width: 52,
                  height: 32,
                  padding: EdgeInsets.symmetric(horizontal: on ? 4 : 6),
                  alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: on
                        ? palette.primary
                        : palette.primary.withValues(alpha: halo),
                    borderRadius: BorderRadius.circular(16),
                    border: on
                        ? null
                        : Border.all(color: colors.textSecondary, width: 2),
                  ),
                  child: Container(
                    width: knob,
                    height: knob,
                    decoration: BoxDecoration(
                      color: on ? palette.onPrimary : colors.textSecondary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            },
      ),
    );
  }
}

/// The size slider, 0 to 64 in steps of 2. Dragging only moves the
/// preview; letting go writes once. The wheel and the keys go through
/// [onNudge], which waits before writing.
class _GapSlider extends StatefulWidget {
  const _GapSlider({
    required this.focusNode,
    required this.pixels,
    required this.label,
    required this.valueText,
    required this.on,
    required this.onDragStart,
    required this.onPreview,
    required this.onDragEnd,
    required this.onNudge,
    super.key,
  });

  /// Room at each end so the thumb is never cut.
  static const double inset = 10;

  final FocusNode focusNode;
  final double pixels;
  final String label;
  final String Function(double) valueText;
  final bool on;
  final VoidCallback onDragStart;
  final ValueChanged<double> onPreview;
  final ValueChanged<double> onDragEnd;
  final ValueChanged<double> onNudge;

  @override
  State<_GapSlider> createState() => _GapSliderState();
}

class _GapSliderState extends State<_GapSlider> {
  bool _focused = false;
  double? _last;
  int? _pointer;

  double _at(Offset local, double width) {
    final track = math.max(1.0, width - 2 * _GapSlider.inset);
    return snapGap((local.dx - _GapSlider.inset) / track * 64);
  }

  void _start(Offset local, double width) {
    widget.focusNode.requestFocus();
    widget.onDragStart();
    _move(local, width);
  }

  void _move(Offset local, double width) {
    final value = _at(local, width);
    _last = value;
    widget.onPreview(value);
  }

  void _end() {
    final value = _last ?? widget.pixels;
    _last = null;
    _pointer = null;
    widget.onDragEnd(value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shellColors;
    final accent = context.shellTheme.accentPalette.primary;
    final pixels = widget.pixels;
    return Semantics(
      container: true,
      slider: true,
      label: widget.label,
      value: widget.valueText(pixels),
      increasedValue: widget.valueText(snapGap(pixels + 2)),
      decreasedValue: widget.valueText(snapGap(pixels - 2)),
      onIncrease: () => widget.onNudge(2),
      onDecrease: () => widget.onNudge(-2),
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            // Raw pointer events: one press, any moves, one release. No
            // gesture arena, so a tap that turns into a drag is still one
            // change with one write.
            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerSignal: (signal) {
                if (signal is PointerScrollEvent) {
                  final dy = signal.scrollDelta.dy;
                  if (dy != 0) widget.onNudge(dy < 0 ? 2 : -2);
                }
              },
              onPointerDown: (event) {
                if (_pointer != null) return;
                _pointer = event.pointer;
                _start(event.localPosition, width);
              },
              onPointerMove: (event) {
                if (event.pointer == _pointer) {
                  _move(event.localPosition, width);
                }
              },
              onPointerUp: (event) {
                if (event.pointer == _pointer) _end();
              },
              onPointerCancel: (event) {
                if (event.pointer == _pointer) _end();
              },
              child: SizedBox(
                height: 40,
                width: width,
                child: CustomPaint(
                  painter: _SliderPainter(
                    fraction: pixels / 64,
                    fill: widget.on ? accent : colors.textSecondary,
                    rail: colors.textTertiary,
                    thumb: colors.sliderThumb,
                    ring: _focused ? accent : null,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.fraction,
    required this.fill,
    required this.rail,
    required this.thumb,
    this.ring,
  });

  final double fraction;
  final Color fill;
  final Color rail;
  final Color thumb;
  final Color? ring;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = _GapSlider.inset;
    final y = size.height / 2;
    final left = inset;
    final right = math.max(left, size.width - inset);
    final x = left + (right - left) * fraction.clamp(0, 1);
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(left, y), Offset(right, y), line..color = rail)
      ..drawLine(Offset(left, y), Offset(x, y), line..color = fill)
      ..drawCircle(Offset(x, y), 8, Paint()..color = fill)
      ..drawCircle(Offset(x, y), 5, Paint()..color = thumb);
    if (ring != null) {
      canvas.drawCircle(
        Offset(x, y),
        12,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = ring!,
      );
    }
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.fraction != fraction ||
      old.fill != fill ||
      old.rail != rail ||
      old.thumb != thumb ||
      old.ring != ring;
}
