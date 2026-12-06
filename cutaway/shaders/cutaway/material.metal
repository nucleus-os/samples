// The material passes: material.vert, shadow-distance.frag, reflective.frag and tiles.frag, with
// the room lighting they share (room-lighting.glsl, indirect-light.glsl, room-reflection.glsl).
// Ported expression by expression from the reference, so the bake produces its numbers.
//
// LIGHT_COUNT and FROSTED_LIGHT, which the reference prepends as defines, are the view's light
// count and each light's frosted flag; SHADOW_RANGE is the view's shadowRange.

#include "cutaway.h"

struct MaterialVaryings {
    float4 position [[position]];
    float3 eyePosition;
    float3 eyeNormal;
    float3 baseColor;
    float porcelainBounce;
    float2 materialUV;
    float3 localPosition;
    float3 brushDirection;
    float3 brushAcross;
    uint material [[flat]];
};

// material.vert
vertex MaterialVaryings cutaway_material_vertex(
    uint vid [[vertex_id]], const device CutawayVertex* vertices [[buffer(CUTAWAY_BUFFER_VERTICES)]],
    constant CutawayTransform& t [[buffer(CUTAWAY_BUFFER_TRANSFORM)]]) {
    CutawayVertex v = vertices[vid];
    float4 glVertex = float4(v.position.xyz, 1.0);
    MaterialVaryings out;
    out.eyePosition = (t.modelView * glVertex).xyz;
    out.eyeNormal = columns3(t.normalMatrix) * v.normal.xyz;
    out.baseColor = toLinear(v.color.rgb);
    // Opaque porcelain can use the unused vertex alpha to retain local bounce.
    out.porcelainBounce = 1.0 - v.color.a;
    out.materialUV = v.texCoord;
    out.localPosition = v.local.xyz;
    out.brushDirection = (t.modelView * float4(v.brush.xyz, 0.0)).xyz;
    out.brushAcross = (t.modelView * float4(v.across.xyz, 0.0)).xyz;
    out.material = v.material;
    out.position = metalClip(t.modelViewProjection * glVertex);
    return out;
}

// shadow-distance.frag: the distance from the light, as a fraction of SHADOW_RANGE in two bytes.
fragment float4 cutaway_shadow_distance(MaterialVaryings in [[stage_in]],
                                        constant CutawayView& view [[buffer(CUTAWAY_BUFFER_VIEW)]]) {
    float scaledDistance = clamp(length(in.eyePosition) / view.shadowRange, 0.0, 1.0) * 255.0;
    return float4(floor(scaledDistance) / 255.0, fract(scaledDistance), 0.0, 1.0);
}

// MARK: room-lighting.glsl

/// The textures and uniforms a shading pass reads: the reference's texture units and uniforms.
struct RoomInputs {
    constant CutawayView* view;
    float2 fragCoord;
    array<texturecube<float>, CUTAWAY_MAX_LIGHTS> lightShadow;
    texture2d<float> sceneOcclusion;
    texture3d<float> indirectRed, indirectGreen, indirectBlue;
    texturecube<float> room, localRoom;
};

inline float frostBand(constant CutawayView& view, float height) {
    float4 frostedEnclosure = view.frostedEnclosure;
    return smoothstep(frostedEnclosure.z - 0.07, frostedEnclosure.z + 0.07, height)
         * (1.0 - smoothstep(frostedEnclosure.w - 0.07, frostedEnclosure.w + 0.07, height));
}

// How much light from a source inside the enclosure (at origin) reaching a point (ray from the
// light, world space) first crossed the frosted glass.
inline float glassDiffusion(constant CutawayView& view, float3 origin, float3 ray) {
    float4 frostedEnclosure = view.frostedEnclosure;
    float3 frostedDoorway = view.frostedDoorway.xyz;
    float3 receiver = origin + ray;
    float diffusion = 0.0;
    if (receiver.x < frostedEnclosure.x) {
        float3 hit = origin + ray * (frostedEnclosure.x - origin.x) / ray.x;
        if (hit.z < frostedEnclosure.y)
            diffusion = frostBand(view, hit.y);
    }
    if (receiver.z > frostedEnclosure.y) {
        float3 hit = origin + ray * (frostedEnclosure.y - origin.z) / ray.z;
        if (hit.x > frostedEnclosure.x) {
            float front = frostBand(view, hit.y);
            // The open door has swung its glass out of the doorway.
            if (hit.x > frostedDoorway.x && hit.x < frostedDoorway.y)
                front *= 1.0 - frostedDoorway.z;
            diffusion = max(diffusion, front);
        }
    }
    return diffusion;
}

