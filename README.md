<p align="center">
  <img src="assets/talus-icon.png" width="112" height="112" alt="Talus icon">
</p>

<h1 align="center">Talus</h1>

<p align="center">
  A landscape studio for the Mac, in the spirit of 1990s 3D.<br>
  Build terrain, skies and impossible chrome spheres, then ray trace them on the GPU.
</p>

<p align="center">
  <a href="https://github.com/danihrndzld/talus/releases/latest"><img src="https://img.shields.io/github/v/release/danihrndzld/talus?label=download" alt="Latest release"></a>
  <a href="https://github.com/danihrndzld/talus/actions/workflows/ci.yml"><img src="https://github.com/danihrndzld/talus/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

![The Talus window with a finished render of chrome, gold and violet spheres over a blue sea](docs/images/app-render.jpg)

## Gallery

Talus rendered every picture here. The scenes are in [`Examples`](Examples), so you can open them and change them.

| | |
|---|---|
| ![Neon Valley: a cyan ring between blue wireframe mountains at night](docs/images/neon-valley.jpg) **Neon Valley** | ![Checker Dream: a glass sphere and a gold ring on a checkerboard](docs/images/checker-dream.jpg) **Checker Dream** |
| ![Chrome Tide: metal spheres over a blue sea](docs/images/chrome-tide.jpg) **Chrome Tide** | ![Ringed World: blue crystals and a ringed planet over an ice field](docs/images/ringed-world.jpg) **Ringed World** |
| ![Glass Lagoon: glass bubbles over a turquoise lagoon](docs/images/glass-lagoon.jpg) **Glass Lagoon** | ![Emerald Pyramid: a green glass pyramid in a desert](docs/images/emerald-pyramid.jpg) **Emerald Pyramid** |

## Features

- **Terrain:** ten land forms, 31 tools, brushes with erosion, and up to 2048 × 2048 heights.
- **Materials:** 15 channels, four texture slots and 27 kinds of noise, on surfaces or inside volumes.
- **Skies:** sun, moon, stars, comets, rainbows, haze, fog and two cloud layers.
- **Modelling:** primitives, booleans, groups, lattices, stones, meshes and five kinds of light.
- **Magnet:** what you drag stops at the ground, follows the land, and holds at water, flat tops and the sides of cubes. Keys hold in the timeline. Hold <kbd>⌥</kbd> to go through, or turn it off in the toolbar.
- **Animation:** keys and time curves for objects, materials, lights, terrain, camera and sky, plus paths.
- **Rendering:** a Metal ray tracer that keeps going while you edit. It makes pictures, 360° panoramas, and H.264, ProRes or PNG animations.
- **Files:** reads OBJ, STL, PLY, USD, 3DS, DXF, LWO, VRML and height maps. Writes OBJ, STL, DXF, VRML and USDA.

| Material editing | Terrain Editor |
|---|---|
| ![A gold ring selected in the scene, with its material settings beside it](docs/images/app-edit.jpg) | ![The Terrain Editor with height colors, brushes and a 3D preview](docs/images/app-terrain.jpg) |

## Install

1. Download `Talus-1.2.0.zip` from the [latest release](https://github.com/danihrndzld/talus/releases/latest) and unzip it. The example scenes are inside too.
2. Move `Talus.app` to your Applications folder and open it.
3. macOS blocks it the first time, because the app is not notarized by Apple. Open **System Settings > Privacy & Security** and choose **Open Anyway**.

You need macOS 14 or later. The app includes code for Apple silicon and Intel, but it has only been tested on Apple silicon. If you prefer not to run a download that is not notarized, [build it yourself](#build-from-source).

## Get started

1. Choose **File > Open** and pick a scene from `Examples`, or add land from the toolbar.
2. Right-drag, or slide two fingers, to orbit around what is under the pointer. Hold <kbd>⇧</kbd> to pan. Turn the wheel or pinch to move closer. To walk over the land, hold the right button and press <kbd>W</kbd> <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd>.
3. The camera stays where it is while you look around. Press <kbd>⌥⌘0</kbd> to put it at the place you found, or open the lock beside **Camera** to move it with the view.
4. Press <kbd>⌘R</kbd> to render. A small card shows the finished picture, and you can drag it into another app.

Finished pictures go to `~/Pictures/Talus`. You can turn this off in Settings, where you also choose whether two fingers orbit or pan.

| Key | Action |
|---|---|
| <kbd>W</kbd> <kbd>E</kbd> <kbd>R</kbd> | Move, rotate, scale |
| Right button with <kbd>W</kbd> <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd>, <kbd>Q</kbd> <kbd>E</kbd> | Walk, go down or up. Add <kbd>⇧</kbd> to go four times faster. |
| Click again in the same place | Select what is behind |
| <kbd>⌥</kbd> while dragging | Go through the ground and past everything else that holds |
| <kbd>N</kbd> | Turn the magnet on or off |
| <kbd>F</kbd>, <kbd>⇧F</kbd> | Frame the selection, or everything |
| <kbd>⌘1</kbd>, <kbd>⌘2</kbd> | See through the camera, or in perspective |
| <kbd>⌥⌘0</kbd> | Put the camera where the view is |
| <kbd>⌘[</kbd>, <kbd>⌘]</kbd> | Go to the previous or the next view |
| <kbd>G</kbd> | Show the composition grid |
| <kbd>C</kbd> | Draw the area to render |
| <kbd>⌥1</kbd> to <kbd>⌥4</kbd> | Go to a saved view. Add <kbd>⇧</kbd> to save one. |
| <kbd>⌘R</kbd>, <kbd>⌘.</kbd> | Render, stop |
| <kbd>⌘Y</kbd> | Show the render history, which can restore the scene of each picture |
| <kbd>⌃⌘S</kbd>, <kbd>⌃⌘I</kbd> | Show or hide the object list, or the inspector |
| <kbd>?</kbd> | Show all keys |

## Render from the command line

```sh
Talus.app/Contents/MacOS/Talus --render "Examples/Neon Valley.talus" neon.png --size 1920x1080 --samples 64
Talus.app/Contents/MacOS/Talus --render scene.talus movie.mov
```

## Open Bryce 4 files

Talus imports `.br4` scenes, `.obp` objects and `.mat` materials that you own. It reads objects, groups, booleans, meshes, terrain, paths, lights, the camera and the sun direction.

It approximates layered textures from their colors. It does not read animation or the other sky settings, and it does not open `.bsk` or `.brt` libraries.

## Build from source

You need Xcode 26 or later.

```sh
git clone https://github.com/danihrndzld/talus.git
cd talus
scripts/build-app.sh
open dist/Talus.app
```

`swift test --filter UnitTests` runs the fast tests, and `swift test` runs all of them. The integration tests need a GPU. This command also checks the whole window, without showing it, and saves pictures of it:

```sh
scripts/check-window.sh /tmp/talus-check
```

| Folder | Contents |
|---|---|
| `Sources/TalusCore` | Scene model, terrain, animation, file formats and the Metal ray tracer |
| `Sources/Talus` | The app, written with SwiftUI and AppKit |
| `Tests/Unit` | Engine tests that stay in memory |
| `Tests/Integration` | Tests with real files and the GPU |

## Contributing

Bug reports and pull requests are welcome. Before you change the window, read [the design system](docs/design-system.md) and run `scripts/check-style.sh`. For a rendering problem, please attach the `.talus` file and name your Mac model.

## License

Talus is available under the [MIT License](LICENSE).

Talus is an independent project with its own code, artwork and presets. It is not affiliated with the makers or owners of Bryce, whose name is used here only to describe file compatibility.
