// The bake's screen passes: occlusion.vert, irradiance-relight.frag and probe-prefilter.frag.

#include "cutaway.h"

/// drawScreenQuad: (−1, −1), (1, −1), (1, 1), (−1, 1) as triangles 0 1 2 and 0 2 3.
vertex ScreenVaryings cutaway_screen_vertex(uint vid [[vertex_id]]) {
    const float2 corners[6] = {float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, -1), float2(1, 1), float2(-1, 1)};
    float2 p = corners[vid];
    ScreenVaryings out;
    out.position = metalClip(float4(p, 0.0, 1.0));
    out.uv = p * 0.5 + 0.5;
    return out;
}

// indirect-light.glsl's indirectLight: the probe grid around a surface, read a little off it.
inline float3 indirectLight(float3 world, float3 worldNormal, float3 indirectScale, float3 indirectOffset,
                            texture3d<float> red, texture3d<float> green, texture3d<float> blue) {
    constexpr sampler grid(filter::linear, address::clamp_to_edge);
    float3 uvw = (world + 0.3 * worldNormal) * indirectScale + indirectOffset;
    float4 basis = float4(1.0, worldNormal);
    return max(float3(dot(red.sample(grid, uvw), basis), dot(green.sample(grid, uvw), basis),
                      dot(blue.sample(grid, uvw), basis)), float3(0.0));
}

// Bake: relights the probe views under the latest indirect light, adding a bounce without
// drawing the room again.
fragment float4 cutaway_irradiance_relight(
    ScreenVaryings in [[stage_in]], constant CutawayRelight& relight [[buffer(CUTAWAY_BUFFER_PARAMETERS)]],
    texture2d<float> direct [[texture(0)]], texture2d<float> albedo [[texture(1)]],
    texture2d<float> position [[texture(2)]], texture2d<float> normal [[texture(3)]],
    texture3d<float> red [[texture(CUTAWAY_TEXTURE_INDIRECT)]],
    texture3d<float> green [[texture(CUTAWAY_TEXTURE_INDIRECT + 1)]],
    texture3d<float> blue [[texture(CUTAWAY_TEXTURE_INDIRECT + 2)]]) {
    constexpr sampler layer(filter::nearest, address::clamp_to_edge);
    float4 lit = direct.sample(layer, in.uv);
    float3 bounce = albedo.sample(layer, in.uv).rgb
                  * indirectLight(position.sample(layer, in.uv).xyz, normal.sample(layer, in.uv).xyz,
                                  relight.indirectScale.xyz, relight.indirectOffset.xyz, red, green, blue);
    return float4(lit.rgb + bounce, lit.a);
}

constant int PREFILTER_SAMPLES = 64;
constant float PREFILTER_PI = 3.14159265;

// Van der Corput sequence (base 2) without integer bit operations.
inline float radicalInverse(float index) {
    float result = 0.0;
    float place = 0.5;
    for (int bit = 0; bit < 6; bit++) {
        result += glslMod(index, 2.0) * place;
        index = floor(index * 0.5);
        place *= 0.5;
    }
    return result;
}

// Prefilters one face of a captured reflection probe for one roughness: each texel averages the
// room over the GGX lobe around its direction, reading the source's box-filtered mips sized to
// each sample's share of the lobe.
fragment float4 cutaway_probe_prefilter(
    ScreenVaryings in [[stage_in]], constant CutawayPrefilter& p [[buffer(CUTAWAY_BUFFER_PARAMETERS)]],
    texturecube<float> source [[texture(0)]]) {
    constexpr sampler trilinear(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float3 normal = normalize(p.forward.xyz + (2.0 * in.uv.x - 1.0) * p.right.xyz + (2.0 * in.uv.y - 1.0) * p.up.xyz);
    if (p.roughness <= 0.0) {
        float3 color = source.sample(trilinear, normal, level(0.0)).rgb;
        return float4(finiteColor(color) ? color : float3(0.0), 1.0);
    }
    float alpha = p.roughness * p.roughness;
    float alpha2 = alpha * alpha;
    float3 tangent = normalize(cross(abs(normal.z) < 0.999 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0), normal));
    float3 bitangent = cross(normal, tangent);
    float texelSolidAngle = 4.0 * PREFILTER_PI / (6.0 * p.sourceSize * p.sourceSize);

    float3 sum = float3(0.0);
    float total = 0.0;
    for (int i = 0; i < PREFILTER_SAMPLES; i++) {
        float phi = 2.0 * PREFILTER_PI * (float(i) + 0.5) / float(PREFILTER_SAMPLES);
        float e = radicalInverse(float(i));
        float cosTheta = sqrt((1.0 - e) / (1.0 + (alpha2 - 1.0) * e));
        float sinTheta = sqrt(max(1.0 - cosTheta * cosTheta, 0.0));
        float3 halfway = (tangent * cos(phi) + bitangent * sin(phi)) * sinTheta + normal * cosTheta;
        float3 light = 2.0 * cosTheta * halfway - normal;
        float facing = dot(normal, light);
        if (facing <= 0.0)
            continue;
        float denominator = cosTheta * cosTheta * (alpha2 - 1.0) + 1.0;
        float pdf = alpha2 / (PREFILTER_PI * denominator * denominator) * 0.25;
        float sampleSolidAngle = 1.0 / (float(PREFILTER_SAMPLES) * pdf);
        float lod = max(0.5 * log2(sampleSolidAngle / texelSolidAngle) + 1.0, 0.0);
        // A bad texel is left out, not averaged in: it would spread across the whole probe.
        float3 color = source.sample(trilinear, light, level(lod)).rgb;
        if (finiteColor(color)) {
            sum += color * facing;
            total += facing;
        }
    }
    return float4(sum / max(total, 0.0001), 1.0);
}
