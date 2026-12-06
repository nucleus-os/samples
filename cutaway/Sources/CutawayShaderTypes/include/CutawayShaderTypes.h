// Every structure that both the Cutaway renderer (Swift) and its shaders (shaders/cutaway, MSL)
// read: vertices, materials, per-draw transforms, the pass's view with its lights, and the bake
// passes' parameters. One definition for both compilers, with each size asserted under both
// (the pattern of the engine's EngineShaderTypes.h).
//
// The names follow the reference's GLSL, whose uniforms and fixed-function state these
// structures carry.
//
// Types: cw_float4 / cw_float2 are MSL vectors on the GPU and Clang ext_vector_type on the CPU
// (Swift SIMD4<Float>, SIMD2<Float>); cw_float4x4 is four float4 columns.
#pragma once

#ifdef __METAL_VERSION__
#include <metal_stdlib>
typedef metal::float4 cw_float4;
typedef metal::float2 cw_float2;
typedef metal::float4x4 cw_float4x4;
typedef uint cw_uint;
typedef int cw_int;
#define CW_ASSERT_SIZE(T, n) static_assert(sizeof(struct T) == (n), #T " layout")
#else
#include <stdint.h>
typedef float cw_float4 __attribute__((ext_vector_type(4)));
typedef float cw_float2 __attribute__((ext_vector_type(2)));
typedef struct { cw_float4 columns[4]; } cw_float4x4;
typedef uint32_t cw_uint;
typedef int32_t cw_int;
#ifdef __cplusplus
#define CW_ASSERT_SIZE(T, n) static_assert(sizeof(struct T) == (n), #T " layout")
#else
#define CW_ASSERT_SIZE(T, n) _Static_assert(sizeof(struct T) == (n), #T " layout")
#endif
#endif

/// The most lights a room has (render.h's RENDER_MAX_LIGHTS).
#define CUTAWAY_MAX_LIGHTS 6

/// Argument-table slots. Vertex stage: the room's vertices and the draw's transform. Fragment
/// stage: the pass's view and the material table; the textures at the reference's texture units
/// (render_internal.h), so a shadow cube sits at 9 + its light.
#define CUTAWAY_BUFFER_VERTICES 0
#define CUTAWAY_BUFFER_TRANSFORM 1
#define CUTAWAY_BUFFER_VIEW 0
#define CUTAWAY_BUFFER_MATERIALS 1
#define CUTAWAY_BUFFER_PARAMETERS 2
#define CUTAWAY_TEXTURE_MATERIAL 0
#define CUTAWAY_TEXTURE_ROOM_PROBE 2
#define CUTAWAY_TEXTURE_OCCLUSION 3
#define CUTAWAY_TEXTURE_LOCAL_PROBE 4
#define CUTAWAY_TEXTURE_INDIRECT 6
#define CUTAWAY_TEXTURE_LIGHT_SHADOWS 9

/// One vertex as the reference's recorder hands it to GL, plus what its modelview implied.
struct CutawayVertex {
    /// xyz: the vertex in the draw's model space (the world for static objects, the object's own
    /// space for movable ones), w = 1.
    cw_float4 position;
    /// xyz: unit normal in model space.
    cw_float4 normal;
    /// GL's current colour (display-referred; alpha is the porcelain bounce's complement).
    cw_float4 color;
    /// xyz: the vertex in its primitive's local coordinates (gl_Vertex: what tiles measure their
    /// joints from).
    cw_float4 local;
    /// xyz: the primitive's local +Y and +X in model space (gl_ModelViewMatrix columns 1 and 0
    /// before the view: brushed steel's grain and the direction across it).
    cw_float4 brush;
    cw_float4 across;
    cw_float2 texCoord;
    /// Index into the room's material table.
    cw_uint material;
    cw_uint pad;
};
CW_ASSERT_SIZE(CutawayVertex, 112);

/// The material state a draw runs under: renderBeginSurfaceMaterial / renderBeginTile and the
/// fixed-function material (gl_FrontMaterial.emission) it was drawn with.
struct CutawayMaterial {
    cw_float4 emission;
    /// xyz: the tile shader's junction (renderBeginTile), in local coordinates.
    cw_float4 junction;
    /// SurfaceMaterial as authored; passes that are not glossy draw the cheaper finish.
    cw_int finish;
    cw_int floorTile;
    float floorTilesPerSide;
    cw_uint pad;
};
CW_ASSERT_SIZE(CutawayMaterial, 48);

/// One draw group's transforms: GL's modelview (eye from model), modelview-projection and normal
/// matrix, as the fixed-function state carries them (Float).
struct CutawayTransform {
    cw_float4x4 modelView;
    cw_float4x4 modelViewProjection;
    /// Columns of gl_NormalMatrix (xyz).
    cw_float4 normalMatrix[3];
};
CW_ASSERT_SIZE(CutawayTransform, 176);

/// One point light (render.h's RenderLight, setLightUniforms and the GL light it drives).
struct CutawayLight {
    /// gl_LightSource[i].position: eye space, w = 1.
    cw_float4 eyePosition;
    cw_float4 diffuse;
    cw_float4 specular;
    /// lightWorld (xyz).
    cw_float4 world;
    /// lightInward (xyz), lightStretchAxis (xyz).
    cw_float4 inward;
    cw_float4 stretchAxis;
    /// lightShape: shadow search, radius, stretch, frosted (1 or 0).
    cw_float4 shape;
    /// lightAperture.
    cw_float4 aperture;
    /// x: linear, y: quadratic attenuation.
    cw_float4 attenuation;
};
CW_ASSERT_SIZE(CutawayLight, 144);

/// What a shading pass's fragments read about the view being drawn and the scene's lighting:
/// the uniforms updateMaterialView, setLightUniforms, setReflectionBounds and the bake switches
/// set, and the defines (LIGHT_COUNT, SHADOW_RANGE) prepended to every shader.
struct CutawayView {
    /// Columns of viewToWorld (xyz).
    cw_float4 viewToWorld[3];
    cw_float4 cameraWorld;
    cw_float4 indirectScale;
    cw_float4 indirectOffset;
    cw_float4 roomProbeCenter;
    cw_float4 localProbeCenter;
    cw_float4 roomMin;
    cw_float4 roomMax;
    /// Left x, front z, frosted band bottom and top.
    cw_float4 frostedEnclosure;
    /// Left x, right x, how far open.
    cw_float4 frostedDoorway;
    /// 1 / window size while screen-space occlusion applies, else zero.
    cw_float2 occlusionViewport;
    cw_int orthographic;
    cw_int irradianceCapture;
    /// Camera views draw the full materials; probes and the bake the cheaper ones.
    cw_int glossy;
    /// Lamps' emission (zero while baking and in the reflection probes).
    float emissionScale;
    /// SHADOW_RANGE, as the reference's define spells it ("%.4f").
    float shadowRange;
    cw_int lightCount;
    struct CutawayLight lights[CUTAWAY_MAX_LIGHTS];
};
CW_ASSERT_SIZE(CutawayView, 1088);

/// probe-prefilter.frag's uniforms: the face's view direction, its column and row directions,
/// the roughness of the level being filtered and the source's face size.
struct CutawayPrefilter {
    cw_float4 forward;
    cw_float4 right;
    cw_float4 up;
    float roughness;
    float sourceSize;
    cw_float2 pad;
};
CW_ASSERT_SIZE(CutawayPrefilter, 64);

/// irradiance-relight.frag's indirect-light lookup.
struct CutawayRelight {
    cw_float4 indirectScale;
    cw_float4 indirectOffset;
};
CW_ASSERT_SIZE(CutawayRelight, 32);