inline float blockerDistance(constant CutawayView& view, texturecube<float> shadow, float3 direction) {
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    float2 packedDepth = shadow.sample(nearest, direction).rg;
    return view.shadowRange * (packedDepth.r + packedDepth.g / 255.0);
}

inline float receiverDistance(float3 ray, float3 normal, float plane, float bias) {
    return plane / min(-0.01, dot(normal, normalize(ray))) - bias;
}

// Soft shadow from a light of the given radius (room-lighting.glsl's lightVisibility).
inline float lightVisibility(thread const RoomInputs& r, texturecube<float> shadow, float3 fromLight, float3 normal,
                             float facing, float search, float radius, float stretch, float3 stretchAxis,
                             bool diffusing, float3 origin) {
    if (facing <= 0.0)
        return 1.0;
    float3x3 viewToWorld = columns3(r.view->viewToWorld);
    float3 ray = viewToWorld * (fromLight + normal * 0.024);
    if (diffusing) {
        float diffusion = glassDiffusion(*r.view, origin, ray);
        search *= 1.0 + 1.0 * diffusion;
        radius *= 1.0 + 1.6 * diffusion;
    }
    float distance = length(ray);
    if (distance < 0.08)
        return 1.0;
    float3 direction = ray / distance;
    float3 worldNormal = viewToWorld * normal;
    float plane = dot(worldNormal, ray);
    if (plane >= 0.0)
        return 1.0;

    // Cubemap texels cover more of a surface as the light gets farther away or more oblique.
    float bias = 0.020 + distance * 0.004 / max(facing, 0.20);
    float receiver = distance - bias;
    float center = blockerDistance(*r.view, shadow, ray);
    // The source looks round when viewed head-on along its long axis.
    float3 longAxis = dot(stretchAxis, stretchAxis) > 0.0 ? stretchAxis : float3(0, 1, 0);
    float3 side = cross(direction, longAxis);
    float projection = length(side);
    float3 across = projection > 0.0001 ? side / projection
                  : normalize(cross(direction, abs(direction.x) < 0.9 ? float3(1, 0, 0) : float3(0, 1, 0)));
    float3 up = cross(direction, across);
    stretch = sqrt(1.0 + (stretch * stretch - 1.0) * projection * projection);

    // Interleaved gradient noise.
    float noise = fract(52.9829189 * fract(dot(r.fragCoord, float2(0.06711056, 0.00583715))));

    float gapTotal = max(0.0, receiver - center);
    float found = gapTotal > 0.0 ? 1.0 : 0.0;
    float ringTurn = 0.7853982 * noise;
    float2x2 ringRotation = float2x2(float2(cos(ringTurn), sin(ringTurn)), float2(-sin(ringTurn), cos(ringTurn)));
    const float2 searchOffsets[8] = {float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1),
                                     float2(0.7, 0.7), float2(-0.7, 0.7), float2(0.7, -0.7), float2(-0.7, -0.7)};
    for (int i = 0; i < 8; i++) {
        float2 offset = ringRotation * searchOffsets[i];
        float3 tap = ray + search * (offset.x * across + stretch * offset.y * up);
        float tapReceiver = min(receiverDistance(tap, worldNormal, plane, bias), receiver);
        float tapGap = tapReceiver - blockerDistance(*r.view, shadow, tap);
        if (tapGap > 0.0) {
            gapTotal += tapGap;
            found += 1.0;
        }
    }
    if (found == 0.0)
        return 1.0;
    float gap = gapTotal / found;

    float blocker = max(0.65, receiver - gap);
    float spread = clamp(radius * gap / blocker, 0.055, max(2.0 * radius, 0.055));
    const int taps = 40;
    const float2x2 goldenRotation = float2x2(float2(-0.7373689, 0.6754903), float2(-0.6754903, -0.7373689));
    float turn = 1.5707963 * noise;
    float2 axis = float2(cos(turn), sin(turn));
    float visible = 0.0;
    float total = 0.0;
    for (int i = 0; i < taps; i++) {
        float radiusSquared = (float(i) + fract(noise + 0.5)) / float(taps);
        float rr = sqrt(radiusSquared) * spread;
        float3 tap = ray + rr * (axis.x * across + stretch * axis.y * up);
        float tapReceiver = min(receiverDistance(tap, worldNormal, plane, bias), receiver);
        float weight = 1.0 - 0.75 * radiusSquared;
        visible += weight * step(tapReceiver, blockerDistance(*r.view, shadow, tap));
        total += weight;
        axis = goldenRotation * axis;
    }
    return visible / total;
}

