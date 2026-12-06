# Cutaway

Three cutaway rooms (a bathroom, a sauna and a kitchen) in a Nucleus window, rendered with
the Nucleus engine on Metal 4. Cutaway is a Swift port of an earlier OpenGL project: comments
that mention "the reference" describe that project's behaviour, which the port keeps.

It shows the pieces a Nucleus game is made of:

- a Nucleus `App` that owns the window, run loop, input and HUD text;
- an engine renderer drawing into an `ExternalImageView`, the view that composites a Metal
  texture produced outside NucleusUI;
- the engine's `EngineGPU` and `EngineGPUMetal` carrying a classic forward renderer, with a
  light bake of shadow cubes, an irradiance grid and reflection probes.

## Requirements

macOS 27 on Apple silicon and Xcode with Swift 6.4. Nucleus arrives as the published
[`nucleus-sdk`](https://github.com/nucleus-os/nucleus-sdk) package; its
[documentation](https://nucleus-os.github.io/nucleus-sdk/) covers the API the sample uses.

## Running

```sh
swift run Cutaway                     # the sauna
swift run Cutaway --scene bathroom    # or kitchen
swift test                            # the scene model's tests
```

Options:

- `--scene bathroom|sauna|kitchen` picks the room.
- `--view azimuth,elevation,zoom[,x,y,z]` sets the camera.
- `--day` starts in daylight.
- `--frames n` stops after `n` frames.
- `--mouse x,y` places the pointer, in window pixels.
- `--no-hud` hides the HUD.
- `--resources dir` loads the textures and figure from `dir/resources` instead of the bundle.

Drag to orbit and shift-drag to pan. Right-click zooms toward the pointer (shift zooms out),
and scrolling or pinching zooms at the pointer. Held arrow keys turn the view. `O` shows the
overhead view and `0` returns home. Each room's own keys and clicks are handled in
`Sources/CutawayScene/Rooms`.

## Layout

- `CutawayScene`: the rooms as values. Static geometry is built once through a `~Copyable`
  `MeshBuilder`; each frame a room reports placements, lights, translucent layers and its HUD
  line. It holds the orbit camera and the room assets, and has no GPU or UI code.
- `CutawayShaderTypes`: the structures the Metal shaders share with Swift.
- `CutawayRenderer`: the renderer, generic over the engine's GPU device, with its shaders in
  `shaders/cutaway`, compiled into a metallib by `MetalLibraryPlugin`.
- `Cutaway`: the app, with a render thread paced by the viewport's frame callback.

The textures and the shower figure are CC0 or original; `Sources/CutawayScene/resources/SOURCES`
lists their origins.

## Status

The rooms, their animations, the orbit camera and the light bake are in place, and the window
shows each room unlit, in its vertex colours. Next, in order:

1. **App shell.** Window capture, resize and Retina changes without validation errors, and
   every interaction reaching its room.
2. **Opaque renderer.** Materials (porcelain, anisotropic steel, marble, wood, tiles), lights
   with soft shadows from the distance cubes, the baked irradiance and reflection probes, SSAO,
   the mirror with its stencil mask and oblique near plane, MSAA resolve, bloom, and present
   with PBR Neutral tone mapping.
3. **Translucent layers.** Water with refraction and depth fade, frosted shower glass, rain,
   steam and spray, and the layers inside the mirror.
4. **Interaction.** Picking with non-blocking readback, every click action, shadow refresh for
   movable objects, relights on light and day/night changes, and room switching.
5. **Performance.** A camera benchmark of average frame rate and p95 frame time, and steady
   frames that allocate nothing in the engine.
