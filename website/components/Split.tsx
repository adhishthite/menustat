"use client";

import { ChevronsLeftRight } from "lucide-react";
import Image from "next/image";
import { type KeyboardEvent, type PointerEvent, useEffect, useRef } from "react";
import { followTrack } from "./motion";

const clamp = (value: number) => Math.min(96, Math.max(4, value));

function Side({ theme }: { theme: "light" | "dark" }) {
  return (
    <>
      <h2 data-track data-layer>The same panel, day and night</h2>
      <div className="split-row">
        <dl className="keys" data-track data-layer>
          <div>
            <dt>Click the number</dt>
            <dd>Opens the panel under the menu bar. Esc closes it.</dd>
          </div>
          <div>
            <dt>
              <kbd>⌘1</kbd> to <kbd>⌘5</kbd>
            </dt>
            <dd>Jump between CPU, memory, GPU, pressure and fans.</dd>
          </div>
          <div>
            <dt>
              <kbd>⌘,</kbd>
            </dt>
            <dd>Pick the menu bar metric, the visible sections, and a refresh of 1, 5 or 30 seconds.</dd>
          </div>
        </dl>
        <figure data-track data-layer>
          <Image
            src={theme === "dark" ? "/menustat-panel.png" : "/menustat-panel-light.png"}
            alt={`MenuStat panel in ${theme === "dark" ? "Dark" : "Light"} appearance: CPU 42%, memory 60%, GPU 31%, pressure Normal, fans 3,200 RPM, with per-core activity and top apps`}
            width={1280}
            height={1440}
          />
          <figcaption>The real panel, rendered with sample data</figcaption>
        </figure>
        <dl className="keys" data-track data-layer>
          <div>
            <dt>Even color</dt>
            <dd>Metric colors share one lightness in each appearance, so none stands out by accident. Critical pressure is the one exception.</dd>
          </div>
          <div>
            <dt>Readable</dt>
            <dd>Text meets WCAG AA contrast in both. Animation follows Reduce Motion.</dd>
          </div>
          <div>
            <dt>Right-click</dt>
            <dd>Turn on Launch at Login, or quit.</dd>
          </div>
        </dl>
      </div>
    </>
  );
}

const START = 50;
const SWEEP = 52; // Percent of the width the divider covers while the section crosses the viewport.

/**
 * Both appearances are rendered whole. The divider only moves the clip edge of the dark one.
 * Scrolling carries the divider across until someone takes hold of it. From then on it is theirs.
 */
export function Split() {
  const root = useRef<HTMLElement>(null);
  const dark = useRef<HTMLDivElement>(null);
  const divider = useRef<HTMLDivElement>(null);
  const handle = useRef<HTMLDivElement>(null);
  const x = useRef(START);
  const taken = useRef(false);

  // The position lives in the DOM, not in state, so neither a scroll nor a drag renders.
  const move = (next: number) => {
    x.current = clamp(next);
    const percent = Math.round(x.current);
    dark.current?.style.setProperty("--x", `${x.current.toFixed(2)}%`);
    divider.current?.style.setProperty("--x", `${x.current.toFixed(2)}%`);
    handle.current?.setAttribute("aria-valuenow", String(percent));
    handle.current?.setAttribute("aria-valuetext", `${percent}% Light, ${100 - percent}% Dark`);
  };

  useEffect(() => {
    if (!root.current) return;
    return followTrack(root.current, ({ section }) => {
      if (!taken.current) move(START + (0.5 - section) * SWEEP);
    });
  }, []);

  const take = () => {
    taken.current = true;
  };

  const drag = (event: PointerEvent<HTMLDivElement>) => {
    const box = root.current?.getBoundingClientRect();
    if (box && event.currentTarget.hasPointerCapture(event.pointerId)) {
      move(((event.clientX - box.left) / box.width) * 100);
    }
  };

  const onKeyDown = (event: KeyboardEvent) => {
    const at = x.current;
    const next = { ArrowLeft: at - 4, ArrowDown: at - 4, ArrowRight: at + 4, ArrowUp: at + 4, Home: 0, End: 100 }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    move(next);
  };

  return (
    <section className="split" id="panel" ref={root} data-track>
      <div className="split-side" data-scheme="light">
        <Side theme="light" />
      </div>
      <div className="split-side" data-scheme="dark" ref={dark} aria-hidden inert>
        <Side theme="dark" />
      </div>
      <div className="split-divider" ref={divider}>
        <div
          ref={handle}
          className="split-handle"
          role="slider"
          tabIndex={0}
          aria-label="Light and Dark divider"
          aria-valuemin={4}
          aria-valuemax={96}
          aria-valuenow={START}
          aria-valuetext={`${START}% Light, ${100 - START}% Dark`}
          onFocus={take}
          onKeyDown={onKeyDown}
          onPointerDown={(event) => {
            take();
            event.currentTarget.setPointerCapture(event.pointerId);
          }}
          onPointerMove={drag}
        >
          <span>
            <ChevronsLeftRight size={20} aria-hidden />
          </span>
        </div>
      </div>
    </section>
  );
}
