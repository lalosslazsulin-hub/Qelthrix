<script lang="ts">
  import { onMount, onDestroy, createEventDispatcher } from 'svelte';
  import { tweened } from 'svelte/motion';
  import { cubicOut } from 'svelte/easing';

  export type DecorationStyle = 'orbital' | 'halo' | 'neural' | 'minimal';
  export type ContributorStatus = 'active' | 'committing' | 'idle' | 'new';

  export let contributorId: string = 'dev-01';
  export let displayName: string = 'Contributor';
  export let avatarUrl: string = '';
  export let baseColor: string = '#38bdf8';
  export let accentColor: string = '#818cf8';
  export let size: number = 64;
  export let styleMode: DecorationStyle = 'orbital';
  export let status: ContributorStatus = 'active';
  export let commitVelocity: number = 0.5;
  export let autoAdaptPalette: boolean = true;
  export let interactive: boolean = true;

  const dispatch = createEventDispatcher<{
    select: { contributorId: string; status: ContributorStatus };
    paletteAdapted: { primary: string; secondary: string };
  }>();

  let canvasEl: HTMLCanvasElement | null = null;
  let rafId: number | null = null;
  let phase: number = 0;
  let isHovered: boolean = false;

  let resolvedPrimary: string = baseColor;
  let resolvedSecondary: string = accentColor;

  const scaleSpring = tweened(1, {
    duration: 240,
    easing: cubicOut
  });

  const glowIntensity = tweened(0.45, {
    duration: 320,
    easing: cubicOut
  });

  $: if (!autoAdaptPalette) {
    resolvedPrimary = baseColor;
    resolvedSecondary = accentColor;
  } else {
    adaptColorsFromSeed(contributorId, baseColor, accentColor);
  }

  $: {
    const targetGlow =
      status === 'committing' ? 0.95 :
      status === 'new' ? 0.85 :
      status === 'active' ? 0.55 : 0.25;
    glowIntensity.set(isHovered ? Math.min(1, targetGlow + 0.2) : targetGlow);
  }

  function hashSeed(input: string): number {
    let hash = 2166136261;
    for (let i = 0; i < input.length; i++) {
      hash ^= input.charCodeAt(i);
      hash = Math.imul(hash, 16777619);
    }
    return hash >>> 0;
  }

  function hslToHex(h: number, s: number, l: number): string {
    const sat = s / 100;
    const light = l / 100;
    const c = (1 - Math.abs(2 * light - 1)) * sat;
    const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
    const m = light - c / 2;
    let r = 0, g = 0, b = 0;

    if (h >= 0 && h < 60) { r = c; g = x; b = 0; }
    else if (h >= 60 && h < 120) { r = x; g = c; b = 0; }
    else if (h >= 120 && h < 180) { r = 0; g = c; b = x; }
    else if (h >= 180 && h < 240) { r = 0; g = x; b = c; }
    else if (h >= 240 && h < 300) { r = x; g = 0; b = c; }
    else { r = c; g = 0; b = x; }

    const toHex = (n: number) =>
      Math.round((n + m) * 255)
        .toString(16)
        .padStart(2, '0');

    return `#${toHex(r)}${toHex(g)}${toHex(b)}`;
  }

  function adaptColorsFromSeed(seed: string, fallbackPrimary: string, fallbackSecondary: string): void {
    if (!seed) {
      resolvedPrimary = fallbackPrimary;
      resolvedSecondary = fallbackSecondary;
      return;
    }
    const numeric = hashSeed(seed);
    const primaryHue = numeric % 360;
    const secondaryHue = (primaryHue + 48 + (numeric % 35)) % 360;
    resolvedPrimary = hslToHex(primaryHue, 78, 58);
    resolvedSecondary = hslToHex(secondaryHue, 82, 64);
    dispatch('paletteAdapted', { primary: resolvedPrimary, secondary: resolvedSecondary });
  }

  function renderFrame(): void {
    if (!canvasEl) return;
    const ctx = canvasEl.getContext('2d');
    if (!ctx) return;

    const dpr = typeof window !== 'undefined' ? window.devicePixelRatio || 1 : 1;
    const canvasDimension = size * 1.65;
    if (canvasEl.width !== Math.round(canvasDimension * dpr)) {
      canvasEl.width = Math.round(canvasDimension * dpr);
      canvasEl.height = Math.round(canvasDimension * dpr);
    }

    ctx.save();
    ctx.scale(dpr, dpr);
    ctx.clearRect(0, 0, canvasDimension, canvasDimension);

    const cx = canvasDimension / 2;
    const cy = canvasDimension / 2;
    const baseRadius = size * 0.54;
    const speed = 0.015 + Math.max(0, Math.min(2, commitVelocity)) * 0.035;
    phase += speed;

    if (styleMode === 'orbital') {
      drawOrbitalDecoration(ctx, cx, cy, baseRadius, phase);
    } else if (styleMode === 'halo') {
      drawHaloDecoration(ctx, cx, cy, baseRadius, phase);
    } else if (styleMode === 'neural') {
      drawNeuralDecoration(ctx, cx, cy, baseRadius, phase);
    } else {
      drawMinimalDecoration(ctx, cx, cy, baseRadius);
    }

    ctx.restore();
    rafId = requestAnimationFrame(renderFrame);
  }

  function drawOrbitalDecoration(
    ctx: CanvasRenderingContext2D,
    cx: number,
    cy: number,
    radius: number,
    t: number
  ): void {
    ctx.strokeStyle = resolvedPrimary;
    ctx.lineWidth = 1.75;
    ctx.globalAlpha = 0.75;
    ctx.beginPath();
    ctx.arc(cx, cy, radius + 5, t, t + Math.PI * 1.35);
    ctx.stroke();

    ctx.strokeStyle = resolvedSecondary;
    ctx.lineWidth = 1.4;
    ctx.globalAlpha = 0.55;
    ctx.beginPath();
    ctx.arc(cx, cy, radius + 10, -t * 1.2, -t * 1.2 + Math.PI * 0.9);
    ctx.stroke();

    const satX = cx + Math.cos(t * 1.5) * (radius + 5);
    const satY = cy + Math.sin(t * 1.5) * (radius + 5);
    ctx.globalAlpha = 1;
    ctx.fillStyle = resolvedSecondary;
    ctx.beginPath();
    ctx.arc(satX, satY, 3.2, 0, Math.PI * 2);
    ctx.fill();
  }

  function drawHaloDecoration(
    ctx: CanvasRenderingContext2D,
    cx: number,
    cy: number,
    radius: number,
    t: number
  ): void {
    const pulse = Math.sin(t * 2) * 3.5;
    const grad = ctx.createRadialGradient(cx, cy, radius * 0.85, cx, cy, radius + 14 + pulse);
    grad.addColorStop(0, `${resolvedPrimary}66`);
    grad.addColorStop(0.6, `${resolvedSecondary}33`);
    grad.addColorStop(1, 'transparent');

    ctx.fillStyle = grad;
    ctx.beginPath();
    ctx.arc(cx, cy, radius + 14 + pulse, 0, Math.PI * 2);
    ctx.fill();
  }

  function drawNeuralDecoration(
    ctx: CanvasRenderingContext2D,
    cx: number,
    cy: number,
    radius: number,
    t: number
  ): void {
    const nodes = 6;
    for (let i = 0; i < nodes; i++) {
      const angle = (i / nodes) * Math.PI * 2 + t * 0.6;
      const dist = radius + 7 + Math.sin(t * 2 + i) * 2.5;
      const nx = cx + Math.cos(angle) * dist;
      const ny = cy + Math.sin(angle) * dist;

      ctx.strokeStyle = resolvedPrimary;
      ctx.globalAlpha = 0.4;
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(cx + Math.cos(angle) * radius, cy + Math.sin(angle) * radius);
      ctx.lineTo(nx, ny);
      ctx.stroke();

      ctx.fillStyle = i % 2 === 0 ? resolvedPrimary : resolvedSecondary;
      ctx.globalAlpha = 0.9;
      ctx.beginPath();
      ctx.arc(nx, ny, 2.4, 0, Math.PI * 2);
      ctx.fill();
    }
  }

  function drawMinimalDecoration(ctx: CanvasRenderingContext2D, cx: number, cy: number, radius: number): void {
    ctx.strokeStyle = resolvedPrimary;
    ctx.lineWidth = 2;
    ctx.globalAlpha = 0.85;
    ctx.beginPath();
    ctx.arc(cx, cy, radius + 3, 0, Math.PI * 2);
    ctx.stroke();
  }

  function handlePointerEnter(): void {
    if (!interactive) return;
    isHovered = true;
    scaleSpring.set(1.08);
  }

  function handlePointerLeave(): void {
    if (!interactive) return;
    isHovered = false;
    scaleSpring.set(1);
  }

  function handleClick(): void {
    if (!interactive) return;
    dispatch('select', { contributorId, status });
  }

  $: initials = displayName
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase() ?? '')
    .join('');

  onMount(() => {
    rafId = requestAnimationFrame(renderFrame);
  });

  onDestroy(() => {
    if (rafId !== null) {
      cancelAnimationFrame(rafId);
    }
  });
