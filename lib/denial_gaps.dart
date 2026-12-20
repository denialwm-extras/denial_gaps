/// Window Gaps: one shortcut for more space between windows and screen edges.
///
/// There is no page in Settings: the shortcut turns it on and opens the
/// controls in the middle of the screen. The saved values keep their keys.
@Plugin()
library;

import 'package:denial_sdk/composition.dart';
import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/widgets.dart';

import 'src/gaps.dart';
import 'src/notice.dart';
import 'src/strings.dart';

export 'src/gaps.dart'
    show
        GapsBlock,
        GapsOptions,
        GapsSize,
        GapsToggle,
        defaultShortcut,
        gapPixels,
        gapsActionId,
        gapsToggleRequests;

/// The action for a shortcut. Its default key, Ctrl+T, is added once through
/// Denial's own shortcut settings and can be changed there.
@Provides(ShellAction)
final class GapsToggleAction implements ShellAction {
  const GapsToggleAction();

  static const String actionId = gapsActionId;

  @override
  String get id => actionId;

  @override
  String get provider => 'Window Gaps';

  @override
  String label(BuildContext context) => GapsStrings.of(context).title;

  @override
  String description(BuildContext context) =>
      GapsStrings.of(context).actionDescription;

  @override
  void invoke(ShellActionContext context) {
    gapsActionMonitor = context.monitorId;
    gapsToggleRequests.value += 1;
  }
}

/// The panel and the short notice, in the middle of a screen's free area: the
/// screen of the focused window, else the main one. There is one on each
/// screen; only one answers each shortcut. It draws nothing and takes no
/// input until the shortcut is used; then only the panel's own card takes the
/// pointer.
@Provides(ShellSurface)
final class GapsNoticeSurface implements ShellSurface {
  const GapsNoticeSurface();

  @override
  String get id => 'denial_gaps.notice';

  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.aboveWindows;

  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment environment) {
    // A screen kept only for input shows nothing.
    if (environment.output.inputOnly) return null;
    final screen = environment.output.logicalRect;
    if (!screen.isFinite || screen.isEmpty) return null;
    // The free area, without the bars Denial keeps at the edges.
    final free = environment.workArea.intersect(screen);
    final area = free.isFinite && !free.isEmpty ? free : screen;
    return ShellSurfacePlacement(
      bounds: Rect.fromCenter(
        center: area.center,
        width: noticeBox.width.clamp(1, area.width).toDouble(),
        height: noticeBox.height.clamp(1, area.height).toDouble(),
      ),
      visible: !environment.locked,
    );
  }

  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      GapsNoticeView(surface: surface);
}
