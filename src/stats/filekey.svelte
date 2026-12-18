<script>
  // Reactive input props: commit list and optional timeline cutoff timestamp (ISO string or epoch ms)
  let { commits = [], activeTimestamp = null } = $props();

  function extractExtension(filePath) {
    const fileName = filePath.split('/').pop() || '';
    const dotIndex = fileName.lastIndexOf('.');
    // Treat dotfiles (e.g., .gitignore) and files without dots (e.g., Makefile) as extensionless
    if (dotIndex <= 0 || dotIndex === fileName.length - 1) {
      return null;
    }
    return fileName.slice(dotIndex + 1).toLowerCase();
  }

  // Derived calculation: deduplicates commits, filters by activeTimestamp, and aggregates metrics
  let metrics = $derived.by(() => {
    const cutoff = activeTimestamp ? new Date(activeTimestamp).getTime() : Infinity;
    const seenShas = new Set();
    const contributors = new Set();
    const extensionCounts = new Map();
    const dailyBuckets = new Map();

    let totalCommits = 0;
    let totalFileChanges = 0;

    // Sort chronologically so timeline state builds deterministically
    const sorted = [...commits].sort(
      (a, b) => new Date(a.timestamp).getTime() - new Date(b.timestamp).getTime()
    );

    for (const commit of sorted) {
      const commitTime = new Date(commit.timestamp).getTime();
      if (commitTime > cutoff) break;

      // Scope deduplication key to project/repo if present for group support
      const uniqueKey = commit.projectId ? `${commit.projectId}:${commit.sha}` : commit.sha;
      if (seenShas.has(uniqueKey)) continue;
      seenShas.add(uniqueKey);

      totalCommits += 1;
      if (commit.author) {
        contributors.add(commit.author);
      }

      const dayKey = new Date(commitTime).toISOString().slice(0, 10);
      dailyBuckets.set(dayKey, (dailyBuckets.get(dayKey) || 0) + 1);

      const files = commit.files || [];
      totalFileChanges += files.length;

      for (const file of files) {
        const path = typeof file === 'string' ? file : file.path;
        if (!path) continue;
        const ext = extractExtension(path) ?? 'no-ext';
        extensionCounts.set(ext, (extensionCounts.get(ext) || 0) + 1);
      }
    }

    const topExtensions = Array.from(extensionCounts.entries())
      .map(([extension, count]) => ({
        extension: extension === 'no-ext' ? null : extension,
        label: extension === 'no-ext' ? 'Extensionless' : `.${extension}`,
        count,
        share: totalFileChanges > 0 ? Number(((count / totalFileChanges) * 100).toFixed(1)) : 0
      }))
      .sort((a, b) => b.count - a.count);

    const activitySeries = Array.from(dailyBuckets.entries()).map(([date, count]) => ({
      date,
      count
    }));

    return {
      totalCommits,
      totalFileChanges,
      contributorCount: contributors.size,
      topExtensions,
      activitySeries
    };
  });
</script>

<section class="commit-calculator">
  <header class="summary-grid">
    <div class="stat-card">
      <span class="label">Commits</span>
      <strong class="value">{metrics.totalCommits}</strong>
    </div>
    <div class="stat-card">
      <span class="label">Contributors</span>
      <strong class="value">{metrics.contributorCount}</strong>
    </div>
    <div class="stat-card">
      <span class="label">File Touches</span>
      <strong class="value">{metrics.totalFileChanges}</strong>
    </div>
  </header>

  <div class="extensions-list">
    <h3>File Extensions</h3>
    {#if metrics.topExtensions.length === 0}
      <p class="empty">No file activity up to the selected timestamp.</p>
    {:else}
      <ul>
        {#each metrics.topExtensions as item (item.label)}
          <li>
            <span class="ext-name">{item.label}</span>
            <span class="ext-stats">{item.count} ({item.share}%)</span>
          </li>
        {/each}
      </ul>
    {/if}
  </div>
</section>

<style>
  .commit-calculator {
    font-family: system-ui, -apple-system, sans-serif;
    display: grid;
    gap: 1rem;
    padding: 1rem;
    border-radius: 10px;
    background: #14161a;
    color: #f3f4f6;
  }

  .summary-grid {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 0.75rem;
  }

  .stat-card {
    background: #1e2128;
    padding: 0.75rem;
    border-radius: 8px;
    display: flex;
    flex-direction: column;
  }

  .label {
    font-size: 0.75rem;
    color: #9ca3af;
  }

  .value {
    font-size: 1.25rem;
    margin-top: 0.2rem;
  }

  ul {
    list-style: none;
    padding: 0;
    margin: 0.5rem 0 0;
    display: grid;
    gap: 0.4rem;
  }

  li {
    display: flex;
    justify-content: space-between;
    font-size: 0.875rem;
    padding: 0.35rem 0.5rem;
    background: #1e2128;
    border-radius: 6px;
  }

  .empty {
    font-size: 0.85rem;
    color: #9ca3af;
  }
</style>
