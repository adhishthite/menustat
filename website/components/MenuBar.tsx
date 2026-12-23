"use client";

import { Moon, Sun } from "lucide-react";
import Image from "next/image";
import { useRef } from "react";
import { MetricIcon } from "./bits";
import { DMG_URL } from "./links";
import { Panel } from "./Panel";
import { METRIC_NAME, summary, useSim } from "./sim";

const NAV = [
  ["Sources", "#sources"],
  ["Sampling", "#sampling"],
  ["CLI", "#cli"],
  ["Panel", "#panel"]
] as const;

function toggleTheme() {
  const root = document.documentElement;
  const dark = getComputedStyle(root).colorScheme === "dark" ||
    (!root.dataset.theme && window.matchMedia("(prefers-color-scheme: dark)").matches);
  const apply = () => {
    root.dataset.theme = dark ? "light" : "dark";
    try {
      localStorage.setItem("theme", root.dataset.theme);
    } catch {
      // Storage can be blocked. The choice then lasts for this visit.
    }
  };
  if (!document.startViewTransition || window.matchMedia("(prefers-reduced-motion: reduce)").matches) apply();
  else document.startViewTransition(apply);
}

export function MenuBar() {
  const sim = useSim();
  const readout = useRef<HTMLButtonElement>(null);
  const { value } = summary(sim.metric, sim);

  return (
    <>
      <header className="menubar">
        <a className="menubar-brand" href="#top">
          <Image src="/app-icon.png" alt="" width={26} height={26} priority />
          MenuStat
        </a>
        <nav aria-label="Page">
          {NAV.map(([label, href]) => (
            <a key={href} href={href}>
              {label}
            </a>
          ))}
        </nav>
        <div className="menubar-extras">
          <button
            ref={readout}
            type="button"
            className="readout"
            data-metric={sim.metric}
            popoverTarget="sim-panel"
            aria-label={`Open the simulated panel. ${METRIC_NAME[sim.metric]} ${value}`}
          >
            <span key={sim.metric} className="readout-in">
              <MetricIcon metric={sim.metric} />
              {value}
            </span>
          </button>
          <button type="button" className="theme" onClick={toggleTheme} aria-label="Switch between Light and Dark">
            <Sun className="theme-sun" size={17} aria-hidden />
            <Moon className="theme-moon" size={17} aria-hidden />
          </button>
          <a className="menubar-get" href={DMG_URL}>
            Download
          </a>
        </div>
        <span className="rail" aria-hidden />
      </header>
      <Panel anchor={readout} />
    </>
  );
}
