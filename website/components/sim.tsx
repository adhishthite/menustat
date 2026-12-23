"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";

export const METRICS = ["cpu", "memory", "gpu", "pressure", "fans"] as const;
export type Metric = (typeof METRICS)[number];
export const METRIC_NAME: Record<Metric, string> = {
  cpu: "CPU",
  memory: "Memory",
  gpu: "GPU",
  pressure: "Pressure",
  fans: "Fans"
};

export const PRESSURE = ["Normal", "Warning", "Critical"] as const;
export type PressureLevel = 1 | 2 | 3;

/** Sample machine, matching the published panel renders. */
export const MAC = { chip: "Apple M1 Pro", performance: 8, efficiency: 2, gpuCores: 14, memory: 16, fanMin: 1200, fanMax: 5779 };
const CORES = MAC.performance + MAC.efficiency;

/** CPU is the share of one core, so an app can exceed 100. Memory is in GB. */
export type App = { name: string; cpu: number; memory: number };

type Scenario = {
  label: string;
  answer: string;
  user: number;
  system: number;
  app: number;
  wired: number;
  compressed: number;
  cached: number;
  swap: number;
  gpu: number;
  gpuMemory: number;
  pressure: PressureLevel;
  rpm: number;
  apps: App[];
};

export const SCENARIOS = {
  idle: {
    label: "Sit idle",
    answer: "Nothing to explain. The fans are off.",
    user: 4, system: 2,
    app: 4.2, wired: 1.9, compressed: 0.4, cached: 5.1, swap: 0,
    gpu: 3, gpuMemory: 0.31, pressure: 1, rpm: 0,
    apps: [
      { name: "Safari", cpu: 14, memory: 1.42 },
      { name: "Music", cpu: 6, memory: 0.38 },
      { name: "Mail", cpu: 3, memory: 0.51 },
      { name: "Notes", cpu: 1, memory: 0.22 },
      { name: "Finder", cpu: 1, memory: 0.14 }
    ]
  },
  build: {
    label: "Build in Xcode",
    answer: "Xcode is using more than six of the ten cores.",
    user: 74, system: 13,
    app: 7.4, wired: 2.3, compressed: 2.1, cached: 2.6, swap: 1.2,
    gpu: 24, gpuMemory: 0.72, pressure: 2, rpm: 4180,
    apps: [
      { name: "Xcode", cpu: 642, memory: 4.86 },
      { name: "Simulator", cpu: 96, memory: 1.31 },
      { name: "Safari", cpu: 31, memory: 1.12 },
      { name: "Terminal", cpu: 8, memory: 0.19 },
      { name: "Music", cpu: 5, memory: 0.36 }
    ]
  },
  video: {
    label: "Export a video",
    answer: "The GPU is busy, and Final Cut Pro leads the CPU list.",
    user: 38, system: 9,
    app: 6.8, wired: 2.6, compressed: 0.9, cached: 4.3, swap: 0.2,
    gpu: 83, gpuMemory: 3.18, pressure: 1, rpm: 3460,
    apps: [
      { name: "Final Cut Pro", cpu: 318, memory: 4.24 },
      { name: "Safari", cpu: 22, memory: 1.08 },
      { name: "Finder", cpu: 9, memory: 0.16 },
      { name: "Music", cpu: 5, memory: 0.35 },
      { name: "Notes", cpu: 1, memory: 0.21 }
    ]
  },
  tabs: {
    label: "Open 200 tabs",
    answer: "Fans at minimum. Memory is the problem, and Safari holds most of it.",
    user: 23, system: 11,
    app: 10.1, wired: 2.2, compressed: 2.8, cached: 0.6, swap: 6.8,
    gpu: 22, gpuMemory: 1.24, pressure: 3, rpm: 1200,
    apps: [
      { name: "Safari", cpu: 188, memory: 8.93 },
      { name: "Mail", cpu: 24, memory: 0.57 },
      { name: "Music", cpu: 6, memory: 0.33 },
      { name: "Notes", cpu: 2, memory: 0.2 },
      { name: "Finder", cpu: 1, memory: 0.13 }
    ]
  }
} satisfies Record<string, Scenario>;

export type ScenarioId = keyof typeof SCENARIOS;

export type Reading = {
  cpu: number;
  user: number;
  system: number;
  cores: number[];
  used: number;
  usedPercent: number;
  gpu: number;
  renderer: number;
  tiler: number;
  rpm: number;
  fanPercent: number;
  fanState: "Off" | "Minimum" | "Cooling";
};

const clamp = (value: number, low: number, high: number) => Math.min(high, Math.max(low, value));

// Offsets add up to zero, so the mean of the cores is the total.
const CORE_OFFSETS = [0.62, 0.4, 0.75, 0.18, -0.12, 0.3, -0.38, -0.05, -0.92, -0.78];