</script>

<div
  class="qelthrix-avatar-wrapper"
  role={interactive ? 'button' : 'img'}
  tabindex={interactive ? 0 : -1}
  aria-label={`${displayName} (${status})`}
  style="--qx-size: {size}px; --qx-primary: {resolvedPrimary}; --qx-secondary: {resolvedSecondary}; --qx-glow: {$glowIntensity}; transform: scale({$scaleSpring});"
  on:mouseenter={handlePointerEnter}
  on:mouseleave={handlePointerLeave}
  on:click={handleClick}
  on:keydown={(e) => (e.key === 'Enter' || e.key === ' ') && handleClick()}
>
  <canvas
    bind:this={canvasEl}
    class="qelthrix-decoration-canvas"
    style="width: {size * 1.65}px; height: {size * 1.65}px;"
  />

  <div class="qelthrix-avatar-core">
    {#if avatarUrl}
      <img src={avatarUrl} alt={displayName} class="qelthrix-avatar-img" loading="lazy" />
    {:else}
      <span class="qelthrix-avatar-initials">{initials || 'QX'}</span>
    {/if}
  </div>

  <span class="qelthrix-status-dot status-{status}" title={`Status: ${status}`} />
</div>

<style>
  .qelthrix-avatar-wrapper {
    position: relative;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: calc(var(--qx-size) * 1.65);
    height: calc(var(--qx-size) * 1.65);
    cursor: pointer;
    user-select: none;
    outline: none;
  }

  .qelthrix-decoration-canvas {
    position: absolute;
    inset: 0;
    pointer-events: none;
  }

  .qelthrix-avatar-core {
    position: relative;
    width: var(--qx-size);
    height: var(--qx-size);
    border-radius: 9999px;
    overflow: hidden;
    display: flex;
    align-items: center;
    justify-content: center;
    background: radial-gradient(circle at 30% 30%, var(--qx-primary), #0f172a 85%);
    border: 2px solid var(--qx-primary);
    box-shadow: 0 0 calc(16px * var(--qx-glow)) var(--qx-primary);
  }

  .qelthrix-avatar-img {
    width: 100%;
    height: 100%;
    object-fit: cover;
  }

  .qelthrix-avatar-initials {
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-weight: 700;
    font-size: calc(var(--qx-size) * 0.34);
    color: #f8fafc;
    letter-spacing: 0.04em;
  }

  .qelthrix-status-dot {
    position: absolute;
    bottom: calc(var(--qx-size) * 0.34);
    right: calc(var(--qx-size) * 0.34);
width: calc(var(--qx-size) * 0.22);
height: calc(var(--qx-size) * 0.22);
border-radius: 9999px;
border: 2px solid #090d16;
background-color: #64748b;
}
.status-active { background-color: #22c55e; }
.status-committing { background-color: #38bdf8; box-shadow: 0 0 8px #38bdf8; }
.status-new { background-color: #f59e0b; box-shadow: 0 0 8px #f59e0b; }
.status-idle { background-color: #64748b; }
