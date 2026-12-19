<script lang="ts">
  import { spring } from 'svelte/motion';
  import { fly } from 'svelte/transition';
  import { backOut } from 'svelte/easing';

  export let activeKey: string = 'default';
  export let velocity: number = 1.2;
  export let direction: 'left' | 'right' | 'up' = 'up';

  const tilt = spring({ x: 0, scale: 1 }, { stiffness: 0.24, damping: 0.42 });

  $: offset = direction === 'left' ? -28 : direction === 'right' ? 28 : 0;
  $: verticalOffset = direction === 'up' ? 22 : 0;
  $: duration = Math.max(160, Math.round(300 / Math.max(0.5, velocity)));

  function triggerImpulse() {
    tilt.set({ x: direction === 'left' ? -4 : 4, scale: 1.03 });
    setTimeout(() => tilt.set({ x: 0, scale: 1 }), 110);
  }
</script>

<div
  class="kinetic-shell"
  style="transform: translateX({$tilt.x}px) scale({$tilt.scale});"
  on:pointerdown={triggerImpulse}
>
  {#key activeKey}
    <div
      class="kinetic-stage"
      in:fly={{ x: offset, y: verticalOffset, duration, easing: backOut }}
      out:fly={{ x: -offset * 0.6, y: -verticalOffset * 0.6, duration: duration * 0.7 }}
    >
      <slot />
    </div>
  {/key}
</div>

<style>
  .kinetic-shell {
    position: relative;
    display: grid;
    will-change: transform;
  }

  .kinetic-stage {
    grid-area: 1 / 1;
    width: 100%;
  }
</style>
