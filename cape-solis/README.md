# Cape Solis

Explore the lighthouse loop at sunset. Select **Nightfall** to bring out the
stars and the sweeping lighthouse beam. Scroll through the seven waypoints
and enter a trail note of up to 64 characters. Clear the field to erase it.

The boat, water and beam animate on separate layers. Two retained views
crossfade between skies. Rotate the phone or resize the window to move the
route beside the illustration. The note field moves above the keyboard.

## How the guide updates

[`GuideModel`](Sources/CapeSolis/GuideModel.swift) owns the time of day,
note and save status. In [`CapeGuide`](Sources/CapeSolis/CapeGuide.swift),
the sky switch reads `night` in both `updateProperties()` and `draw(in:)`.
Changing it updates the title and redraws the icon. Typing a note updates
the count without restarting the sky animation. Each edit has a revision
so a late restore or save cannot overwrite a newer edit or its warning.

## Desktop

Use Swift 6.4.4 and the [native prerequisites](../README.md#native-applications).
From this directory, run

```sh
swift package resolve
swift test
swift run
```

## Web

Open [Cape Solis](https://nucleus-os.github.io/samples/cape-solis/) in Chrome
with WebGPU. The trail note stays in this browser's local storage. Clear the
field to remove it. For a local preview on Linux x86_64, follow the
[Web prerequisites](../README.md#web) and run `nucleus run --platform web`.

## Android

On Linux x86_64, install [the Nucleus CLI](https://github.com/nucleus-os/cli),
Swift 6.4.4 and JDK 17. Resolve the same SDK as the desktop build, then
install the matching Android tools and build the debug APK.

```sh
swift package resolve
nucleus doctor --platform android --yes
nucleus build --platform android --json
```

To launch on an authorized Android 17 arm64 device, use its ADB serial.

```sh
nucleus run --platform android --device SERIAL
```

The note stays in the app’s private files on Android or in
`CapeSolis/trail-note.txt` under the user’s application support directory
on desktop. The sample stores the note as plain text and uses no server.
On Android and Linux, `TrailNote` uses `FoundationEssentials` for atomic
UTF-8 writes. A missing file starts an empty note. Other read failures
show “Note unavailable” so a damaged file doesn’t look like a blank note.
