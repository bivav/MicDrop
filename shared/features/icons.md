# Icons

## One set

The icons are [Lucide's](https://lucide.dev), from `shared/design/icons.json`, one for each idea. Each is a line of 1.4 on
screen, whether it is small on a card or large on an empty page.

What iOS draws itself stays as it is: the magnifier in its search field, the arrow back, the ticks in its menus. A new icon goes into the
file first. The check refuses one from another set, and one that nothing shows.

## App icon

Mochi, from `shared/design/AppIcon.icon`, on every device. Apple's tools draw the iPhone's and the Mac's from it, and `shared/generate`
draws Android's, also the one in one colour for themed icons. The check fails when Android's is another one.

## Filled when chosen

An icon is only filled while it is chosen: the page in the tab bar, the group of emojis, shift while it is on, the star of a
favourite, and the microphone in the menu bar of a Mac while it listens. Everything else is a line, also what can be pressed.
