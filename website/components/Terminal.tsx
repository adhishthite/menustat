"use client";

import { type ReactNode, useState } from "react";
import { Choice, CopyButton } from "./bits";
import { gb, MAC, PRESSURE, useSim } from "./sim";

const COMMANDS = {
  dashboard: { command: "menustat dashboard --interval 1", note: "Live, with block gauges. Press q to quit." },
  snapshot: { command: "menustat snapshot --json", note: "One sample as JSON, schema version 2. Shortened here." },
  top: { command: "menustat top --by impact --limit 5", note: "Impact is CPU plus 0.35 times the app’s share of memory." },
  fans: { command: "menustat fans", note: "Speed, state and reported range for each fan." }
} as const;
type Command = keyof typeof COMMANDS;
const TABS = (Object.keys(COMMANDS) as Command[]).map((id) => ({ id, label: id }));

const load = (value: number) => (value < 60 ? "green" : value < 85 ? "amber" : "red");

function Gauge({ percent, tone, plain }: { percent: number; tone: string; plain: boolean }) {
  const filled = Math.round((Math.min(100, Math.max(0, percent)) / 100) * 10);
  return <span data-tone={plain ? undefined : tone}>{"█".repeat(filled) + "░".repeat(10 - filled)}</span>;
}

function useOutput(command: Command, plain: boolean): ReactNode {
  const { now, scenario, tick } = useSim();
  const score = (app: { cpu: number; memory: number }) => app.cpu + (0.35 * app.memory * 100) / MAC.memory;
  const apps = [...scenario.apps].sort((a, b) => score(b) - score(a));
  const available = MAC.memory - now.used;
  const top = [
    "Top by CPU + memory",
    ...apps.map(
      (app, index) =>
        `${`${index + 1}.`.padStart(3)} ${app.name.padEnd(24)}  cpu ${`${app.cpu}%`.padStart(7)}  mem ${gb(app.memory).padStart(9)}  score ${score(app).toFixed(1).padStart(5)}`
    ),
    "Current user only: 412 of 638 processes"
  ].join("\n");
  const fans = `${now.fanState}, ${now.rpm} / ${now.rpm} RPM, range ${MAC.fanMin}-${MAC.fanMax} RPM`;
  const time = `2026-03-04T09:${String(41 + (Math.floor(tick / 60) % 19)).padStart(2, "0")}:${String(tick % 60).padStart(2, "0")}Z`;

  switch (command) {
    case "dashboard":
      return (
        <>
          {`MenuStat ${time}    refresh 1s    press q to quit\n${"-".repeat(80)}\n`}
          {"CPU      "}
          <Gauge percent={now.cpu} tone={load(now.cpu)} plain={plain} />
          {`  ${now.cpu}%  user ${now.user}%  system ${now.system}%  busiest ${Math.max(...now.cores)}%\n`}
          {"Memory   "}
          <Gauge percent={now.usedPercent} tone={["green", "amber", "red"][scenario.pressure - 1]} plain={plain} />
          {`  ${gb(now.used)} / 16 GB  used ${now.usedPercent}%  available ${gb(available)}\n`}
          {"GPU      "}
          <Gauge percent={now.gpu} tone={load(now.gpu)} plain={plain} />
          {`  ${now.gpu}% device, renderer ${now.renderer}%, tiler ${now.tiler}%, memory ${gb(scenario.gpuMemory)}\n`}
          {`Pressure ${PRESSURE[scenario.pressure - 1]} (${scenario.pressure} of 3)\n`}
          {"Fans     "}
          <Gauge percent={now.fanPercent} tone="cyan" plain={plain} />
          {`  ${fans}\n`}
          {`Uptime   4d 03h\n\n${top}`}
        </>
      );
    case "snapshot":
      return `{
  "apps" : { "top_impact" : [ { "name" : "${apps[0].name}", "impact_score" : ${score(apps[0]).toFixed(1)}, ... } ], ... },
  "cpu" : {
    "chip_name" : "${MAC.chip}",
    "core_count" : 10,
    "core_types" : [ "efficiency", "efficiency", "performance", ... ],
    "total_percent" : ${now.cpu},
    ...
  },
  "fans" : { "fans" : [ { "activity" : "spinning", "rpm" : ${now.rpm}, ... } ], ... },
  "gpu" : { "utilization_percent" : ${now.gpu}, ... },
  "memory" : { "used_percent" : ${now.usedPercent}, ... },
  "pressure" : { "level" : ${scenario.pressure}, "title" : "${PRESSURE[scenario.pressure - 1]}", ... },
  "schema_version" : 2,
  ...
}`.replace('"spinning"', now.rpm === 0 ? '"off"' : now.rpm === MAC.fanMin ? '"minimum"' : '"spinning"');
    case "top":
      return top;
    case "fans":
      return [
        `Fans: ${now.fanState}`,
        "Source: AppleSMCKeysEndpoint",
        ...[0, 1].map((fan) => `Fan ${fan}: ${now.rpm} RPM (${now.rpm === 0 ? "Off" : now.rpm === MAC.fanMin ? "Minimum" : "Spinning"}), min ${MAC.fanMin}, max ${MAC.fanMax}, range ${now.fanPercent}%`)
      ].join("\n");
  }
}

export function Terminal() {
  const [id, setId] = useState<Command>("dashboard");
  const [plain, setPlain] = useState(false);
  const output = useOutput(id, plain);
  const { command, note } = COMMANDS[id];
  const typed = plain && id === "dashboard" ? `NO_COLOR=1 ${command}` : command;

  return (
    <section className="cli" id="cli">
      <div className="intro" data-track>
        <h2 data-layer>The same readings in your terminal</h2>
        <p data-layer>
          The <code>menustat</code> command ships inside the app and as its own download. Watch it live, or pipe JSON into
          a script. It only reads: it never opens or changes the app.
        </p>
      </div>
      <div className="terminal" data-track data-layer>
        <div className="terminal-bar">
          <Choice label="Command" options={TABS} value={id} onChange={setId} />
          {id === "dashboard" && (
            <label className="check">
              <input type="checkbox" checked={plain} onChange={(event) => setPlain(event.target.checked)} />
              NO_COLOR
            </label>
          )}
          <CopyButton text={typed} label={`Copy ${typed}`} />
        </div>
        <pre tabIndex={0} role="region" aria-label="Simulated command output">
          <span className="prompt">$ </span>
          <b>{typed}</b>
          {"\n\n"}
          {output}
        </pre>
        <p className="fine">
          {note} Simulated preview, using the sample Mac at the top of this page.
        </p>
      </div>
    </section>
  );
}
