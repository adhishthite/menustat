"use client";

import { type CSSProperties, useEffect, useRef, useState } from "react";
import { Choice } from "./bits";
import { followTrack } from "./motion";
import { linePath } from "./Panel";
import { MAC, PRESSURE, type PressureLevel } from "./sim";

const CHIPS = [
  { id: "m1", label: "M1", performance: 4, efficiency: 4 },
  { id: "m4max", label: "M4 Max", performance: 12, efficiency: 4 },
  { id: "m3ultra", label: "M3 Ultra", performance: 24, efficiency: 8 }
] as const;
const CORE_LOAD = [78, 64, 91, 42, 55, 70, 33, 86, 60, 47, 73, 38, 82, 51, 66, 29, 58, 88, 44, 62, 36, 75, 49, 68, 22, 14, 31, 9, 18, 26, 12, 20];

function CpuSource() {
  const [id, setId] = useState<(typeof CHIPS)[number]["id"]>("m4max");
  const chip = CHIPS.find((item) => item.id === id) ?? CHIPS[1];
  const cores = [
    ...CORE_LOAD.slice(0, chip.performance).map((load, index) => ({ name: `P${index}`, load })),
    ...CORE_LOAD.slice(24, 24 + chip.efficiency).map((load, index) => ({ name: `E${index}`, load }))
  ];
  return (
    <article className="block block-cpu" data-metric="cpu" data-track data-layer>
      <div className="block-text" data-layer>
        <h3>Every core gets its own bar</h3>
        <p>
          Total and per-core load come from Mach’s <code>host_processor_info</code>. The plot fits 32 cores and more, and
          labels performance and efficiency cores when macOS reports them.
        </p>
      </div>
      <div className="cores" data-layer data-velocity data-dense={cores.length > 16 || undefined} aria-hidden>
        {cores.map((core, index) => (
          <div key={core.name} data-kind={core.name[0]}>
            <i style={{ "--v": core.load / 100, "--at": index / cores.length } as CSSProperties} />
            <span>{core.name}</span>
          </div>
        ))}
      </div>
      <div className="block-foot">
        <Choice label="Chip" options={CHIPS} value={id} onChange={setId} />
        <span>
          {chip.performance} performance, {chip.efficiency} efficiency
        </span>
      </div>
    </article>
  );
}

const MEMORY = [
  { id: "app", label: "App", value: 6.1, note: "Memory your apps asked for, less what they marked as purgeable." },
  { id: "wired", label: "Wired", value: 2.2, note: "Memory the system must keep in place. It cannot be compressed or swapped." },
  { id: "compressed", label: "Compressed", value: 1.5, note: "Memory macOS has squeezed to make room instead of writing it to disk." }
] as const;

function MemorySource() {
  const [id, setId] = useState<(typeof MEMORY)[number]["id"]>("app");
  const part = MEMORY.find((item) => item.id === id) ?? MEMORY[0];
  const total = MEMORY.reduce((sum, item) => sum + item.value, 0);
  return (
    <article className="block block-memory" data-metric="memory" data-track data-layer>
      <div className="block-text" data-layer>
        <h3>Adds up like Activity Monitor</h3>
        <p>Same formula, so the two agree. Cached files and swap are listed on their own.</p>
      </div>
      <div className="stack" data-layer role="group" aria-label="Parts of used memory">
        {MEMORY.map((item) => (
          <button
            key={item.id}
            type="button"
            aria-pressed={item.id === id}
            style={{ flexGrow: item.value } as CSSProperties}
            onClick={() => setId(item.id)}
          >
            <span>{item.label}</span>
            <b>{item.value.toFixed(1)}</b>
          </button>
        ))}
        <p>
          <span>Used</span>
          <b>{total.toFixed(1)} GB</b>
        </p>
      </div>
      <p className="block-foot block-note" aria-live="polite">
        {part.note}
      </p>
    </article>
  );
}

const SAMPLES = 40;
const trace = (base: number, seed: number, swing: number) =>
  Array.from({ length: SAMPLES }, (_, i) =>
    Math.round(base + swing * Math.sin(i / 4.2 + seed) + swing * 0.5 * Math.sin(i / 1.7 + seed * 2))
  );
const TRACES = [
  { name: "Device", values: trace(66, 0.2, 17) },
  { name: "Renderer", values: trace(48, 0.5, 15) },
  { name: "Tiler", values: trace(24, 1.1, 9) }
];

function GpuSource() {
  const [at, setAt] = useState(27);
  return (
    <article className="block block-gpu" data-metric="gpu" data-track data-layer>
      <div className="block-text" data-layer>
        <h3>Three views of the GPU</h3>
        <p>
          Device, renderer and tiler use from <code>AGXAccelerator</code>, with GPU memory and core count.
        </p>
      </div>
      <div className="traces" data-layer data-velocity>
        <svg viewBox="0 0 300 150" preserveAspectRatio="none" aria-hidden>
          {TRACES.map((item) => (
            <path key={item.name} d={linePath(item.values, 300, 150)} />
          ))}
        </svg>
        <i style={{ left: `${(at / (SAMPLES - 1)) * 100}%` }} />
        <input
          type="range"
          min={0}
          max={SAMPLES - 1}
          value={at}
          aria-label="Read the sample GPU traces at a point in time"
          aria-valuetext={TRACES.map((item) => `${item.name} ${item.values[at]}%`).join(", ")}
          onChange={(event) => setAt(Number(event.target.value))}
          onPointerMove={(event) => {
            if (event.pointerType !== "mouse") return;
            const box = event.currentTarget.getBoundingClientRect();
            setAt(Math.min(SAMPLES - 1, Math.max(0, Math.round(((event.clientX - box.left) / box.width) * (SAMPLES - 1)))));
          }}
        />
      </div>
      <dl className="block-foot trio">
        {TRACES.map((item) => (
          <div key={item.name}>
            <dt>{item.name}</dt>
            <dd>{item.values[at]}%</dd>
          </div>
        ))}
      </dl>
    </article>
  );
}

