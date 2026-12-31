# Hand Lens

Control your Mac’s pointer with hand gestures or nose movement using a camera. Hand Lens processes video locally with Apple Vision. It does not save or upload camera footage.

**Version 1.8.3 · Build 12 · Apple Silicon · macOS 13 or later**

[Download Hand Lens.app.zip](https://github.com/VahidTaghiyev/Mac-Hand-Control/raw/refs/heads/main/Hand%20Lens.app.zip) · [Version history](CHANGELOG.md)

## Get started

1. Unzip the download and move **Hand Lens.app** to Applications. This is an ad hoc signed build without Apple notarization. You can also build from source below.
2. Launch Hand Lens and allow camera access. Select **Hand control** or **Nose control** to request mouse access.
3. In System Settings → Privacy & Security, allow the app in **Device Control and Data Access** or **Accessibility**, depending on your macOS version. Only grant access to a copy you trust.
4. Return to Hand Lens. Check that the status says **Hand control** or **Nose control**. Preview alone does not move the pointer.

## Controls

| Action | How to do it |
| --- | --- |
| Move | Show an open right hand, then pinch thumb and index finger together and move your hand. Release to pause. |
| Point | Select **Index finger** for right-hand movement. Raise the index finger and curl the others. |
| Click | Open the left hand, pinch thumb and index finger, then release. |
| Drag | Hold the left pinch while steering with the right hand. Open your left fingers to drop. |
| Nose control | Look ahead with both eyes open during setup. Move your nose to steer and close both eyes for about half a second to click. |
| Stop | Press Escape in Hand Lens or select the active mode again. **Stop camera** ends capture. |

Use **Swap labels** if hand roles are reversed. For missed pinches, open your fingers until the right hand is ready, then try **Easy** sensitivity. Adjust pointer speed separately.

## Performance and privacy

- **Show preview** hides or shows the camera image. Tracking continues when hidden or minimized.
- Battery Saver, Balanced and High Performance cap preview rendering at 10, 30 and 60 FPS respectively. Actual rates depend on the camera and Mac.
- **Head tracking** defaults to off. Enabling it adds posture alerts. Nose control uses separate face landmarks for steering and blinking.

## Updating and troubleshooting

If the camera detects hands but the app reports **Mouse access required**, click **Mouse access…**. A previous local build can still appear enabled. Use **Show this app** to locate the running copy, remove only the outdated Hand Lens entry, then add the current copy. Reopen the app if macOS requests it.

## Build and test

Install the Apple Command Line Tools and run from the repository root.

```sh
zsh build.command
"./build/Hand Lens.app/Contents/MacOS/HandLens" --self-test
open "./build/Hand Lens.app"
```

The build uses Swift, AppKit, AVFoundation, Vision and Core Image. No package manager is required. Set `HAND_LENS_SIGN_IDENTITY` to a valid, consistent code-signing identity if available. Otherwise the build uses ad hoc signing, and changed binaries may need fresh permissions.

The self-tests use synthetic inputs and intercept mouse events. For local performance counters, launch the executable with `--diagnostics`.

## Verify the download

Run `shasum -a 256 "Hand Lens.app.zip"` and compare the result with the SHA-256 below.

`b3d5940f80cef2aaa00d0aa4ae20ce75bde843d69a0dbf0d9b44d940f5d9fa23`
