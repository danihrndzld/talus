<p align="center">
  <img src="assets/talus-icon.png" width="112" height="112" alt="Talus icon">
</p>

<h1 align="center">Talus</h1>

<p align="center">
  A landscape studio for the Mac, in the spirit of 1990s 3D.<br>
  Make land, skies and chrome spheres, and turn them into pictures with ray tracing.
</p>

<p align="center">
  <a href="https://github.com/danihrndzld/talus/releases/latest"><img src="https://img.shields.io/github/v/release/danihrndzld/talus?label=download" alt="Latest release"></a>
  <a href="https://github.com/danihrndzld/talus/actions/workflows/ci.yml"><img src="https://github.com/danihrndzld/talus/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

![The Talus window with a finished render of chrome, gold and violet spheres over a blue sea](docs/images/app-render.jpg)

## Gallery

Talus rendered these pictures. You can open and change their scenes, which are in [`Examples`](Examples).

| | |
|---|---|
| ![Neon Valley: a cyan ring between blue wireframe mountains at night](docs/images/neon-valley.jpg) **Neon Valley** | ![Checker Dream: a glass sphere and a gold ring on a checkerboard](docs/images/checker-dream.jpg) **Checker Dream** |
| ![Chrome Tide: metal spheres over a blue sea](docs/images/chrome-tide.jpg) **Chrome Tide** | ![Ringed World: blue crystals and a ringed planet over an ice field](docs/images/ringed-world.jpg) **Ringed World** |
| ![Glass Lagoon: glass bubbles over a turquoise lagoon](docs/images/glass-lagoon.jpg) **Glass Lagoon** | ![Emerald Pyramid: a green glass pyramid in a desert](docs/images/emerald-pyramid.jpg) **Emerald Pyramid** |

## What you can do

- **Shape land.** Start from ten land forms, paint with brushes, and apply 32 effects such as erosion. One terrain holds up to 2048 × 2048 heights.
- **Choose materials and skies.** Start from 30 materials and 12 skies, and change what you like. A material mixes up to four textures. A sky can have a sun, a moon, stars, comets, rainbows, fog and two layers of clouds.
- **Build objects.** Add shapes, stones, imported meshes and five kinds of light. You can group objects, or combine them to add, subtract or intersect them.
- **Place things with the magnet.** An object that you drag stops at the ground and follows the land. It also holds at water, flat tops and the sides of cubes.
- **Animate.** Set keys for objects, materials, lights, terrain, the camera and the sky, and shape their timing with curves. Objects can also follow a path.
- **Render while you edit.** Talus uses the GPU and keeps rendering while you work. On a Mac with an M2 Pro, the example scenes take 4 to 31 seconds at 1920 × 1080 with up to 144 rays per pixel. Talus saves pictures, 360° panoramas, and animations as H.264, ProRes or PNG files.
- **Bring your files.** Talus reads OBJ, STL, PLY, USD, 3DS, DXF, LWO and VRML models, and makes land from pictures, PGM or DEM files. It writes OBJ, STL, DXF, VRML and USDA.

| Material editing | Terrain Editor |
|---|---|
| ![A gold ring selected in the scene, with its material settings beside it](docs/images/app-edit.jpg) | ![The Terrain Editor with height colors, brushes and a 3D preview](docs/images/app-terrain.jpg) |

## Install

