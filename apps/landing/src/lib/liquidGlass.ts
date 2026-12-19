/**
 * Liquid Glass for the landing, in the Frutiger Aero palette.
 *
 * Adapted from Liquid Glass JS by Mehmet Bilir (dashersw), MIT licence:
 * https://github.com/dashersw/liquid-glass-js (see THIRD_PARTY_NOTICES.md).
 * As in the original, the page is captured once with html2canvas and each
 * glass element refracts that capture in its own WebGL canvas: shape-aware
 * refraction at the edge and rim, a soft ripple, corner boost and blur.
 *
 * Changes from the original:
 * - one TypeScript module, html2canvas-pro bundled from npm (no CDN, the CSP
 *   allows no third party) and no logging;
 * - texture coordinates are normalised, so the capture can be taken at a
 *   reduced scale that fits the GPU's texture limit;
 * - the fixed Aero sky is rebuilt in the shader (html2canvas cannot see a
 *   fixed pseudo-element), and a specular rim and white gloss are added;
 * - frames are drawn only when the page scrolls, resizes or is captured again.
 *
 * Without WebGL, with software WebGL or with `prefers-reduced-transparency`,
 * nothing happens and the element keeps its CSS glass.
 */
import html2canvas from 'html2canvas-pro';
import { useCallback, useRef } from 'react';
import { tokenRgb } from './theme';

export interface LiquidGlassOptions {
  /** Corner radius in CSS px; `'pill'` uses half the height. */
  radius: number | 'pill';
  /** Strength of the white Aero gloss, 0..1. */
  tint?: number;
}

const VERTEX = `
attribute vec2 a_position;
varying vec2 v_uv;
void main() {
  v_uv = vec2(a_position.x * 0.5 + 0.5, 0.5 - a_position.y * 0.5);
  gl_Position = vec4(a_position, 0.0, 1.0);
}`;

const FRAGMENT = `
precision mediump float;
uniform sampler2D u_page;
uniform vec2 u_size;        // glass element, CSS px
uniform vec2 u_origin;      // its top-left corner in page coordinates, CSS px
uniform vec2 u_pageSize;    // captured band, CSS px
uniform float u_bandTop;    // page y of the band's first row, CSS px
uniform vec2 u_viewport;    // viewport, CSS px
uniform float u_scrollY;
uniform float u_radius;
uniform float u_tint;
uniform vec3 u_skyTop;
uniform vec3 u_skyMid;
uniform vec3 u_skyBottom;
varying vec2 v_uv;

// Signed distance to a rounded rectangle (negative inside), as in the original.
float roundedRect(vec2 p, vec2 size, float radius) {
  vec2 toCorner = abs(p - size * 0.5) - (size * 0.5 - radius);
  return length(max(toCorner, 0.0)) + min(max(toCorner.x, toCorner.y), 0.0) - radius;
}

vec3 sky(float viewportY) {
  float t = clamp(viewportY / u_viewport.y, 0.0, 1.0);
  return t < 0.55 ? mix(u_skyTop, u_skyMid, t / 0.55) : mix(u_skyMid, u_skyBottom, (t - 0.55) / 0.45);
}

// The page as seen through the glass: the capture over the fixed sky.
vec3 page(vec2 pagePixel) {
  vec4 captured = texture2D(u_page, (pagePixel - vec2(0.0, u_bandTop)) / u_pageSize);
  // Outside the band (only during a fast fling) the sky stands in.
  captured *= step(0.0, pagePixel.y - u_bandTop) * step(pagePixel.y - u_bandTop, u_pageSize.y);
  return mix(sky(pagePixel.y - u_scrollY), captured.rgb, captured.a);
}

void main() {
  vec2 p = v_uv * u_size;
  float d = roundedRect(p, u_size, u_radius);
  float inside = 1.0 - smoothstep(-1.0, 0.5, d);
  float depth = max(-d, 0.0);

  // Shape-aware normal: away from the nearest straight edge or corner centre.
  vec2 h = u_size * 0.5 - u_radius;
  vec2 q = p - u_size * 0.5;
  vec2 normal = normalize(q - clamp(q, -h, h) + vec2(0.0001));

  // Refraction, as in Liquid Glass JS: strong at the rim, gentle at the edge,
  // a little extra in the corners and a ripple along the border.
  float edge = exp(-depth * 0.15) * 0.010;
  float rim = exp(-depth * 0.8) * 0.050;
  vec2 cornerDist = min(p, u_size - p);
  float corner = exp(-max(cornerDist.x, cornerDist.y) * 0.3) * 0.020;
  float ripple = sin(depth / min(u_size.x, u_size.y) * 25.0) * 0.1 * exp(-depth * 0.8);
  vec2 offset = (normal * (edge + rim + corner) + vec2(-normal.y, normal.x) * ripple * 0.06) * 360.0;

  vec2 pagePixel = u_origin + p - offset;

  // Soft blur, 9 × 9 taps on the reduced-resolution capture.
  vec3 color = vec3(0.0);
  float total = 0.0;
  for (float i = -4.0; i <= 4.0; i += 1.0) {
    for (float j = -4.0; j <= 4.0; j += 1.0) {
      float w = exp(-(i * i + j * j) / 8.0);
      color += page(pagePixel + vec2(i, j) * 2.2) * w;
      total += w;
    }
  }
  color /= total;

  // Aero gloss: white on the upper half, a touch of aqua at the bottom.
  float gloss = mix(1.0, 0.25, smoothstep(0.0, 0.55, v_uv.y));
  color = mix(color, vec3(1.0), u_tint * gloss);

  // Specular rim, brighter on the top edge where the light comes from.
  float rimLight = exp(-depth * 0.9) * (0.35 + 0.45 * max(-normal.y, 0.0));
  color = mix(color, vec3(1.0), clamp(rimLight, 0.0, 0.8));

  gl_FragColor = vec4(color * inside, inside);
}`;

