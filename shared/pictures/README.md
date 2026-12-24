# Pictures

`scenes.json` lists the screens both apps draw, with the same content. The approved pictures are in `ios-<version>` and
`android-<version>`; every system version draws a little differently.

- `tools/pictures/check.sh ios` or `android` draws them again and fails when one changed. Add `--approve` to keep the new
  ones, after looking at them.
- `tools/pictures/side-by-side.py` makes a page with both apps next to each other. Compare them after every change to a
  screen. Fonts, emoji and system controls are different; everything else should be the same.