struct RoomLight {
    float3 diffuse;
    float3 specular;
};

inline float ambientVisibility(thread const RoomInputs& r) {
    constexpr sampler occlusion(filter::linear, address::clamp_to_edge);
    return r.view->occlusionViewport.x > 0.0
         ? r.sceneOcclusion.sample(occlusion, r.fragCoord * r.view->occlusionViewport).r : 1.0;
}

inline float3 directionToViewer(constant CutawayView& view, float3 eyePosition) {
    return view.orthographic != 0 ? float3(0.0, 0.0, 1.0) : normalize(-eyePosition);
}

/// writeSurface's targets: the light, and while baking the probe views' albedo, world position
/// and normal.
struct SurfaceOutput {
    float4 color;
    float4 albedo;
    float4 position;
    float4 normal;
};

// Writes an opaque surface. While baking, a surface seen from behind gets zero alpha.
inline SurfaceOutput writeSurface(constant CutawayView& view, float3 color, float3 albedo, float3 eyePosition,
                                  float3 normal, float3 viewDirection) {
    color = finiteColor(color) ? color : float3(0.0);
    SurfaceOutput out;
    if (view.irradianceCapture == 0) {
        out.color = float4(color, 1.0);
        out.albedo = out.position = out.normal = float4(0.0);
        return out;
    }
    float3x3 viewToWorld = columns3(view.viewToWorld);
    out.color = float4(color, dot(normal, viewDirection) < 0.0 ? 0.0 : 1.0);
    out.albedo = float4(albedo, 1.0);
    out.position = float4(view.cameraWorld.xyz + viewToWorld * eyePosition, 1.0);
    out.normal = float4(viewToWorld * normal, 1.0);
    return out;
}

// Widens a (perceptual) roughness by how much the normal turns within the pixel.
inline float filteredRoughness(float roughness, float3 normal) {
    float3 dx = dfdx(normal), dy = dfdy(normal);
    float variance = 0.25 * (dot(dx, dx) + dot(dy, dy));
    float alpha2 = roughness * roughness * roughness * roughness;
    return sqrt(sqrt(clamp(alpha2 + min(2.0 * variance, 0.18), 0.0, 1.0)));
}

