/// Every text Window Gaps shows, in English and Portuguese.
library;

import 'package:flutter/widgets.dart';

import 'gaps.dart';

final class GapsStrings {
  const GapsStrings._(this._pt);

  factory GapsStrings.of(BuildContext context) => GapsStrings.forLanguage(
    Localizations.maybeLocaleOf(context)?.languageCode,
  );

  factory GapsStrings.forLanguage(String? languageCode) =>
      GapsStrings._(languageCode == 'pt');

  final bool _pt;

  String get title => _pt ? 'Espaço entre janelas' : 'Window gaps';

  String get actionDescription => _pt
      ? 'Liga o espaço entre as janelas e abre os controles no centro da '
            'tela. Com ele ligado, desliga.'
      : 'Turns on the space between windows and opens its controls in the '
            'middle of the screen. When it is on, turns it off.';

  String sizeName(GapsSize size) => switch (size) {
    GapsSize.small => _pt ? 'Pequeno' : 'Small',
    GapsSize.medium => _pt ? 'Médio' : 'Medium',
    GapsSize.large => _pt ? 'Grande' : 'Large',
  };

  /// The one-letter mark under the slider.
  String sizeMark(GapsSize size) => switch (size) {
    GapsSize.small => _pt ? 'P' : 'S',
    GapsSize.medium => 'M',
    GapsSize.large => _pt ? 'G' : 'L',
  };

  String pixels(double value) => '${value.round()} px';

  /// The notice's first line, before the size chip.
  String headline(GapsToggle result) => switch (result) {
    GapsToggle.turnedOn => _pt ? 'Espaço ligado' : 'Gaps on',
    GapsToggle.turnedOff => _pt ? 'Espaço desligado' : 'Gaps off',
    GapsToggle.blocked => _pt ? 'Espaço em pausa' : 'Gaps paused',
  };

  /// The notice's second line. Null leaves it out: on, with no key to show.
  String? detail(
    GapsToggle result,
    GapsBlock block,
    String? key,
  ) => switch (result) {
    GapsToggle.turnedOn =>
      key == null ? null : (_pt ? '$key desliga' : '$key turns it off'),
    GapsToggle.turnedOff =>
      _pt ? 'Seu espaço de antes voltou' : 'Your previous spacing is back',
    GapsToggle.blocked => switch (block) {
      GapsBlock.maximized =>
        _pt
            ? 'Restaure a janela maximizada para usar'
            : 'Restore the maximized window to use it',
      _ => _pt ? 'Saia da tela cheia para usar' : 'Leave full screen to use it',
    },
  };

  // The panel in the middle of the screen.

  /// The line under the title: the switch's state, read aloud when it changes.
  String panelState({required bool on}) => on
      ? (_pt ? 'Ligado · vale para todos os lados' : 'On · every side together')
      : (_pt
            ? 'Desligado · seu espaço de antes voltou'
            : 'Off · your previous spacing is back');

  /// Next to the big value while it is off.
  String get whenOn => _pt ? 'quando ligar' : 'when on';

  String get sizeLabel => _pt ? 'Tamanho do espaço' : 'Gap size';

  String get less => _pt ? 'Menos espaço' : 'Less space';

  String get more => _pt ? 'Mais espaço' : 'More space';

  String get reset => _pt ? 'Restaurar padrão' : 'Reset to default';

  String get close => _pt ? 'Fechar' : 'Close';

  String get spaceKey => _pt ? 'Espaço' : 'Space';

  String get hintAdjust => _pt ? 'ajustar' : 'adjust';

  String get hintClose => _pt ? 'fechar' : 'close';

  String get hintTurnOn => _pt ? 'ligar' : 'turn on';
}
