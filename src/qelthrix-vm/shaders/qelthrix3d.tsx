import {
  createSignal,
  createEffect,
  onMount,
  onCleanup,
  mergeProps,
  splitProps,
  Show,
  type Component,
  type JSX,
} from "solid-js";

export interface Qelthrix3DProps extends JSX.HTMLAttributes<HTMLDivElement> {
  /** Maximum tilt angle in degrees along X and Y axes */
  maxTilt?: number;
  /** CSS perspective distance in pixels */
  perspective?: number;
  /** Z-axis elevation depth for inner content layers */
  depth?: number;
  /** Scale factor applied when hovered or active */
  hoverScale?: number;
  /** Enable dynamic specular lighting glare overlay */
  glare?: boolean;
  /** Maximum opacity of the glare overlay (0 to 1) */
  maxGlare?: number;
  /** Transition speed in milliseconds when resetting or smoothing */
  speed?: number;
  /** Enable gyroscope/device orientation tracking on mobile */
  gyroscope?: boolean;
  /** Smoothly interpolate values using requestAnimationFrame lerp */
  smooth?: boolean;
  /** Lerp damping factor (0.01 to 1.0) */
  damping?: number;
  /** Lock rotation to a single axis if specified */
  axis?: "x" | "y" | "both";
  /** Invert the tilt direction */
  reverse?: boolean;
  /** Optional callback triggered with normalized tilt coordinates */
  onTilt?: (coords: { x: number; y: number; percentX: number; percentY: number }) => void;
  children?: JSX.Element;
}

interface Vector2D {
  x: number;
  y: number;
}

const DEFAULT_PROPS: Partial<Qelthrix3DProps> = {
  maxTilt: 18,
  perspective: 1100,
  depth: 36,
  hoverScale: 1.03,
  glare: true,
  maxGlare: 0.28,
  speed: 350,
  gyroscope: false,
  smooth: true,
  damping: 0.12,
  axis: "both",
  reverse: false,
};

