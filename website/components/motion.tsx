"use client";

import { useEffect } from "react";

/**
 * One scroll engine for the page.
 *
 * Mark an element with `data-track` to measure it, and the parts that move with `data-layer`. A layer follows its
 * closest track, which can be itself. The engine writes these numbers to the track and its layers, and CSS turns them
 * into transforms:
 *
 *   --section-p  0 when the track is just below the viewport, 0.5 when centered, 1 when just above it. Near the ends
 *                of the page, 0.5 is as close to the center as scrolling can bring it, so nothing rests out of line.
 *   --enter      0 to 1 while the top of the track rises into its reading position
 *   --exit       0 to 1 from the moment the whole track has been in view until it is gone
 *   --scroll-v   -1 to 1, on layers that also have `data-velocity`
 *   --scroll-p   0 to 1 down the page, on the progress rail only
 *
 * They are registered as non-inheriting in globals.css, so a write restyles one element and not its subtree. Their
 * initial values describe the settled layout. Without the engine, the page is simply still.
 */
export type Progress = { section: number; enter: number; exit: number };
type Listener = (progress: Progress, velocity: number) => void;

type Track = {
  element: HTMLElement;
  layers: HTMLElement[];
  lively: HTMLElement[];
  top: number;
  height: number;
  active: boolean;
  written: string;
};

const listeners = new Map<Element, Listener>();

/** Follow a track from an effect, without a render. */
export function followTrack(element: Element, listener: Listener) {
  listeners.set(element, listener);
  return () => {
    if (listeners.get(element) === listener) listeners.delete(element);
  };
}

export const REDUCED_MOTION = "(prefers-reduced-motion: reduce)";

const STIFFNESS = 17; // Natural frequency of the spring, in radians a second. Higher follows the finger more closely.
const FULL_SPEED = 3600; // Pixels a second that count as a velocity of 1.
const READING_LINE = 0.35; // A track has entered when its top is this far down the viewport.

const clamp = (value: number, low = 0, high = 1) => Math.min(high, Math.max(low, value));
const ratio = (value: number, start: number, end: number) => (end <= start ? 1 : clamp((value - start) / (end - start)));

/** Transforms do not change offsetTop, so a track can move and still be measured. */
function pageTop(element: HTMLElement) {
  let top = 0;
  for (let node: HTMLElement | null = element; node; node = node.offsetParent as HTMLElement | null) top += node.offsetTop;
  return top;
}

function start(still: boolean) {
  const root = document.documentElement;
  const rail = document.querySelector<HTMLElement>(".rail");
  const tracks: Track[] = still
    ? []
    : Array.from(document.querySelectorAll<HTMLElement>("[data-track]"), (element) => {
        const layers = [element, ...element.querySelectorAll<HTMLElement>("[data-layer]")].filter(
          (layer) => layer.closest("[data-track]") === element
        );
        return { element, layers, lively: layers.filter((layer) => "velocity" in layer.dataset), top: 0, height: 0, active: false, written: "" };
      });

  let viewport = 0;
  let end = 0;
  let position = window.scrollY;
  let speed = 0;
  let last = 0;
  let frame = 0;
  let railWritten = "";

  const measure = () => {
    viewport = root.clientHeight;
    end = Math.max(1, root.scrollHeight - viewport);
    for (const track of tracks) {
      track.top = pageTop(track.element);
      track.height = track.element.offsetHeight;
    }
  };

  const rest = (track: Track) => {
    track.active = false;
    delete track.element.dataset.moving;
  };

  const write = () => {
    const progress = (position / end).toFixed(4);
    if (progress !== railWritten) {
      railWritten = progress;
      // On the rail, never on <html>: a style change on the root restyles the whole page, at 12 ms a frame.
      rail?.style.setProperty("--scroll-p", progress);
    }

    const velocity = clamp(speed / FULL_SPEED, -1, 1);
    const v = velocity.toFixed(3);
    for (const track of tracks) {
      const { element, top, height } = track;
      const bottom = top + height;
      const center = clamp((top + bottom - viewport) / 2, 0, end);
      const section =
        position <= center ? ratio(position, top - viewport, center) / 2 : 0.5 + ratio(position, center, bottom) / 2;
      // Each track gets one last write at 0 or 1, then stays out of the loop until it is near again.
      const inside = section > 0 && section < 1;
      if (inside !== track.active) {
        if (inside) {
          track.active = true;
          element.dataset.moving = "";
        } else rest(track);
      }
      const enter = ratio(position, top - viewport, Math.min(top - viewport * READING_LINE, end));
      const exit = ratio(position, Math.max(0, bottom - viewport), bottom);
      const values = [section.toFixed(4), enter.toFixed(4), exit.toFixed(4)];
      const pace = inside ? v : "0";
      const written = `${values} ${track.lively.length || listeners.has(element) ? pace : ""}`;
      if (written === track.written) continue;
      track.written = written;
      for (const layer of track.layers) {
        layer.style.setProperty("--section-p", values[0]);
        layer.style.setProperty("--enter", values[1]);
        layer.style.setProperty("--exit", values[2]);
      }
      for (const layer of track.lively) layer.style.setProperty("--scroll-v", pace);
      listeners.get(element)?.({ section, enter, exit }, inside ? velocity : 0);
    }
  };

  const tick = (now: number) => {
    const target = clamp(window.scrollY, 0, end);
    if (still) {
      position = target;
      write();
      frame = 0;
      return;
    }
    const dt = last ? Math.min(0.1, (now - last) / 1000) : 1 / 60;
    last = now;
    // Exact step of a critically damped spring: the same path at 60 and 120 frames a second.
    const offset = position - target;
    const push = (speed + STIFFNESS * offset) * dt;
    const decay = Math.exp(-STIFFNESS * dt);
    position = target + (offset + push) * decay;
    speed = (speed - STIFFNESS * push) * decay;

    const settled = Math.abs(position - target) < 0.1 && Math.abs(speed) < 2;
    if (settled) {
      position = target;
      speed = 0;
    }
    write();
    if (settled) {
      frame = 0;
      last = 0;
      // Dropping will-change lets the browser draw text again at its final scale.
      for (const track of tracks) if (track.active) rest(track);
    } else frame = requestAnimationFrame(tick);
  };

  const wake = () => {
    if (!frame) frame = requestAnimationFrame(tick);
  };
  const remeasure = () => {
    measure();
    wake();
  };

  const observer = new ResizeObserver(remeasure);
  observer.observe(document.body);
  window.addEventListener("resize", remeasure);
  window.addEventListener("scroll", wake, { passive: true });
  measure();
  position = clamp(window.scrollY, 0, end);
  write();

  return () => {
    cancelAnimationFrame(frame);
    observer.disconnect();
    window.removeEventListener("resize", remeasure);
    window.removeEventListener("scroll", wake);
    for (const track of tracks) {
      rest(track);
      for (const layer of track.layers)
        for (const name of ["--section-p", "--enter", "--exit", "--scroll-v"]) layer.style.removeProperty(name);
    }
  };
}

/** Mount once. With Reduce Motion on, only the progress rail follows the page, without the spring. */
export function ScrollEngine() {
  useEffect(() => {
    const preference = window.matchMedia(REDUCED_MOTION);
    let stop = start(preference.matches);
    const restart = () => {
      stop();
      stop = start(preference.matches);
    };
    preference.addEventListener("change", restart);
    return () => {
      preference.removeEventListener("change", restart);
      stop();
    };
  }, []);
  return null;
}
