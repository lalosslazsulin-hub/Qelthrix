export type FileAction = "A" | "M" | "D";

export interface QxFileChange {
  path: string;
  action: FileAction;
}

export interface QxCommitInput {
  hash: string;
  author: string;
  timestamp: number;
  message: string;
  changes: QxFileChange[];
}

export interface QxCommitSummary {
  shortHash: string;
  headline: string;
  statsText: string;
  primaryScope: string;
  dominantExt: string;
}

export function summarizeCommit(commit: QxCommitInput): QxCommitSummary {
  let added = 0, modified = 0, deleted = 0;
  const scopes = new Map<string, number>();
  const exts = new Map<string, number>();

  for (const { path, action } of commit.changes) {
    if (action === "A") added++;
    else if (action === "M") modified++;
    else deleted++;

    const parts = path.split("/");
    const scope = parts.length > 1 ? parts[0] : "root";
    scopes.set(scope, (scopes.get(scope) ?? 0) + 1);

    const file = parts[parts.length - 1];
    const dotIdx = file.lastIndexOf(".");
    const ext = dotIdx > 0 ? file.slice(dotIdx).toLowerCase() : "no-ext";
    exts.set(ext, (exts.get(ext) ?? 0) + 1);
  }

  const topKey = (map: Map<string, number>, fallback: string): string =>
    [...map.entries()].sort((a, b) => b[1] - a[1])[0]?.[0] ?? fallback;

  const primaryScope = topKey(scopes, "root");
  const dominantExt = topKey(exts, "none");
  const cleanMsg = commit.message.split("\n")[0].trim() || "No message";
  const stats = [
    added ? `+${added} added` : "",
    modified ? `~${modified} modified` : "",
    deleted ? `-${deleted} deleted` : "",
  ].filter(Boolean).join(", ") || "No file changes";

  return {
    shortHash: commit.hash.slice(0, 7),
    headline: `${commit.author}: ${cleanMsg} (${primaryScope})`,
    statsText: stats,
    primaryScope,
    dominantExt,
  };
}
