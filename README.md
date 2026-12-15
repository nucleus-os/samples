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
For SDK 0.8.0 also install `libdrm-dev` and `pkgconf` for the DRM headers.

Run `swift run` inside a sample directory. macOS uses the SDK's prebuilt
frameworks. Each command-line executable includes the runpath for the
frameworks SwiftPM places beside it. Linux builds the Swift targets from
source. Field Notes stores its entries under `NucleusFieldNotesSample`
in the user's application support directory. Import reads the packaged
survey and requires no server.

The SDK's API documentation is at <https://nucleus-os.github.io/nucleus-sdk/>.

## Verification

[Native samples](https://github.com/nucleus-os/samples/actions/workflows/samples.yml)
builds each supported package and runs its tests on Ubuntu 26.04 with
Swift 6.4.3 and on macOS with Xcode 27.2. Pushes to main and pull
requests use the SDK versions in the checked-in lockfiles.

[Release discovery](https://github.com/nucleus-os/samples/actions/workflows/sdk-releases.yml)
checks public SDK tags hourly and dispatches a separate run for each new
binary-era version. It looks back 30 days to cover missed checks. These
runs resolve the requested version in disposable checkouts and leave the
tracked pins alone. Rerun a failed job from Actions or start Native samples
manually with the exact version to test an older tag.

Original code is licensed under [Apache 2.0](LICENSE). Cutaway's
[asset inventory](cutaway/Sources/CutawayScene/resources/SOURCES) identifies
the CC0 material and its sources.
