# Window Gaps

A small plugin for the [Denial](https://github.com/denialwm/denial) desktop.
It does one thing: it makes the space between your windows, and between the
windows and the edges of the screen, bigger. Turn it off and the space goes
back to exactly what you had.


## Install

```sh
denial-plugins add https://github.com/denialwm-extras/denial_gaps.git && denial-plugins apply
```

To go back to the version you had before: `denial-plugins undo`. To remove
it, turn the space off with your configured shortcut first, then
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

1. With **Super+G** configured in Denial, press it to turn the space on and
   open the panel. Press your configured shortcut again to close the panel.
   With the panel closed, that shortcut turns the space off.
2. In the panel: drag the slider or use **← →** (2 px), **Shift + ← →** (8 px),
   **Home/End** (0/64). **Space** turns it on or off. **Esc**, **Enter**,
   **Close**, **your configured shortcut** or a click outside closes it. **Reset to default** goes back to
   16 px. It also closes by itself after 4 seconds with nothing done, but not
   while the pointer is over it.
3. Use Denial's general **Settings → Shortcuts** page to edit the binding for
   **Window gaps** (`denial_gaps.toggle`) and keep its existing action target.
   Set it to **Super+G** if that key is free. If it belongs to another action,
   choose another free shortcut or resolve the conflict first. Custom shortcuts
   remain valid; the panel also closes with the configured shortcut.
   This is the general Shortcuts page, not a separate Window Gaps settings page.

## Shortcut version status

**Super+G is the recommended binding.** Configure it in Denial's general
**Settings → Shortcuts** page, keeping the **Window gaps** action target.

**The code currently published on `main` still offers Ctrl+T on first start**,
only if that key is free. Installing with the command above therefore does not
yet guarantee Super+G. The published plugin preserves an existing custom binding
and does not restore Ctrl+T after you change or remove it. Check general
**Settings → Shortcuts** after installation and configure Super+G there.

A planned update, **not yet released**, changes the
first-start default to Super+G and adds automatic migration of only the exact
legacy **Ctrl+T → Window gaps** binding. Custom bindings and intentional removals
are preserved. In that pending version, an occupied Super+G or concurrent
configuration edit defers migration without overwriting anything. Resolve a
conflict in general **Shortcuts** settings; Ctrl+T becomes available to apps only
after a successful migration or manual removal of its global binding.

A global shortcut is handled before the focused app, including in full screen.
The plugin's full-screen/maximized pause notice does not pass that key through
to the app. Moving Window Gaps away from Ctrl+T avoids taking that chord from
apps such as Krita, provided no other global Ctrl+T binding remains.

## Good to know

- There is no separate plugin settings page: gap controls are in the panel;
  key bindings are in general **Settings → Shortcuts**.
- Denial has one setting for this space. Window Gaps saves your own value the
  first time you turn it on, and puts it back when you turn it off.
- Sizes picked in the first version are kept: the slider starts at that size.
- If you remove the plugin while it is on, turn it off first so your own space
  comes back.

---

## License

GPL-3.0-only. See [LICENSE](LICENSE).
