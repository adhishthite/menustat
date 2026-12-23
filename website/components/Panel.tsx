"use client";

import { X } from "lucide-react";
import { type KeyboardEvent, type RefObject, useRef } from "react";
import { gb, MAC, METRIC_NAME, METRICS, PRESSURE, type Reading, summary, useSim } from "./sim";

const HEADLINE = {
  cpu: "CPU load",
  memory: "Memory used",
  gpu: "GPU use",
  pressure: "Memory pressure",
  fans: "Fan speed"
} as const;

const coreName = (index: number) => (index < MAC.performance ? `P${index}` : `E${index - MAC.performance}`);

export function linePath(values: number[], width: number, height: number) {
  const step = width / (values.length - 1);
  return values
    .map((value, index) => `${index ? "L" : "M"}${(index * step).toFixed(1)} ${(height - (value / 100) * height).toFixed(1)}`)
    .join("");
}

/** A working miniature of the app's panel, driven by the same simulated Mac as the bars. */
export function Panel({ anchor }: { anchor: RefObject<HTMLButtonElement | null> }) {
  const sim = useSim();
  const { now, scenario, metric, setMetric, history } = sim;
  const panel = useRef<HTMLDivElement>(null);
  const current = summary(metric, sim);

  const trend = (reading: Reading) =>
    ({ cpu: reading.cpu, memory: reading.usedPercent, gpu: reading.gpu, pressure: 0, fans: reading.fanPercent })[metric];

  const stats: [string, string][] = {
    cpu: [
      ["User", `${now.user}%`],
      ["System", `${now.system}%`],
      ["Idle", `${100 - now.cpu}%`],
      ["Busiest core", `${Math.max(...now.cores)}%`]
    ],
    memory: [
      ["App", gb(scenario.app)],
      ["Wired", gb(scenario.wired)],
      ["Compressed", gb(scenario.compressed)],
      ["Swap", scenario.swap ? gb(scenario.swap) : "0 MB"]
    ],
    gpu: [
      ["Device", `${now.gpu}%`],
      ["Renderer", `${now.renderer}%`],
      ["Tiler", `${now.tiler}%`],
      ["Memory", gb(scenario.gpuMemory)]
    ],
    pressure: [
      ["Level", `${scenario.pressure} of 3`],
      ["Used", gb(now.used)],
      ["Compressed", gb(scenario.compressed)],
      ["Swap", scenario.swap ? gb(scenario.swap) : "0 MB"]
    ],
    fans: [
      ["State", now.fanState],
      ["Minimum", MAC.fanMin.toLocaleString("en-US")],
      ["Maximum", MAC.fanMax.toLocaleString("en-US")],
      ["Of range", `${now.fanPercent}%`]
    ]
  }[metric] as [string, string][];

  const byMemory = metric === "memory" || metric === "pressure";
  const apps = [...scenario.apps].sort((a, b) => (byMemory ? b.memory - a.memory : b.cpu - a.cpu));
  const most = byMemory ? apps[0].memory : apps[0].cpu;

  const onKeyDown = (event: KeyboardEvent) => {
    const index = METRICS.indexOf(metric);
    const next = event.key === "ArrowRight" ? index + 1 : event.key === "ArrowLeft" ? index - 1 : Number(event.key) - 1;
    if (event.metaKey || event.ctrlKey || event.altKey || !Number.isInteger(next)) return;
    const target = METRICS[(next + METRICS.length) % METRICS.length];
    if (event.key.startsWith("Arrow") || METRICS[next]) {
      event.preventDefault();
      setMetric(target);
      panel.current?.querySelector<HTMLElement>(`#tab-${target}`)?.focus();
    }
  };

  return (
    <div
      ref={panel}
      id="sim-panel"
      className="panel"
      popover="auto"
      role="dialog"
      aria-label="Simulated MenuStat panel"
      onBeforeToggle={() => {
        const box = anchor.current?.getBoundingClientRect();
        if (box) panel.current?.style.setProperty("--anchor", `${Math.round(box.left + box.width / 2)}px`);
      }}
      onToggle={(event) => {
        if (event.newState === "open") panel.current?.querySelector<HTMLElement>("[aria-selected=true]")?.focus();
      }}
    >
      <div className="panel-head">
        <div>
          <strong>{MAC.chip}</strong>
          <span>Simulated preview, not your Mac</span>
        </div>
        <button type="button" popoverTarget="sim-panel" popoverTargetAction="hide" aria-label="Close panel">
          <X size={16} aria-hidden />
        </button>
      </div>

      <div className="tiles" role="tablist" aria-label="Metric" onKeyDown={onKeyDown}>
        {METRICS.map((id) => {
          const tile = summary(id, sim);
          return (
            <button
              key={id}
              id={`tab-${id}`}
              type="button"
              role="tab"
              aria-selected={id === metric}
              aria-controls="sim-detail"
              tabIndex={id === metric ? 0 : -1}
              data-metric={id}
              data-pressure={scenario.pressure}
              onClick={() => setMetric(id)}
            >
              <span>{METRIC_NAME[id]}</span>
              <b>{tile.value}</b>
              <i style={{ "--v": tile.level / 100 } as React.CSSProperties} />
            </button>
          );
        })}
      </div>

      <div id="sim-detail" role="tabpanel" aria-labelledby={`tab-${metric}`} data-metric={metric} data-pressure={scenario.pressure}>
        <div className="well panel-now">
          <div>
            <span>{HEADLINE[metric]}</span>
            <b>{current.value}</b>
          </div>
          {metric === "pressure" ? (
            <ol className="levels">
              {PRESSURE.map((name, index) => (
                <li key={name} data-on={index < scenario.pressure || undefined}>
                  {name}
                </li>
              ))}
            </ol>
          ) : (
            <svg viewBox="0 -2 200 48" preserveAspectRatio="none" aria-hidden>
              <path d={linePath(history.map(trend), 200, 44)} />
            </svg>
          )}
        </div>

        <dl className="well panel-stats">
          {stats.map(([term, detail]) => (
            <div key={term}>
              <dt>{term}</dt>
              <dd>{detail}</dd>
            </div>
          ))}
        </dl>

        {metric === "cpu" && (
          <div className="well panel-cores" aria-hidden>
            {now.cores.map((value, index) => (
              <div key={coreName(index)} data-kind={index < MAC.performance ? "p" : "e"}>
                <i style={{ "--v": value / 100 } as React.CSSProperties} />
                <span>{coreName(index)}</span>
              </div>
            ))}
          </div>
        )}

        <div className="well panel-apps">
          <h3>Top apps by {byMemory ? "memory" : "CPU"}</h3>
          <ol>
            {apps.map((app) => (
              <li key={app.name} style={{ "--v": (byMemory ? app.memory : app.cpu) / most } as React.CSSProperties}>
                <span>{app.name}</span>
                <b>{byMemory ? gb(app.memory) : `${app.cpu}%`}</b>
              </li>
            ))}
          </ol>
        </div>
      </div>
    </div>
  );
}
