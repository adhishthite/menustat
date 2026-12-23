"use client";

import { ArrowDownToLine } from "lucide-react";
import { type CSSProperties, Fragment } from "react";
import { Choice, MetricIcon } from "./bits";
import { DMG_URL } from "./links";
import { gb, METRIC_NAME, METRICS, type Metric, SCENARIOS, type ScenarioId, summary, useSim } from "./sim";

const OPTIONS = (Object.keys(SCENARIOS) as ScenarioId[]).map((id) => ({ id, label: SCENARIOS[id].label }));

const HEADLINE = "Know why the fans came on.".split(" ");

/** The detail that explains a bar. CSS hides it when the bar is too short to hold it. */
function Inside({ metric }: { metric: Metric }) {
  const { scenario, now } = useSim();
  const rows: Record<Metric, [string, string][]> = {
    cpu: scenario.apps.slice(0, 3).map((app) => [app.name, `${app.cpu}%`]),
    memory: [
      ["App", gb(scenario.app)],
      ["Wired", gb(scenario.wired)],
      ["Compressed", gb(scenario.compressed)]
    ],
    gpu: [
      ["Renderer", `${now.renderer}%`],
      ["Tiler", `${now.tiler}%`],
      ["Memory", gb(scenario.gpuMemory)]
    ],
    pressure: [
      ["Swap", scenario.swap ? gb(scenario.swap) : "0 MB"],
      ["Cached files", gb(scenario.cached)]
    ],
    fans: [
      ["Minimum", "1,200"],
      ["Maximum", "5,779"]
    ]
  };
  return (
    <dl>
      {rows[metric].map(([term, detail]) => (
        <div key={term}>
          <dt>{term}</dt>
          <dd>{detail}</dd>
        </div>
      ))}
    </dl>
  );
}

export function Hero() {
  const sim = useSim();

  return (
    <section className="hero" id="top">
      <div className="hero-copy" data-track>
        <h1 data-layer>
          {HEADLINE.map((word, index) => (
            <Fragment key={word}>
              <span style={{ "--i": index } as CSSProperties}>{word}</span>{" "}
            </Fragment>
          ))}
        </h1>
        <div className="hero-side" data-layer>
          <p>
            MenuStat keeps one live number in your Mac’s menu bar: CPU, memory, GPU, memory pressure or fan speed. Click
            it to see the other four, and the apps using the most.
          </p>
          <div className="actions">
            <a className="button" href={DMG_URL}>
              <ArrowDownToLine size={18} aria-hidden />
              Download for Mac
            </a>
            <button type="button" className="button button-quiet" popoverTarget="sim-panel">
              Open the panel
            </button>
          </div>
          <p className="fine">Free and open source. Apple Silicon, macOS 26 or later.</p>
        </div>
      </div>

      <div className="stage" data-track>
        <div className="stage-controls" data-layer>
          <p>
            <strong>Simulated preview.</strong> Have this Mac
          </p>
          <Choice label="What the simulated Mac is doing" options={OPTIONS} value={sim.scenarioId} onChange={sim.setScenario} />
          <p className="stage-answer" aria-live="polite">
            {sim.scenario.answer}
          </p>
        </div>

        <div className="bars" role="group" aria-label="Choose the menu bar metric">
          {METRICS.map((metric, index) => {
            const { value, level, note } = summary(metric, sim);
            const selected = metric === sim.metric;
            return (
              <button
                key={metric}
                type="button"
                className="bar"
                data-layer
                data-metric={metric}
                data-pressure={sim.scenario.pressure}
                aria-pressed={selected}
                aria-label={`Show ${METRIC_NAME[metric]} in the menu bar. ${value}, ${note}`}
                style={{ "--v": level / 100, "--i": index } as CSSProperties}
                onClick={() => sim.setMetric(metric)}
              >
                <span className="bar-track">
                  <span className="bar-lift">
                    <span className="bar-value">{value}</span>
                    <span className="bar-fill">
                      <Inside metric={metric} />
                    </span>
                  </span>
                </span>
                <span className="bar-foot">
                  <span className="bar-name">
                    <MetricIcon metric={metric} />
                    {METRIC_NAME[metric]}
                  </span>
                  <span className="bar-note">{selected ? "In the menu bar" : note}</span>
                </span>
              </button>
            );
          })}
        </div>
      </div>
    </section>
  );
}
