export interface CommitBeam {
  startX: number;
  startY: number;
  endX: number;
  endY: number;
  colorHex: number;
  ttl: number;
}

export interface DeveloperAvatar {
  username: string;
  colorHex: number;
  x: number;
  y: number;
  vx: number;
  vy: number;
  targetX: number | null;
  targetY: number | null;
  energy: number;
  beams: CommitBeam[];
}

export class AvatarSimulation {
  private avatars = new Map<string, DeveloperAvatar>();
  private readonly orbitRadius: number;
  private readonly stiffness: number;

  constructor(orbitRadius = 34, stiffness = 7.5) {
    this.orbitRadius = orbitRadius;
    this.stiffness = stiffness;
  }

  private hashColor(name: string): number {
    let hash = 2166136261;
    for (let i = 0; i < name.length; i++) {
      hash ^= name.charCodeAt(i);
      hash = Math.imul(hash, 16777619);
    }
    return ((hash >>> 0) & 0xffffff) | 0x202020;
  }

  public getOrCreate(username: string): DeveloperAvatar {
    let dev = this.avatars.get(username);
    if (!dev) {
      const angle = this.avatars.size * 2.39996;
      dev = {
        username,
        colorHex: this.hashColor(username),
        x: Math.cos(angle) * 140,
        y: Math.sin(angle) * 140,
        vx: 0,
        vy: 0,
        targetX: null,
        targetY: null,
        energy: 0,
        beams: [],
      };
      this.avatars.set(username, dev);
    }
    return dev;
  }

  public onCommit(username: string, nodeX: number, nodeY: number, fileColor: number): void {
    const dev = this.getOrCreate(username);
    const angle = Math.atan2(dev.y - nodeY, dev.x - nodeX);
    dev.targetX = nodeX + Math.cos(angle) * this.orbitRadius;
    dev.targetY = nodeY + Math.sin(angle) * this.orbitRadius;
    dev.energy = 1.0;
    dev.beams.push({
      startX: dev.x,
      startY: dev.y,
      endX: nodeX,
      endY: nodeY,
      colorHex: fileColor,
      ttl: 0.6,
    });
  }

  public update(dt: number): DeveloperAvatar[] {
    const damping = Math.exp(-5.0 * dt);
    const active: DeveloperAvatar[] = [];

    for (const dev of this.avatars.values()) {
      if (dev.targetX !== null && dev.targetY !== null) {
        dev.vx = (dev.vx + (dev.targetX - dev.x) * this.stiffness * dt) * damping;
        dev.vy = (dev.vy + (dev.targetY - dev.y) * this.stiffness * dt) * damping;
      } else {
        dev.vx *= damping;
        dev.vy *= damping;
      }

      dev.x += dev.vx * dt;
      dev.y += dev.vy * dt;
      dev.energy = Math.max(0, dev.energy - dt * 0.45);
      dev.beams = dev.beams.filter((b) => {
        b.ttl -= dt;
        b.startX = dev.x;
        b.startY = dev.y;
        return b.ttl > 0;
      });

      if (dev.energy > 0.02 || dev.beams.length > 0) active.push(dev);
    }
    return active;
  }
}
