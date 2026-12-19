<script lang="ts">
  import { tweened } from 'svelte/motion';
  import { expoOut } from 'svelte/easing';

  export let activeKey: string = 'default';
  export let snapTightness: number = 140;

  const detentProgress = tweened(1, {
    duration: snapTightness,
    easing: expoOut
  });

  $: if (activeKey) {
    detentProgress.set(0, { duration: 0 });
    detentProgress.set(1, { duration: snapTightness });
  }

  function crispSnap(node: Element, { duration = 140 }) {
    return {
      duration,
      easing: expoOut,
      css: (t: number) => `
        opacity: ${0.35 + t * 0.65};
        transform: translateY(${(1 - t) * 8}px) scale(${0.97 + t * 0.03});
      `
    };
  }
</script>

<div
  class="tactile-shell"
  style="--detent: {$detentProgress};"
>
  {#key activeKey}
    <div
      class="tactile-stage"
      in:crispSnap={{ duration: snapTightness }}
      out:crispSnap={{ duration: Math.round(snapTightness * 0.6) }}
    >
      <slot />
    </div>
  {/key}
</div>

<style>
  .tactile-shell {
    position: relative;
    display: grid;
    border-radius: 10px;
  }

  .tactile-stage {
    grid-area: 1 / 1;
    transform-origin: center top;
    will-change: transform, opacity;
  }
</style>
