from dataclasses import dataclass, field
import hashlib
import math
from typing import Dict, List, Optional, Tuple


@dataclass
class CommitBeam:
    start: Tuple[float, float]
    end: Tuple[float, float]
    color_hex: int
    ttl: float = 0.6


@dataclass
class DeveloperAvatar:
    username: str
    color_hex: int
    x: float = 0.0
    y: float = 0.0
    vx: float = 0.0
    vy: float = 0.0
    target_x: Optional[float] = None
    target_y: Optional[float] = None
    energy: float = 0.0
    active_beams: List[CommitBeam] = field(default_factory=list)


class AvatarController:
    def __init__(self, orbit_radius: float = 34.0, stiffness: float = 7.5) -> None:
        self.avatars: Dict[str, DeveloperAvatar] = {}
        self.orbit_radius = orbit_radius
        self.stiffness = stiffness

    def _color_from_name(self, name: str) -> int:
        digest = hashlib.sha256(name.encode("utf-8")).hexdigest()
        return int(digest[:6], 16) | 0x202020

    def get_or_create(self, username: str) -> DeveloperAvatar:
        if username not in self.avatars:
            idx = len(self.avatars)
            angle = idx * 2.39996
            self.avatars[username] = DeveloperAvatar(
                username=username,
                color_hex=self._color_from_name(username),
                x=math.cos(angle) * 140.0,
                y=math.sin(angle) * 140.0,
            )
        return self.avatars[username]

    def assign_commit(self, username: str, node_x: float, node_y: float, file_color: int) -> None:
        dev = self.get_or_create(username)
        angle = math.atan2(dev.y - node_y, dev.x - node_x)
        dev.target_x = node_x + math.cos(angle) * self.orbit_radius
        dev.target_y = node_y + math.sin(angle) * self.orbit_radius
        dev.energy = 1.0
        dev.active_beams.append(
            CommitBeam(start=(dev.x, dev.y), end=(node_x, node_y), color_hex=file_color)
        )

    def step(self, dt: float) -> None:
        damping = math.exp(-5.0 * dt)
        for dev in self.avatars.values():
            if dev.target_x is not None and dev.target_y is not None:
                dx = dev.target_x - dev.x
                dy = dev.target_y - dev.y
                dev.vx = (dev.vx + dx * self.stiffness * dt) * damping
                dev.vy = (dev.vy + dy * self.stiffness * dt) * damping
            else:
                dev.vx *= damping
                dev.vy *= damping

            dev.x += dev.vx * dt
            dev.y += dev.vy * dt
            dev.energy = max(0.0, dev.energy - dt * 0.45)

            surviving: List[CommitBeam] = []
            for beam in dev.active_beams:
                beam.ttl -= dt
                if beam.ttl > 0.0:
                    beam.start = (dev.x, dev.y)
                    surviving.append(beam)
            dev.active_beams = surviving

    def serialize_frame(self) -> List[dict]:
        return [
            {
                "user": d.username,
                "x": round(d.x, 2),
                "y": round(d.y, 2),
                "color": d.color_hex,
                "energy": round(d.energy, 3),
                "beams": [(b.start, b.end, b.color_hex, round(b.ttl, 2)) for b in d.active_beams],
            }
            for d in self.avatars.values()
            if d.energy > 0.02 or d.active_beams
        ]