const LEVELS = PRESSURE.map((label, index) => ({ id: String(index + 1), label }));

function PressureSource() {
  const [level, setLevel] = useState<PressureLevel>(2);
  return (
    <article className="block block-pressure" data-metric="pressure" data-pressure={level} data-track data-layer>
      <div className="block-text" data-layer>
        <h3>The kernel’s own verdict</h3>
        <p>
          Read from <code>kern.memorystatus_vm_pressure_level</code>. MenuStat does not estimate it from free memory.
        </p>
      </div>
      <p className="verdict" data-layer data-velocity aria-live="polite">
        {PRESSURE[level - 1]}
      </p>
      <div className="block-foot">
        <Choice label="Pressure level" options={LEVELS} value={String(level)} onChange={(id) => setLevel(Number(id) as PressureLevel)} />
      </div>
    </article>
  );
}

function FanSource() {
  const [rpm, setRpm] = useState(3200);
  const block = useRef<HTMLElement>(null);
  const rotor = useRef<SVGGElement>(null);

  // Changing playbackRate keeps the blade angle, so the rotor speeds up without a jump.
  useEffect(() => {
    const animation = rotor.current?.getAnimations()[0];
    if (!animation || !block.current) return;
    const rate = rpm / 2400;
    animation.playbackRate = rate;
    if (rpm === 0) return;
    // Scrolling pushes the blades along. A fan that is off stays off.
    return followTrack(block.current, (_, velocity) => {
      const pushed = rate + Math.round(Math.abs(velocity) * 40) / 10;
      if (pushed !== animation.playbackRate) animation.playbackRate = pushed;
    });
  }, [rpm]);

  return (
    <article className="block block-fans" data-metric="fans" data-track data-layer ref={block}>
      <div className="block-text" data-layer>
        <h3>Real RPM, real limits</h3>
        <p>
          <code>AppleSMC</code> reports each fan’s speed, minimum and maximum. A stopped fan reads Off.
        </p>
      </div>
      <div className="fan" data-layer>
        <svg viewBox="-100 -100 200 200" aria-hidden>
          <circle r="97" fill="none" stroke="currentColor" strokeWidth="3" />
          <g ref={rotor} className="rotor">
            {Array.from({ length: 7 }, (_, index) => (
              <path key={index} d="M-4 -27C-2 -46 20 -58 22 -83C6 -91 -14 -89 -27 -79C-14 -64 -22 -44 -17 -22Z" transform={`rotate(${(index * 360) / 7})`} />
            ))}
            <circle r="21" />
          </g>
        </svg>
        <p>
          <b>{rpm === 0 ? "Off" : rpm.toLocaleString("en-US")}</b>
          <span>{rpm === 0 ? "0 RPM" : rpm === MAC.fanMin ? "RPM, minimum" : "RPM, cooling"}</span>
        </p>
      </div>
      <label className="block-foot dial">
        <span>Simulated fan speed</span>
        <input
          type="range"
          min={0}
          max={MAC.fanMax}
          step={1}
          value={rpm}
          style={{ "--v": rpm / MAC.fanMax } as CSSProperties}
          onChange={(event) => {
            const value = Number(event.target.value);
            // A fan is either stopped or at least at its minimum.
            setRpm(value >= MAC.fanMin ? value : value > rpm || value > MAC.fanMin / 2 ? MAC.fanMin : 0);
          }}
        />
      </label>
    </article>
  );
}

const PROCESSES = [
  ["swift-frontend", 214], ["swift-frontend", 187], ["swift-frontend", 121], ["SourceKitService", 68], ["Xcode", 34], ["ibtoold", 18]
] as const;

function Grouping() {
  const [view, setView] = useState<"app" | "process">("app");
  return (
    <div className="grouping" data-track>
      <div className="grouping-text" data-layer>
        <h3>Helpers count toward their app</h3>
        <p>
          A process inside an app bundle is added to the outermost <code>.app</code>, so you see Xcode, not every compiler it started.
          Memory is the physical footprint of each app.
        </p>
        <p>
          MenuStat runs as you and reads the processes you can read. When others are hidden, the list says how many it
          could see.
        </p>
      </div>
      <div className="grouping-demo" data-layer>
        <Choice
          label="Grouping"
          options={[
            { id: "app", label: "As MenuStat shows it" },
            { id: "process", label: "Process by process" }
          ]}
          value={view}
          onChange={setView}
        />
        <ol data-view={view} data-layer>
          {(view === "app" ? [["Xcode", PROCESSES.reduce((sum, [, cpu]) => sum + cpu, 0)] as const] : PROCESSES).map(
            ([name, cpu], index) => (
              <li key={`${view}-${index}`} style={{ "--v": cpu / 642, "--i": index } as CSSProperties}>
                <span>{name}</span>
                <b>{cpu}%</b>
              </li>
            )
          )}
        </ol>
        <p className="fine">Sample values. 100% is one full core.</p>
      </div>
    </div>
  );
}

export function Sources() {
  return (
    <section className="sources" id="sources">
      <div className="intro" data-track>
        <h2 data-layer>Where each number comes from</h2>
        <p data-layer>
          MenuStat asks the kernel and the hardware directly. Try each reading here. These are simulated previews with
          sample values, not readings from your Mac.
        </p>
      </div>
      <div className="mosaic">
        <CpuSource />
        <MemorySource />
        <GpuSource />
        <PressureSource />
        <FanSource />
      </div>
      <Grouping />
    </section>
  );
}
