export interface ContributorNode {
  id: string;
  username: string;
  x: number;
  y: number;
  targetX: number;
  targetY: number;
  primaryColor: string;
  secondaryColor: string;
}

export class QelthrixAvatarSVGManager {
  // Fresh random starting hue every time a repo/group visualization begins
  private sessionHue: number = Math.random() * 360;
  private contributorIndex: number = 0;
  private assignedColors = new Map<string, { primary: string; secondary: string }>();

  /** Generates a distinct random color per session for each new contributor */
  public getColorForContributor(contributorId: string) {
    const existing = this.assignedColors.get(contributorId);
    if (existing) return existing;

    // Golden-angle offset guarantees distinct hues for incoming contributors
    const hue = (this.sessionHue + this.contributorIndex * 137.508) % 360;
    this.contributorIndex++;

    const colors = {
      primary: `hsl(${hue.toFixed(1)}, 88%, 60%)`,
      secondary: `hsl(${((hue + 18) % 360).toFixed(1)}, 82%, 42%)`,
    };

    this.assignedColors.set(contributorId, colors);
    return colors;
  }

  /** Renders an SVG group (<g>) for a moving developer + commit laser beam */
  public renderDeveloperSVG(dev: ContributorNode): string {
    const { primary, secondary } = this.getColorForContributor(dev.id);
    const safeId = dev.id.replace(/[^a-zA-Z0-9]/g, '_');

    return `
      <g id="dev-${safeId}" class="qelthrix-avatar">
        <defs>
          <linearGradient id="grad-${safeId}" x1="0%" y1="0%" x2="100%" y2="100%">
            <stop offset="0%" stop-color="${primary}"/>
            <stop offset="100%" stop-color="${secondary}"/>
          </linearGradient>
        </defs>

        <!-- Commit Beam to Target File -->
        <line x1="${dev.x}" y1="${dev.y}" x2="${dev.targetX}" y2="${dev.targetY}"
              stroke="${primary}" stroke-width="2" stroke-dasharray="5 3" opacity="0.75"/>

        <!-- Avatar Positioned & Scaled at (dev.x, dev.y) -->
        <g transform="translate(${dev.x - 24}, ${dev.y - 24}) scale(0.4)">
          <circle cx="60" cy="60" r="46" fill="${primary}" opacity="0.18"/>
          <path d="M 30 92 C 30 74, 43 66, 60 66 C 77 66, 90 74, 90 92 C 90 97, 85 100, 80 100 L 40 100 C 35 100, 30 97, 30 92 Z"
                fill="url(#grad-${safeId})"/>
          <path d="M 54 80 L 49 85 L 54 90 M 66 80 L 71 85 L 66 90"
                fill="none" stroke="#FFFFFF" stroke-width="2.5" stroke-linecap="round"/>
          <circle cx="60" cy="45" r="17" fill="#0F172A" stroke="url(#grad-${safeId})" stroke-width="3.5"/>
          <rect x="47" y="40" width="26" height="9" rx="4.5" fill="${primary}"/>
          <rect x="37" y="40" width="5" height="11" rx="2.5" fill="${primary}"/>
          <rect x="78" y="40" width="5" height="11" rx="2.5" fill="${primary}"/>
        </g>

        <!-- Contributor Handle Pill -->
        <text x="${dev.x}" y="${dev.y + 26}" fill="#F8FAFC" font-family="-apple-system, SF Pro Text, sans-serif"
              font-size="10" font-weight="600" text-anchor="middle">
          ${dev.username}
        </text>
      </g>
    `;
  }
}
