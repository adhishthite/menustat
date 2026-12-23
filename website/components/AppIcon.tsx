"use client";

import Image from "next/image";
import { type PointerEvent, useEffect, useRef } from "react";
import { METRICS } from "./sim";
import { REDUCED_MOTION } from "./motion";

const SPRING = { stiffness: 170, damping: 13 };
const STEP = 1 / 240;

/**
 * The app icon. Scrolling brings it in and drops one capsule onto each of its five tubes. The pointer tilts it, and a
 * loose spring lets it swing back.
 */
export function AppIcon() {
  const tilt = useRef<HTMLDivElement>(null);
  // x and y are the pointer from -1 to 1 across the icon. light is the strength of the highlight.
  const spring = useRef({ now: [0, 0, 0], speed: [0, 0, 0], target: [0, 0, 0], frame: 0, last: 0 });

  useEffect(() => {
    const state = spring.current;
    return () => cancelAnimationFrame(state.frame);
  }, []);

  const tick = (time: number) => {
    const state = spring.current;
    let left = state.last ? Math.min(0.05, (time - state.last) / 1000) : STEP * 4;
    state.last = time;
    for (; left > 0; left -= STEP) {
      state.now = state.now.map((value, i) => {
        state.speed[i] += ((state.target[i] - value) * SPRING.stiffness - state.speed[i] * SPRING.damping) * STEP;
        return value + state.speed[i] * STEP;
      });
    }
    const settled = state.now.every((value, i) => Math.abs(value - state.target[i]) < 0.001 && Math.abs(state.speed[i]) < 0.01);
    if (settled) state.now = [...state.target];
    ["--px", "--py", "--light"].forEach((name, i) => tilt.current?.style.setProperty(name, state.now[i].toFixed(4)));
    state.frame = settled ? 0 : requestAnimationFrame(tick);
    if (settled) state.last = 0;
  };

  const aim = (target: number[]) => {
    const state = spring.current;
    state.target = target;
    if (!state.frame) state.frame = requestAnimationFrame(tick);
  };

  const onPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    if (event.pointerType === "touch" || window.matchMedia(REDUCED_MOTION).matches) return;
    const box = event.currentTarget.getBoundingClientRect();
    aim([((event.clientX - box.left) / box.width) * 2 - 1, ((event.clientY - box.top) / box.height) * 2 - 1, 1]);
  };

  return (
    <div className="icon" data-track data-layer onPointerMove={onPointerMove} onPointerLeave={() => aim([0, 0, 0])}>
      <div className="icon-tilt" ref={tilt}>
        <Image src="/app-icon.png" alt="MenuStat app icon" width={512} height={512} />
        <span className="icon-sheen" aria-hidden>
          <i />
        </span>
        <span className="icon-drops" data-scheme="dark" data-layer aria-hidden>
          {METRICS.map((metric) => (
            <i key={metric} data-metric={metric} />
          ))}
        </span>
      </div>
    </div>
  );
}
