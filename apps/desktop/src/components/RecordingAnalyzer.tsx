import { createSignal, For, Show } from "solid-js";
import {
  AlertTriangle,
  CheckCircle2,
  Download,
  FileVideo,
  Info,
  Play,
  SlidersHorizontal,
} from "lucide-solid";
import {
  analyzeVideo,
  exportMarkdownReport,
  isTauriRuntime,
  mediaUrlForPath,
  pickVideoFile,
} from "../api";
import { HitchEvent, VideoAnalysisReport } from "../types";
import TimelineChart from "./TimelineChart";

export default function RecordingAnalyzer() {
  const [videoPath, setVideoPath] = createSignal("");
  const [targetGameFps, setTargetGameFps] = createSignal(144);
  const [dupMad, setDupMad] = createSignal(0.85);
  const [motionMad, setMotionMad] = createSignal(2.2);
  const [ptsOnly, setPtsOnly] = createSignal(false);
  const [showAdvanced, setShowAdvanced] = createSignal(false);

  const [loading, setLoading] = createSignal(false);
  const [error, setError] = createSignal<string | null>(null);
  const [toast, setToast] = createSignal<string | null>(null);
  const [report, setReport] = createSignal<VideoAnalysisReport | null>(null);
  const [selectedEvent, setSelectedEvent] = createSignal<HitchEvent | null>(null);
  const [playheadMs, setPlayheadMs] = createSignal<number | null>(null);

  let videoEl: HTMLVideoElement | undefined;

  const runAnalysis = async (pathToRun: string) => {
    if (!pathToRun) return;
    setLoading(true);
    setError(null);
    setSelectedEvent(null);
    try {
      const res = await analyzeVideo(pathToRun, {
        targetGameFps: targetGameFps(),
        dupMad: dupMad(),
        motionMad: motionMad(),
        ptsOnly: ptsOnly(),
      });
      setReport(res);
      if (res.events.length > 0) {
        setSelectedEvent(res.events[0]);
      }
    } catch (err) {
      setError(String(err));
    } finally {
      setLoading(false);
    }
  };

  const handleBrowse = async () => {
    const picked = await pickVideoFile();
    if (picked) {
      setVideoPath(picked);
      await runAnalysis(picked);
    }
  };

  const handleLoadSample = async () => {
    const sample = "sample://league-1080p60-hevc-medal.mp4";
    setVideoPath(sample);
    await runAnalysis(sample);
  };

  const seekVideoTo = (ms: number) => {
    setPlayheadMs(ms);
    if (videoEl) {
      const targetSec = Math.max(0, ms / 1000 - 0.35);
      videoEl.currentTime = targetSec;
      videoEl.play().catch(() => {});
    }
  };

  const handleSelectEvent = (ev: HitchEvent) => {
    setSelectedEvent(ev);
    seekVideoTo(ev.startMs);
  };

  const handleExport = async () => {
    const r = report();
    if (!r) return;
    try {
      const msg = await exportMarkdownReport(videoPath(), targetGameFps(), r);
      setToast(msg);
      setTimeout(() => setToast(null), 4000);
    } catch (err) {
      setError(String(err));
    }
  };

  const verdictStyle = (v: string) => {
    switch (v) {
      case "smooth":
        return { bg: "var(--accent-ok-soft)", fg: "var(--accent-ok)", label: "SMOOTH" };
      case "minor_hitches":
        return { bg: "var(--accent-warn-soft)", fg: "var(--accent-warn)", label: "MINOR HITCHES" };
      case "stutter_detected":
        return { bg: "var(--accent-warn-soft)", fg: "var(--accent-warn)", label: "STUTTER DETECTED" };
      default:
        return { bg: "var(--accent-danger-soft)", fg: "var(--accent-danger)", label: "SEVERE STUTTER" };
    }
  };

  const kindLabel = (kind: string) => {
    switch (kind) {
      case "game_duplicate_hitch":
        return "Game Duplicate";
      case "vfr_timestamp_gap":
        return "VFR / Encoder Gap";
      case "sub_target_cadence_zone":
        return "Sub-60 Cadence";
      case "motion_jump_anomaly":
        return "Motion Jump";
      default:
        return kind;
    }
  };

  const videoSrc = () => mediaUrlForPath(videoPath());

  return (
    <div class="flex flex-col gap-5">
      {/* Top control bar */}
      <section class="rounded-[var(--radius-panel)] border border-[var(--border-subtle)] bg-[var(--surface-muted)] p-4">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div class="flex min-w-0 flex-1 items-center gap-3">
            <button
              onClick={handleBrowse}
              disabled={loading()}
              class="inline-flex cursor-pointer items-center gap-2 rounded-[var(--radius-control)] bg-[var(--accent-primary)] px-3.5 py-2 text-sm font-semibold text-[#0b0d10] transition hover:brightness-110 disabled:opacity-50"
            >
              <FileVideo class="h-4 w-4" />
              {loading() ? "Analyzing..." : "Open Recording"}
            </button>

            <button
              onClick={handleLoadSample}
              disabled={loading()}
              class="cursor-pointer rounded-[var(--radius-control)] border border-[var(--border-strong)] bg-[var(--surface-elevated)] px-3 py-2 text-xs font-medium text-[var(--text-secondary)] transition hover:bg-[var(--surface-hover)] hover:text-[var(--text-primary)]"
            >
              Load 60fps Sample
            </button>

            <div class="min-w-0 flex-1 truncate font-mono-data text-xs text-[var(--text-muted)]">
              {videoPath() || "Select an MP4, MKV, MOV, or WebM recording captured by Medal, OBS, or Game Bar"}
            </div>
          </div>

          <div class="flex items-center gap-2.5">
            <label class="flex items-center gap-2 text-xs text-[var(--text-secondary)]">
              <span>Game Hz</span>
              <select
                value={targetGameFps()}
                onChange={(e) => setTargetGameFps(Number(e.currentTarget.value))}
                class="rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] px-2 py-1.5 font-mono-data text-xs text-[var(--text-primary)]"
              >
                <option value={60}>60 Hz</option>
                <option value={120}>120 Hz</option>
                <option value={144}>144 Hz</option>
                <option value={165}>165 Hz</option>
                <option value={240}>240 Hz</option>
                <option value={360}>360 Hz</option>
              </select>
            </label>

            <button
              onClick={() => setShowAdvanced(!showAdvanced())}
              class="inline-flex cursor-pointer items-center gap-1.5 rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] px-2.5 py-1.5 text-xs text-[var(--text-secondary)] hover:border-[var(--border-strong)] hover:text-[var(--text-primary)]"
            >
              <SlidersHorizontal class="h-3.5 w-3.5" />
              Thresholds
            </button>

            <Show when={report()}>
              <button
                onClick={handleExport}
                class="inline-flex cursor-pointer items-center gap-1.5 rounded-[var(--radius-control)] border border-[var(--border-strong)] bg-[var(--surface-elevated)] px-3 py-1.5 text-xs font-medium text-[var(--text-primary)] hover:bg-[var(--surface-hover)]"
              >
                <Download class="h-3.5 w-3.5" />
                Export Evidence
              </button>
            </Show>
          </div>
        </div>

        <Show when={showAdvanced()}>
          <div class="mt-3.5 flex flex-wrap items-center gap-5 border-t border-[var(--border-subtle)] pt-3.5 text-xs text-[var(--text-secondary)]">
            <label class="flex items-center gap-2">
              <span>Duplicate MAD &le;</span>
              <input
                type="number"
                step="0.05"
                min="0.1"
                max="5.0"
                value={dupMad()}
                onInput={(e) => setDupMad(Number(e.currentTarget.value))}
                class="w-20 rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] px-2 py-1 font-mono-data text-[var(--text-primary)]"
              />
            </label>
            <label class="flex items-center gap-2">
              <span>Active Motion MAD &ge;</span>
              <input
                type="number"
                step="0.2"
                min="0.5"
                max="15.0"
                value={motionMad()}
                onInput={(e) => setMotionMad(Number(e.currentTarget.value))}
                class="w-20 rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] px-2 py-1 font-mono-data text-[var(--text-primary)]"
              />
            </label>
            <label class="flex cursor-pointer items-center gap-2">
              <input
                type="checkbox"
                checked={ptsOnly()}
                onChange={(e) => setPtsOnly(e.currentTarget.checked)}
              />
              <span>PTS-only (skip ffmpeg visual frame diff)</span>
            </label>
            <Show when={videoPath()}>
              <button
                onClick={() => runAnalysis(videoPath())}
                class="cursor-pointer rounded-[var(--radius-control)] border border-[var(--border-strong)] px-2.5 py-1 text-xs text-[var(--text-primary)] hover:bg-[var(--surface-hover)]"
              >
                Re-run
              </button>
            </Show>
          </div>
        </Show>
      </section>

      <Show when={error()}>
        <div class="rounded-[var(--radius-panel)] border border-[var(--accent-danger)] bg-[var(--accent-danger-soft)] px-4 py-3 text-xs text-[var(--text-primary)]">
          {error()}
        </div>
      </Show>

      <Show when={toast()}>
        <div class="rounded-[var(--radius-panel)] border border-[var(--accent-ok)] bg-[var(--accent-ok-soft)] px-4 py-2.5 text-xs text-[var(--text-primary)]">
          {toast()}
        </div>
      </Show>

      <Show
        when={report()}
        fallback={
          <div class="flex flex-col items-center justify-center rounded-[var(--radius-panel)] border border-dashed border-[var(--border-strong)] bg-[var(--surface-muted)] px-8 py-16 text-center">
            <p class="text-base font-semibold text-[var(--text-primary)]">
              2-Layer Frame-Timing Analysis (ffprobe PTS + Motion-Gated Visual Diff)
            </p>
            <p class="mt-2 max-w-xl text-sm text-[var(--text-secondary)]">
              Detects game freezes hidden inside Constant Frame Rate (CFR) 60 fps recordings,
              separates recorder/encoder VFR timestamp gaps from game-side stalls, and filters out
              static menus automatically.
            </p>
            <div class="mt-5 flex items-center gap-3">
              <button
                onClick={handleBrowse}
                class="cursor-pointer rounded-[var(--radius-control)] bg-[var(--accent-primary)] px-4 py-2 text-sm font-semibold text-[#0b0d10] hover:brightness-110"
              >
                Analyze a Recording
              </button>
              <button
                onClick={handleLoadSample}
                class="cursor-pointer rounded-[var(--radius-control)] border border-[var(--border-strong)] bg-[var(--surface-elevated)] px-4 py-2 text-sm text-[var(--text-primary)] hover:bg-[var(--surface-hover)]"
              >
                Inspect Sample Report
              </button>
            </div>
          </div>
        }
      >
        {(r) => {
          const vs = verdictStyle(r().verdict);
          return (
            <>
              {/* Verdict + KPI strip */}
              <section class="grid grid-cols-1 gap-3 lg:grid-cols-6">
                <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4 lg:col-span-2">
                  <div class="flex items-center gap-2">
                    <span
                      class="inline-flex items-center gap-1.5 rounded-[var(--radius-control)] px-2 py-0.5 font-mono-data text-xs font-semibold"
                      style={{ background: vs.bg, color: vs.fg }}
                    >
                      {r().verdict === "smooth" ? (
                        <CheckCircle2 class="h-3.5 w-3.5" />
                      ) : (
                        <AlertTriangle class="h-3.5 w-3.5" />
                      )}
                      {vs.label}
                    </span>
                    <span class="font-mono-data text-xs text-[var(--text-muted)]">
                      {r().metadata.width}x{r().metadata.height} {r().metadata.codec.toUpperCase()} ·{" "}
                      {r().metadata.nominalFps.toFixed(0)} FPS ({r().metadata.captureRateMode})
                    </span>
                  </div>
                  <p class="mt-2 text-sm text-[var(--text-primary)]">{r().verdictSummary}</p>
                </div>

                <KpiTile
                  label="Hitches Detected"
                  value={`${r().stats.hitchCount}`}
                  sub={`${r().stats.gameDuplicateHitches} game dup · ${r().stats.vfrGapHitches} VFR gap`}
                />
                <KpiTile
                  label="Worst Hitch"
                  value={`${r().stats.worstHitchMs.toFixed(1)} ms`}
                  sub={`Total stalled: ${r().stats.totalHitchMs.toFixed(0)} ms`}
                />
                <KpiTile
                  label="1% Low Effective"
                  value={`${r().stats.onePercentLowFps.toFixed(1)} FPS`}
                  sub={`p99: ${r().stats.p99Ms.toFixed(1)} ms · median: ${r().stats.medianMs.toFixed(1)} ms`}
                />
                <KpiTile
                  label="Active Motion"
                  value={`${r().stats.activeMotionPercent.toFixed(0)}%`}
                  sub={`Analyzed in ${r().analysisElapsedMs.toFixed(0)} ms`}
                />
              </section>

              {/* Timeline Chart */}
              <section class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
                <TimelineChart
                  frames={r().frames}
                  events={r().events}
                  nominalFrameMs={r().metadata.nominalFrameMs || 16.67}
                  selectedEventId={selectedEvent()?.id ?? null}
                  playheadMs={playheadMs()}
                  onSeekMs={seekVideoTo}
                  onSelectEvent={handleSelectEvent}
                />
              </section>

              {/* Events Table + Video Scrubber */}
              <section class="grid grid-cols-1 gap-4 xl:grid-cols-12">
                <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4 xl:col-span-7">
                  <div class="mb-3 flex items-center justify-between">
                    <h3 class="text-sm font-semibold text-[var(--text-primary)]">
                      Detected Frame-Timing Events ({r().events.length})
                    </h3>
                    <span class="font-mono-data text-xs text-[var(--text-muted)]">
                      Click any event to inspect
                    </span>
                  </div>

                  <Show
                    when={r().events.length > 0}
                    fallback={
                      <p class="py-8 text-center text-sm text-[var(--text-muted)]">
                        No frame-timing anomalies detected in active motion segments.
                      </p>
                    }
                  >
                    <div class="max-h-[340px] overflow-auto">
                      <table class="w-full border-collapse text-left text-xs">
                        <thead>
                          <tr class="border-b border-[var(--border-subtle)] text-[var(--text-muted)]">
                            <th class="py-2 pr-3 font-medium">#</th>
                            <th class="py-2 pr-3 font-medium">Time</th>
                            <th class="py-2 pr-3 font-medium">Duration</th>
                            <th class="py-2 pr-3 font-medium">Type</th>
                            <th class="py-2 pr-3 font-medium">Likely Source</th>
                            <th class="py-2 font-medium">Details</th>
                          </tr>
                        </thead>
                        <tbody>
                          <For each={r().events}>
                            {(ev) => {
                              const active = () => selectedEvent()?.id === ev.id;
                              return (
                                <tr
                                  onClick={() => handleSelectEvent(ev)}
                                  class={`cursor-pointer border-b border-[var(--border-subtle)] transition ${
                                    active()
                                      ? "bg-[var(--surface-hover)]"
                                      : "hover:bg-[var(--surface-elevated)]"
                                  }`}
                                >
                                  <td class="py-2.5 pr-3 font-mono-data text-[var(--text-muted)]">
                                    {ev.id}
                                  </td>
                                  <td class="py-2.5 pr-3 font-mono-data text-[var(--text-primary)]">
                                    {(ev.startMs / 1000).toFixed(2)}s
                                  </td>
                                  <td class="py-2.5 pr-3 font-mono-data font-semibold text-[var(--accent-warn)]">
                                    {ev.durationMs.toFixed(1)} ms
                                  </td>
                                  <td class="py-2.5 pr-3 text-[var(--text-secondary)]">
                                    {kindLabel(ev.kind)}
                                  </td>
                                  <td class="py-2.5 pr-3 font-mono-data text-[var(--text-muted)]">
                                    {ev.likelySource}
                                  </td>
                                  <td class="py-2.5 text-[var(--text-secondary)]">{ev.summary}</td>
                                </tr>
                              );
                            }}
                          </For>
                        </tbody>
                      </table>
                    </div>
                  </Show>
                </div>

                {/* Video preview & capture caveats */}
                <div class="flex flex-col gap-4 xl:col-span-5">
                  <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
                    <div class="mb-2.5 flex items-center justify-between">
                      <h3 class="text-sm font-semibold text-[var(--text-primary)]">
                        Clip Verification Scrubber
                      </h3>
                      <Show when={selectedEvent()}>
                        {(ev) => (
                          <button
                            onClick={() => seekVideoTo(ev().startMs)}
                            class="inline-flex cursor-pointer items-center gap-1 font-mono-data text-xs text-[var(--accent-primary)] hover:underline"
                          >
                            <Play class="h-3 w-3" />
                            Jump to {(ev().startMs / 1000).toFixed(2)}s
                          </button>
                        )}
                      </Show>
                    </div>

                    <Show
                      when={videoSrc()}
                      fallback={
                        <div class="flex h-48 flex-col items-center justify-center rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] p-4 text-center text-xs text-[var(--text-muted)]">
                          <p>
                            {isTauriRuntime()
                              ? "Open a local recording file to scrub and verify exact hitches in-app."
                              : "Sample dataset preview — local video playback activates automatically inside the Tauri desktop app."}
                          </p>
                        </div>
                      }
                    >
                      {(src) => (
                        <video
                          ref={videoEl}
                          src={src()}
                          controls
                          onTimeUpdate={(e) => setPlayheadMs(e.currentTarget.currentTime * 1000)}
                          class="aspect-video w-full rounded-[var(--radius-control)] bg-black"
                        />
                      )}
                    </Show>
                  </div>

                  {/* Honest capture-rate caveats */}
                  <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
                    <div class="mb-2 flex items-center gap-2 text-xs font-semibold text-[var(--text-secondary)]">
                      <Info class="h-3.5 w-3.5 text-[var(--accent-info)]" />
                      Capture-Rate Interpretation Notes
                    </div>
                    <ul class="m-0 list-disc space-y-1.5 pl-4 text-xs text-[var(--text-muted)]">
                      <For each={r().captureNotes}>{(note) => <li>{note}</li>}</For>
                    </ul>
                  </div>
                </div>
              </section>
            </>
          );
        }}
      </Show>
    </div>
  );
}

function KpiTile(props: { label: string; value: string; sub: string }) {
  return (
    <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
      <div class="text-xs text-[var(--text-muted)]">{props.label}</div>
      <div class="mt-1 font-mono-data text-xl font-semibold text-[var(--text-primary)]">
        {props.value}
      </div>
      <div class="mt-1 font-mono-data text-[11px] text-[var(--text-muted)]">{props.sub}</div>
    </div>
  );
}
