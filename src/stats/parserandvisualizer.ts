export type GitProvider = "github" | "gitlab";
export type EntityType = "repository" | "group";
export type GraphGranularity = "hour" | "day" | "week" | "month";

export interface PlatformAdapterConfig {
  maxVisibleExtensions: number;
  graphHeight: number;
  compactMode: boolean;
}

export interface StatsLayout {
  placement: "bottomDock";
  platformAdapters: {
    iOS: PlatformAdapterConfig;
    macOS: PlatformAdapterConfig;
  };
}

export interface TargetContext {
  provider: GitProvider;
  entityType: EntityType;
  identifier: string;
  displayName: string;
  activeProjectsCount: number;
  projectFilter: string;
}

export interface TimelineCursor {
  currentTimestamp: string;
  formattedDate: string;
  relativeLabel: string;
  progressRatio: number;
  activeCommitHash: string;
  activeProjectName?: string;
}

export interface ExtensionFallbackRule {
  noExtensionLabel: string;
  unknownColorHex: string;
  hashColorFromExtensionString: boolean;
}

export interface ExtensionStat {
  extension: string;
  displayName: string;
  colorHex?: string;
  fileCount: number;
  percentage: number;
  deltaSinceLastBucket: number;
}

export interface ExtensionMetrics {
  indexingMode: "unbounded_dynamic";
  totalTrackedFiles: number;
  distinctExtensionCount: number;
  fallbackRule: ExtensionFallbackRule;
  breakdown: ExtensionStat[];
}

export interface CommitBucket {
  index: number;
  startTimestamp: string;
  endTimestamp: string;
  commitCount: number;
  filesAdded: number;
  filesModified: number;
  filesDeleted: number;
  topContributor: string;
}

export interface CommitActivityGraph {
  granularity: GraphGranularity;
  totalCommitsInRange: number;
  commitsUpToCursor: number;
  peakBucketCount: number;
  cursorBucketIndex: number;
  buckets: CommitBucket[];
}

export interface QelthrixBottomStats {
  schemaVersion: string;
  layout: StatsLayout;
  targetContext: TargetContext;
  timelineCursor: TimelineCursor;
  extensionMetrics: ExtensionMetrics;
  commitActivityGraph: CommitActivityGraph;
}

/**
 * Extracts normalized file extension or extensionless filename (e.g., "Makefile").
 */
export function extractFileExtension(filePath: string): string {
  const fileName = filePath.split("/").pop() ?? filePath;
  const lastDot = fileName.lastIndexOf(".");
  if (lastDot <= 0) {
    return fileName || "unknown";
  }
  return fileName.slice(lastDot).toLowerCase();
}

/**
 * Matches Swift's DJB2 color hash so arbitrary extensions render with identical colors across platforms.
 */
export function resolveExtensionColor(
  stat: Pick<ExtensionStat, "extension" | "colorHex">,
  fallbackRule: ExtensionFallbackRule
): string {
  if (stat.colorHex) {
    return stat.colorHex;
  }
  if (!fallbackRule.hashColorFromExtensionString) {
    return fallbackRule.unknownColorHex;
  }

  let hash = 5381n;
  const encoder = new TextEncoder();
  for (const byte of encoder.encode(stat.extension)) {
    hash = ((hash << 5n) + hash + BigInt(byte)) & 0xffffffffffffffffn;
  }
  const hue = Number(hash % 360n);
  return `hsl(${hue}, 68%, 55%)`;
}

/**
 * Parses and validates a raw JSON string into a typed QelthrixBottomStats object.
 */
export function parseQelthrixBottomStats(rawJson: string): QelthrixBottomStats {
  const data = JSON.parse(rawJson) as QelthrixBottomStats;

  if (!data.schemaVersion || !data.targetContext || !data.extensionMetrics || !data.commitActivityGraph) {
    throw new Error("Invalid QelthrixBottomStats payload: missing required top-level sections.");
  }

  // Ensure breakdown is sorted descending by fileCount
  data.extensionMetrics.breakdown.sort((a, b) => b.fileCount - a.fileCount);

  return data;
  }
