// FARO — Savings ripple.
// Two concentric gold / emerald waves with cubic attenuation and a sprinkle
// of elegant micro-sparkles, played once when the user records a saving.
// Output is premultiplied; the overlay ignores pointer events in Dart.
#version 460 core
#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;
uniform float uProgress;  // 0..1
uniform vec2 uOrigin;     // px
uniform vec4 uGold;
uniform vec4 uEmerald;

out vec4 fragColor;

float hash(vec2 v) {
    return fract(sin(dot(v, vec2(127.1, 311.7))) * 43758.5453);
}

float easeOutCubic(float t) {
    float u = 1.0 - clamp(t, 0.0, 1.0);
    return 1.0 - u * u * u;
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    float maxDim = max(uSize.x, uSize.y);
    float r = length(frag - uOrigin) / maxDim;
    float t = clamp(uProgress, 0.0, 1.0);
    float fade = (1.0 - t) * (1.0 - t) * (1.0 - t);

    float r1 = easeOutCubic(t) * 1.05;
    float r2 = easeOutCubic(clamp(t * 1.3 - 0.18, 0.0, 1.0)) * 0.82;
    float w1 = 0.022 + 0.03 * t;
    float w2 = 0.016 + 0.024 * t;
    float ring1 = exp(-((r - r1) * (r - r1)) / (w1 * w1)) * fade;
    float ring2 = exp(-((r - r2) * (r - r2)) / (w2 * w2)) * fade * 0.85;

    // Sparkles: one candidate per 22 px cell, only inside the first wave.
    vec2 cell = floor(frag / 22.0);
    float h = hash(cell);
    vec2 spot = (cell + vec2(hash(cell + 3.1), hash(cell + 7.7))) * 22.0;
    float twinkle = 0.5 + 0.5 * sin(t * 26.0 + h * 6.2831);
    float sparkle = smoothstep(2.4, 0.0, length(frag - spot)) * step(0.92, h) * twinkle;
    sparkle *= smoothstep(r1 + 0.02, r1 - 0.12, r) * fade * 1.4;

    vec3 sparkleColor = mix(uGold.rgb, vec3(1.0), 0.6);
    vec3 premultiplied = uGold.rgb * ring1 * 0.75 + uEmerald.rgb * ring2 * 0.6 + sparkleColor * sparkle;
    float alpha = clamp(ring1 * 0.75 + ring2 * 0.6 + sparkle, 0.0, 1.0);
    fragColor = vec4(min(premultiplied, vec3(alpha)), alpha);
}
