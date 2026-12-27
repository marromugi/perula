#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float speck(float2 p, float s) { float3 q = fract(float3(p.xyx) * 0.1031 + s); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }

/// Pigment from up to four pools. Light ground: specks thin out into paper. Dark ground: a glow that carries grain.
[[ stitchable ]] half4 grain(float2 at, half4 now, float2 size, float scale, float dark, float time, device const float *pools, int count) {
  float2 u = at / size; u.y *= size.y / size.x;
  float3 sum = 0; float weight = 0;
  for (int i = 0; i + 6 < count; i += 7) {
    float2 c = float2(pools[i], pools[i + 1] * size.y / size.x);
    c += 0.035 * float2(sin(time * 0.5 + i), cos(time * 0.41 + i * 1.7));
    float r = max(pools[i + 2], 0.001), k = pools[i + 6] * exp(-length_squared(u - c) / (r * r));
    sum += float3(pools[i + 3], pools[i + 4], pools[i + 5]) * k; weight += k;
  }
  float3 color = sum / max(weight, 0.0001); float cover = 1 - exp(-1.5 * weight);
  float2 dot = floor(at * scale); float a = speck(dot, 0.17), b = speck(dot, 0.71);
  float3 light = mix(float3(1), color, cover * cover * 0.6); if (a < cover * 0.55) light = mix(light, color, 0.62);
  float3 night = mix(float3(0.03, 0.03, 0.04), color * color * 1.08, cover * 0.8) + (a + b - 1) * 0.28 * (0.05 + cover);
  return half4(half3(saturate(mix(light, night, dark))), 1);
}
