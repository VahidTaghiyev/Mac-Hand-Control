# Architecture

Hand Lens is an AppKit application. The capture queue delivers camera buffers to Vision. Control decisions and mouse events run on the main queue. A separate worker renders the optional preview.

```mermaid
flowchart LR
    Camera[AVFoundation] --> Mode{Selected mode}
    Mode -->|Hand| Hand[Vision hand pose]
    Hand --> Track[Palm tracking]
    Track --> Gestures[Pinch or point]
    Mode -->|Nose| Face[Vision face landmarks]
    Face --> Nose[Nose motion and blink]
    Gestures --> Gate{Mouse access}
    Nose --> Gate
    Gate -->|Granted and active| Mouse[Core Graphics events]
    Camera -.-> Preview[Optional preview]
    Camera -.-> Tilt[Optional posture alerts]
```

## Source map

| Path | Responsibility |
| --- | --- |
| [App](../Sources/HandLens/App) | Window, controls, status and overlays |
| [Camera](../Sources/HandLens/Camera) | Capture, Vision scheduling, diagnostics and preview throttling |
| [Tracking](../Sources/HandLens/Tracking) | Hand identity, landmark geometry, blink and posture detection |
| [Input](../Sources/HandLens/Input) | Gesture state, pointer filtering, event permissions and button sequences |
| [Resources](../Resources) | Bundle metadata and application icon |
| [Tests](../Tests) | Deterministic replay, gesture and permission checks |

## Behavior to preserve

- Hand position is measured in mirrored camera pixels. Pinch distance is normalized by palm size.
- An unseen hand arriving closed cannot immediately click. The left hand must first open to arm the click.
- Losing the steering hand freezes motion. Short gaps can recover using the same track and bounded palm displacement. Ambiguous identity cancels recovery.
- A watchdog releases a held button if updates stop. Stopping control also releases the button.
- Preview work is bounded to one outstanding frame. Preview visibility must never gate control.