// Adds one shadowed point light to the running diffuse and specular (GGX with Smith visibility
// and Schlick Fresnel, widened by the lamp's radius; anisotropic for brushed metal).
inline void addPointLight(thread const RoomInputs& r, int i, float3 eyePosition, float3 normal, float3 viewDirection,
                          float roughness, float anisotropy, float3 brush, float3 across, float3 f0,
                          thread RoomLight& result) {
    constant CutawayLight& source = r.view->lights[i];
    float3x3 viewToWorld = columns3(r.view->viewToWorld);
    float3 delta = source.eyePosition.xyz - eyePosition;
    float distance = length(delta);
    float3 light = delta / max(distance, 0.001);
    float facing = max(dot(normal, light), 0.0);
    if (facing <= 0.0 || !any(source.diffuse.rgb > float3(0.0)))
        return;
    float3 inward = source.inward.xyz;
    float emission = dot(inward, inward) > 0.0 ? smoothstep(0.0, 0.42, dot(inward, viewToWorld * -light)) : 1.0;
    if (emission <= 0.0)
        return;
    float4 shape = source.shape;
    float radius = shape.y;
    float visibilityToLight = lightVisibility(r, r.lightShadow[i], -delta, normal, facing, shape.x, radius, shape.z,
                                              source.stretchAxis.xyz, shape.w > 0.5, source.world.xyz);
    float direct = emission * visibilityToLight
                 / (1.0 + source.attenuation.x * distance + source.attenuation.y * distance * distance);
    float3 radiance = source.diffuse.rgb * facing * direct;
    result.diffuse += radiance;

    // Trace a parallel ray back to the glazing.
    float4 aperture = source.aperture;
    if (aperture.x > 0.0) {
        float3 receiver = viewToWorld * -delta + inward * aperture.z;
        float depth = dot(receiver, inward);
        float3 acrossWindow = cross(float3(0.0, 1.0, 0.0), inward);
        float3 sunRay = inward + 0.16 * acrossWindow - float3(0.0, 1.04, 0.0);
        float3 hit = receiver - depth * sunRay;
        float feather = 0.035 + max(depth, 0.0) * 0.025;
        float u = abs(dot(hit, acrossWindow));
        float2 edge = aperture.xy - float2(u, abs(hit.y));
        float opening = smoothstep(-feather, feather, min(edge.x, edge.y));
        float acrossBar = smoothstep(max(0.0, aperture.w - feather), aperture.w + feather, u);
        float sunFacing = max(0.0, dot(viewToWorld * normal, -normalize(sunRay)));
        result.diffuse += source.diffuse.rgb * (0.86 * visibilityToLight * sunFacing * opening * acrossBar
                                                * smoothstep(0.0, 0.12, depth));
    }

    float3 halfway = normalize(light + viewDirection);
    float nh = max(dot(normal, halfway), 0.0);
    float nv = max(dot(normal, viewDirection), 0.0001);
    float spread = 0.5 * radius / max(distance, radius);
    float alpha = roughness * roughness;
    float distribution;
    float lobe;
    if (anisotropy > 0.0) {
        float aspect = sqrt(1.0 - 0.9 * anisotropy);
        float alongBrush = min(1.0, alpha * aspect + spread);
        float acrossBrush = min(1.0, alpha / aspect + spread);
        float3 h = float3(dot(halfway, brush) / alongBrush, dot(halfway, across) / acrossBrush, nh);
        float d = dot(h, h);
        distribution = 1.0 / (alongBrush * acrossBrush * d * d);
        lobe = sqrt(alongBrush * acrossBrush);
    } else {
        lobe = min(1.0, alpha + spread);
        float a2 = lobe * lobe;
        float d = nh * nh * (a2 - 1.0) + 1.0;
        distribution = a2 / (d * d);
    }
    float visibility = 0.5 / max(mix(2.0 * facing * nv, facing + nv, lobe), 0.0001);
    float3 fresnel = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(viewDirection, halfway), 0.0, 1.0), 5.0);
    result.specular += radiance * distribution * visibility * fresnel;
}

// indirect-light.glsl's indirectLight, from the view's grid placement.
inline float3 roomIndirectLight(thread const RoomInputs& r, float3 world, float3 worldNormal) {
    constexpr sampler grid(filter::linear, address::clamp_to_edge);
    float3 uvw = (world + 0.3 * worldNormal) * r.view->indirectScale.xyz + r.view->indirectOffset.xyz;
    float4 basis = float4(1.0, worldNormal);
    return max(float3(dot(r.indirectRed.sample(grid, uvw), basis), dot(r.indirectGreen.sample(grid, uvw), basis),
                      dot(r.indirectBlue.sample(grid, uvw), basis)), float3(0.0));
}

