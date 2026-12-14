import React, { useEffect, useRef, useState } from 'react';
type Physics = { stiffness: number; damping: number; maxSpeed: number; orbit: number };
type Avatar = { id: string; color: string; x: number; y: number; vx: number; vy: number; tx: number; ty: number; physics: Physics };
const PRESETS: Physics[] = [
  { stiffness: 0.08, damping: 0.82, maxSpeed: 6, orbit: 0.2 },
  { stiffness: 0.16, damping: 0.72, maxSpeed: 9, orbit: 0.9 },
  { stiffness: 0.05, damping: 0.9, maxSpeed: 4.5, orbit: 1.5 },
];
function hashId(id: string): number {
  let h = 2166136261;
  for (let i = 0; i < id.length; i++) h = Math.imul(h ^ id.charCodeAt(i), 16777619);
  return Math.abs(h);
}
export function makeAvatar(id: string, tx: number, ty: number): Avatar {
  const h = hashId(id), base = PRESETS[h % PRESETS.length], scale = 0.85 + (h % 35) / 100;
  return {
    id, tx, ty, x: tx + ((h % 120) - 60), y: ty + (((h >> 4) % 120) - 60), vx: 0, vy: 0,
    color: `hsl(${h % 360} 70% 56%)`,
    physics: {
      stiffness: base.stiffness * scale,
      damping: Math.min(0.95, base.damping + ((h % 9) - 4) * 0.01),
      maxSpeed: base.maxSpeed * scale,
      orbit: base.orbit * (0.7 + (h % 6) * 0.1),
    },
  };
}
export function AvatarPhysicsLayer({ initial }: { initial: Avatar[] }) {
  const [avatars, setAvatars] = useState<Avatar[]>(initial);
  const raf = useRef<number>(0);
  useEffect(() => setAvatars(initial), [initial]);
  useEffect(() => {
    const step = () => {
      setAvatars((prev) => prev.map((a) => {
        const dx = a.tx - a.x, dy = a.ty - a.y, dist = Math.hypot(dx, dy) || 1;
        let vx = (a.vx + dx * a.physics.stiffness - (dy / dist) * a.physics.orbit) * a.physics.damping;
        let vy = (a.vy + dy * a.physics.stiffness + (dx / dist) * a.physics.orbit) * a.physics.damping;
        const speed = Math.hypot(vx, vy);
        if (speed > a.physics.maxSpeed) { vx = (vx / speed) * a.physics.maxSpeed; vy = (vy / speed) * a.physics.maxSpeed; }
        return { ...a, x: a.x + vx, y: a.y + vy, vx, vy };
      }));
      raf.current = requestAnimationFrame(step);
    };
    raf.current = requestAnimationFrame(step);
    return () => cancelAnimationFrame(raf.current);
  }, []);
  return (
    <svg viewBox="0 0 640 360" width="100%" height="360">
      {avatars.map((a) => <circle key={a.id} cx={a.x} cy={a.y} r={8} fill={a.color}><title>{a.id}</title></circle>)}
    </svg>
  );
    }
