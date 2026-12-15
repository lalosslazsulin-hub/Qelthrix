/**
 * Parses public GitHub commit pages and changed file paths over time
 * using only public HTML pages (no git CLI, no REST/GraphQL API, no token).
 */
export async function parseGitHubRepo(owner, repo, { branch = "HEAD", maxPages = 3, fetchImpl = fetch } = {}) {
  const events = [];
  const seenShas = new Set();
  let cursor = null;

  for (let page = 0; page < maxPages; page++) {
    const query = cursor ? `?after=${encodeURIComponent(cursor)}` : "";
    const listUrl = `https://github.com{owner}/${repo}/commits/${encodeURIComponent(branch)}${query}`;
    const res = await fetchImpl(listUrl, { headers: { Accept: "text/html" } });
    if (!res.ok) break;

    const html = await res.text();
    const shaMatches = [...html.matchAll(new RegExp(`/${owner}/${repo}/commit/([0-9a-f]{40})`, "gi"))];
    const pageShas = [...new Set(shaMatches.map((m) => m[1]))].filter((sha) => !seenShas.has(sha));
    if (pageShas.length === 0) break;

    for (const sha of pageShas) {
      seenShas.add(sha);
      const commitUrl = `https://github.com{owner}/${repo}/commit/${sha}`;
      const commitRes = await fetchImpl(commitUrl, { headers: { Accept: "text/html" } });
      if (!commitRes.ok) continue;

      const commitHtml = await commitRes.text();
      const isoMatch = commitHtml.match(/<relative-time[^>]*datetime="([^"]+)"/i);
      const authorMatch = commitHtml.match(/class="commit-author[^"]*"[^>]*>([^<]+)</i);
      const timestamp = isoMatch ? Math.floor(Date.parse(isoMatch[1]) / 1000) : 0;
      const authorId = authorMatch ? authorMatch[1].trim() : "unknown";

      const fileMatches = [...commitHtml.matchAll(/data-tagsearch-path="([^"]+)"/g)];
      const files = [...new Set(fileMatches.map((m) => m[1]))];
      const fileList = files.length > 0 ? files : [""];

      for (const filePath of fileList) {
        events.push({
          source: "github",
          scope: `${owner}/${repo}`,
          sha,
          timestamp,
          author_id: authorId,
          file_path: filePath,
          additions: 0,
          deletions: 0,
        });
      }
    }

    const nextCursorMatch = html.match(/after=([0-9a-f]{40}\+\d+)/i);
    if (!nextCursorMatch) break;
    cursor = nextCursorMatch[1];
  }

  return events.sort((a, b) => a.timestamp - b.timestamp);
}
