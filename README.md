# Nucleus samples

Projects built on [Nucleus](https://github.com/nucleus-os/nucleus), each consuming it the way
any app does: through the published [`nucleus-sdk`](https://github.com/nucleus-os/nucleus-sdk)
Swift package. Each sample is its own package; run it from its directory.

| Sample | What it shows | Platforms |
|---|---|---|
| [`ui-basics`](ui-basics) | A NucleusUI window: text, controls, scrolling, animation and gestures. | macOS, Linux |
| [`cutaway`](cutaway) | Three cutaway rooms rendered by the Nucleus engine inside a Nucleus window. | macOS |

A sample whose directory holds a `platforms` file builds only on the platforms it lists; the rest
build everywhere the SDK does. On Linux, install the development packages the SDK's
[README](https://github.com/nucleus-os/nucleus-sdk#readme) lists.

The SDK's API documentation is at <https://nucleus-os.github.io/nucleus-sdk/>.
