# Window Gaps / Espaço entre janelas

A small plugin for the [Denial](https://github.com/denialwm/denial) desktop.
It does one thing: it makes the space between your windows, and between the
windows and the edges of the screen, bigger. Turn it off and the space goes
back to exactly what you had.

*Português abaixo.*

## Install

```sh
denial-plugins add https://github.com/denialwm-extras/denial_gaps.git && denial-plugins apply
```

To go back to the version you had before: `denial-plugins undo`. To remove
it, turn the space off with Ctrl+T first, then
`denial-plugins remove denial_gaps && denial-plugins apply`.

## What it does

- **One switch.** On: windows get more room around them. Off: your old space
  comes back, to the pixel.
- **Controls in the middle of the screen.** When the shortcut turns it on, a
  glass panel opens in the middle of the screen: a switch, a small drawing of
  the space, the size in px and a slider from 0 to 64 px in steps of 2, with
  − and + buttons. Small (8), Medium (16, the default) and Large (28) are the
  marks to aim for. Changes apply at once; there is no Save button. With
  more than one monitor, it opens on the monitor of the window you are using,
  or on the main one when no window has the focus.
- **Every side together.** The same space is used between windows and on all
  four screen edges. A different size for each side needs a change in Denial.
- **A short notice.** When the shortcut turns it off, a glass pill shows up in
  the middle of the screen for about 1.6 seconds and then goes away on its
  own. It never takes your clicks. With reduced motion on, it only fades.
- **It stays out of the way.** If the window you are using is full screen or
  maximized, the shortcut does nothing, no panel opens and a short notice
  says why.

It does not change how windows are arranged. It only changes the space
around them.

## How to use it

1. Press **Ctrl+T**. If the space is off, it turns on and the panel opens.
   Press it again to close the panel. With the panel closed, Ctrl+T turns the
   space off.
2. In the panel: drag the slider or use **← →** (2 px), **Shift + ← →** (8 px),
   **Home/End** (0/64). **Space** turns it on or off. **Esc**, **Enter**,
   **Close**, **Ctrl+T** or a click outside closes it. **Reset to default** goes back to
   16 px. It also closes by itself after 4 seconds with nothing done, but not
   while the pointer is over it.
3. **Ctrl+T** is the default key: the first time the plugin
   starts, it adds Ctrl+T to Denial's shortcuts, but only if Ctrl+T is still
   free. A key set in Denial is no longer sent to your apps, so Ctrl+T will not
   open a new browser tab any more. To use another key, open Denial's
   **shortcut settings** and change the **Window gaps** action. The plugin never
   puts Ctrl+T back after you change or remove it.

## Good to know

- There is no page in Settings: everything is in the panel.
- Denial has one setting for this space. Window Gaps saves your own value the
  first time you turn it on, and puts it back when you turn it off.
- Sizes picked in the first version are kept: the slider starts at that size.
- If you remove the plugin while it is on, turn it off first so your own space
  comes back.

---

## Em português

Um plugin pequeno para o Denial. Ele faz uma coisa só: aumenta o espaço entre
as janelas, e entre as janelas e as bordas da tela. Ao desligar, o espaço volta
exatamente ao que era.

### Instalar

```sh
denial-plugins add https://github.com/denialwm-extras/denial_gaps.git && denial-plugins apply
```

Para voltar à versão de antes: `denial-plugins undo`. Para remover, desligue
o espaço com Ctrl+T antes e depois rode
`denial-plugins remove denial_gaps && denial-plugins apply`.

### O que ele faz

- **Um liga/desliga.** Ligado: as janelas ganham mais espaço em volta.
  Desligado: o espaço antigo volta, igualzinho.
- **Controles no meio da tela.** Quando o atalho liga, abre um painel de
  vidro no meio da tela: a chave, um desenho pequeno do espaço, o tamanho em
  px e um controle deslizante de 0 a 64 px, de 2 em 2, com botões − e +.
  Pequeno (8), Médio (16, o padrão) e Grande (28) são as marcas de
  referência. As mudanças valem na hora; não há botão Salvar. Com mais de um
  monitor, ele abre no monitor da janela em uso, ou no principal quando
  nenhuma janela está em foco.
- **Todos os lados juntos.** O mesmo espaço vale entre as janelas e nas quatro
  bordas da tela. Um tamanho diferente para cada lado depende de uma mudança
  no Denial.
- **Um aviso curto.** Quando o atalho desliga, aparece uma pílula de vidro no
  meio da tela por cerca de 1,6 segundo, que some sozinha. Ela nunca pega seus
  cliques. Com movimento reduzido, ela só esmaece.
- **Não atrapalha.** Se a janela em uso estiver em tela cheia ou maximizada, o
  atalho não faz nada, nenhum painel abre e um aviso curto explica o motivo.

Ele não muda a forma como as janelas são organizadas. Só muda o espaço em volta
delas.

### Como usar

1. Aperte **Ctrl+T**. Se o espaço estiver desligado, ele liga e o painel abre.
   Aperte de novo para fechar o painel. Com o painel fechado, o Ctrl+T
   desliga o espaço.
2. No painel: arraste o controle ou use **← →** (2 px), **Shift + ← →** (8 px),
   **Home/End** (0/64). **Espaço** liga ou desliga. **Esc**, **Enter**,
   **Fechar**, **Ctrl+T** ou um clique fora fecham. **Restaurar padrão** volta a 16 px.
   Ele também fecha sozinho após 4 segundos sem uso, mas não enquanto o
   ponteiro estiver em cima dele.
3. **Ctrl+T** é a tecla padrão: na primeira vez que o plugin
   inicia, ele cadastra o Ctrl+T nos atalhos do Denial, mas só se o Ctrl+T
   estiver livre. Uma tecla cadastrada no Denial não chega mais aos apps, então
   o Ctrl+T deixa de abrir nova aba no navegador. Para usar outra tecla, abra os
   **atalhos** do Denial e troque a ação **Espaço entre janelas**. Depois que
   você troca ou remove, o plugin nunca põe o Ctrl+T de volta.

### Bom saber

- Não há página em Configurações: tudo fica no painel.
- O Denial tem uma configuração só para esse espaço. O plugin guarda o seu
  valor na primeira vez que você liga e devolve esse valor ao desligar.
- O tamanho escolhido na primeira versão é mantido: o controle começa nele.
- Se for remover o plugin com ele ligado, desligue antes para o seu espaço
  voltar.

## License

GPL-3.0-only. See [LICENSE](LICENSE).
