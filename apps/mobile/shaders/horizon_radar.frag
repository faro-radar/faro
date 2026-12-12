// FARO — Living Horizon Radar.
// Luminous horizon arc, radial beacon glow tinted by the horizon status,
// a soft rotating lighthouse beam (max opacity 0.14) and a continuous
// arc → flat-bar compression driven by `uCollapse` (0..1, from scroll).
// Branch-free: only mix / smoothstep / clamp / exp.
#version 460 core
#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;        // logical size in px
uniform float uTime;       // seconds
uniform float uCollapse;   // 0 = full arc, 1 = compact horizon bar
uniform vec4 uTone;        // status color (rgb) + intensity (a)
uniform vec4 uBeacon;      // beacon gold (rgb) + intensity (a)
uniform vec4 uBackground;  // background (rgb)
uniform float uMotion;     // 1 = full motion, 0 = reduced motion (static beam)

out vec4 fragColor;

const float PI = 3.14159265;
const float TAU = 6.28318530;

// Arc geometry, mirrored by HorizonGeometry in Dart (node placement).
float peakY(float collapse) { return mix(0.60, 0.80, collapse); }
float arcRadius(float collapse) { return mix(1.55, 9.0, collapse * collapse); }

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

    vec3 color = uBackground.rgb;

    // Ground: a whisper darker below the horizon.
    float ground = smoothstep(0.0, 0.05, -d);
    color = mix(color, color * 0.86, ground * 0.6);

    // Atmosphere: status-tinted haze rising from the horizon.
    float haze = exp(-max(d, 0.0) * 5.5) * smoothstep(-0.01, 0.004, d);
    color = mix(color, uTone.rgb, haze * 0.20 * uTone.a * energy);

    // Rotating lighthouse beam from the beacon (opacity capped at 0.14).
    vec2 beacon = vec2(0.0, py - 0.015);
    vec2 toPixel = q - beacon;
    float angle = atan(toPixel.y, toPixel.x);
    float sweep = mix(-0.62 * PI, uTime * 0.42, uMotion);
    float delta = abs(mod(angle - sweep + PI, TAU) - PI);
    float beam = smoothstep(0.34, 0.0, delta) * exp(-length(toPixel) * 1.25);
    beam *= smoothstep(-0.004, 0.03, d);
    color = mix(color, uBeacon.rgb, clamp(beam * 0.14 * energy * uBeacon.a, 0.0, 0.14));

    // Beacon glow (gold core, tone halo).
    float r = length(toPixel);
    float halo = exp(-r * mix(7.5, 14.0, c)) * breath;
    float core = exp(-r * 38.0) * breath;
    color = mix(color, uTone.rgb, clamp(halo * 0.42 * uTone.a, 0.0, 1.0));
    color = mix(color, uBeacon.rgb, clamp(core * 0.85 * uBeacon.a, 0.0, 1.0));

    // The horizon line itself: crisp 1.5 px stroke + soft glow, gold at the
    // beacon fading to the status tone towards the edges.
    float stroke = 1.0 - smoothstep(0.5 * px, 2.0 * px, abs(d));
    float glow = exp(-abs(d) * mix(26.0, 60.0, c)) * 0.55;
    float centerWeight = exp(-abs(q.x) * 2.2);
    vec3 lineColor = mix(uTone.rgb, uBeacon.rgb, centerWeight);
    color = mix(color, lineColor, clamp(glow * energy + stroke * 0.95, 0.0, 1.0));

    // The ground dissolves into the page: no seam under the expanded header.
    float dissolve = smoothstep(0.70, 1.0, p.y) * (1.0 - smoothstep(0.5, 1.0, c));
    color = mix(color, uBackground.rgb, dissolve);

    // Edge vignette keeps the header calm and editorial.
    float vignette = smoothstep(1.25, 0.35, length(vec2(q.x / max(aspect, 0.0001), p.y - 0.5) * vec2(1.6, 1.0)));
    color = mix(uBackground.rgb, color, mix(0.82, 1.0, vignette));

    fragColor = vec4(color, 1.0);
}
