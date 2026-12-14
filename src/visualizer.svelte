<script>
  import { onMount, onDestroy } from 'svelte';

  /**
   * Expected node shape:
   * { id: string, x: number, y: number, radius: number, color: [r, g, b], energy: number }
   */
  let {
    nodes = [],
    edges = [],
    fluidViscosity = 0.35,
    fluidTurbulence = 1.4,
    chromaticAbberation = 0.012,
    pulseDecay = 0.94
  } = $props();

  let canvas;
  let gl;
  let rafId;
  let startTime = performance.now();

  // Internal simulation state for smooth commit bursts
  let globalPulseEnergy = $state(0.0);
  let pointer = { x: 0.5, y: 0.5, active: 0.0 };

  // WebGL handles
  let fbo, sceneTex, depthBuf;
  let nodeProgram, postProgram;
  let quadVao, nodeVao, nodeInstanceBuffer;
  const MAX_NODES = 8192;
  const instanceData = new Float32Array(MAX_NODES * 7); // x, y, radius, r, g, b, energy

  // --- SHADERS ---

  const NODE_VS = `#version 300 es
    precision highp float;

    layout(location = 0) in vec2 a_quad;
    layout(location = 1) in vec2 i_pos;
    layout(location = 2) in float i_radius;
    layout(location = 3) in vec3 i_color;
    layout(location = 4) in float i_energy;

    uniform vec2 u_resolution;
    uniform float u_time;

    out vec2 v_uv;
    out vec3 v_color;
    out float v_energy;

    void main() {
      v_uv = a_quad;
      v_color = i_color;
      v_energy = i_energy;

      float pulseScale = 1.0 + i_energy * 0.45 * sin(u_time * 8.0 + i_pos.x * 10.0);
      vec2 worldPos = i_pos + a_quad * i_radius * pulseScale;

      // Aspect-correct NDC mapping
      float aspect = u_resolution.x / max(u_resolution.y, 1.0);
      vec2 ndc = vec2(worldPos.x / aspect, worldPos.y);
      gl_Position = vec4(ndc, 0.0, 1.0);
    }
  `;

  const NODE_FS = `#version 300 es
    precision highp float;

    in vec2 v_uv;
    in vec3 v_color;
    in float v_energy;

    out vec4 fragColor;

    void main() {
      float dist = length(v_uv);
      if (dist > 1.0) discard;

      // Crisp core + soft energy halo
      float core = smoothstep(0.45, 0.25, dist);
      float halo = exp(-dist * 3.5) * (0.45 + v_energy * 0.85);
      float alpha = clamp(core + halo, 0.0, 1.0);

      vec3 col = mix(v_color, vec3(1.0), core * 0.35 + v_energy * 0.4);
      fragColor = vec4(col * (1.0 + v_energy * 1.2), alpha);
    }
  `;

  const POST_VS = `#version 300 es
    precision highp float;
    layout(location = 0) in vec2 a_pos;
    out vec2 v_uv;
    void main() {
      v_uv = a_pos * 0.5 + 0.5;
      gl_Position = vec4(a_pos, 0.0, 1.0);
    }
  `;

  const POST_FS = `#version 300 es
    precision highp float;

    in vec2 v_uv;
    out vec4 fragColor;

    uniform sampler2D u_scene;
    uniform vec2 u_resolution;
    uniform float u_time;
    uniform float u_viscosity;
    uniform float u_turbulence;
    uniform float u_chromatic;
    uniform float u_pulseEnergy;
    uniform vec3 u_pointer;

    // Simplex-like hash & gradient noise for curl fluid field
    vec2 hash2(vec2 p) {
      p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
      return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
    }

    float noise(vec2 p) {
      vec2 i = floor(p);
      vec2 f = fract(p);
      vec2 u = f * f * (3.0 - 2.0 * f);
      return mix(
        mix(dot(hash2(i + vec2(0.0, 0.0)), f - vec2(0.0, 0.0)),
            dot(hash2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0)), u.x),
        mix(dot(hash2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0)),
            dot(hash2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0)), u.x),
        u.y
      );
    }

    // 2D Curl Noise produces divergence-free fluid swirls
    vec2 computeCurl(vec2 p) {
      float eps = 0.01;
      float n1 = noise(p + vec2(0.0, eps));
      float n2 = noise(p - vec2(0.0, eps));
      float n3 = noise(p + vec2(eps, 0.0));
      float n4 = noise(p - vec2(eps, 0.0));
      float dx = (n1 - n2) / (2.0 * eps);
      float dy = (n3 - n4) / (2.0 * eps);
      return vec2(dx, -dy);
    }

    void main() {
      vec2 uv = v_uv;
      float aspect = u_resolution.x / max(u_resolution.y, 1.0);
      vec2 scaledUv = vec2(uv.x * aspect, uv.y);

      // Multi-octave fluid advection
      vec2 flowPos = scaledUv * u_turbulence + vec2(u_time * 0.12, -u_time * 0.09);
      vec2 curl1 = computeCurl(flowPos);
      vec2 curl2 = computeCurl(flowPos * 2.15 - curl1 * 0.5);
      vec2 fluidVel = (curl1 * 0.65 + curl2 * 0.35);

      // Interactive pointer vortex
      vec2 toPointer = scaledUv - vec2(u_pointer.x * aspect, u_pointer.y);
      float pDist = length(toPointer);
      vec2 vortex = vec2(-toPointer.y, toPointer.x) * exp(-pDist * 5.0) * u_pointer.z * 0.35;

      // Combine base fluid drift with commit-burst shockwaves
      float fluidStrength = (0.004 + u_pulseEnergy * 0.022) * (1.1 - u_viscosity * 0.7);
      vec2 distortedUv = uv + (fluidVel + vortex) * fluidStrength;

      // Chromatic aberration vector: radial + fluid velocity directional dispersion
      vec2 centerOffset = uv - 0.5;
      float radialDist = length(centerOffset);
      vec2 aberrationDir = centerOffset * (0.6 + radialDist) + fluidVel * 0.35;
      float shift = u_chromatic * (1.0 + u_pulseEnergy * 2.5);

      float r = texture(u_scene, clamp(distortedUv + aberrationDir * shift, 0.001, 0.999)).r;
      float g = texture(u_scene, clamp(distortedUv, 0.001, 0.999)).g;
      float b = texture(u_scene, clamp(distortedUv - aberrationDir * shift, 0.001, 0.999)).b;

      // Subtle fluid dye caustics in background
      float caustic = smoothstep(0.2, 0.85, length(fluidVel)) * (0.04 + u_pulseEnergy * 0.08);
      vec3 bgTint = vec3(0.03, 0.05, 0.09) + vec3(0.08, 0.16, 0.28) * caustic;

      vec3 finalColor = bgTint + vec3(r, g, b);

      // Subtle vignette
      float vig = 1.0 - smoothstep(0.55, 1.35, radialDist * 1.4);
      fragColor = vec4(finalColor * mix(0.75, 1.0, vig), 1.0);
    }
  `;

  // --- WEBGL HELPERS ---

  function compileShader(gl, type, source) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      const err = gl.getShaderInfoLog(shader);
      gl.deleteShader(shader);
      throw new Error(`Shader compile error: ${err}`);
    }
    return shader;
  }

  function createProgram(gl, vsSrc, fsSrc) {
    const prog = gl.createProgram();
    gl.attachShader(prog, compileShader(gl, gl.VERTEX_SHADER, vsSrc));
    gl.attachShader(prog, compileShader(gl, gl.FRAGMENT_SHADER, fsSrc));
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      throw new Error(`Program link error: ${gl.getProgramInfoLog(prog)}`);
    }
    return prog;
  }

  function resizeFramebuffer(width, height) {
    if (!gl || !sceneTex) return;
    gl.bindTexture(gl.TEXTURE_2D, sceneTex);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, width, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
    gl.bindRenderbuffer(gl.RENDERBUFFER, depthBuf);
    gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT16, width, height);
  }

  // Public method to trigger a fluid/chromatic shockwave on new commit events
  export function triggerCommitPulse(intensity = 1.0) {
    globalPulseEnergy = Math.min(2.5, globalPulseEnergy + intensity);
  }

  function initWebGL() {
    gl = canvas.getContext('webgl2', { antialias: false, alpha: false });
    if (!gl) return;

    nodeProgram = createProgram(gl, NODE_VS, NODE_FS);
    postProgram = createProgram(gl, POST_VS, POST_FS);

    // Fullscreen quad VAO
    quadVao = gl.createVertexArray();
    gl.bindVertexArray(quadVao);
    const quadBuf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);

    // Instanced Node VAO
    nodeVao = gl.createVertexArray();
    gl.bindVertexArray(nodeVao);
    gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);

    nodeInstanceBuffer = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, nodeInstanceBuffer);
    gl.bufferData(gl.ARRAY_BUFFER, instanceData.byteLength, gl.DYNAMIC_DRAW);

    const stride = 7 * 4;
    // i_pos (vec2)
    gl.enableVertexAttribArray(1);
    gl.vertexAttribPointer(1, 2, gl.FLOAT, false, stride, 0);
    gl.vertexAttribDivisor(1, 1);
    // i_radius (float)
    gl.enableVertexAttribArray(2);
    gl.vertexAttribPointer(2, 1, gl.FLOAT, false, stride, 8);
    gl.vertexAttribDivisor(2, 1);
    // i_color (vec3)
    gl.enableVertexAttribArray(3);
    gl.vertexAttribPointer(3, 3, gl.FLOAT, false, stride, 12);
    gl.vertexAttribDivisor(3, 1);
    // i_energy (float)
    gl.enableVertexAttribArray(4);
    gl.vertexAttribPointer(4, 1, gl.FLOAT, false, stride, 24);
    gl.vertexAttribDivisor(4, 1);

    // Offscreen FBO setup
    fbo = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);

    sceneTex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, sceneTex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sceneTex, 0);

    depthBuf = gl.createRenderbuffer();
    gl.bindRenderbuffer(gl.RENDERBUFFER, depthBuf);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, depthBuf);

    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  }

  function renderFrame(now) {
    if (!gl) return;

    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const displayW = Math.floor(canvas.clientWidth * dpr);
    const displayH = Math.floor(canvas.clientHeight * dpr);

class="shader-canvas"
.qelthrix-viewport {
position: relative;
width: 100%;
height: 100%;
overflow: hidden;
background: #060911;
}
.shader-canvas {
display: block;
width: 100%;
height: 100%;
touch-action: none;
}
