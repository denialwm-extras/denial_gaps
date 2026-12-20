/// Every text Window Gaps shows, in English.
library;

import 'package:flutter/widgets.dart';

import 'gaps.dart';

final class GapsStrings {
  const GapsStrings._();

  factory GapsStrings.of(BuildContext context) => const GapsStrings._();

  factory GapsStrings.forLanguage(String? languageCode) => const GapsStrings._();

  String get title => 'Window gaps';

  String get actionDescription =>
      'Turns on the space between windows and opens its controls in the '
      'middle of the screen. When it is on, turns it off.';

  String sizeName(GapsSize size) => switch (size) {
    GapsSize.small => 'Small',
    GapsSize.medium => 'Medium',
    GapsSize.large => 'Large',
  };

  /// The one-letter mark under the slider.
  String sizeMark(GapsSize size) => switch (size) {
    GapsSize.small => 'S',
    GapsSize.medium => 'M',
    GapsSize.large => 'L',
  };

  String pixels(double value) => '${value.round()} px';

  /// The notice's first line, before the size chip.
  String headline(GapsToggle result) => switch (result) {
    GapsToggle.turnedOn => 'Gaps on',
    GapsToggle.turnedOff => 'Gaps off',
    GapsToggle.blocked => 'Gaps paused',
  };

  /// The notice's second line. Null leaves it out: on, with no key to show.
  String? detail(
    GapsToggle result,
    GapsBlock block,
    String? key,
  ) => switch (result) {
    GapsToggle.turnedOn => key == null ? null : '$key turns it off',
    GapsToggle.turnedOff => 'Your previous spacing is back',
    GapsToggle.blocked => switch (block) {
      GapsBlock.maximized => 'Restore the maximized window to use it',
      _ => 'Leave full screen to use it',
    },
  };

  // The panel in the middle of the screen.

  /// The line under the title: the switch's state, read aloud when it changes.
  String panelState({required bool on}) => on
      ? 'On · every side together'
      : 'Off · your previous spacing is back';

  /// Next to the big value while it is off.
  String get whenOn => 'when on';

  String get sizeLabel => 'Gap size';

  String get less => 'Less space';

  String get more => 'More space';

  String get reset => 'Reset to default';

  String get close => 'Close';

  String get spaceKey => 'Space';

  String get hintAdjust => 'adjust';

  String get hintClose => 'close';

  String get hintTurnOn => 'turn on';
}
