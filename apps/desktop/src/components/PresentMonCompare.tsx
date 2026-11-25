import { createSignal, For, Show } from "solid-js";
import { ArrowLeftRight, FileSpreadsheet } from "lucide-solid";
import { analyzePresentMon, pickCsvFile } from "../api";
import { PresentMonComparison, PresentMonReport } from "../types";

function isComparison(x: PresentMonReport | PresentMonComparison): x is PresentMonComparison {
  return "baseline" in x && "candidate" in x;
}

export default function PresentMonCompare() {
  const [baselinePath, setBaselinePath] = createSignal("");
  const [candidatePath, setCandidatePath] = createSignal("");
  const [result, setResult] = createSignal<PresentMonReport | PresentMonComparison | null>(null);
  const [loading, setLoading] = createSignal(false);
  const [error, setError] = createSignal<string | null>(null);

  const run = async (a: string, b?: string) => {
    if (!a) return;
    setLoading(true);
    setError(null);
    try {
      const res = await analyzePresentMon(a, b);
      setResult(res);
    } catch (err) {
      setError(String(err));
    } finally {
      setLoading(false);
    }
  };

  const pickBaseline = async () => {
    const p = await pickCsvFile("Select Baseline PresentMon CSV (e.g. without capture app)");
    if (p) {
      setBaselinePath(p);
      await run(p, candidatePath());
    }
  };

  const pickCandidate = async () => {
    const p = await pickCsvFile("Select Candidate PresentMon CSV (e.g. with Medal/overlay)");
    if (p) {
      setCandidatePath(p);
      if (baselinePath()) await run(baselinePath(), p);
    }
  };

  const loadSample = async () => {
    setBaselinePath("sample://league-no-medal.csv");
    setCandidatePath("sample://league-with-medal-overlay.csv");
    await run("sample://league-no-medal.csv", "sample://league-with-medal-overlay.csv");
  };

  return (
    <div class="flex flex-col gap-5">
      <section class="rounded-[var(--radius-panel)] border border-[var(--border-subtle)] bg-[var(--surface-muted)] p-4">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 class="text-sm font-semibold text-[var(--text-primary)]">
              PresentMon Live Telemetry &amp; A/B Proof Comparison
            </h2>
            <p class="mt-0.5 text-xs text-[var(--text-muted)]">
              Compare 2-minute PresentMon captures (e.g. League without Medal vs. with Medal
              overlay) to prove frametime spikes and Hardware Independent Flip drops even when
              average FPS looks identical.
            </p>
          </div>
          <div class="flex items-center gap-2">
            <button
              onClick={pickBaseline}
              disabled={loading()}
              class="inline-flex cursor-pointer items-center gap-1.5 rounded-[var(--radius-control)] bg-[var(--accent-primary)] px-3 py-2 text-xs font-semibold text-[#0b0d10] hover:brightness-110"
            >
              <FileSpreadsheet class="h-3.5 w-3.5" />
              Baseline CSV
            </button>
            <button
              onClick={pickCandidate}
              disabled={loading()}
              class="inline-flex cursor-pointer items-center gap-1.5 rounded-[var(--radius-control)] border border-[var(--border-strong)] bg-[var(--surface-elevated)] px-3 py-2 text-xs text-[var(--text-primary)] hover:bg-[var(--surface-hover)]"
            >
              <ArrowLeftRight class="h-3.5 w-3.5" />
              Compare CSV
            </button>
            <button
              onClick={loadSample}
              class="cursor-pointer rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] px-3 py-2 text-xs text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
            >
              Load A/B Sample
            </button>
          </div>
        </div>
      </section>

      <Show when={error()}>
        <div class="rounded-[var(--radius-panel)] border border-[var(--accent-danger)] bg-[var(--accent-danger-soft)] px-4 py-3 text-xs">
          {error()}
        </div>
      </Show>

      <Show
        when={result()}
        fallback={
          <div class="rounded-[var(--radius-panel)] border border-dashed border-[var(--border-strong)] bg-[var(--surface-muted)] px-8 py-14 text-center">
            <p class="text-sm font-medium text-[var(--text-primary)]">
              Sub-millisecond 144 Hz / 240 Hz ETW PresentMon CSV Analysis
            </p>
            <p class="mt-1.5 text-xs text-[var(--text-muted)]">
              Load one capture to inspect frametime percentiles &amp; PresentMode transitions, or
              two captures for an objective A/B bug report.
            </p>
            <button
              onClick={loadSample}
              class="mt-4 cursor-pointer rounded-[var(--radius-control)] border border-[var(--border-strong)] bg-[var(--surface-elevated)] px-4 py-2 text-xs text-[var(--text-primary)] hover:bg-[var(--surface-hover)]"
            >
              Preview League + Medal A/B Example
            </button>
          </div>
        }
      >
        {(res) => {
          const data = res();
          if (isComparison(data)) {
            return (
              <div class="flex flex-col gap-4">
                <div class="rounded-[var(--radius-panel)] border border-[var(--accent-warn)] bg-[var(--accent-warn-soft)] p-4 text-sm text-[var(--text-primary)]">
                  {data.verdict}
                </div>

                <div class="grid grid-cols-2 gap-3 lg:grid-cols-4">
                  <DeltaCard
                    label="Average FPS Delta"
                    val={`${data.avgFpsDelta >= 0 ? "+" : ""}${data.avgFpsDelta.toFixed(1)} FPS`}
                    bad={data.avgFpsDelta < -5}
                  />
                  <DeltaCard
                    label="1% Low FPS Delta"
                    val={`${data.onePercentLowDelta >= 0 ? "+" : ""}${data.onePercentLowDelta.toFixed(1)} FPS`}
                    bad={data.onePercentLowDelta < -10}
                  />
                  <DeltaCard
                    label="p99 Frametime Delta"
                    val={`${data.p99MsDelta >= 0 ? "+" : ""}${data.p99MsDelta.toFixed(2)} ms`}
                    bad={data.p99MsDelta > 2.5}
                  />
                  <DeltaCard
                    label="Hitch Count Delta"
                    val={`${data.hitchCountDelta >= 0 ? "+" : ""}${data.hitchCountDelta}`}
                    bad={data.hitchCountDelta > 0}
                  />
                </div>

                <div class="grid grid-cols-1 gap-4 lg:grid-cols-2">
                  <SingleRunPanel title="Baseline (A)" rep={data.baseline} />
                  <SingleRunPanel title="Candidate (B)" rep={data.candidate} />
                </div>
              </div>
            );
          }
          return <SingleRunPanel title="PresentMon Capture" rep={data} />;
        }}
      </Show>
    </div>
  );
}

