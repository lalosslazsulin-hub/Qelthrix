<script>
  import { spring } from 'svelte/motion';
  import { onMount } from 'svelte';

  export let accentColor = '#6366f1';
  export let personality = {
    friendliness: 0.75,
    focus: 0.5,
    energy: 0.65
  };

  // Spring-driven morphological state for organic AI adaptation
  const traits = spring(
    { friendliness: 0.75, focus: 0.5, energy: 0.65 },
    { stiffness: 0.08, damping: 0.45 }
  );

  $: traits.set(personality);

  let phase = 0;
  let blinking = false;

  onMount(() => {
    let frameId;
    const animate = () => {
      phase += 0.03 + $traits.energy * 0.06;
      frameId = requestAnimationFrame(animate);
    };
    frameId = requestAnimationFrame(animate);

    const blinkInterval = setInterval(() => {
      blinking = true;
      setTimeout(() => (blinking = false), 110);
    }, 2800);

    return () => {
      cancelAnimationFrame(frameId);
      clearInterval(blinkInterval);
    };
  });

  // Reactive facial geometry derived from adapted AI traits
  $: hoverY = Math.sin(phase) * (1.5 + $traits.energy * 2.5);
  $: eyeSpacing = 17 - $traits.focus * 3.5;
  $: eyeRadius = 3.5 + $traits.energy * 2.2;
  $: eyeY = 46 - (1 - $traits.focus) * 3;
  $: browTilt = ($traits.focus - 0.5) * 5;
  $: mouthWidth = 14 + $traits.friendliness * 8;
  $: mouthCurve = ($traits.friendliness - 0.35) * 18;
</script>

<svg viewBox="0 0 100 100" class="qelthrix-ai-avatar" width="120" height="120">
  <g transform="translate(0, {hoverY})">
    <!-- Base Avatar Head -->
    <circle cx="50" cy="50" r="42" fill={accentColor} />

    <!-- Left & Right Eyes -->
    {#if blinking}
      <line x1={50 - eyeSpacing - 4} y1={eyeY} x2={50 - eyeSpacing + 4} y2={eyeY} stroke="#fff" stroke-width="2.2" stroke-linecap="round" />
      <line x1={50 + eyeSpacing - 4} y1={eyeY} x2={50 + eyeSpacing + 4} y2={eyeY} stroke="#fff" stroke-width="2.2" stroke-linecap="round" />
    {:else}
      <circle cx={50 - eyeSpacing} cy={eyeY} r={eyeRadius} fill="#fff" />
      <circle cx={50 + eyeSpacing} cy={eyeY} r={eyeRadius} fill="#fff" />
    {/if}

    <!-- Adaptive Eyebrows -->
    <line
      x1={50 - eyeSpacing - 5}
      y1={eyeY - eyeRadius - 4 - browTilt}
      x2={50 - eyeSpacing + 5}
      y2={eyeY - eyeRadius - 4 + browTilt}
      stroke="#fff"
      stroke-width="2"
      stroke-linecap="round"
    />
    <line
      x1={50 + eyeSpacing - 5}
      y1={eyeY - eyeRadius - 4 + browTilt}
      x2={50 + eyeSpacing + 5}
      y2={eyeY - eyeRadius - 4 - browTilt}
      stroke="#fff"
      stroke-width="2"
      stroke-linecap="round"
    />

    <!-- Adaptive Mouth Curve -->
    <path
      d="M {50 - mouthWidth} 66 Q 50 {66 + mouthCurve} {50 + mouthWidth} 66"
      fill="none"
      stroke="#fff"
      stroke-width="2.8"
      stroke-linecap="round"
    />
  </g>
</svg>

<style>
  .qelthrix-ai-avatar {
    overflow: visible;
    display: block;
  }
</style>
      
