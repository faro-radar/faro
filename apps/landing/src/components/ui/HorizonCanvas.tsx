import { useReducedMotion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import shaderSource from '@mobile/shaders/horizon_radar.frag?raw';
import { tokenRgb, useTheme } from '../../lib/theme';
import type { HorizonStatus } from '../../lib/types';

/**
 * The fragment shader is the app's own file. Only the Flutter header changes:
 * GLSL ES 3.00 for WebGL2 and `FlutterFragCoord()` in logical pixels with the
 * origin at the top left.
 */
const FRAGMENT = `#version 300 es
precision highp float;
uniform vec2 uView; // logical height, device pixel ratio
vec4 FlutterFragCoord() {
  return vec4(gl_FragCoord.x / uView.y, uView.x - gl_FragCoord.y / uView.y, 0.0, 1.0);
}
${shaderSource
  .replace(/^#version.*$/m, '')
  .replace(/^#include.*$/m, '')
  .replace(/^precision mediump float;$/m, '')}`;

const VERTEX = `#version 300 es
in vec2 position;
void main() { gl_Position = vec4(position, 0.0, 1.0); }`;

/** Same arc as the shader and as HorizonGeometry in Dart. */
const peakY = (c: number) => 0.6 + 0.2 * c;
const arcRadius = (c: number) => 1.55 + (9 - 1.55) * c * c;

export function nodePosition(width: number, height: number, collapse: number, t: number, lane: number) {
  const x = 0.07 + Math.min(Math.max(t, 0), 1) * 0.86;
  const qx = ((x - 0.5) * width) / Math.max(height, 1);
  const r = arcRadius(collapse);
  const y = peakY(collapse) + r - Math.sqrt(Math.max(r * r - qx * qx, 0));
  return { x: x * width, y: (y - lane * 0.22 * (1 - collapse)) * height - 2 };
}

export const toneToken: Record<HorizonStatus, string> = {
  expired: '--status-urgent',
  urgent: '--status-urgent',
  action_window: '--status-action-window',
  approaching: '--status-approaching',
  calm: '--status-calm',
  resolved: '--text-muted',
};

const BEAM_SPEED = 0.42; // rad/s, as in the shader

/**
 * Keeps slow GPUs (and software rendering) responsive: when frames take too
 * long the canvas first loses resolution, then frame rate. Never below 0.6:
 * under that the horizon line starts to look like a staircase.
 */
const SLOW_FRAME_MS = 26;
const QUALITY_STEPS = [1, 0.78, 0.6] as const;
const TAU = Math.PI * 2;

interface Props {
  tone: HorizonStatus;
  /** Read on every frame, so scrolling never re-renders React. */
  collapse?: () => number;
  /** The beam follows the pointer over the parent element. */
  trackPointer?: boolean;
  maxPixelRatio?: number;
  className?: string;
}

function compile(gl: WebGL2RenderingContext, type: number, source: string): WebGLShader {
  const shader = gl.createShader(type);
  if (!shader) throw new Error('WebGL shader allocation failed');
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
    throw new Error(`horizon_radar.frag: ${gl.getShaderInfoLog(shader) ?? 'compile error'}`);
  }
  return shader;
}