function DeltaCard(props: { label: string; val: string; bad: boolean }) {
  return (
    <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
      <div class="text-xs text-[var(--text-muted)]">{props.label}</div>
      <div
        class="mt-1 font-mono-data text-xl font-semibold"
        style={{ color: props.bad ? "var(--accent-danger)" : "var(--text-primary)" }}
      >
        {props.val}
      </div>
    </div>
  );
}

function SingleRunPanel(props: { title: string; rep: PresentMonReport }) {
  return (
    <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
      <div class="flex items-center justify-between">
        <h3 class="text-sm font-semibold text-[var(--text-primary)]">{props.title}</h3>
        <span class="font-mono-data text-xs text-[var(--text-muted)]">{props.rep.application}</span>
      </div>
      <div class="mt-3 grid grid-cols-3 gap-2 font-mono-data text-xs">
        <div class="rounded-[var(--radius-control)] bg-[var(--surface-primary)] p-2.5">
          <div class="text-[var(--text-muted)]">Avg FPS</div>
          <div class="mt-0.5 text-sm font-semibold">{props.rep.stats.avgFps.toFixed(1)}</div>
        </div>
        <div class="rounded-[var(--radius-control)] bg-[var(--surface-primary)] p-2.5">
          <div class="text-[var(--text-muted)]">1% Low</div>
          <div class="mt-0.5 text-sm font-semibold">
            {props.rep.stats.onePercentLowFps.toFixed(1)}
          </div>
        </div>
        <div class="rounded-[var(--radius-control)] bg-[var(--surface-primary)] p-2.5">
          <div class="text-[var(--text-muted)]">p99 / Max</div>
          <div class="mt-0.5 text-sm font-semibold">
            {props.rep.stats.p99Ms.toFixed(1)} / {props.rep.stats.maxMs.toFixed(1)} ms
          </div>
        </div>
      </div>

      <div class="mt-3 border-t border-[var(--border-subtle)] pt-2.5 text-xs">
        <div class="mb-1.5 text-[var(--text-muted)]">
          PresentMode Breakdown ({props.rep.presentModeDrops} Independent Flip drop(s))
        </div>
        <div class="flex flex-col gap-1 font-mono-data">
          <For each={props.rep.presentModes}>
            {(pm) => (
              <div class="flex items-center justify-between text-[var(--text-secondary)]">
                <span>{pm.mode}</span>
                <span>{pm.percent.toFixed(1)}%</span>
              </div>
            )}
          </For>
        </div>
      </div>
    </div>
  );
}
