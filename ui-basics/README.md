# UI basics

One NucleusUI window: labels, a button, a slider, a scrolling list, a view animated by
per-frame callbacks, and magnify and rotate gestures. Colours follow the system appearance and
accent colour. The code uses only Nucleus's API, so the same app runs on each platform's own
Nucleus host.

## Running

```sh
swift run UIBasics
```

Resize the window, scroll the list, press the button, drag the slider to change the animation's
speed, and pinch or rotate on a trackpad to see the gesture readout.

Nucleus arrives as the published [`nucleus-sdk`](https://github.com/nucleus-os/nucleus-sdk)
package, which is published for macOS 27 on Apple silicon today; the sample builds on Linux once
the SDK is published for Linux. The [API documentation](https://nucleus-os.github.io/nucleus-sdk/)
covers what it uses.
