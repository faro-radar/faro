// FARO — Receipt scanner reticle.
// Four breathing magnetic corner brackets, a dimmed surround and a laser line
// with a beacon-gold gradient trail moving in a smooth sinusoid (2.2 s).
// Corners are drawn with a single folded distance field (no branches).
#version 460 core
#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;
uniform float uTime;      // seconds
uniform vec4 uGold;       // laser color (rgb)
uniform vec4 uFrame;      // bracket color (rgb)
uniform float uMotion;    // 1 full motion, 0 reduced

out vec4 fragColor;

const float TAU = 6.28318530;

float segment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 center = uSize * 0.5;

    // Reticle: portrait receipt window, breathing by ±1.2% of the short side.
    float shortSide = min(uSize.x, uSize.y);
    float breath = sin(uTime * 2.4) * 0.012 * shortSide * uMotion;
    vec2 halfSize = vec2(uSize.x * 0.38, uSize.y * 0.34) + breath;

    // Folded coordinates: one bracket covers the four corners.
    vec2 q = abs(frag - center);
    float arm = shortSide * 0.11;
    float d = min(
        segment(q, vec2(halfSize.x - arm, halfSize.y), vec2(halfSize.x, halfSize.y)),
        segment(q, vec2(halfSize.x, halfSize.y - arm), vec2(halfSize.x, halfSize.y))
    );
    float bracket = 1.0 - smoothstep(1.6, 3.2, d);

    // Dim outside the reticle (soft edge).
    vec2 outside = q - halfSize;
    float outsideMask = smoothstep(-1.0, 1.0, max(outside.x, outside.y));
    float dimAlpha = outsideMask * 0.46;

    // Laser: sinusoidal sweep between top and bottom of the window.
    float phase = uTime * TAU / 2.2;
    float travel = mix(0.5, 0.5 + 0.5 * sin(phase), uMotion);
    float laserY = center.y - halfSize.y + travel * (2.0 * halfSize.y);
    float direction = mix(1.0, cos(phase), uMotion); // + moving down, - moving up
    float dy = frag.y - laserY;
    float inside = 1.0 - smoothstep(halfSize.x - 2.0, halfSize.x, q.x);
    float line = exp(-abs(dy) * 0.55) * inside;
    // Trail lives behind the movement direction.
    float behind = clamp(-dy * sign(direction + 0.0001), 0.0, halfSize.y);
    float trail = exp(-behind / (shortSide * 0.12)) * step(0.0, -dy * sign(direction + 0.0001)) * 0.35 * inside;
    float laserAlpha = clamp(line + trail * abs(direction), 0.0, 1.0) * (1.0 - outsideMask);

    // Compose premultiplied layers: dim → laser → brackets.
    vec4 color = vec4(0.0, 0.0, 0.0, dimAlpha);
    color = color * (1.0 - laserAlpha) + vec4(uGold.rgb * laserAlpha, laserAlpha);
    color = color * (1.0 - bracket) + vec4(uFrame.rgb * bracket, bracket);
    fragColor = color;
}
