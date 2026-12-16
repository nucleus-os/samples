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
| [`landscape`](landscape) | Animate SkSL terrain, drag a glass lens and adjust its blur. | Web preview |
| [`cutaway`](cutaway) | Three cutaway rooms rendered by NucleusGPU inside a Nucleus window. | macOS |

## Browser preview

Landscape, Pelagia, Orbit Studio and Field Notes build for Chrome with hardware
WebGPU. Use Linux x86_64 with Swift 6.4.3, Python 3.12+, Node.js, curl,
GNU tar, xz and bubblewrap with user namespaces. The first build
downloads and verifies the [experimental Web SDK](https://github.com/nucleus-os/nucleus/releases/tag/web-0.9.0-preview.2)
and about 2.5 GB of compiler tools. Run from the repository root.

```sh
bash build-web.sh pelagia
python3 -m http.server 8000 --bind 127.0.0.1 --directory web-sites
```

Open [Pelagia](http://127.0.0.1:8000/pelagia/). Substitute `landscape`, `orbit-studio`
or `field-notes` in the command and URL. Omit the argument to build
all four into a fresh `web-sites` directory. Move previous outputs
aside before rebuilding. The browser workflow publishes these directories
as a downloadable artifact. To deploy, serve each directory intact over
HTTPS with the [SDK's MIME and caching rules](https://github.com/nucleus-os/nucleus/blob/web-0.9.0-preview.2/platforms/web/Package/README.md#deploy).
Field Notes uses local browser storage. The isolated Orca check requires
direct navigation to `/field-notes/#semantics`. Browser and accessibility
qualification remains experimental.

Landscape uses Shader and BackdropView from Web preview 2. Its SwiftPM
lockfile pins 0.9.0 for the same builder as the other browser samples.
Native SDK 0.9.0 lacks these APIs. Use `bash build-web.sh landscape` and open
[Landscape](http://127.0.0.1:8000/landscape/) with the server above.

## Native applications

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

The SDK repository runs the same workflow against these samples for each
version it tags. The result is a check on that tag in
[its Actions](https://github.com/nucleus-os/nucleus-sdk/actions/workflows/samples.yml).
[Release discovery](https://github.com/nucleus-os/samples/actions/workflows/sdk-releases.yml)
reconciles hourly: it dispatches a run here for each binary-era version
of the last 30 days that has none in either repository. These runs
resolve the requested version in disposable checkouts and leave the
tracked pins alone. Rerun a failed job from Actions or start Native samples
manually with the exact version to test an older tag.

Original code is licensed under [Apache 2.0](LICENSE). Cutaway's
[asset inventory](cutaway/Sources/CutawayScene/resources/SOURCES) identifies
the CC0 material and its sources.