/** Smooth, repeatable variation. A pure function of the tick keeps server and client markup equal. */
const wave = (tick: number, seed: number) => (Math.sin(tick * 0.9 + seed) + Math.sin(tick * 0.37 + seed * 2.3)) / 2;

function read(scenario: Scenario, tick: number): Reading {
  const base = scenario.user + scenario.system;
  const cpu = clamp(Math.round(base + wave(tick, 1) * Math.min(6, base * 0.35)), 1, 100);
  const system = Math.round((cpu * scenario.system) / base);
  const spread = Math.min(cpu, 100 - cpu);
  const cores = CORE_OFFSETS.map((offset, index) =>
    Math.round(clamp(cpu + offset * spread + wave(tick, index + 3) * spread * 0.2, 0, 100))
  );
  const used = scenario.app + scenario.wired + scenario.compressed;
  const gpu = clamp(Math.round(scenario.gpu + wave(tick, 5) * Math.min(4, scenario.gpu * 0.4)), 0, 100);
  const rpm = scenario.rpm > MAC.fanMin ? Math.round(scenario.rpm + wave(tick, 8) * 36) : scenario.rpm;
  return {
    cpu,
    user: cpu - system,
    system,
    cores,
    used,
    usedPercent: Math.round((used / MAC.memory) * 100),
    gpu,
    renderer: Math.max(0, gpu - 1),
    tiler: Math.max(0, gpu - 2),
    rpm,
    fanPercent: rpm === 0 ? 0 : Math.round(((rpm - MAC.fanMin) / (MAC.fanMax - MAC.fanMin)) * 100),
    fanState: rpm === 0 ? "Off" : rpm <= MAC.fanMin ? "Minimum" : "Cooling"
  };
}

const HISTORY = 48;

type Sim = {
  tick: number;
  scenarioId: ScenarioId;
  scenario: Scenario;
  setScenario: (id: ScenarioId) => void;
  metric: Metric;
  setMetric: (metric: Metric) => void;
  now: Reading;
  history: Reading[];
};

const SimContext = createContext<Sim | null>(null);

export function SimProvider({ children }: { children: React.ReactNode }) {
  const [scenarioId, setScenarioId] = useState<ScenarioId>("build");
  const [metric, setMetric] = useState<Metric>("cpu");
  const [tick, setTick] = useState(0);
  const [history, setHistory] = useState(() =>
    Array.from({ length: HISTORY }, (_, index) => read(SCENARIOS.build, index - HISTORY + 1))
  );

  const push = useCallback((id: ScenarioId, at: number) => {
    setTick(at);
    setHistory((past) => [...past.slice(1), read(SCENARIOS[id], at)]);
  }, []);

  useEffect(() => {
    const still = window.matchMedia("(prefers-reduced-motion: reduce)");
    const timer = window.setInterval(() => {
      if (!document.hidden && !still.matches) push(scenarioId, tick + 1);
    }, 1000);
    return () => window.clearInterval(timer);
  }, [push, scenarioId, tick]);

  const value = useMemo<Sim>(
    () => ({
      tick,
      scenarioId,
      scenario: SCENARIOS[scenarioId],
      setScenario: (id) => {
        setScenarioId(id);
        push(id, tick + 1);
      },
      metric,
      setMetric,
      now: history[history.length - 1],
      history
    }),
    [tick, scenarioId, metric, history, push]
  );

  return <SimContext value={value}>{children}</SimContext>;
}

export function useSim() {
  const sim = useContext(SimContext);
  if (!sim) throw new Error("useSim needs a SimProvider");
  return sim;
}

export const gb = (value: number) => (value < 1 ? `${(value * 1000).toFixed(1)} MB` : `${value.toFixed(2)} GB`);

/** What the menu bar, tiles and bars show for a metric. */
export function summary(metric: Metric, sim: Pick<Sim, "now" | "scenario">) {
  const { now, scenario } = sim;
  switch (metric) {
    case "cpu":
      return { value: `${now.cpu}%`, level: now.cpu, note: `${CORES} cores` };
    case "memory":
      return { value: `${now.usedPercent}%`, level: now.usedPercent, note: `${now.used.toFixed(2)} GB` };
    case "gpu":
      return { value: `${now.gpu}%`, level: now.gpu, note: `${MAC.gpuCores} cores` };
    case "pressure":
      return {
        value: PRESSURE[scenario.pressure - 1],
        level: (scenario.pressure / 3) * 100,
        note: `Level ${scenario.pressure} of 3`
      };
    case "fans":
      return {
        value: now.rpm === 0 ? "Off" : now.rpm.toLocaleString("en-US"),
        level: now.fanPercent,
        note: now.rpm === 0 ? "0 RPM" : `RPM, ${now.fanState.toLowerCase()}`
      };
  }
}
