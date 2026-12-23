"use client";

import { Check, Copy, Cpu, Fan, Gauge, Layers, MemoryStick } from "lucide-react";
import { useEffect, useState } from "react";
import type { Metric } from "./sim";

const ICONS = { cpu: Cpu, memory: MemoryStick, gpu: Layers, pressure: Gauge, fans: Fan };

export function MetricIcon({ metric, size = 16 }: { metric: Metric; size?: number }) {
  const Icon = ICONS[metric];
  return <Icon size={size} strokeWidth={2.1} aria-hidden />;
}

export function Choice<T extends string>({
  label,
  options,
  value,
  onChange
}: {
  label: string;
  options: readonly { id: T; label: string }[];
  value: T;
  onChange: (id: T) => void;
}) {
  return (
    <div className="choice" role="group" aria-label={label}>
      {options.map((option) => (
        <button key={option.id} type="button" aria-pressed={option.id === value} onClick={() => onChange(option.id)}>
          {option.label}
        </button>
      ))}
    </div>
  );
}

export function CopyButton({ text, label }: { text: string; label: string }) {
  const [state, setState] = useState<"idle" | "copied" | "failed">("idle");
  useEffect(() => {
    if (state === "idle") return;
    const timer = window.setTimeout(() => setState("idle"), 2000);
    return () => window.clearTimeout(timer);
  }, [state]);

  return (
    <button
      type="button"
      className="copy"
      aria-label={label}
      onClick={() => {
        navigator.clipboard.writeText(text).then(
          () => setState("copied"),
          () => setState("failed")
        );
      }}
    >
      {state === "copied" ? <Check size={15} aria-hidden /> : <Copy size={15} aria-hidden />}
      <span aria-live="polite">{state === "copied" ? "Copied" : state === "failed" ? "Select and copy" : "Copy"}</span>
    </button>
  );
}