// Every scene light, then indirect light from the probe grid.
inline RoomLight shadeRoom(thread const RoomInputs& r, float3 eyePosition, float3 normal, float3 viewDirection,
                           float visibility, float indirectLift, float roughness, float anisotropy, float3 brush,
                           float3 f0) {
    float3x3 viewToWorld = columns3(r.view->viewToWorld);
    RoomLight result;
    float3 world = r.view->cameraWorld.xyz + viewToWorld * eyePosition;
    result.diffuse = (roomIndirectLight(r, world, viewToWorld * normal) + float3(indirectLift)) * visibility;
    result.specular = float3(0.0);
    float3 across = float3(0.0);
    if (anisotropy > 0.0) {
        across = normalize(cross(normal, brush));
        brush = cross(across, normal);
    }
    for (int i = 0; i < r.view->lightCount; i++)
        addPointLight(r, i, eyePosition, normal, viewDirection, roughness, anisotropy, brush, across, f0, result);
    return result;
}

// MARK: room-reflection.glsl

constant float PROBE_ROUGHEST_LEVEL = 5.0;

inline float3 probeDirection(constant CutawayView& view, float3 worldPosition, float3 direction, float3 probeCenter) {
    float3 roomMin = view.roomMin.xyz, roomMax = view.roomMax.xyz;
    float3 signOfRay = mix(float3(-1.0), float3(1.0), step(float3(0.0), direction));
    float3 wall = mix(roomMin, roomMax, step(float3(0.0), direction));
    float3 travel = (wall - clamp(worldPosition, roomMin, roomMax)) / (signOfRay * max(abs(direction), float3(0.0001)));
    return worldPosition + direction * min(travel.x, min(travel.y, travel.z)) - probeCenter;
}

inline float probeLevel(float3 worldPosition, float3 fromProbe, float3 probeCenter, float roughness) {
    float ratio = length(fromProbe + probeCenter - worldPosition) / max(length(fromProbe), 0.001);
    return min(roughness * sqrt(ratio), 1.0) * PROBE_ROUGHEST_LEVEL;
}

inline float3 sampleRoomReflection(thread const RoomInputs& r, float3 worldPosition, float3 direction, float roughness) {
    constexpr sampler trilinear(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float3 roomProbeCenter = r.view->roomProbeCenter.xyz, localProbeCenter = r.view->localProbeCenter.xyz;
    float3 fromRoomProbe = probeDirection(*r.view, worldPosition, direction, roomProbeCenter);
    float3 broad = r.room.sample(trilinear, fromRoomProbe,
                                 level(probeLevel(worldPosition, fromRoomProbe, roomProbeCenter, roughness))).rgb;
    float3 distanceFromProbe = abs(worldPosition - localProbeCenter);
    float weight = (1.0 - smoothstep(1.45, 2.25, distanceFromProbe.x))
                 * (1.0 - smoothstep(1.35, 2.05, distanceFromProbe.y))
                 * (1.0 - smoothstep(1.30, 2.35, distanceFromProbe.z));
    if (weight <= 0.0)
        return broad;
    float3 fromLocalProbe = probeDirection(*r.view, worldPosition, direction, localProbeCenter);
    float3 near = r.localRoom.sample(trilinear, fromLocalProbe,
                                     level(probeLevel(worldPosition, fromLocalProbe, localProbeCenter, roughness))).rgb;
    return mix(broad, near, weight);
}

inline float2 environmentResponse(float roughness, float facing) {
    const float4 c0 = float4(-1.0, -0.0275, -0.572, 0.022);
    const float4 c1 = float4(1.0, 0.0425, 1.04, -0.04);
    float4 r = roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * facing)) * r.x + r.y;
    return float2(-1.04, 1.04) * a004 + r.zw;
}

// MARK: reflective.frag

constant int STEEL = 1, MARBLE = 2, WOOD = 3, MATTE = 4, EMISSIVE = 5, PROBE_MARBLE = 6, UNLIT = 7;

/// renderBeginSurfaceMaterial's substitution: probes and the bake draw steel and porcelain matte
/// and marble as probe marble.
inline int passFinish(constant CutawayView& view, int finish) {
    if (view.glossy != 0) return finish;
    if (finish == MARBLE) return PROBE_MARBLE;
    if (finish == STEEL || finish == 0) return MATTE;
    return finish;
}