1. Download `Talus-1.4.0.zip` from the [latest release](https://github.com/danihrndzld/talus/releases/latest) and unzip it. The zip also holds the example scenes.
2. Move `Talus.app` to your Applications folder and open it.
3. macOS blocks the app the first time, because Apple has not notarized it. Open **System Settings > Privacy & Security** and choose **Open Anyway**.

You need macOS 14 or later. The app includes code for Apple silicon and Intel, but we have only tested it on Apple silicon. If you prefer not to run an app that Apple has not checked, [build it yourself](#build-from-source).

## Get started

1. Choose **File > Open** and pick one of the example scenes, or add land from the toolbar.
2. Drag with the right button, or slide two fingers, to look around.
3. Click an object to see its settings on the right. Drag its handles to move, rotate or scale it.
4. Press <kbd>⌘R</kbd> to render. A small card shows the finished picture, and you can drag it into another app.

Talus saves finished pictures in `~/Pictures/Talus`. You can choose another folder or turn this off in Settings.

### Look around

| To do this | Use |
|---|---|
| Orbit around what is under the pointer | Drag with the right button, or slide two fingers |
| Pan | Hold <kbd>⇧</kbd> while you orbit |
| Move closer or farther | Turn the wheel, or pinch |
| Walk over the land | Hold the right button and press <kbd>W</kbd> <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd>. <kbd>Q</kbd> goes down, <kbd>E</kbd> goes up, and <kbd>⇧</kbd> goes four times faster. |
| Frame the selection, or everything | <kbd>F</kbd>, or <kbd>⇧F</kbd> |
| Go to the previous or the next view | <kbd>⌘[</kbd>, or <kbd>⌘]</kbd> |
| Go to a saved view, or save one | <kbd>⌥1</kbd> to <kbd>⌥4</kbd>, or add <kbd>⇧</kbd> |

**Render** draws the view that is open. Four white corners show how much of it fits in the picture.

The camera stays where it is while you look around, and animations show what it sees. Press <kbd>⌥⌘0</kbd> to put it where you are. To make the camera follow you, open the lock beside **Camera**.

### Work with objects and pictures

| To do this | Press |
|---|---|
| Move, rotate or scale | <kbd>W</kbd>, <kbd>E</kbd> or <kbd>R</kbd> |
| Select what is behind | Click again in the same place |
| Turn the magnet on or off | <kbd>N</kbd> |
| Go through what the magnet holds | <kbd>⌥</kbd> while you drag |
| Play or pause the animation | <kbd>Space</kbd> |
| Draw the area to render | <kbd>C</kbd> |
| Render, or stop | <kbd>⌘R</kbd>, or <kbd>⌘.</kbd> |
| See earlier renders and restore their scenes | <kbd>⌘Y</kbd> |
| See all keys | <kbd>?</kbd> |

## Render from the command line

```sh
cd /Applications/Talus.app/Contents/MacOS
./Talus --render ~/scene.talus ~/picture.png --size 1920x1080 --samples 64
./Talus --render ~/scene.talus ~/movie.mov
```

A `.mov` file holds the whole animation. More samples give a smoother picture and take longer. From 16 on, Talus stops early at the pixels that no longer change. Add `--time 2.5` to render another moment, or `--panorama` for a 360° picture. `--help` shows every option.

## Open Bryce 4 files

Choose **File > Import** to add your own `.br4` scenes, `.obp` objects and `.mat` materials.

| What Talus reads | What it does not read |
|---|---|
| Objects, groups, booleans, meshes, terrain and paths | Animation |
| Lights, the camera and the direction of the sun | The other settings of the sky |
| Materials, with a color close to that of their textures | The textures themselves |
| | `.bsk` and `.brt` libraries |

## Build from source

You need Xcode 26 or later.

```sh
git clone https://github.com/danihrndzld/talus.git
cd talus
scripts/build-app.sh
open dist/Talus.app
```

| Folder | Contents |
|---|---|
| `Sources/TalusCore` | The scene, terrain, animation, file formats and the ray tracer, written in Swift and Metal |
| `Sources/Talus` | The app, written with SwiftUI and AppKit |
| `Tests` | Unit tests that stay in memory, and integration tests that use files and the GPU |

## Contributing

We welcome bug reports and pull requests. If a picture looks wrong, please attach the `.talus` file and name your Mac model.

Run these checks before you open a pull request:

| Command | What it checks |
|---|---|
| `swift test --filter UnitTests` | The parts of the engine that need no files and no GPU |
| `swift test` | The whole engine |
| `scripts/check-window.sh <folder>` | The app itself, without showing it. The folder gets pictures of the window. |
| `scripts/check-style.sh` | That views follow [the design system](docs/design-system.md) |

## License

Talus has the [MIT License](LICENSE).

Talus is an independent project with its own code, artwork and presets. It has no relation to the makers or owners of Bryce. We use that name only to say which files Talus can open.
