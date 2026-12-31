<p align="center">
  <img src="docs/assets/hand-lens.png" alt="Hand Lens pinch logo" width="112">
</p>

<h1 align="center">Hand Lens</h1>

<p align="center">
  Control your Mac’s pointer with hand gestures, or steer with your nose and blink to click.
  <br>
  Built with Swift and Apple Vision. Camera processing stays on your Mac.
</p>

<p align="center">
  <a href="https://raw.githubusercontent.com/VahidTaghiyev/Mac-Hand-Control/896add987eab0f088d3c293a607f1a7fa1638e4f/Hand%20Lens.app.zip"><strong>Download 1.8.3 for Mac</strong></a>
  &nbsp; · &nbsp; <a href="#controls">Controls</a>
  &nbsp; · &nbsp; <a href="docs/troubleshooting.md">Troubleshooting</a>
  &nbsp; · &nbsp; <a href="CHANGELOG.md">What’s new</a>
</p>

<p align="center">
  <a href="https://github.com/VahidTaghiyev/Mac-Hand-Control/actions/workflows/build.yml"><img alt="Build and test" src="https://github.com/VahidTaghiyev/Mac-Hand-Control/actions/workflows/build.yml/badge.svg?branch=main"></a>
  <img alt="macOS 13 or newer" src="https://img.shields.io/badge/macOS-13%2B-222222?logo=apple">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple_Silicon-arm64-136C64">
</p>

## How it works

Your right hand moves the pointer. Your left hand controls the mouse button. Keeping those actions separate lets you hold a file, reposition your steering hand, and continue dragging without dropping the file.

For hands-free use, switch to **Nose control**. Hand Lens learns your open-eye position, pauses movement during a deliberate blink, and clicks when you reopen your eyes.

## Installation

You’ll need an Apple Silicon Mac running macOS 13 or later and a camera.

1. [Download Hand Lens 1.8.3](https://raw.githubusercontent.com/VahidTaghiyev/Mac-Hand-Control/896add987eab0f088d3c293a607f1a7fa1638e4f/Hand%20Lens.app.zip), unzip it and move **Hand Lens.app** to Applications.
2. Open Hand Lens and allow camera access. Select **Hand control** or **Nose control**.
3. Grant mouse access under **System Settings → Privacy & Security → Device Control and Data Access** (called **Accessibility** on some versions). Return to Hand Lens.

The release is ad hoc signed and has no Apple notarization. Only authorize a copy you trust. You can [verify the download](docs/troubleshooting.md#verify-a-download) or [build from source](#build-from-source).

## Controls

**First try** — Show your open right hand until the status reads *Ready*. Touch thumb to index finger, keep them together, and move your hand sideways. Open your fingers to pause.

| Action | Gesture |
| --- | --- |
| Move | Pinch with the right hand and move it. |
| Point instead | Select **Index finger**, then raise the right index finger with the others curled. |
| Click | Pinch and release the left thumb and index finger. |
| Drag and drop | Hold the left pinch, steer with the right, then release the left pinch. |
| Steer with your nose | Look ahead with both eyes open during setup, then move your nose. |
| Blink to click | Close both eyes for about half a second, then reopen them. |

**Press Esc in Hand Lens to stop control.** You can also select the active mode again. **Stop camera** ends capture.

## Privacy and performance

- Hand Lens processes frames locally. It does not save video or send it to a server.
- **Head tracking** is an optional posture alert, off by default. Nose control uses face landmarks independently.
- **Show preview** controls the image only. Tracking continues when the preview is hidden or the window is minimized.
- Battery Saver, Balanced and High Performance cap the preview at 10, 30 and 60 FPS respectively. Actual rates depend on the camera and Mac.

## Build from source

With the Apple Command Line Tools installed, run the following on an Apple Silicon Mac.

```sh
git clone https://github.com/VahidTaghiyev/Mac-Hand-Control.git
cd Mac-Hand-Control
zsh scripts/build.command
"./build/Hand Lens.app/Contents/MacOS/HandLens" --self-test
open "./build/Hand Lens.app"
```

The project uses native macOS frameworks and has no third-party runtime dependencies.

[Architecture](docs/architecture.md) · [Contributing](CONTRIBUTING.md) · [Report a bug](https://github.com/VahidTaghiyev/Mac-Hand-Control/issues/new/choose)
