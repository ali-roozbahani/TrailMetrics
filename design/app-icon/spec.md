# App icon: design spec

This design belongs to no roadmap step, so it has no roadmap link lines.

Source of the visuals: `design/app-icon/index.html`. The icon's files are in this folder. Where `index.html` and this spec differ, this spec wins.

## Goal

Replace the template launcher icon on Android and give iOS its icon, with the same drawing on both.

## Owner decisions (2027-01-02)

- A route from a start dot to a location pin at the finish, on dark green.

## Drawing

On a 108 x 108 canvas, scaled to 0.76 around its center (54, 54). Route: white, 8 wide, round caps. Start dot and pin: `#88d982`; the pin's hole shows the background. Background: `#0d2b12`. These are the icon's own fixed colors: they do not follow the theme and are not tokens in `design/tokens.json`.

## States

### app-icon.android

Adaptive icon. Background: the color `#0d2b12`. Foreground: a vector drawable with the paths, colors and transform of `android-foreground.svg`. The round icon is the same. The template icon's drawables and bitmaps are removed (every supported version reads the adaptive icon).

### app-icon.android-themed

Monochrome layer: a vector drawable from `android-monochrome.svg`. The system chooses its colors.

### app-icon.ios

`ios-icon.png` (1024 x 1024, opaque), byte for byte, for the default and the dark appearance of the asset catalog's app icon.

### app-icon.ios-tinted

`ios-icon-tinted.png` (1024 x 1024, grayscale), byte for byte, for the tinted appearance.

## Not in this design

The notification's small icon, the launch screen and store graphics.
