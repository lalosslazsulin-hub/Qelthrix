export function extractExtension(path) {
  if (!path || path.endsWith("/")) return "none";
  const filename = path.split("/").pop() || path;
  const dotIndex = filename.lastIndexOf(".");
  if (dotIndex <= 0 || dotIndex === filename.length - 1) return "none";
  return filename.slice(dotIndex + 1).toLowerCase();
}

/**
 * Calculates commit statistics, sorted file-extension counts,
 * and chronological activity buckets from normalized events.
 */
export function calculateCommitMetrics(events, bucketSeconds = 86400) {
  if (!Array.isArray(events) || events.length === 0) {
    return {
      total_commits: 0,
      total_file_changes: 0,
      total_additions: 0,
      total_deletions: 0,
      unique_authors: 0,
      min_timestamp: 0,
      max_timestamp: 0,
      extensions: [],
      activity: [],
    };
  }

  const bucketSize = Math.max(1, Math.floor(bucketSeconds));
  const authors = new Set();
  const seenCommits = new Set();
  const extensionCounts = new Map();
  const bucketCounts = new Map();

  let minTimestamp = Infinity;
  let maxTimestamp = -Infinity;
  let totalCommits = 0;
  let totalFileChanges = 0;
  let totalAdditions = 0;
  let totalDeletions = 0;

  for (const event of events) {
    const ts = Number(event.timestamp) || 0;
    const author = event.author_id || "unknown";
    const commitKey = event.sha ? `${event.scope || ""}:${event.sha}` : `${ts}:${author}`;

    if (ts < minTimestamp) minTimestamp = ts;
    if (ts > maxTimestamp) maxTimestamp = ts;

    totalFileChanges += 1;
    totalAdditions += Number(event.additions) || 0;
    totalDeletions += Number(event.deletions) || 0;
    authors.add(author);

    if (!seenCommits.has(commitKey)) {
      seenCommits.add(commitKey);
      totalCommits += 1;
      const bucket = Math.floor(ts / bucketSize) * bucketSize;
      bucketCounts.set(bucket, (bucketCounts.get(bucket) || 0) + 1);
    }

    const ext = extractExtension(event.file_path || "");
    extensionCounts.set(ext, (extensionCounts.get(ext) || 0) + 1);
  }

  const extensions = [...extensionCounts.entries()]
    .map(([ext, count]) => ({ ext, count }))
    .sort((a, b) => b.count - a.count || a.ext.localeCompare(b.ext));

  const activity = [...bucketCounts.entries()]
    .sort((a, b) => a[0] - b[0])
    .map(([timestamp, commits]) => ({ timestamp, commits }));

  return {
    total_commits: totalCommits,
    total_file_changes: totalFileChanges,
    total_additions: totalAdditions,
    total_deletions: totalDeletions,
    unique_authors: authors.size,
    min_timestamp: minTimestamp === Infinity ? 0 : minTimestamp,
    max_timestamp: maxTimestamp === -Infinity ? 0 : maxTimestamp,
    extensions,
    activity,
  };
}