type Glass = {
  element: HTMLElement;
  canvas: HTMLCanvasElement;
  gl: WebGLRenderingContext;
  uniforms: Record<string, WebGLUniformLocation | null>;
  texture: WebGLTexture;
  options: LiquidGlassOptions;
};

const glasses = new Set<Glass>();
let capture: HTMLCanvasElement | null = null;
let captureSize = { width: 1, height: 1 };
let bandTop = 0;
let capturing: Promise<void> | null = null;
let frame = 0;

let support: boolean | undefined;
/** Checked once; the probe context is released at once. */
export function liquidGlassSupported(): boolean {
  if (support !== undefined) return support;
  if (typeof window === 'undefined' || window.matchMedia('(prefers-reduced-transparency: reduce)').matches) return (support = false);
  const probe = document.createElement('canvas').getContext('webgl');
  // Software WebGL (no GPU, or a blocked driver): every capture would cost
  // seconds of main thread, so the CSS glass stays.
  const info = probe?.getExtension('WEBGL_debug_renderer_info');
  const renderer = info && probe ? String(probe.getParameter(info.UNMASKED_RENDERER_WEBGL)) : '';
  const software = /swiftshader|llvmpipe|software|basic render/i.test(renderer);
  probe?.getExtension('WEBGL_lose_context')?.loseContext();
  return (support = Boolean(probe) && !software);
}

/** Elements waiting for glass: their WebGL context is created with the first capture. */
const waiting = new Map<HTMLElement, LiquidGlassOptions>();

function compile(gl: WebGLRenderingContext, type: number, source: string) {
  const shader = gl.createShader(type);
  if (!shader) throw new Error('liquid glass: no shader');
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(`liquid glass: ${gl.getShaderInfoLog(shader) ?? 'compile error'}`);
  return shader;
}

