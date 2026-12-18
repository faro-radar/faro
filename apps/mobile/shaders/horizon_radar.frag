// FARO — Living Horizon Radar, Frutiger Aero.
// A glossy horizon arc over a soft green (day) or teal (night) hill, a radial
// beacon glow tinted by the horizon status, a soft rotating lighthouse beam
// (max opacity 0.14) and a continuous arc → flat-bar compression driven by
// `uCollapse` (0..1, from scroll). The output is premultiplied and mostly
// transparent, so the sky painted behind the page shows through.
// Branch-free: only mix / smoothstep / clamp / exp.
#version 460 core
#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;        // logical size in px
uniform float uTime;       // seconds
uniform float uCollapse;   // 0 = full arc, 1 = compact horizon bar
uniform vec4 uTone;        // status color (rgb) + intensity (a)
uniform vec4 uBeacon;      // beacon aqua (rgb) + intensity (a)
uniform vec4 uBackground;  // ground tint below the horizon (rgb)
uniform float uMotion;     // 1 = full motion, 0 = reduced motion (static beam)

out vec4 fragColor;

const float PI = 3.14159265;
const float TAU = 6.28318530;

// Arc geometry, mirrored by HorizonGeometry in Dart (node placement).
float peakY(float collapse) { return mix(0.60, 0.80, collapse); }
float arcRadius(float collapse) { return mix(1.55, 9.0, collapse * collapse); }

// Paints `c` with coverage `a` over the premultiplied colour `acc`.
vec4 over(vec4 acc, vec3 c, float a) { return vec4(c * a, a) + acc * (1.0 - a); }

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 p = frag / uSize;
    float aspect = uSize.x / max(uSize.y, 1.0);
    vec2 q = vec2((p.x - 0.5) * aspect, p.y);

    float c = clamp(uCollapse, 0.0, 1.0);
    float py = peakY(c);
    float radius = arcRadius(c);
    vec2 center = vec2(0.0, py + radius);
    // Signed distance to the arc: > 0 above (sky), < 0 below (ground).
    float d = length(q - center) - radius;

    float px = 1.0 / max(uSize.y, 1.0);
    float energy = mix(1.0, 0.45, c);

    // Breathing (5.2 s) — frozen to a steady value when motion is reduced.
    float breath = mix(1.0, 0.78 + 0.22 * sin(uTime * TAU / 5.2), uMotion);

    vec4 acc = vec4(0.0);

    // Ground: a soft hill below the horizon, brighter at its crest.
    float ground = smoothstep(0.0, 0.05, -d);
    float crest = exp(-max(-d, 0.0) * 9.0);
    acc = over(acc, mix(uBackground.rgb, vec3(1.0), crest * 0.25), ground * 0.58);

    // Atmosphere: status-tinted haze rising from the horizon.
    float haze = exp(-max(d, 0.0) * 5.5) * smoothstep(-0.01, 0.004, d);
    acc = over(acc, uTone.rgb, clamp(haze * 0.14 * uTone.a * energy, 0.0, 1.0));

    // Rotating lighthouse beam from the beacon (opacity capped at 0.14).
    vec2 beacon = vec2(0.0, py - 0.015);
    vec2 toPixel = q - beacon;
    float angle = atan(toPixel.y, toPixel.x);
    float sweep = mix(-0.62 * PI, uTime * 0.42, uMotion);
    float delta = abs(mod(angle - sweep + PI, TAU) - PI);
    float beam = smoothstep(0.34, 0.0, delta) * exp(-length(toPixel) * 1.25);
    beam *= smoothstep(-0.004, 0.03, d);
    acc = over(acc, mix(uBeacon.rgb, vec3(1.0), 0.35), clamp(beam * 0.14 * energy * uBeacon.a, 0.0, 0.14));

    // Beacon glow: tone halo and a pearly aqua core.
    float r = length(toPixel);
    float halo = exp(-r * mix(7.5, 14.0, c)) * breath;
    float core = exp(-r * 38.0) * breath;
    acc = over(acc, uTone.rgb, clamp(halo * 0.42 * uTone.a, 0.0, 1.0));
    acc = over(acc, mix(uBeacon.rgb, vec3(1.0), 0.4), clamp(core * 0.9 * uBeacon.a, 0.0, 1.0));

    // The horizon line: crisp 1.5 px stroke with a white specular centre and a
    // soft glow, aqua at the beacon fading to the status tone at the edges.
    float stroke = 1.0 - smoothstep(0.5 * px, 2.0 * px, abs(d));
    float glow = exp(-abs(d) * mix(26.0, 60.0, c)) * 0.55;
    float centerWeight = exp(-abs(q.x) * 2.2);
    vec3 lineColor = mix(uTone.rgb, uBeacon.rgb, centerWeight);
    acc = over(acc, lineColor, clamp(glow * energy, 0.0, 1.0));
    acc = over(acc, mix(lineColor, vec3(1.0), 0.45), clamp(stroke * 0.95, 0.0, 1.0));

    // The hill dissolves into the page and the edges stay calm.
    float dissolve = smoothstep(0.70, 1.0, p.y) * (1.0 - smoothstep(0.5, 1.0, c));
    float vignette = smoothstep(1.25, 0.35, length(vec2(q.x / max(aspect, 0.0001), p.y - 0.5) * vec2(1.6, 1.0)));
    acc *= (1.0 - dissolve) * mix(0.82, 1.0, vignette);

    fragColor = acc;
}
