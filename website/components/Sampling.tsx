"use client";

import { type CSSProperties, useEffect, useRef, useState } from "react";
import { Choice, MetricIcon } from "./bits";
import { METRIC_NAME, METRICS, type Metric, useSim } from "./sim";

const STATES = [
  { id: "open", label: "Panel open" },
  { id: "closed", label: "Panel closed" },
  { id: "asleep", label: "Display asleep" }
] as const;
type State = (typeof STATES)[number]["id"];
type Column = { state: State; metric: Metric };

const EXPLAIN: Record<State, (metric: string) => string> = {
  open: () => "Every visible metric is read, and the app list too.",
  closed: (metric) => `Only ${metric} is read, because it is in the menu bar.`,
  asleep: () => "Nothing is read until the display wakes."
};

const COLUMNS = 48;
const seed: Column[] = Array.from({ length: COLUMNS }, (_, index) => ({
  state: index < 9 ? "open" : index < 24 ? "closed" : index < 32 ? "asleep" : index < 38 ? "closed" : index < 42 ? "open" : "closed",
  metric: "cpu"
}));

export function Sampling() {
  const { tick, metric, setMetric } = useSim();
  const [state, setState] = useState<State>("closed");
  const [columns, setColumns] = useState(seed);
  const latest = useRef<Column>({ state, metric });
  latest.current = { state, metric };

  useEffect(() => {
    if (tick) setColumns((past) => [...past.slice(1), latest.current]);
  }, [tick]);

  const change = (next: Column) => {
    setState(next.state);
    setMetric(next.metric);
    setColumns((past) => [...past.slice(5), ...Array.from({ length: 5 }, () => next)]);
  };

  return (
    <section className="sampling" id="sampling">
      <div className="intro" data-track>
        <h2 data-layer>Close the panel and it goes quiet</h2>
        <p data-layer>
          While the panel is hidden, MenuStat reads only the metric in your menu bar. It stops when the display or the Mac
          sleeps. Idle, it takes about 13 MB of memory and holds no drawing surfaces.
        </p>
      </div>

      <div className="recorder" data-track>
        <div className="recorder-top">
          <Choice label="Simulated state" options={STATES} value={state} onChange={(id) => change({ state: id, metric })} />
          <p aria-live="polite">{EXPLAIN[state](METRIC_NAME[metric])}</p>
        </div>
        <div className="lanes" data-layer data-velocity>
          {[...METRICS, "apps" as const].map((lane, row) => (
            <div className="lane" key={lane} data-metric={lane} style={{ "--i": row } as CSSProperties}>
              {lane === "apps" ? (
                <span className="lane-name">App list</span>
              ) : (
                <button
                  type="button"
                  className="lane-name"
                  aria-pressed={lane === metric}
                  aria-label={`Put ${METRIC_NAME[lane]} in the menu bar`}
                  onClick={() => change({ state, metric: lane })}
                >
                  <MetricIcon metric={lane} />
                  {METRIC_NAME[lane]}
                </button>
              )}
              <div className="ticks" aria-hidden>
                {columns.map((column, index) => (
                  <i
                    key={index}
                    data-on={column.state === "open" || (column.state === "closed" && column.metric === lane) || undefined}
                  />
                ))}
              </div>
            </div>
          ))}
        </div>
        <p className="fine" data-layer>
          Simulated preview. Each mark is one reading, newest on the right. Choose a metric to put it in the menu bar.
          Fan limits are cached, so a fan reading takes two SMC calls.
        </p>
      </div>
    </section>
  );
}
