# UI basics

One NucleusUI window: labels, a button, a slider, a scrolling list, a view animated by
per-frame callbacks, and magnify and rotate gestures. Colours follow the system appearance and
accent colour. The same app runs on Linux, macOS, Windows, Android and Web.
Gesture events depend on the input device and host.

## From a press to a label

The button increments `SampleModel.presses`. The view reads that property
in `updateProperties()` to set the title. Nucleus tracks those reads and
updates the existing controls before layout. Try changing the speed and
pressing the button while the ball moves. Only the motion track needs
the frame callback.

## How the window fits its contents

In [UIBasics.swift](Sources/UIBasics/UIBasics.swift), `SampleRootView`
arranges a column with `setArrangedBody`. The column stretches children
across the available width. The button and slider cap their widths,
the instructions wrap, and `list.grow(1)` gives the remaining height
to a scrolling list. The list reuses row views as you scroll.

Try changing the instructions to a longer sentence and narrowing the
window. Watch the list yield space as the text wraps. Then change
`layoutStyle.gap` to adjust spacing without moving individual controls.

Only `MotionTrack` positions a child by hand. It reports a natural
size to the column and moves its ball inside the assigned bounds.
The sample stops requesting frames when Reduce Motion is enabled.

## Running

```sh
swift run UIBasics
```

Resize the window, scroll the list, press the button, drag the slider to change the animation's
speed, and pinch or rotate on a trackpad to see the gesture readout.

Nucleus arrives as the published [`nucleus-sdk`](https://github.com/nucleus-os/nucleus-sdk)
package. Follow the [desktop setup instructions](../README.md#native-applications)
for your platform. The [API documentation](https://nucleus-os.github.io/nucleus-sdk/)
covers what it uses.
