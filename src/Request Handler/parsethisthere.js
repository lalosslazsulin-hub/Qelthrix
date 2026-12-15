import { parseGitHubRepo } from "./qelthrixrepoparser.js";
import { parseGitLabGroup } from "./qelthrixGroupParser.js";
import { calculateCommitMetrics } from "./commitestimator.js";

/**
 * Loads chronological events for either a GitHub repository ("owner/repo")
 * or a GitLab group ("group" or "parent/subgroup") and computes metrics.
 */
export async function buildTimelineStats({ provider, target, bucketSeconds = 86400, options = {} }) {
  let events = [];

  if (provider === "github") {
    const [owner, repo] = target.split("/");
    if (!owner || !repo) {
      throw new Error('GitHub target must use "owner/repo" format');
    }
    events = await parseGitHubRepo(owner, repo, options);
  } else if (provider === "gitlab") {
    events = await parseGitLabGroup(target, options);
  } else {
    throw new Error(`Unsupported provider: ${provider}`);
  }

  return {
    events,
    summary: calculateCommitMetrics(events, bucketSeconds),
    metricsAtTimestamp(activeTimestamp) {
      const sliced = events.filter((event) => event.timestamp <= activeTimestamp);
      return calculateCommitMetrics(sliced, bucketSeconds);
    },
  };
}