/// The fragment inputs every material shader binds.
#define CUTAWAY_FRAGMENT_INPUTS                                                                              \
    MaterialVaryings in [[stage_in]], constant CutawayView& view [[buffer(CUTAWAY_BUFFER_VIEW)]],           \
    constant CutawayMaterial* materials [[buffer(CUTAWAY_BUFFER_MATERIALS)]],                           \
    texture2d<float> surfaceMap [[texture(CUTAWAY_TEXTURE_MATERIAL)]],                                      \
    texturecube<float> room [[texture(CUTAWAY_TEXTURE_ROOM_PROBE)]],                                        \
    texture2d<float> sceneOcclusion [[texture(CUTAWAY_TEXTURE_OCCLUSION)]],                                 \
    texturecube<float> localRoom [[texture(CUTAWAY_TEXTURE_LOCAL_PROBE)]],                                  \
    texture3d<float> indirectRed [[texture(CUTAWAY_TEXTURE_INDIRECT)]],                                     \
    texture3d<float> indirectGreen [[texture(CUTAWAY_TEXTURE_INDIRECT + 1)]],                               \
    texture3d<float> indirectBlue [[texture(CUTAWAY_TEXTURE_INDIRECT + 2)]],                                \
    array<texturecube<float>, CUTAWAY_MAX_LIGHTS> lightShadow [[texture(CUTAWAY_TEXTURE_LIGHT_SHADOWS)]]

#define CUTAWAY_ROOM_INPUTS                                                                                  \
    RoomInputs r{&view, in.position.xy, lightShadow, sceneOcclusion, indirectRed, indirectGreen, indirectBlue, \
                 room, localRoom}

inline SurfaceOutput reflectiveSurface(thread const RoomInputs& r, thread const MaterialVaryings& in,
                                       constant CutawayMaterial& material, texture2d<float> surfaceMap) {
    constexpr sampler surface(filter::linear, mip_filter::linear, address::repeat);
    constant CutawayView& view = *r.view;
    float3x3 viewToWorld = columns3(view.viewToWorld);
    int finish = passFinish(view, material.finish);
    bool metal = finish == STEEL;
    bool marble = finish == MARBLE || finish == PROBE_MARBLE;
    bool wood = finish == WOOD;
    float3 normal = normalize(in.eyeNormal);
    float3 viewDirection = directionToViewer(view, in.eyePosition);
    if (finish == UNLIT) {
        // Bright sky contributes to bloom and reflections. Its separate emitter lights the room.
        float3 radiance = in.baseColor * (float3(1.0) + material.emission.rgb);
        return writeSurface(view, view.irradianceCapture != 0 ? float3(0.0) : radiance, float3(0.0), in.eyePosition,
                            normal, viewDirection);
    }
    float3 brush = normalize(in.brushDirection);
    if (abs(dot(brush, normal)) > 0.95) brush = normalize(in.brushAcross);
    float lift = finish == 0 ? 0.05 : 0.0;
    float visibility = ambientVisibility(r);
    if (finish == 0)
        visibility = mix(visibility, 1.0, in.porcelainBounce);
    float roughness = filteredRoughness(metal ? 0.08 : (marble ? 0.26 : (wood ? 0.48 : (finish == 0 ? 0.09 : 0.62))),
                                        normal);
    float3 f0 = metal ? min(in.baseColor * 1.75, float3(1.0)) : float3(0.04);
    RoomLight light = shadeRoom(r, in.eyePosition, normal, viewDirection, visibility, lift, roughness,
                                metal ? 0.6 : 0.0, brush, f0);
    float3 color = (marble || wood) ? surfaceMap.sample(surface, in.materialUV).rgb * in.baseColor : in.baseColor;
    if (finish == PROBE_MARBLE)
        return writeSurface(view, color * light.diffuse, color * visibility, in.eyePosition, normal, viewDirection);
    if (wood || finish == MATTE || finish == EMISSIVE) {
        // Rough enough that only the lamps show in their sheen, not the room.
        float3 emission = finish == EMISSIVE ? view.emissionScale * material.emission.rgb : float3(0.0);
        return writeSurface(view, color * light.diffuse + light.specular + emission, color * visibility,
                            in.eyePosition, normal, viewDirection);
    }
    float3 worldPosition = view.cameraWorld.xyz + viewToWorld * in.eyePosition;
    float3 direction = viewToWorld * reflect(-viewDirection, normal);
    float2 response = environmentResponse(roughness, max(dot(normal, viewDirection), 0.0));
    if (metal) {
        // Brushing smears the reflection across the grain: blend lookups spread that way.
        float3 spread = viewToWorld * normalize(cross(normal, brush)) * 0.095;
        float3 steel = 0.50 * sampleRoomReflection(r, worldPosition, direction, roughness);
        steel += 0.25 * sampleRoomReflection(r, worldPosition, direction + spread, roughness + 0.06);
        steel += 0.25 * sampleRoomReflection(r, worldPosition, direction - spread, roughness + 0.06);
        float3 reflectance = f0 * response.x + response.y;
        return writeSurface(view, steel * reflectance * visibility + light.specular, float3(0.0), in.eyePosition,
                            normal, viewDirection);
    }
    float reflectance = f0.x * response.x + response.y;
    float3 reflected = sampleRoomReflection(r, worldPosition, direction, roughness);
    return writeSurface(view, color * light.diffuse * (1.0 - reflectance) + reflected * reflectance * visibility
                                  + light.specular,
                        (1.0 - reflectance) * color * visibility, in.eyePosition, normal, viewDirection);
}