export function HorizonCanvas({ tone, collapse, trackPointer = false, maxPixelRatio = 1.5, className = 'h-full w-full' }: Props) {
  const ref = useRef<HTMLCanvasElement>(null);
  const reduceMotion = useReducedMotion() ?? false;
  const { theme } = useTheme();
  const [supported, setSupported] = useState(true);
  const readCollapse = useRef(collapse);
  readCollapse.current = collapse;

  useEffect(() => {
    const canvas = ref.current;
    if (!canvas) return;
    const gl = canvas.getContext('webgl2', { antialias: false, alpha: true, premultipliedAlpha: true, powerPreference: 'low-power' });
    if (!gl) {
      setSupported(false);
      return;
    }
    const program = gl.createProgram();
    gl.attachShader(program, compile(gl, gl.VERTEX_SHADER, VERTEX));
    gl.attachShader(program, compile(gl, gl.FRAGMENT_SHADER, FRAGMENT));
    gl.linkProgram(program);
    gl.useProgram(program);
    const buffer = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const position = gl.getAttribLocation(program, 'position');
    gl.enableVertexAttribArray(position);
    gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);
    const uniform = (name: string) => gl.getUniformLocation(program, name);
    const u = {
      view: uniform('uView'),
      size: uniform('uSize'),
      time: uniform('uTime'),
      collapse: uniform('uCollapse'),
      tone: uniform('uTone'),
      beacon: uniform('uBeacon'),
      background: uniform('uBackground'),
      motion: uniform('uMotion'),
    };
    gl.uniform4f(u.tone, ...tokenRgb(toneToken[tone]), 1);
    gl.uniform4f(u.beacon, ...tokenRgb('--beacon'), 1);
    // Ground tint of the hill, as in the app (horizon_radar.dart).
    gl.uniform4f(u.background, ...tokenRgb('--ground'), 1);
    // Software WebGL (no GPU): a full-screen shader at 60 fps would take the
    // whole CPU and slow the rest of the page, so the horizon is drawn once,
    // still, and only redrawn when its size changes.
    const info = gl.getExtension('WEBGL_debug_renderer_info');
    const software = /swiftshader|llvmpipe|software|basic render/i.test(info ? String(gl.getParameter(info.UNMASKED_RENDERER_WEBGL)) : '');
    const still = reduceMotion || software;
    gl.uniform1f(u.motion, still ? 0 : 1);

    let width = 0;
    let height = 0;
    let frame = 0;
    let visible = true;
    let last = performance.now();
    let time = 4.4; // the beam starts in the sky, sweeping right
    let quality = 0;
    let average = 16;
    let sinceChange = 0;
    let skip = 0;
    let pointer: { x: number; y: number } | null = null;

    const resize = () => {
      const ratio = Math.min(window.devicePixelRatio || 1, maxPixelRatio) * (QUALITY_STEPS[quality] ?? 1);
      width = canvas.clientWidth;
      height = canvas.clientHeight;
      canvas.width = Math.max(1, Math.round(width * ratio));
      canvas.height = Math.max(1, Math.round(height * ratio));
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.uniform2f(u.view, height, ratio);
      gl.uniform2f(u.size, width, height);
    };

    const draw = () => {
      const c = Math.min(Math.max(readCollapse.current?.() ?? 0, 0), 1);
      gl.uniform1f(u.time, time);
      gl.uniform1f(u.collapse, c);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      return c;
    };

    const tick = (now: number) => {
      const elapsed = now - last;
      const dt = Math.min(elapsed / 1000, 0.05);
      last = now;
      average += (Math.min(elapsed, 200) - average) * 0.12;
      sinceChange += 1;
      const crawling = average > SLOW_FRAME_MS * 3;
      if (average > SLOW_FRAME_MS && sinceChange > (crawling ? 2 : 12) && quality < QUALITY_STEPS.length - 1) {
        quality = crawling ? QUALITY_STEPS.length - 1 : quality + 1;
        sinceChange = 0;
        resize();
      }
      // Last resort: one frame out of four.
      const struggling = quality === QUALITY_STEPS.length - 1 && average > SLOW_FRAME_MS;
      skip = struggling ? (skip + 1) % 4 : 0;
      const c = skip === 0 ? draw() : Math.min(Math.max(readCollapse.current?.() ?? 0, 0), 1);
      if (pointer && height > 0) {
        // Turn the lighthouse towards the pointer along the shortest arc.
        const beaconY = (peakY(c) - 0.015) * height;
        const wanted = Math.atan2(pointer.y - beaconY, pointer.x - width / 2);
        const current = time * BEAM_SPEED;
        const delta = ((((wanted - current + Math.PI) % TAU) + TAU) % TAU) - Math.PI;
        time += (delta * Math.min(1, dt * 5)) / BEAM_SPEED;
      } else {
        time += dt;
      }
      if (visible) frame = requestAnimationFrame(tick);
    };

    const start = () => {
      cancelAnimationFrame(frame);
      if (still) {
        draw();
        return;
      }
      last = performance.now();
      frame = requestAnimationFrame(tick);
    };

    const observer = new ResizeObserver(() => {
      resize();
      draw();
    });
    observer.observe(canvas);
    // Off-screen canvases cost nothing.
    const intersection = new IntersectionObserver(([entry]) => {
      visible = entry?.isIntersecting ?? false;
      if (visible) start();
      else cancelAnimationFrame(frame);
    });
    intersection.observe(canvas);

    const host = canvas.parentElement;
    const move = (event: PointerEvent) => {
      if (event.pointerType === 'touch') return;
      const box = canvas.getBoundingClientRect();
      pointer = { x: event.clientX - box.left, y: event.clientY - box.top };
    };
    const leave = () => {
      pointer = null;
    };
    if (trackPointer && !still && host) {
      host.addEventListener('pointermove', move, { passive: true });
      host.addEventListener('pointerleave', leave);
    }
    resize();
    start();
    return () => {
      cancelAnimationFrame(frame);
      observer.disconnect();
      intersection.disconnect();
      host?.removeEventListener('pointermove', move);
      host?.removeEventListener('pointerleave', leave);
      gl.deleteProgram(program);
      gl.deleteBuffer(buffer);
    };
  }, [tone, theme, reduceMotion, trackPointer, maxPixelRatio]);

  return supported ? (
    <canvas ref={ref} aria-hidden="true" className={`block ${className}`} />
  ) : (
    // Same horizon without a GPU: a static gradient.
    <div
      aria-hidden="true"
      className={className}
      style={{
        background: `radial-gradient(120% 70% at 50% 118%, color-mix(in srgb, var(--ground) 58%, transparent) 62%, color-mix(in srgb, var(${toneToken[tone]}) 55%, white) 62.6%, transparent 64%)`,
      }}
    />
  );
}
