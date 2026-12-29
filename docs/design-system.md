# The design system of Talus

Talus follows macOS first. It uses the system controls, text styles and materials, and adds only the rules below.
[`Style.swift`](../Sources/Talus/Style.swift) holds the numbers. [`check-style.sh`](../scripts/check-style.sh) fails in CI when a view brings its own.

## What the audit found

We measured version 1.2.0 before we changed it. The script counted 172 values outside the system.

| What we counted | Version 1.2.0 | Now |
|---|---|---|
| Gaps that were not a named step | 96 | 0 |
| Fonts chosen in place | 25, in 7 styles | 0, in 4 styles |
| Sizes off the grid of 4 points | 21 | 0 |
| Colors chosen in place | 14; orange had 3 meanings | 0; each color has one meaning |
| Corner radii | 9 different ones | 3 |
| Shadows | 3 different ones | 2, plus flat |
| Animation times | 2 | 1 |
| Opacity for hover, pressed, on, disabled | 0.07, 0.14, 0.3, 0.35 | 0.08, 0.16, 0.24, 0.4 |

## Tokens

### Space

Every gap is one of seven steps.

| Token | Points | Where we use it |
|---|---|---|
| `xs` | 4 | Between an axis letter and its field |
| `s` | 8 | Between a label and its control, and between buttons |
| `m` | 12 | Between tiles |
| `l` | 16 | Around an editor, and around what floats over the picture |
| `xl` | 24 | Around a sheet |
| `xxl` | 32 | The height of a floating button |
| `xxxl` | 48 | The height of a bar |

`Space.hairline` is 1 point. It is no gap: it keeps macOS from cutting off the border of a field in a fold.
A grouped form of macOS leaves 10 points in an inspector and 20 in a window. `Fields` corrects both, so cards line up with what is above them at 12, 16 or 24 points.

### Corners

| Token | Points | Where we use it |
|---|---|---|
| `small` | 4 | Pictures inside a tile |
| `medium` | 8 | Tiles, buttons and previews |
| `large` | 16 | Cards that float over the picture |

A corner inside another one is smaller by the gap between them. A card of 16 with a gap of 8 holds a picture of 8.

### Height

| Token | Shadow | Where we use it |
|---|---|---|
| `flat` | None | Everything in a panel |
| `raised` | 16 % black, 8 blur, 4 down | A tile under the pointer |
| `floating` | 24 % black, 16 blur, 8 down | Cards over the picture, before macOS 26 |

On macOS 26 the cards over the picture use Liquid Glass, which brings its own shadow.

### Type

Four styles come from the text styles of macOS. Everything else is body text, 13 on 16 points.

| Token | Size and line | Weight | Where we use it |
|---|---|---|---|
| `dialogTitle` | 15 on 20 | Semibold | The title of a sheet or a popover |
| `heading` | 13 on 16 | Bold | The title of a fold |
| `small` | 11 on 14 | Regular | Names of tiles, hints and notes |
| `symbol` | 13 | Regular | Icons in a button |

Numbers that change use digits of equal width, so they do not shift.

### Color

| Token | Meaning |
|---|---|
| Accent color | Chosen, on, or the main button |
| `keyframe` | A key on a track |
| `guide` | A line that shows what an object touches |
| `sunlight` | The sun and the lights |
| `axes` | X, Y and Z, in red, green and blue |
| `danger`, `warning`, `done` | The result of a render or of saving |

Render is the only accent in the toolbar. The magnet is gray when it is on.

### States

| State | What the user sees |
|---|---|
| Hover | 8 % of the text color behind the button, or a tile that rises |
| Pressed | 16 % of the text color |
| On | 24 % of the accent color, and the filled icon |
| Disabled | 40 % opacity, with no answer to the pointer |
| Focused | The focus ring of macOS, in the shape of the button |

A state changes in 0.15 seconds. Tiles do not grow when Reduce Motion is on.

## Icons

1. Use the SF Symbol when Apple has one. Draw it at 13 points in outline, and fill it only when the thing is on or running.
2. Draw an icon only when Apple has none: the shapes, the lights, the land tools and the magnet.
3. A drawn icon fits 20 by 20 points, has a line of 1.3 points and three shades of gray, and takes its light from the upper left.
4. An icon has a name beside it or a tooltip, and VoiceOver reads the same name.

## What we changed so people do not have to think

Don Norman asks what a control shows about itself. Steve Krug asks what makes people stop.

| Principle | What stopped people | What Talus does now |
|---|---|---|
| Affordance | Align, Flip and Reset looked like text | They look like the buttons they are |
| Feedback | You opened a menu to see whether the magnet was on | A button in the toolbar shows it, and turns it on or off |
| Feedback | A render that you stopped showed a green check | It shows a plain note |
| Constraints | Back stayed on when there was no earlier view | It turns off, and so does Forward |
| Mapping | The mix of two components of a texture sat below all of them | It sits in the component that it mixes in |
| Affordance | The sliders of the brush were 40 points long, and shorter in a narrow window | Each one has its own row and takes its full width |
| Mapping | Scale, turn and move of a texture were nine numbers without names | Each group has its name |
| Do not make me think | "Boolean: Neutral, Positive, Negative" | "Combine: None, Add, Subtract, Intersect" |
| Do not make me think | The hints over the picture never left | They leave after three moves; the View menu brings them back |

## What we cut

- Three buttons to export presets left the panels. They are in **File > Export Presets**.
- "View Shows" and "Show Only Selection" left the inspector. **View > Display** has both.
- "Subdivide and Relax" left the mesh editor, because Subdivide and Relax are beside it.
- The object panel shows place and size first. Links, display and animation wait in closed folds.

## How to add something

1. Look for a part that does the job: `Row`, `Fields`, `Fold`, `Section2`, `Tile`, `ToolStyle`, `IconButton`, `SheetFrame`.
2. Take gaps, corners, fonts and colors from `Style.swift`. If a step is missing, ask whether the layout is wrong before you add one.
3. Run `scripts/check-style.sh`, then `scripts/check-window.sh <folder>`, and look at the pictures.
