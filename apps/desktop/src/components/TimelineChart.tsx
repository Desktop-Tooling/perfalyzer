import { createEffect, createSignal, onCleanup, onMount } from "solid-js";
import { FrameSample, HitchEvent } from "../types";

interface TimelineChartProps {
  frames: FrameSample[];
  events: HitchEvent[];
  nominalFrameMs: number;
  selectedEventId: number | null;
  playheadMs: number | null;
  onSeekMs: (ms: number) => void;
  onSelectEvent: (ev: HitchEvent) => void;
}

export default function TimelineChart(props: TimelineChartProps) {
  let canvasRef: HTMLCanvasElement | undefined;
  let containerRef: HTMLDivElement | undefined;
  const [hoverInfo, setHoverInfo] = createSignal<{
    x: number;
    ptsMs: number;
    effectiveMs: number;
    visualMad: number;
    isDuplicate: boolean;
    isVfrGap: boolean;
  } | null>(null);
  const [canvasWidth, setCanvasWidth] = createSignal(860);

  const height = 220;
  const pad = { top: 18, right: 16, bottom: 28, left: 48 };

  const totalDurationMs = () => {
    const f = props.frames;
    if (f.length === 0) return 1000;
    return Math.max(100, f[f.length - 1].ptsMs + props.nominalFrameMs);
  };

  const maxFrameMs = () => {
    let m = Math.max(50, props.nominalFrameMs * 3.5);
    for (const f of props.frames) {
      if (f.effectiveMs > m) m = f.effectiveMs;
      if (f.ptsDeltaMs > m) m = f.ptsDeltaMs;
    }
    for (const e of props.events) {
      if (e.kind !== "sub_target_cadence_zone" && e.durationMs > m) {
        m = e.durationMs;
      }
    }
    return Math.min(350, Math.ceil(m / 10) * 10 + 10);
  };

  const draw = () => {
    const canvas = canvasRef;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    const w = canvasWidth();
    const dpr = window.devicePixelRatio || 1;
    canvas.width = Math.floor(w * dpr);
    canvas.height = Math.floor(height * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    const plotW = w - pad.left - pad.right;
    const plotH = height - pad.top - pad.bottom;
    const durMs = totalDurationMs();
    const maxY = maxFrameMs();

    const xOf = (ms: number) => pad.left + (ms / durMs) * plotW;
    const yOf = (ms: number) => pad.top + plotH - (Math.min(ms, maxY) / maxY) * plotH;

    // Background
    ctx.fillStyle = "#0e1217";
    ctx.fillRect(0, 0, w, height);

    // Horizontal grid lines
    const yTicks = [props.nominalFrameMs, 33.3, 50, 100, maxY].filter(
      (v, i, arr) => v <= maxY && arr.findIndex((o) => Math.abs(o - v) < 6) === i
    );
    ctx.font = '11px "JetBrains Mono Variable", monospace';
    ctx.textAlign = "right";
    ctx.textBaseline = "middle";

    for (const tick of yTicks) {
      const y = yOf(tick);
      ctx.strokeStyle =
        Math.abs(tick - props.nominalFrameMs) < 1
          ? "rgba(52, 195, 143, 0.25)"
          : "rgba(255, 255, 255, 0.06)";
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(pad.left, y);
      ctx.lineTo(w - pad.right, y);
      ctx.stroke();

      ctx.fillStyle =
        Math.abs(tick - props.nominalFrameMs) < 1 ? "#34c38f" : "#6b7788";
      ctx.fillText(`${tick.toFixed(0)}ms`, pad.left - 8, y);
    }

    // Active-motion subtle band at bottom
    const frames = props.frames;
    if (frames.length > 1) {
      ctx.fillStyle = "rgba(90, 169, 230, 0.08)";
      ctx.beginPath();
      ctx.moveTo(xOf(frames[0].ptsMs), pad.top + plotH);
      for (const f of frames) {
        const mh = Math.min(1, f.motionEnvelope / 18) * (plotH * 0.28);
        ctx.lineTo(xOf(f.ptsMs), pad.top + plotH - mh);
      }
      ctx.lineTo(xOf(frames[frames.length - 1].ptsMs), pad.top + plotH);
      ctx.closePath();
      ctx.fill();
    }

    // Highlight event spans
    for (const ev of props.events) {
      const x1 = xOf(ev.startMs);
      const x2 = Math.max(x1 + 3, xOf(ev.endMs));
      const selected = props.selectedEventId === ev.id;
      const color =
        ev.kind === "vfr_timestamp_gap"
          ? "rgba(90, 169, 230,"
          : ev.severity === "severe"
          ? "rgba(232, 93, 93,"
          : "rgba(229, 154, 56,";

      ctx.fillStyle = `${color}${selected ? "0.32)" : "0.14)"}`;
      ctx.fillRect(x1, pad.top, x2 - x1, plotH);

      if (selected) {
        ctx.strokeStyle = `${color}0.9)`;
        ctx.lineWidth = 1.5;
        ctx.strokeRect(x1, pad.top, x2 - x1, plotH);
      }
    }

    // Frame-time trace
    if (frames.length > 1) {
      ctx.strokeStyle = "#d5dde8";
      ctx.lineWidth = 1.35;
      ctx.beginPath();
      frames.forEach((f, idx) => {
        const x = xOf(f.ptsMs);
        const y = yOf(Math.max(f.effectiveMs, f.ptsDeltaMs));
        if (idx === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      });
      ctx.stroke();

      // Spike dots
      for (const f of frames) {
        if (f.effectiveMs >= props.nominalFrameMs * 1.8 || f.isVfrGap) {
          const x = xOf(f.ptsMs);
          const y = yOf(Math.max(f.effectiveMs, f.ptsDeltaMs));
          ctx.fillStyle = f.isVfrGap
            ? "#5aa9e6"
            : f.effectiveMs >= 80
            ? "#e85d5d"
            : "#e59a38";
          ctx.beginPath();
          ctx.arc(x, y, 3.2, 0, Math.PI * 2);
          ctx.fill();
        }
      }
    }

    // Playhead
    if (props.playheadMs !== null && props.playheadMs >= 0) {
      const px = xOf(props.playheadMs);
      ctx.strokeStyle = "#ffffff";
      ctx.lineWidth = 1.25;
      ctx.beginPath();
      ctx.moveTo(px, pad.top);
      ctx.lineTo(px, pad.top + plotH);
      ctx.stroke();
    }

    // X-axis time labels
    ctx.fillStyle = "#6b7788";
    ctx.textAlign = "center";
    ctx.textBaseline = "top";
    const steps = 6;
    for (let i = 0; i <= steps; i++) {
      const ms = (durMs / steps) * i;
      ctx.fillText(`${(ms / 1000).toFixed(1)}s`, xOf(ms), height - 18);
    }
  };

  onMount(() => {
    if (!containerRef) return;
    const ro = new ResizeObserver((entries) => {
      for (const e of entries) {
        if (e.contentRect.width > 120) {
          setCanvasWidth(Math.floor(e.contentRect.width));
        }
      }
    });
    ro.observe(containerRef);
    onCleanup(() => ro.disconnect());
  });

  createEffect(() => {
    // Track reactive dependencies explicitly
    props.frames;
    props.events;
    props.selectedEventId;
    props.playheadMs;
    canvasWidth();
    draw();
  });

  const handlePointer = (e: MouseEvent, isClick: boolean) => {
    if (!canvasRef || props.frames.length === 0) return;
    const rect = canvasRef.getBoundingClientRect();
    const x = e.clientX - rect.left;
    const plotW = canvasWidth() - pad.left - pad.right;
    const ratio = Math.max(0, Math.min(1, (x - pad.left) / plotW));
    const ms = ratio * totalDurationMs();

    if (isClick) {
      // Snap to nearby hitch event if clicked close to one
      const near = props.events.find(
        (ev) => ms >= ev.startMs - 150 && ms <= ev.endMs + 150
      );
      if (near) {
        props.onSelectEvent(near);
      } else {
        props.onSeekMs(ms);
      }
      return;
    }

    // Find closest frame sample
    let closest = props.frames[0];
    let bestDiff = Math.abs(closest.ptsMs - ms);
    for (const f of props.frames) {
      const d = Math.abs(f.ptsMs - ms);
      if (d < bestDiff) {
        bestDiff = d;
        closest = f;
      }
    }
    setHoverInfo({
      x,
      ptsMs: closest.ptsMs,
      effectiveMs: closest.effectiveMs,
      visualMad: closest.visualMad,
      isDuplicate: closest.isDuplicate,
      isVfrGap: closest.isVfrGap,
    });
  };

  return (
    <div ref={containerRef} class="relative w-full select-none">
      <div class="mb-2 flex items-center justify-between text-xs text-[var(--text-muted)]">
        <div class="flex items-center gap-4">
          <span class="inline-flex items-center gap-1.5">
            <span class="h-2 w-2 rounded-full bg-[#d5dde8]" />
            Effective Frame Time (ms)
          </span>
          <span class="inline-flex items-center gap-1.5">
            <span class="h-2 w-2 rounded-full bg-[var(--accent-warn)]" />
            Game Duplicate Hitch
          </span>
          <span class="inline-flex items-center gap-1.5">
            <span class="h-2 w-2 rounded-full bg-[var(--accent-info)]" />
            VFR / Encoder PTS Gap
          </span>
          <span class="inline-flex items-center gap-1.5">
            <span class="h-2 w-2 rounded-sm bg-[rgba(90,169,230,0.35)]" />
            Scene Motion Activity
          </span>
        </div>
        <span class="font-mono-data">Click timeline to scrub or inspect hitch</span>
      </div>

      <canvas
        ref={canvasRef}
        style={{ width: "100%", height: `${height}px` }}
        class="block cursor-crosshair rounded-[var(--radius-panel)] border border-[var(--border-subtle)]"
        onMouseMove={(e) => handlePointer(e, false)}
        onMouseLeave={() => setHoverInfo(null)}
        onClick={(e) => handlePointer(e, true)}
      />

      {hoverInfo() && (
        <div
          class="pointer-events-none absolute top-8 rounded-[var(--radius-control)] border border-[var(--border-strong)] bg-[var(--surface-elevated)] px-2.5 py-1.5 text-xs font-mono-data text-[var(--text-primary)]"
          style={{
            left: `${Math.min(canvasWidth() - 210, Math.max(52, hoverInfo()!.x + 12))}px`,
          }}
        >
          <div>t = {(hoverInfo()!.ptsMs / 1000).toFixed(2)}s</div>
          <div>frame = {hoverInfo()!.effectiveMs.toFixed(1)} ms</div>
          <div class="text-[var(--text-muted)]">
            motion MAD = {hoverInfo()!.visualMad.toFixed(2)}
            {hoverInfo()!.isDuplicate ? " (DUP)" : ""}
            {hoverInfo()!.isVfrGap ? " (VFR GAP)" : ""}
          </div>
        </div>
      )}
    </div>
  );
}