// MARK: tiles.frag

constant float BEVEL_WIDTH = 0.035;

inline float seamFalloff(float distance, float reach, float strength) {
    return 1.0 - strength * (1.0 - smoothstep(0.0, reach, distance));
}

inline float3 bevelNormal(float3 eyePosition, float3 normal, float2 tileCoord, float2 tile, float2 groutHalfWidth) {
    float3 dp1 = dfdx(eyePosition), dp2 = dfdy(eyePosition);
    float2 duv1 = dfdx(tileCoord), duv2 = dfdy(tileCoord);
    float det = duv1.x * duv2.y - duv2.x * duv1.y;
    if (abs(det) < 1e-12)
        return normal;
    float3 alongU = (dp1 * duv2.y - dp2 * duv1.y) / det;
    float3 alongV = (dp2 * duv1.x - dp1 * duv2.x) / det;
    float2 size = float2(length(alongU), length(alongV));
    float2 fromGrout = (min(tile, 1.0 - tile) - groutHalfWidth) * size;
    float pixel = max(length(dp1), length(dp2));
    float detail = clamp((BEVEL_WIDTH / pixel - 1.2) / 1.8, 0.0, 1.0);
    float2 depth = clamp(1.0 - fromGrout / BEVEL_WIDTH, 0.0, 1.0) * smoothstep(-0.5 * pixel, 0.5 * pixel, fromGrout);
    float2 slope = 0.9 * detail * depth * depth;
    float2 toward = float2(tile.x < 0.5 ? -1.0 : 1.0, tile.y < 0.5 ? -1.0 : 1.0);
    return normalize(normal + slope.x * toward.x * alongU / size.x + slope.y * toward.y * alongV / size.y);
}

