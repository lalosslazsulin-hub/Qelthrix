export type ForgeHost = 'github' | 'gitlab';

export interface ForkNode {
  id: string;
  host: ForgeHost;
  namespace: string;
  project: string;
  canonicalUrl: string;
  defaultBranch: string;
  isFork: boolean;
  aheadBy: number;
  behindBy: number;
  lastActivityAt: string;
}

export interface ForkLineage {
  target: ForkNode;
  parent: ForkNode | null;
  root: ForkNode | null;
  activeSiblings: ForkNode[];
  lineageDepth: number;
}

export class ForklineResolver {
  /**
   * Resolves the upstream parent, root source, and active sibling forks
   * for a repository target identified by Forkline.
   */
  public static async resolveLineage(
    host: ForgeHost,
    namespace: string,
    project: string,
    token?: string
  ): Promise<ForkLineage> {
    const headers: Record<string, string> = {
      Accept: 'application/json',
    };
    if (token) {
      headers['Authorization'] = host === 'github' ? `Bearer ${token}` : token;
    }

    if (host === 'github') {
      return this.resolveGitHubLineage(namespace, project, headers);
    }
    return this.resolveGitLabLineage(namespace, project, headers);
  }

  private static async resolveGitHubLineage(
    owner: string,
    repo: string,
    headers: Record<string, string>
  ): Promise<ForkLineage> {
    const baseUrl = `https://github.com{owner}/${repo}`;
    const res = await fetch(baseUrl, { headers });
    if (!res.ok) {
      throw new Error(`GitHub lookup failed (${res.status}): ${owner}/${repo}`);
    }

    const data = await res.json();
    const target = this.mapGitHubNode(data);
    const parent = data.parent ? this.mapGitHubNode(data.parent) : null;
    const root = data.source ? this.mapGitHubNode(data.source) : target;

    // Fetch top recently pushed forks from the root repository
    const forksRes = await fetch(
      `https://github.com{root.namespace}/${root.project}/forks?sort=newest&per_page=8`,
      { headers }
    );
    const forksData = forksRes.ok ? await forksRes.json() : [];
    const activeSiblings: ForkNode[] = Array.isArray(forksData)
      ? forksData
          .map((item: any) => this.mapGitHubNode(item))
          .filter((node: ForkNode) => node.id !== target.id)
      : [];

    // Calculate ahead/behind divergence if target is a fork
    if (parent) {
      const compareUrl = `https://github.com{parent.namespace}/${parent.project}/compare/${parent.defaultBranch}...${target.namespace}:${target.defaultBranch}`;
      const compareRes = await fetch(compareUrl, { headers });
      if (compareRes.ok) {
        const diff = await compareRes.json();
        target.aheadBy = diff.ahead_by ?? 0;
        target.behindBy = diff.behind_by ?? 0;
      }
    }

    return {
      target,
      parent,
      root,
      activeSiblings,
      lineageDepth: !parent ? 0 : parent.id === root.id ? 1 : 2,
    };
  }

  private static async resolveGitLabLineage(
    namespace: string,
    project: string,
    headers: Record<string, string>
  ): Promise<ForkLineage> {
    const encodedPath = encodeURIComponent(`${namespace}/${project}`);
    const baseUrl = `https://gitlab.com{encodedPath}`;
    const res = await fetch(baseUrl, { headers });
    if (!res.ok) {
      throw new Error(`GitLab lookup failed (${res.status}): ${namespace}/${project}`);
    }

    const data = await res.json();
    const target = this.mapGitLabNode(data);
    const parent = data.forked_from_project
      ? this.mapGitLabNode(data.forked_from_project)
      : null;

    const forksRes = await fetch(`${baseUrl}/forks?order_by=last_activity_at&per_page=8`, {
      headers,
    });
    const forksData = forksRes.ok ? await forksRes.json() : [];
    const activeSiblings: ForkNode[] = Array.isArray(forksData)
      ? forksData.map((item: any) => this.mapGitLabNode(item))
      : [];

    return {
      target,
      parent,
      root: parent ?? target,
      activeSiblings,
      lineageDepth: parent ? 1 : 0,
    };
  }

  private static mapGitHubNode(raw: any): ForkNode {
    const [namespace, project] = (raw.full_name || '/').split('/');
    return {
      id: `gh:${raw.id}`,
      host: 'github',
      namespace,
      project,
      canonicalUrl: raw.html_url,
      defaultBranch: raw.default_branch || 'main',
      isFork: Boolean(raw.fork),
      aheadBy: 0,
      behindBy: 0,
      lastActivityAt: raw.pushed_at || raw.updated_at || new Date().toISOString(),
    };
  }

  private static mapGitLabNode(raw: any): ForkNode {
    const fullPath: string = raw.path_with_namespace || '';
    const lastSlash = fullPath.lastIndexOf('/');
    const namespace = lastSlash > -1 ? fullPath.slice(0, lastSlash) : '';
    const project = lastSlash > -1 ? fullPath.slice(lastSlash + 1) : fullPath;

    return {
      id: `gl:${raw.id}`,
      host: 'gitlab',
      namespace,
      project,
      canonicalUrl: raw.web_url,
      defaultBranch: raw.default_branch || 'main',
      isFork: Boolean(raw.forked_from_project),
      aheadBy: 0,
      behindBy: 0,
      lastActivityAt: raw.last_activity_at || new Date().toISOString(),
    };
  }
}
