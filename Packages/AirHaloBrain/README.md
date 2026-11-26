# AirHaloBrain

The gesture "brain" of AirHalo: **21 hand points in, mouse/trackpad commands out.**

It uses Foundation only, with no camera, Vision, AppKit or CoreGraphics code. A port to
Windows, Linux or Android rewrites this logic (a few hundred lines) and checks it against
the same rules and the same recorded sessions in `Tests/AirHaloBrainTests/Fixtures`.

```
camera → hand tracker (Apple Vision / MediaPipe) → HandFrame → GestureEngine → [Command] → OS input
                                                                          ↘ HaloState → halo cursor
```

## Input: `HandFrame`

- 21 joints per hand, in **MediaPipe order** (`Joint`): wrist, thumb ×4, then index, middle,
  ring and little ×4 each (knuckle → tip).
- Origin top-left, y down, **mirrored like a selfie** (move your hand right → x grows).
- Units are fractions of the image **height**: y is 0…1 and x is 0…aspect.
- A joint with confidence below `minJointConfidence` (0.2) counts as missing. A hand needs only
  its wrist and four knuckles. A hidden fingertip (back of the hand toward the camera) makes
  that finger neither raised nor folded, and rules out a pinch with it, so it can't look like a fist.

## Measurements

- **Hand scale** = wrist → middle knuckle. Every threshold is in hand scales, so it works
  near or far from the camera.
- **Palm centre** = average of the wrist and four knuckles. The pointer follows this point,
  because it barely moves when you pinch.
- **Pinch** = thumb tip → fingertip ÷ hand scale. Closes below `pinchClose` (0.25) and
  opens above `pinchOpen` (0.40). The gap stops flicker.
- **Finger extension** = wrist → tip ÷ wrist → knuckle. Extended above 1.5, folded below 1.3.

## Gestures

| Action | Gesture | Rule |
|---|---|---|
| Engage | A relaxed or open hand held still | Not a fist or pinch, palm within 0.5 hand scales for `engageHold` 0.4 s. After a fist stop, only an open palm engages, until the hand leaves view |
| Disengage | Fist, or hand gone | Fist held 0.8 s (shows "stopped"), or no hand for 1.5 s. Held buttons are released |
| Move | Move the hand, any relaxed shape | Palm centre → One-Euro filter → zone → screen (absolute, default: the pointer goes where the hand is; a still hand sends nothing) or acceleration curve (relative, like a trackpad). Holding the two- or three-finger pose keeps the pointer still |
| Left click | Thumb–index pinch | Button down on close, up on open. Pointer frozen 0.12 s after closing |
| Double click | Two pinches | Within the system double-click time and 6 pt of travel |
| Drag | Pinch held 0.3 s, or moved > 0.02 units | Movement while pinched drags |
| Right click | Thumb–middle pinch, other fingers relaxed | Held 0.1 s (a brush past doesn't count). Only when the index is clearly apart, and never in the scroll shape (ring and little folded) |
| Scroll | Index + middle raised, then move | Pose held `scrollHold` 0.2 s. Follows the two fingertips, so moving the hand up/down scrolls and so does bending the fingers toward the camera and back. Natural direction. Momentum after a fast release |
| Back / forward | Index + middle raised, hand moved right / left | Swipe rule below |
| Switch Space | Index + middle + ring raised, hand moved sideways | Hand left → Space on the right, like a trackpad |
| Mission Control / App Exposé | Three fingers raised, hand moved up / down | |
| Zoom | Both hands pinching | Distance change of ±18% → one zoom step in or out |

**Raised fingers** (two- and three-finger poses) need wrist→tip > 1.3 × wrist→knuckle, lower
than an open palm's 1.5, since fingers bent toward the camera look shorter. The others must be
folded (< 1.3; a hidden tip counts as folded, tucked behind the palm or thumb) and the raised
ones at least 0.3 longer, so a loosely curled hand doesn't count. Once scrolling or swiping,
the pose holds with half that gap (the fingers may bend), and pinches are blocked until the
thumb is clearly away from the fingertips: bent fingers brushing the thumb aren't a click.

**Swipes** need no speed: once the pose is held, the hand travels `swipeMinTravel` 1.0 hand
scales from where it started, mostly along one axis. One swipe per pose, like one swipe per
touch on a trackpad: relax the fingers to swipe again.

**Blur:** moves blur the image, so a pose can look wrong for a moment. Scrolling and swipes
carry on through a lost pose shorter than `poseGrace` (0.15 s).

**Two hands in view never click.** Pinches only zoom, so reaching in with a second hand
can't click by accident.

## Output: `Command`

`move(dx, dy)` in points · `moveTo(x, y)` 0…1 · `buttonDown/Up(button, clickCount)` ·
`scroll(dx, dy, phase)` · `action(SystemAction)`: zoom in/out, Space left/right, Mission
Control, App Exposé, back, forward. The platform layer picks the shortcut for each.

`releaseAll()` returns the commands that let go of anything held. Call it when pausing.

## Tuning

Every number lives in `BrainSettings`. The app saves the user's copy as JSON.

## Tests

```bash
swift test
```
