import QelthrixVisualizer from './QelthrixVisualizer.svelte';

  let visualizerRef;
  let nodes = $state([
    { id: 'src/core.c', x: -0.25, y: 0.1, radius: 0.028, color: [0.2, 0.85, 1.0], energy: 0.9 },
    { id: 'src/render.glsl', x: 0.2, y: -0.15, radius: 0.022, color: [1.0, 0.35, 0.65], energy: 0.4 },
    { id: 'README.md', x: 0.05, y: 0.3, radius: 0.016, color: [0.45, 1.0, 0.55], energy: 0.1 }
  ]);

  let chromatic = $state(0.012);
  let turbulence = $state(1.4);

  function simulateCommit() {
    visualizerRef?.triggerCommitPulse(0.85);
    nodes = nodes.map((n, idx) =>
      idx === 0 ? { ...n, energy: 1.0 } : { ...n, energy: n.energy * 0.8 }
    );
  }
</script>

<main class="shell">
  <QelthrixVisualizer
    bind:this={visualizerRef}
    {nodes}
    chromaticAbberation={chromatic}
    fluidTurbulence={turbulence}
  />

  <aside class="hud">
    <button onclick={simulateCommit}>Simulate Commit Burst</button>
    <label>
      Chromatic Shift
      <input type="range" min="0" max="0.04" step="0.001" bind:value={chromatic} />
    </label>
    <label>
      Fluid Turbulence
      <input type="range" min="0.2" max="4.0" step="0.1" bind:value={turbulence} />
    </label>
  </aside>
</main>

<style>
  .shell {
    position: relative;
    width: 100vw;
    height: 100vh;
  }
  .hud {
    position: absolute;
    bottom: 1.25rem;
    left: 1.25rem;
    display: flex;
    gap: 1rem;
    padding: 0.75rem 1rem;
    background: rgba(10, 14, 24, 0.75);
    backdrop-filter: blur(10px);
    border: 1px solid rgba(255, 255, 255, 0.12);
    border-radius: 8px;
    color: #e2e8f0;
    font-family: system-ui, sans-serif;
    font-size: 0.85rem;
  }
</style>
