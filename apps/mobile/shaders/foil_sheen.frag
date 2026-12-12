// FARO — Specular anodized foil sheen for Pass / Document cards.
// A thin diagonal specular band driven by scroll offset or horizontal drag
// (`uTilt`), with faint brushed-metal striations. Alpha is capped by
// `uMaxAlpha` (0.09 dark / 0.18 light). Output is premultiplied.
#version 460 core
#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;
uniform float uTilt;      // -1..1
uniform float uMaxAlpha;  // 0.09 (dark) / 0.18 (light)
uniform vec4 uTint;       // sheen tint (rgb)

out vec4 fragColor;

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 p = frag / uSize;
    float aspect = uSize.x / max(uSize.y, 1.0);

    // Diagonal coordinate (≈ 32°), corrected for the card aspect ratio.
    float s = p.x + p.y * 0.62 / max(aspect, 0.0001);
    float centerLine = 0.62 + clamp(uTilt, -1.0, 1.0) * 0.72;
    float offset = s - centerLine;

    float band = exp(-(offset * offset) / (2.0 * 0.11 * 0.11));
    float core = exp(-(offset * offset) / (2.0 * 0.022 * 0.022));
    float secondary = exp(-((offset + 0.34) * (offset + 0.34)) / (2.0 * 0.05 * 0.05)) * 0.35;

    // Brushed striations, very subtle.
    float striation = 0.5 + 0.5 * sin(frag.y * 0.85 + frag.x * 0.06);
    float texture = mix(0.82, 1.0, striation);

    float alpha = clamp((band * 0.55 + core * 0.9 + secondary) * texture, 0.0, 1.0) * uMaxAlpha;
    fragColor = vec4(uTint.rgb * alpha, alpha);
}
