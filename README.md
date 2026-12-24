# Nucleus samples

> **Use at your own risk.** These experimental samples come without warranty
> to the extent permitted by law. They can cause system instability, data loss
> or service interruptions. See [LICENSE](LICENSE) for the terms.

Projects built on [Nucleus](https://github.com/nucleus-os/nucleus), each consuming it the way
any app does: through the published [`nucleus-sdk`](https://github.com/nucleus-os/nucleus-sdk)
Swift package. Each sample is its own package; run it from its directory.

| Sample | What it shows | Platforms |
|---|---|---|
| [`cape-solis`](cape-solis) | Explore an animated coastline, switch between sunset and nightfall, and save a trail note. | macOS, Linux, Windows, Android, Web |
| [`ui-basics`](ui-basics) | A NucleusUI window: text, controls, scrolling, animation and gestures. | macOS, Linux, Windows |
| [`pelagia`](pelagia) | Guide a school of jellyfish with the pointer. Pause playback or change the underwater palette. | macOS, Linux, Windows, Web |
| [`orbit-studio`](orbit-studio) | Design a radial print with a slider, guide rings, drag gestures and color palettes. | macOS, Linux, Windows, Web |
| [`field-notes`](field-notes) | Search a virtual list, edit observations and import a bundled survey. Notes persist locally. | macOS, Linux, Windows, Web |
| [`landscape`](landscape) | Animate SkSL terrain, drag a glass lens and adjust its blur. | Web |

## Web

Try them at <https://nucleus-os.github.io/samples/>, or build them yourself.

Cape Solis, Landscape, Pelagia, Orbit Studio and Field Notes build for Chrome with hardware
WebGPU. Use Linux x86_64 with Swift 6.4.4, Python 3.12+, Node.js, curl,
GNU tar, xz and bubblewrap with user namespaces. Install the [Nucleus CLI](https://github.com/nucleus-os/cli)
v0.0.2 or later. Each application uses the same SwiftPM lock on native and
Web targets. The CLI verifies the selected Web archive and downloads about 2.5 GB of compiler tools. Run from the repository root.

```sh
bash build-web.sh pelagia
python3 -m http.server 8000 --bind 127.0.0.1 --directory web-sites
```

Open [Pelagia](http://127.0.0.1:8000/pelagia/). Substitute `cape-solis`, `landscape`, `orbit-studio`
or `field-notes` in the command and URL. Omit the argument to build
all five into a fresh `web-sites` directory. Move previous outputs
aside before rebuilding. The [browser workflow](.github/workflows/web.yml)
builds them for each change and publishes `main` to GitHub Pages with the
landing page in [`site`](site). It keeps the previous build's files so that
a recently cached page still loads. To host them elsewhere, serve each
directory intact over HTTPS with the
[SDK's MIME and caching rules](https://github.com/nucleus-os/nucleus/blob/sdk-0.0.9/platforms/web/Package/README.md#deploy).
Field Notes uses local browser storage. The isolated Orca check requires
direct navigation to `/field-notes/#semantics`. Browser and accessibility
qualification remains experimental.

For a local preview, run `nucleus run --platform web` inside a sample
directory. For a headless canvas check in Chrome or Chromium, add
`--check --capture frame.png --json` and choose a new PNG path.

## Native applications

A sample whose directory holds a `platforms` file builds only on the platforms it lists; the rest
build everywhere the SDK does. On Linux, install the development packages the SDK's
[README](https://github.com/nucleus-os/nucleus-sdk#readme) lists.
Also install `libdrm-dev`, `libgbm-dev` and `pkgconf` for Linux window presentation.
If an older Linux build reports a missing `LinuxDBusC` after the SDK update,
run `swift package clean` inside that sample and rebuild.

On Windows x86_64, install the Visual Studio C++ build tools with the
Windows 10.0.26100.0 SDK, then Swift 6.4.4. Open a new terminal so it sees
Swift's environment. The window host selects Vulkan 1.4 or Direct3D 12
through Dawn at launch.

Run `swift run` inside a sample directory. The SDK is prebuilt for macOS,
Linux and Windows, so only the sample compiles, and its executable contains the
parts of Nucleus it uses. Field Notes stores its entries under `NucleusFieldNotesSample`
in the user's application support directory. Import reads the packaged
survey and requires no server.

With the [Nucleus CLI](https://github.com/nucleus-os/cli) v0.0.3 or later,
run `nucleus run` inside a resolved desktop package. To capture the first
presented frame and exit, use `nucleus run --check --capture first.png --json`
with a new output path. Linux developers can also run Cape Solis with
[Proton](https://github.com/nucleus-os/cli#run-windows-applications-on-linux).

The SDK's API documentation is at <https://nucleus-os.github.io/nucleus-sdk/>.

## Verification

[Native samples](https://github.com/nucleus-os/samples/actions/workflows/samples.yml)
builds each supported package and runs its tests on Ubuntu 26.04 and
Windows Server 2025 with Swift 6.4.4, and on macOS with Xcode 27.3.
The Windows job checks compilation, linking and tests without opening a
window. Pushes to main and pull requests use each sample's exact SDK
requirement and checked-in lockfile. CI checks the requirement SwiftPM
evaluates and builds with automatic resolution disabled.
Each desktop host builds Cape Solis with the published Nucleus CLI.
Linux also builds the [Cape Solis Android APK](cape-solis#android)
from the same SDK version.

The SDK repository runs the same workflow against these samples for each
version it tags, including the browser builds without deployment. The
Pages workflow deploys from main and compares each served page, JavaScript
bundle and Wasm module with the build. The tag result appears in
[its Actions](https://github.com/nucleus-os/nucleus-sdk/actions/workflows/samples.yml).
[Release discovery](https://github.com/nucleus-os/samples/actions/workflows/sdk-releases.yml)
reconciles hourly: it dispatches a run here for each version
of the last 30 days that has none in either repository. These runs
resolve the requested version in disposable checkouts and leave the
tracked pins alone. Rerun a failed job from Actions or start Native samples
manually with the exact version to test an older tag.

Original code is licensed under [Apache 2.0](LICENSE).