export const Qelthrix3D: Component<Qelthrix3DProps> = (rawProps) => {
  const merged = mergeProps(DEFAULT_PROPS, rawProps);
  const [local, others] = splitProps(merged, [
    "maxTilt",
    "perspective",
    "depth",
    "hoverScale",
    "glare",
    "maxGlare",
    "speed",
    "gyroscope",
    "smooth",
    "damping",
    "axis",
    "reverse",
    "onTilt",
    "children",
    "style",
    "class",
  ]);

  let containerRef: HTMLDivElement | undefined;
  let rafId: number | undefined;

  const [isHovered, setIsHovered] = createSignal(false);
  const [currentTilt, setCurrentTilt] = createSignal<Vector2D>({ x: 0, y: 0 });
  const [targetTilt, setTargetTilt] = createSignal<Vector2D>({ x: 0, y: 0 });
  const [glarePos, setGlarePos] = createSignal<Vector2D>({ x: 50, y: 50 });
  const [glareOpacity, setGlareOpacity] = createSignal(0);

  const clamp = (val: number, min: number, max: number) =>
    Math.min(Math.max(val, min), max);

  const lerp = (start: number, end: number, factor: number) =>
    start + (end - start) * factor;

  const updateAnimationFrame = () => {
    const target = targetTilt();
    const current = currentTilt();
    const factor = local.smooth ? local.damping! : 1;

    const nextX = lerp(current.x, target.x, factor);
    const nextY = lerp(current.y, target.y, factor);

    setCurrentTilt({ x: nextX, y: nextY });

    const isSettled =
      Math.abs(target.x - nextX) < 0.01 && Math.abs(target.y - nextY) < 0.01;

    if (!isSettled || isHovered()) {
      rafId = requestAnimationFrame(updateAnimationFrame);
    } else {
      setCurrentTilt({ x: target.x, y: target.y });
      rafId = undefined;
    }
  };

  const triggerLoop = () => {
    if (rafId === undefined) {
      rafId = requestAnimationFrame(updateAnimationFrame);
    }
  };

  const computeTiltFromClient = (clientX: number, clientY: number) => {
    if (!containerRef) return;
    const rect = containerRef.getBoundingClientRect();
    const width = rect.width || 1;
    const height = rect.height || 1;

    const percentX = clamp((clientX - rect.left) / width, 0, 1);
    const percentY = clamp((clientY - rect.top) / height, 0, 1);

    const dir = local.reverse ? -1 : 1;
    const max = local.maxTilt!;

    let rotateY = (percentX - 0.5) * 2 * max * dir;
    let rotateX = (0.5 - percentY) * 2 * max * dir;

    if (local.axis === "x") rotateY = 0;
    if (local.axis === "y") rotateX = 0;

    setTargetTilt({ x: rotateX, y: rotateY });
    setGlarePos({ x: percentX * 100, y: percentY * 100 });
    setGlareOpacity(local.maxGlare!);

    local.onTilt?.({ x: rotateX, y: rotateY, percentX, percentY });
    triggerLoop();
  };

  const handlePointerEnter = () => {
    setIsHovered(true);
    triggerLoop();
  };

  const handlePointerMove = (e: PointerEvent) => {
    if (!isHovered()) setIsHovered(true);
    computeTiltFromClient(e.clientX, e.clientY);
  };

  const handlePointerLeave = () => {
    setIsHovered(false);
    setTargetTilt({ x: 0, y: 0 });
    setGlareOpacity(0);
    local.onTilt?.({ x: 0, y: 0, percentX: 0.5, percentY: 0.5 });
    triggerLoop();
  };

  const handleDeviceOrientation = (e: DeviceOrientationEvent) => {
    if (!local.gyroscope || e.beta === null || e.gamma === null) return;
    const dir = local.reverse ? -1 : 1;
    const max = local.maxTilt!;
    const rotateX = clamp(e.beta, -max, max) * dir;
    const rotateY = clamp(e.gamma, -max, max) * dir;
    setTargetTilt({
      x: local.axis === "y" ? 0 : rotateX,
      y: local.axis === "x" ? 0 : rotateY,
    });
    triggerLoop();
  };

  onMount(() => {
    if (local.gyroscope && typeof window !== "undefined") {
      window.addEventListener("deviceorientation", handleDeviceOrientation);
    }
  });

  onCleanup(() => {
    if (rafId !== undefined) cancelAnimationFrame(rafId);
    if (typeof window !== "undefined") {
      window.removeEventListener("deviceorientation", handleDeviceOrientation);
    }
  });

  createEffect(() => {
    if (!isHovered()) {
      setGlareOpacity(0);
    }
  });

  const computedTransform = () => {
    const { x, y } = currentTilt();
    const scale = isHovered() ? local.hoverScale : 1;
    const zLift = isHovered() ? local.depth! * 0.25 : 0;
    return `perspective(${local.perspective}px) rotateX(${x.toFixed(2)}deg) rotateY(${y.toFixed(2)}deg) translateZ(${zLift}px) scale3d(${scale}, ${scale}, ${scale})`;
  };

  return (
    <div
      ref={containerRef}
      {...others}
      class={local.class}
      onPointerEnter={handlePointerEnter}
      onPointerMove={handlePointerMove}
      onPointerLeave={handlePointerLeave}
      style={{
        position: "relative",
        "transform-style": "preserve-3d",
        "will-change": "transform",
        transform: computedTransform(),
        transition: local.smooth
          ? `box-shadow ${local.speed}ms ease-out`
          : `transform ${local.speed}ms cubic-bezier(0.22, 1, 0.36, 1)`,
        ...(typeof local.style === "object" ? local.style : {}),
      }}
    >
      <div
        style={{
          "transform-style": "preserve-3d",
          transform: `translateZ(${local.depth}px)`,
          width: "100%",
          height: "100%",
        }}
      >
        {local.children}
      </div>
      <Show when={local.glare}>
        <div
          aria-hidden="true"
          style={{
            position: "absolute",
            inset: "0",
            "pointer-events": "none",
            "border-radius": "inherit",
            overflow: "hidden",
            opacity: glareOpacity(),
            transition: `opacity ${local.speed}ms ease-out`,
            background: `radial-gradient(circle at ${glarePos().x}% ${glarePos().y}%, rgba(255, 255, 255, 0.9) 0%, rgba(255, 255, 255, 0) 68%)`,
            "mix-blend-mode": "overlay",
            transform: `translateZ(${local.depth! + 1}px)`,
          }}
        />
      </Show>
    </div>
  );
};

export default Qelthrix3D;