function create(element: HTMLElement, options: LiquidGlassOptions): Glass | null {
  const canvas = document.createElement('canvas');
  canvas.setAttribute('aria-hidden', 'true');
  canvas.className = 'liquid-glass-canvas';
  const gl = canvas.getContext('webgl', { premultipliedAlpha: true, antialias: false });
  if (!gl) return null;
  const program = gl.createProgram();
  if (!program) return null;
  gl.attachShader(program, compile(gl, gl.VERTEX_SHADER, VERTEX));
  gl.attachShader(program, compile(gl, gl.FRAGMENT_SHADER, FRAGMENT));
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(`liquid glass: ${gl.getProgramInfoLog(program) ?? 'link error'}`);
  gl.useProgram(program);
  const buffer = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const position = gl.getAttribLocation(program, 'a_position');
  gl.enableVertexAttribArray(position);
  gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);
  const texture = gl.createTexture();
  if (!texture) return null;
  gl.bindTexture(gl.TEXTURE_2D, texture);
  for (const [key, value] of [
    [gl.TEXTURE_MIN_FILTER, gl.LINEAR],
    [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
    [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE],
    [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE],
  ] as const) {
    gl.texParameteri(gl.TEXTURE_2D, key, value);
  }
  const names = ['u_size', 'u_origin', 'u_pageSize', 'u_bandTop', 'u_viewport', 'u_scrollY', 'u_radius', 'u_tint', 'u_skyTop', 'u_skyMid', 'u_skyBottom'];
  const uniforms = Object.fromEntries(names.map((name) => [name, gl.getUniformLocation(program, name)]));
  // Marked as glass now (kept out of the capture); the CSS glass gives way
  // only once a capture is on the GPU (`ready`).
  element.dataset['liquidGlass'] = 'pending';
  element.prepend(canvas);
  return { element, canvas, gl, uniforms, texture, options };
}

function upload(glass: Glass) {
  if (!capture) return;
  const { gl } = glass;
  gl.bindTexture(gl.TEXTURE_2D, glass.texture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, capture);
  glass.element.dataset['liquidGlass'] = 'on';
}

function draw(glass: Glass) {
  const { gl, canvas, element, uniforms: u, options } = glass;
  const rect = element.getBoundingClientRect();
  const ratio = Math.min(window.devicePixelRatio || 1, 2);
  const width = Math.max(1, Math.round(rect.width * ratio));
  const height = Math.max(1, Math.round(rect.height * ratio));
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width;
    canvas.height = height;
  }
  gl.viewport(0, 0, width, height);
  const radius = options.radius === 'pill' ? rect.height / 2 : options.radius;
  gl.uniform2f(u['u_size'] ?? null, rect.width, rect.height);
  gl.uniform2f(u['u_origin'] ?? null, rect.left + window.scrollX, rect.top + window.scrollY);
  gl.uniform2f(u['u_pageSize'] ?? null, captureSize.width, captureSize.height);
  gl.uniform1f(u['u_bandTop'] ?? null, bandTop);
  gl.uniform2f(u['u_viewport'] ?? null, window.innerWidth, window.innerHeight);
  gl.uniform1f(u['u_scrollY'] ?? null, window.scrollY);
  gl.uniform1f(u['u_radius'] ?? null, Math.min(radius, rect.height / 2, rect.width / 2));
  gl.uniform1f(u['u_tint'] ?? null, options.tint ?? 0.22);
  gl.uniform3f(u['u_skyTop'] ?? null, ...tokenRgb('--sky-top'));
  gl.uniform3f(u['u_skyMid'] ?? null, ...tokenRgb('--sky-mid'));
  gl.uniform3f(u['u_skyBottom'] ?? null, ...tokenRgb('--sky-bottom'));
  gl.clearColor(0, 0, 0, 0);
  gl.clear(gl.COLOR_BUFFER_BIT);
  gl.drawArrays(gl.TRIANGLES, 0, 3);
}

function schedule() {
  if (frame) return;
  frame = requestAnimationFrame(() => {
    frame = 0;
    for (const glass of glasses) draw(glass);
  });
}

