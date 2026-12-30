#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Shapes by their distance: below 0 is inside. Each fills -1…1, with y up.
// Of every kind, x is the mass and y what is cut out of it. `ball` is where the point is, and how large.

constant float NONE = 9;

static float grit(float2 p) { float3 q = fract(float3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float eased(float x) { x = saturate(x); return x * x * (3 - 2 * x); }
static float melt(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float box(float2 p, float2 half_size, float r) { float2 q = abs(p) - half_size + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
static float line(float2 p, float2 a, float2 b, float r) { float2 u = p - a, v = b - a; return length(u - v * saturate(dot(u, v) / max(dot(v, v), 1e-5))) - r; }
static float drop(float2 p, float r1, float r2, float h) {
  p.x = abs(p.x);
  float b = (r1 - r2) / h, a = sqrt(1 - b * b), k = dot(p, float2(-b, a));
  if (k < 0) return length(p) - r1;
  if (k > a * h) return length(p - float2(0, h)) - r2;
  return dot(p, float2(a, b)) - r1;
}

static float2 thinking(float2 p, float t, thread float3 &ball) {
  float d = NONE;
  for (int i = 0; i < 3; i++) {
    float a = t * 1.1 + i * 2.094;
    d = melt(d, length(p - 0.27 * float2(cos(a), sin(a))) - (0.39 + 0.06 * sin(t * 2.3 + i * 2.0)), 0.3);
  }
  ball = float3(0.77 * float2(cos(-t * 1.9), sin(-t * 1.9)), 0.2);
  return float2(d, NONE);
}

static float2 looking(float2 p, float t, thread float3 &ball) {
  float2 c = float2(-0.16, 0.17) + 0.13 * float2(cos(t * 2), sin(t * 2));
  float d = abs(length(p - c) - 0.46) - 0.105;
  d = min(d, line(p, c + 0.4 * float2(1, -1), c + 0.68 * float2(1, -1), 0.145));
  ball = float3(-0.16, 0.17, 0.19);
  return float2(d, NONE);
}

static float2 reading(float2 p, float t, thread float3 &ball) {
  float torn = 0.18 * abs(fract(p.x / 0.31 + 0.5) - 0.5);
  float d = max(box(p - float2(0, 0.02), float2(0.6, 0.84), 0.12), -(p.y + 0.8 - torn * 1.4));
  float u = fmod(t / 0.75, 3.8), n = min(floor(u), 2.0), f = u >= 3 ? 1 : eased(u - n), cut = NONE;
  for (int i = 0; i < 3; i++) {
    float y = 0.44 - i * 0.38, part = i < n ? 1 : i == n ? f : 0;
    if (part > 0) cut = min(cut, line(p, float2(-0.32, y), float2(-0.32 + 0.64 * part, y), 0.07));
  }
  ball = float3(-0.32 + 0.64 * f, 0.44 - n * 0.38, 0.15);
  return float2(d, cut);
}

static float2 day(float n) { return float2(-0.4 + 0.4 * fmod(n, 3.0), -0.07 - 0.38 * floor(n / 3)); }
static float2 planning(float2 p, float t, thread float3 &ball) {
  float d = box(p + float2(0, 0.08), float2(0.76, 0.7), 0.2);
  d = min(d, line(p, float2(-0.36, 0.55), float2(-0.36, 0.8), 0.085));
  d = min(d, line(p, float2(0.36, 0.55), float2(0.36, 0.8), 0.085));
  float cut = box(p - float2(0, 0.29), float2(0.76, 0.045), 0);
  for (int i = 0; i < 6; i++) cut = min(cut, length(p - day(i)) - 0.075);
  float u = fmod(t / 0.6, 6.0), n = floor(u), f = eased((u - n) * 2.2 - 1.2);
  ball = float3(mix(day(n), day(fmod(n + 1, 6.0)), f) + float2(0, 0.16 * sin(f * M_PI_F)), 0.17);
  return float2(d, cut);
}

static float2 placing(float2 p, float t, thread float3 &ball) {
  float up = 0.17 * abs(sin(t * 2.6));
  float d = drop(float2(p.x, 0.22 + up - p.y), 0.5, 0.04, 0.9);
  d = min(d, box(p + float2(0, 0.86), float2(0.36 - up * 0.9, 0.05), 0.05));
  ball = float3(0, 0.22 + up, 0.21);
  return float2(d, NONE);
}

static float tall(float i, float t) { return 0.82 + 0.36 * sin(t * 1.7 + i * 2.1); }
static float2 summing(float2 p, float t, thread float3 &ball) {
  float d = NONE;
  for (int i = 0; i < 3; i++) {
    float h = tall(i, t);
    d = min(d, box(p - float2(-0.56 + 0.56 * i, -0.9 + h * 0.5), float2(0.23, h * 0.5), 0.09));
  }
  // Up and down again: 0, 1, 2, 1.
  float u = fmod(t / 0.7, 4.0), n = floor(u), f = eased((u - n) * 1.6 - 0.6);
  float a = n < 3 ? n : 1, b = n < 2 ? n + 1 : n < 3 ? 1 : 0;
  ball = float3(-0.56 + 0.56 * mix(a, b, f), -0.7 + mix(tall(a, t), tall(b, t), f) + 0.2 * sin(f * M_PI_F), 0.2);
  return float2(d, NONE);
}

static float2 writing(float2 p, float t, thread float3 &ball) {
  float u = fract(t / 1.7); bool is_writing = u < 0.8;
  float back = (u - 0.8) * 5, f = is_writing ? u / 0.8 : 1 - eased(back);
  float2 tip = float2(-0.62 + 0.62 * f, -0.58 + (is_writing ? 0.07 * sin(f * 22) : 0.16 * sin(back * M_PI_F)));
  float2 q = (p - tip) * M_SQRT1_2_F; q = float2(q.x - q.y, q.x + q.y);
  float d = max(box(q - float2(0, 0.72), float2(0.19, 0.66), 0.07), abs(q.x) * 0.9 - q.y * 0.45 - 0.02);
  float cut = box(q - float2(0, 1.08), float2(0.3, 0.045), 0);
  d = min(d, line(p, float2(-0.72, -0.82), float2(is_writing ? tip.x : 0, -0.82), 0.075));
  ball = float3(tip, 0.14);
  return float2(d, cut);
}

static float2 remembering(float2 p, float t, thread float3 &ball) {
  float u = fract(t / 1.8), land = eased(u / 0.3), sunk = u < 0.28 ? 0 : 0.1 * exp(-(u - 0.28) * 14);
  float2 q = p + float2(0, sunk);
  float d = max(box(q, float2(0.52, 0.82), 0.14), (-0.44 - q.y - abs(q.x) * 0.8) * 0.78);
  ball = float3(0, mix(1.05, 0.2, land * land) - sunk, 0.23 * (1 - eased((u - 0.86) / 0.14)) * eased(u / 0.08));
  return float2(d, NONE);
}

static float2 corner(float i) { i = fmod(i, 4.0); return 0.42 * (i < 0.5 ? float2(-1, 1) : i < 1.5 ? float2(1, 1) : i < 2.5 ? float2(1, -1) : float2(-1, -1)); }
static float2 laying(float2 p, float t, thread float3 &ball) {
  float u = t / 0.8, n = floor(u), f = eased((u - n) * 1.7 - 0.5), d = NONE;
  for (int i = 1; i < 4; i++) {
    float2 c = corner(n + i); if (i == 1) c = mix(c, corner(n), f);
    d = min(d, box(p - c, 0.35, 0.13));
  }
  ball = float3(mix(corner(n), corner(n + 1), f), 0.3 - 0.1 * sin(f * M_PI_F));
  return float2(d, NONE);
}

/// In the order of `Doing.Kind`.
static float2 shape(int kind, float2 p, float t, thread float3 &ball) {
  switch (kind) {
    case 0: return thinking(p, t, ball);
    case 1: return looking(p, t, ball);
    case 2: return reading(p, t, ball);
    case 3: return planning(p, t, ball);
    case 4: return placing(p, t, ball);
    case 5: return summing(p, t, ball);
    case 6: return writing(p, t, ball);
    case 7: return remembering(p, t, ball);
    default: return laying(p, t, ball);
  }
}

/// The shapes by how much each has a share. Between two of them the mass draws together into a drop, and opens again.
[[ stitchable ]] half4 work(float2 at, half4 now, float2 size, device const float *shares, int count, device const float *times, int, half4 mass, half4 deep, half4 point) {
  float2 p = float2(at.x / size.x * 2 - 1, 1 - at.y / size.y * 2) * 1.03;
  float2 d = 0; float3 ball = 0; float all = 0, most = 0;
  for (int i = 0; i < count; i++) {
    float share = shares[i]; if (share < 0.004) continue;
    float3 one = 0; d += min(shape(i, p, times[i], one), 1.2) * share; ball += one * share;
    all += share; most = max(most, share);
  }
  if (all <= 0) return 0;
  d /= all; ball /= all;
  float between = 1 - most / all, drawn = smoothstep(0.0, 0.5, between) * 0.8;
  d.x = mix(d.x, length(p - ball.xy * 0.35) - 0.6, drawn); d.y += 0.9 * drawn;
  float to_ball = length(p - ball.xy) - ball.z * (1 + 0.35 * between);
  // One pixel of the screen, at three to a point.
  float edge = 2.06 / size.x / 3;
  float body = saturate(0.5 - max(max(d.x, -d.y), 0.075 - to_ball) / edge), dot_ = saturate(0.5 - to_ball / edge);
  float shade = clamp(0.42 - p.y * 0.45 + p.x * 0.3, 0.0, 0.9);
  half4 ink = mix(mass, deep, half(step(grit(floor(at * 3)), shade) * 0.8));
  return mix(ink * half(body), point, half(dot_));
}