inline SurfaceOutput tileSurface(thread const RoomInputs& r, thread const MaterialVaryings& in,
                                 constant CutawayMaterial& material, texture2d<float> tileMap) {
    constexpr sampler surface(filter::linear, mip_filter::linear, address::repeat);
    constant CutawayView& view = *r.view;
    float3x3 viewToWorld = columns3(view.viewToWorld);
    bool floorTile = material.floorTile != 0;
    float3 viewDirection = directionToViewer(view, in.eyePosition);
    float2 tileCoord = in.materialUV * (floorTile ? material.floorTilesPerSide : 1.0);
    float2 tile = fract(tileCoord);
    float2 edge = min(tile, 1.0 - tile);
    float3 color = tileMap.sample(surface, in.materialUV).rgb * in.baseColor;
    float glaze;
    float2 groutHalfWidth;
    if (floorTile) {
        float2 width = max(fwidth(tileCoord), float2(0.0001));
        float2 coverage = smoothstep(float2(0.0), width, edge - 0.0035 + 0.5 * width);
        glaze = coverage.x * coverage.y;
        color = mix(toLinear(float3(0.70, 0.69, 0.67)), color, glaze);
        groutHalfWidth = float2(0.0035);
    } else {
        color *= toLinear(float3(0.87, 0.90, 0.93));
        glaze = smoothstep(0.004, 0.010, min(edge.x, edge.y));
        groutHalfWidth = float2(0.007);
    }
    float3 normal = bevelNormal(in.eyePosition, normalize(in.eyeNormal), tileCoord, tile, groutHalfWidth);
    float3 distanceToJoin = abs(in.localPosition - material.junction.xyz);
    float seamVisibility;
    if (floorTile) {
        seamVisibility = seamFalloff(distanceToJoin.x, 1.55, 0.20) * seamFalloff(distanceToJoin.z, 1.55, 0.20);
    } else {
        seamVisibility = seamFalloff(distanceToJoin.y, 1.30, 0.18)
                       * seamFalloff(max(distanceToJoin.x, distanceToJoin.z), 1.60, 0.14);
    }
    float visibility = seamVisibility * ambientVisibility(r);
    // Honed marble on the floor, glossier glazed ceramic on the walls.
    float roughness = floorTile ? 0.24 : 0.18;
    const float3 GLAZE_REFLECTANCE = float3(0.04);
    RoomLight light = shadeRoom(r, in.eyePosition, normal, viewDirection, visibility, 0.0, roughness, 0.0,
                                float3(1, 0, 0), GLAZE_REFLECTANCE);
    float facing = max(dot(normal, viewDirection), 0.0);
    float2 response = environmentResponse(roughness, facing);
    float reflectance = glaze * (GLAZE_REFLECTANCE.x * response.x + response.y);
    float3 reflected = view.irradianceCapture != 0
                     ? float3(0.0)
                     : sampleRoomReflection(r, view.cameraWorld.xyz + viewToWorld * in.eyePosition,
                                            viewToWorld * reflect(-viewDirection, normal), roughness);
    return writeSurface(view, color * light.diffuse * (1.0 - reflectance) + glaze * light.specular
                                  + reflected * reflectance * visibility,
                        (1.0 - reflectance) * color * visibility, in.eyePosition, normal, viewDirection);
}

// MARK: Entry points: one target, or the irradiance capture's four.

struct CaptureTargets {
    float4 color [[color(0)]];
    float4 albedo [[color(1)]];
    float4 position [[color(2)]];
    float4 normal [[color(3)]];
};

inline CaptureTargets captureTargets(SurfaceOutput s) { return CaptureTargets{s.color, s.albedo, s.position, s.normal}; }

fragment float4 cutaway_reflective(CUTAWAY_FRAGMENT_INPUTS) {
    CUTAWAY_ROOM_INPUTS;
    return reflectiveSurface(r, in, materials[in.material], surfaceMap).color;
}

fragment CaptureTargets cutaway_reflective_capture(CUTAWAY_FRAGMENT_INPUTS) {
    CUTAWAY_ROOM_INPUTS;
    return captureTargets(reflectiveSurface(r, in, materials[in.material], surfaceMap));
}

fragment float4 cutaway_tiles(CUTAWAY_FRAGMENT_INPUTS) {
    CUTAWAY_ROOM_INPUTS;
    return tileSurface(r, in, materials[in.material], surfaceMap).color;
}

fragment CaptureTargets cutaway_tiles_capture(CUTAWAY_FRAGMENT_INPUTS) {
    CUTAWAY_ROOM_INPUTS;
    return captureTargets(tileSurface(r, in, materials[in.material], surfaceMap));
}

fragment float4 cutaway_unlit(MaterialVaryings in [[stage_in]]) {
    return float4(in.baseColor, 1.0);
}
