/**
 * Parses public GitLab group project pages and their public Atom feeds
 * over time without tokens, GraphQL/REST APIs, or git commands.
 */
export async function parseGitLabGroup(groupPath, { host = "https://gitlab.com", maxProjects = 10, fetchImpl = fetch } = {}) {
  const cleanHost = host.replace(/\/+$/, "");
  const cleanGroup = groupPath.replace(/^\/+|\/+$/g, "");
  const groupRes = await fetchImpl(`${cleanHost}/${cleanGroup}`, { headers: { Accept: "text/html" } });
  if (!groupRes.ok) {
    throw new Error(`Failed to fetch GitLab group page (${groupRes.status})`);
  }

  const groupHtml = await groupRes.text();
  const escapedGroup = cleanGroup.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const projectRegex = new RegExp(`href="/(${escapedGroup}/[a-zA-Z0-9_.-]+(?:/[a-zA-Z0-9_.-]+)*)"`, "g");
  const ignoredSegments = new Set(["-", "issues", "merge_requests", "labels", "milestones", "activity"]);

  const projectPaths = [...new Set([...groupHtml.matchAll(projectRegex)].map((m) => m[1]))]
    .filter((p) => !p.split("/").some((seg) => ignoredSegments.has(seg)))
    .slice(0, maxProjects);

  const events = [];

  for (const project of projectPaths) {
    const feedRes = await fetchImpl(`${cleanHost}/${project}/-/commits/HEAD?format=atom`, {
      headers: { Accept: "application/atom+xml,text/xml" },
    });
    if (!feedRes.ok) continue;

    const xml = await feedRes.text();
    const entries = xml.match(/<entry>[\s\S]*?<\/entry>/g) || [];

    for (const entry of entries) {
      const idMatch = entry.match(/\/commit\/([0-9a-f]{7,40})/i);
      const updatedMatch = entry.match(/<updated>([^<]+)<\/updated>/i);
      const authorMatch = entry.match(/<author>\s*<name>([^<]+)<\/name>/i);

      const sha = idMatch ? idMatch[1] : `${project}-${events.length}`;
      const timestamp = updatedMatch ? Math.floor(Date.parse(updatedMatch[1]) / 1000) : 0;
      const authorId = authorMatch ? authorMatch[1].trim() : "unknown";

      events.push({
        source: "gitlab",
        scope: project,
        sha,
        timestamp,
        author_id: authorId,
        file_path: `${project}/`,
        additions: 0,
        deletions: 0,
      });
    }
  }

  return events.sort((a, b) => a.timestamp - b.timestamp);
}
