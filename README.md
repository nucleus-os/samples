# Nucleus samples

> **Use at your own risk.** These experimental samples come without warranty
> to the extent permitted by law. They can cause system instability, data loss
> or service interruptions. See [LICENSE](LICENSE) for the terms.

Projects built on [Nucleus](https://github.com/nucleus-os/nucleus), each consuming it the way
any app does: through the published [`nucleus-sdk`](https://github.com/nucleus-os/nucleus-sdk)
Swift package. Each sample is its own package; run it from its directory.

| Sample | What it shows | Platforms |
|---|---|---|
| [`ui-basics`](ui-basics) | A NucleusUI window: text, controls, scrolling, animation and gestures. | macOS, Linux |
| [`pelagia`](pelagia) | Guide a school of jellyfish with the pointer. Pause playback or change the underwater palette. | macOS, Linux |
| [`orbit-studio`](orbit-studio) | Design a radial print with a slider, guide rings, drag gestures and color palettes. | macOS, Linux |
| [`field-notes`](field-notes) | Search a virtual list, edit observations and import a bundled survey. Notes persist locally. | macOS, Linux |
| [`cutaway`](cutaway) | Three cutaway rooms rendered by NucleusGPU inside a Nucleus window. | macOS |

A sample whose directory holds a `platforms` file builds only on the platforms it lists; the rest
build everywhere the SDK does. On Linux, install the development packages the SDK's
[README](https://github.com/nucleus-os/nucleus-sdk#readme) lists.

Run `swift run` inside a sample directory. macOS uses the SDK's prebuilt
frameworks. Each command-line executable includes the runpath for the
frameworks SwiftPM places beside it. Linux builds the Swift targets from
source. Field Notes stores its entries under `NucleusFieldNotesSample`
in the user's application support directory. Import reads the packaged
survey and requires no server.

The SDK's API documentation is at <https://nucleus-os.github.io/nucleus-sdk/>.

Original code is licensed under [Apache 2.0](LICENSE). Cutaway's
[asset inventory](cutaway/Sources/CutawayScene/resources/SOURCES) identifies
the CC0 material and its sources.