/** Captures the page (without the glass itself) and refreshes every glass. */
export function recaptureLiquidGlass(): Promise<void> {
  if (capturing) return capturing;
  if (!liquidGlassSupported()) {
    // Software WebGL or none: give up for good and keep the CSS glass.
    for (const element of waiting.keys()) delete element.dataset['liquidGlass'];
    waiting.clear();
    return Promise.resolve();
  }
  // Only a band of three screens around the visible one: painting the whole
  // page would block the main thread for too long.
  const page = document.documentElement;
  const width = page.scrollWidth;
  const top = Math.max(0, window.scrollY - window.innerHeight);
  const height = Math.min(page.scrollHeight - top, window.innerHeight * 3);
  const scale = 0.35;
  capturing = html2canvas(document.body, {
    scale,
    backgroundColor: null,
    logging: false,
    useCORS: false,
    x: 0,
    y: top,
    width,
    height,
    windowWidth: width,
    windowHeight: window.innerHeight,
    ignoreElements: (node) => node instanceof HTMLElement && (node.dataset['liquidGlass'] !== undefined || node.tagName === 'CANVAS'),
    // The fixed sky is rebuilt by the shader.
    onclone: (clone) => {
      clone.documentElement.classList.add('liquid-glass-capture');
      // Sections outside the band become empty boxes of the same height: the
      // layout does not move, and html2canvas skips their styles and paint.
      const originals = document.querySelectorAll<HTMLElement>('main > section, footer');
      const copies = clone.querySelectorAll<HTMLElement>('main > section, footer');
      originals.forEach((section, index) => {
        const copy = copies[index];
        const rect = section.getBoundingClientRect();
        const pageTop = rect.top + window.scrollY;
        if (!copy || (pageTop < top + height && pageTop + rect.height > top)) return;
        copy.replaceChildren();
        copy.style.height = `${rect.height}px`;
      });
    },
  })
    .then((canvas) => {
      capture = canvas;
      captureSize = { width, height };
      bandTop = top;
      for (const [element, options] of waiting) {
        waiting.delete(element);
        let glass: Glass | null = null;
        try {
          glass = create(element, options);
        } catch {
          glass = null;
        }
        if (glass) glasses.add(glass);
      }
      for (const glass of glasses) upload(glass);
      schedule();
    })
    .catch(() => {
      // Keep the CSS glass: the page works the same without the effect.
    })
    .finally(() => {
      capturing = null;
    });
  return capturing;
}

let listening = false;
let recaptureTimer = 0;
let wanted = false;
/**
 * The capture is expensive (seconds on a slow phone): it never runs while the
 * page loads. It waits for the first scroll, then for an idle moment.
 */
const recaptureSoon = () => {
  if (!wanted && !capture) return;
  window.clearTimeout(recaptureTimer);
  recaptureTimer = window.setTimeout(() => {
    const run = () => void recaptureLiquidGlass();
    if ('requestIdleCallback' in window) window.requestIdleCallback(run, { timeout: 2000 });
    else run();
  }, 900);
};
/**
 * Every scroll pushes the capture back, so it runs once the page rests: the
 * first time, and whenever the visible screen nears the edge of the band.
 */
const scrolled = () => {
  wanted = true;
  const margin = window.innerHeight * 0.5;
  const outside = window.scrollY < bandTop + margin || window.scrollY + window.innerHeight > bandTop + captureSize.height - margin;
  if (!capture || (outside && bandTop + captureSize.height < document.documentElement.scrollHeight) || (outside && bandTop > 0)) recaptureSoon();
};

function listen() {
  if (listening) return;
  listening = true;
  window.addEventListener('scroll', schedule, { passive: true });
  window.addEventListener('scroll', scrolled, { passive: true });
  window.addEventListener('resize', () => {
    schedule();
    recaptureSoon();
  });
  // Theme switch: new colours on the page and in the sky.
  new MutationObserver(() => {
    schedule();
    recaptureSoon();
  }).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
}

/** Turns `element` into Liquid Glass. Returns the cleanup. */
export function attachLiquidGlass(element: HTMLElement, options: LiquidGlassOptions): () => void {
  // No WebGL here: probing the GPU can take seconds on a machine without one,
  // so it waits for the first capture, after the page has rested.
  if (support === false || (typeof window !== 'undefined' && window.matchMedia('(prefers-reduced-transparency: reduce)').matches)) return () => {};
  // Kept out of any capture from now on; CSS glass until the WebGL one is ready.
  element.dataset['liquidGlass'] = 'pending';
  waiting.set(element, options);
  listen();
  if (capture) recaptureSoon();
  return () => {
    waiting.delete(element);
    for (const glass of glasses) {
      if (glass.element !== element) continue;
      glasses.delete(glass);
      glass.canvas.remove();
      glass.gl.getExtension('WEBGL_lose_context')?.loseContext();
    }
    delete element.dataset['liquidGlass'];
  };
}

/** React: `ref={useLiquidGlass({ radius: 'pill' })}`. */
export function useLiquidGlass(options: LiquidGlassOptions) {
  const cleanup = useRef<(() => void) | null>(null);
  const { radius, tint } = options;
  return useCallback(
    (element: HTMLElement | null) => {
      cleanup.current?.();
      cleanup.current = element ? attachLiquidGlass(element, { radius, ...(tint === undefined ? {} : { tint }) }) : null;
    },
    [radius, tint],
  );
}
