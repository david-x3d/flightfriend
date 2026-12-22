#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4x4 matrix;
    float4 eye;     // camera position, meters
    float4 params;  // x: aircraft altitude MSL (m), y: alerts on, z: flat color flag, w: fog distance (m)
};
struct VertexIn {
    packed_float3 position;
    packed_float3 normal;
    float elevation; // meters MSL, negative infinity where data is missing
};
struct VertexOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float elevation;
};

vertex VertexOut terrain_vertex(uint id [[vertex_id]], const device VertexIn *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    VertexOut out;
    out.world = float3(v[id].position);
    out.position = u.matrix * float4(out.world, 1);
    out.normal = float3(v[id].normal);
    out.elevation = v[id].elevation;
    return out;
}

fragment float4 terrain_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float light = 0.45 + 0.65 * saturate(dot(normalize(in.normal), normalize(float3(-0.5, 0.7, 0.5))));
    float h = in.elevation;
    float3 color;
    if (h < -9000) {
        color = float3(0.23, 0.24, 0.26); // no data: neutral gray
    } else {
        const float3 low = float3(0.22, 0.36, 0.20), mid = float3(0.45, 0.40, 0.25), high = float3(0.47, 0.43, 0.40), snow = float3(0.86, 0.89, 0.92);
        color = mix(low, mid, smoothstep(200.0, 1000.0, h));
        color = mix(color, high, smoothstep(1000.0, 2100.0, h));
        color = mix(color, snow, smoothstep(2300.0, 3000.0, h));
        // Height lines every 500 ft give scale and motion.
        float f = h / 152.4, w = fwidth(f);
        float edge = 1 - smoothstep(0.0, 1.5, abs(fract(f - 0.5) - 0.5) / max(w, 1e-4));
        color *= 1 - 0.22 * edge * saturate(1 - w * 3);
        if (u.params.y > 0.5) {
            float below = (u.params.x - h) / 0.3048;
            if (below < 100) color = mix(color, float3(1.0, 0.18, 0.14), 0.72);
            else if (below < 1000) color = mix(color, float3(1.0, 0.72, 0.15), 0.62);
        }
    }
    color *= light;
    float d = distance(in.world, u.eye.xyz) / u.params.w;
    return float4(mix(color, float3(0.62, 0.74, 0.84), saturate(d * d * 1.1)), 1);
}

struct ShapeIn { packed_float3 position; packed_float4 color; };
struct ShapeOut { float4 position [[position]]; float4 color; };

vertex ShapeOut shape_vertex(uint id [[vertex_id]], const device ShapeIn *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    ShapeOut out;
    out.position = u.matrix * float4(float3(v[id].position), 1);
    out.position.z -= 0.00002 * out.position.w; // lift runways off the ground they lie on
    out.color = float4(v[id].color);
    return out;
}

fragment float4 shape_fragment(ShapeOut in [[stage_in]]) { return in.color; }
