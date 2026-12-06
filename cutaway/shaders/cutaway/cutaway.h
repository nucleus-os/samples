// Shared by the Cutaway shaders: the CPU/GPU structures, GL's clip and window conventions, and
// color.glsl (every reference shader is prefixed with it).
//
// GL conventions, kept so every texel lands where the reference puts it:
// - clip space: the vertex stage flips y and maps GL's −w…w depth onto Metal's 0…w, so window
//   row 0 is GL's bottom row and [[position]].xy equals gl_FragCoord.xy. Textures rendered this
//   way hold the reference's rows in the reference's memory order ("rows from the bottom"), and
//   cube faces sample as GL samples them.
// - derivatives: with rows running the way GL's do, dfdx / dfdy equal dFdx / dFdy.
#pragma once

#include <metal_stdlib>
#include "CutawayShaderTypes.h"

using namespace metal;

/// GL clip space to Metal's.
inline float4 metalClip(float4 gl) { return float4(gl.x, -gl.y, (gl.z + gl.w) * 0.5, gl.w); }

// color.glsl

// Colors are authored as display (sRGB) values; lighting runs on linear light.
inline float3 toLinear(float3 color) {
    color = max(color, float3(0.0));
    return mix(color / 12.92, pow((color + 0.055) / 1.055, float3(2.4)), step(float3(0.04045), color));
}

// False for NaN or infinite colors (or ones too bright for a half-float target): NaN fails
// every comparison. Kept as written, without negation.
inline bool finiteColor(float3 color) {
    return all(abs(color) <= float3(65504.0));
}

/// GLSL's mod (x − y·floor(x / y)), which MSL's fmod (truncating) is not.
inline float glslMod(float x, float y) { return x - y * floor(x / y); }

/// GLSL's mat3 from three column vectors.
inline float3x3 columns3(const constant cw_float4 c[3]) { return float3x3(c[0].xyz, c[1].xyz, c[2].xyz); }

/// The full-screen quad of drawScreenQuad (GL_QUADS −1…1) as two triangles, and
/// occlusion.vert's uv.
struct ScreenVaryings {
    float4 position [[position]];
    float2 uv;
};
