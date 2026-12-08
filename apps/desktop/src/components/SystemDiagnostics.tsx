import { UpdatesDiagnosticsBox } from "./UpdatesDiagnosticsBox";
import { createSignal, For, onMount, Show } from "solid-js";
import { Monitor, RefreshCw, ShieldCheck } from "lucide-solid";
import { runDiagnostics } from "../api";
import { FindingSeverity, SystemDiagnosticReport } from "../types";

export default function SystemDiagnostics() {
  const [report, setReport] = createSignal<SystemDiagnosticReport | null>(null);
  const [loading, setLoading] = createSignal(false);
  const [error, setError] = createSignal<string | null>(null);

  const scan = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await runDiagnostics();
      setReport(res);
    } catch (err) {
      setError(String(err));
    } finally {
      setLoading(false);
    }
  };

  onMount(() => {
    scan();
  });

  const badgeStyle = (sev: FindingSeverity) => {
    switch (sev) {
      case "suspect":
        return { bg: "var(--accent-danger-soft)", fg: "var(--accent-danger)", label: "SUSPECT" };
      case "warning":
        return { bg: "var(--accent-warn-soft)", fg: "var(--accent-warn)", label: "WARNING" };
      case "ok":
        return { bg: "var(--accent-ok-soft)", fg: "var(--accent-ok)", label: "OK" };
      default:
        return { bg: "var(--accent-info-soft)", fg: "var(--accent-info)", label: "INFO" };
    }
  };

  return (
    <div class="flex flex-col gap-5">
      <section class="flex flex-wrap items-center justify-between gap-3 rounded-[var(--radius-panel)] border border-[var(--border-subtle)] bg-[var(--surface-muted)] p-4">
        <div>
          <div class="flex items-center gap-2 text-sm font-semibold text-[var(--text-primary)]">
            <ShieldCheck class="h-4 w-4 text-[var(--accent-ok)]" />
            Vanguard-Safe User-Mode System Culprit Scan
          </div>
          <p class="mt-0.5 text-xs text-[var(--text-muted)]">
            Zero kernel drivers and zero game process injection — inspects active capture/overlay
            pipelines, Windows Game Mode &amp; Game DVR, display refresh/VRR geometry, storage cache
            minifilters, and 30-day WHEA hardware logs.
          </p>
        </div>

        <button
          onClick={scan}
          disabled={loading()}
          class="inline-flex cursor-pointer items-center gap-2 rounded-[var(--radius-control)] bg-[var(--accent-primary)] px-3.5 py-2 text-xs font-semibold text-[#0b0d10] transition hover:brightness-110 disabled:opacity-50"
        >
          <RefreshCw class={`h-3.5 w-3.5 ${loading() ? "animate-spin" : ""}`} />
          {loading() ? "Scanning..." : "Rescan System"}
        </button>
      </section>

      <Show when={error()}>
        <div class="rounded-[var(--radius-panel)] border border-[var(--accent-danger)] bg-[var(--accent-danger-soft)] px-4 py-3 text-xs">
          {error()}
        </div>
      </Show>

      <Show when={report()}>
        {(r) => (
          <>
            <Show when={r().displays.length > 0}>
              <section class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
                <div class="mb-3 flex items-center gap-2 text-xs font-semibold uppercase tracking-wider text-[var(--text-muted)]">
                  <Monitor class="h-3.5 w-3.5" />
                  Active Display Geometry &amp; VRR Targets
                </div>
                <div class="grid grid-cols-1 gap-3 md:grid-cols-2 lg:grid-cols-3">
                  <For each={r().displays}>
                    {(d) => (
                      <div class="rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] p-3">
                        <div class="flex items-center justify-between">
                          <span class="text-xs font-semibold text-[var(--text-primary)]">
                            {d.monitorName}
                          </span>
                          {d.isPrimary && (
                            <span class="font-mono-data text-[10px] text-[var(--accent-primary)]">
                              PRIMARY
                            </span>
                          )}
                        </div>
                        <div class="mt-1 font-mono-data text-sm text-[var(--text-secondary)]">
                          {d.width} &times; {d.height} @ {d.refreshHz} Hz
                        </div>
                        {d.refreshHz >= 100 && (
                          <div class="mt-1 font-mono-data text-[11px] text-[var(--text-muted)]">
                            Recommended VRR cap: {d.refreshHz - 3} FPS
                          </div>
                        )}
                      </div>
                    )}
                  </For>
                </div>
              </section>
            </Show>

            <section class="flex flex-col gap-3">
              <For each={r().findings}>
                {(f) => {
                  const st = badgeStyle(f.severity);
                  return (
                    <div class="rounded-[var(--radius-panel)] bg-[var(--surface-muted)] p-4">
                      <div class="flex flex-wrap items-center justify-between gap-2">
                        <div class="flex items-center gap-2.5">
                          <span
                            class="rounded-[var(--radius-control)] px-2 py-0.5 font-mono-data text-[11px] font-semibold"
                            style={{ background: st.bg, color: st.fg }}
                          >
                            {st.label}
                          </span>
                          <h3 class="text-sm font-semibold text-[var(--text-primary)]">{f.title}</h3>
                        </div>
                        <span class="font-mono-data text-[11px] text-[var(--text-muted)]">
                          {f.category}
                        </span>
                      </div>

                      <p class="mt-2 text-xs text-[var(--text-secondary)]">{f.summary}</p>

                      <div class="mt-3 grid grid-cols-1 gap-2 border-t border-[var(--border-subtle)] pt-2.5 text-xs md:grid-cols-2">
                        <div>
                          <span class="text-[var(--text-muted)]">Evidence: </span>
                          <span class="font-mono-data text-[var(--text-secondary)]">
                            {f.evidence}
                          </span>
                        </div>
                        <div>
                          <span class="text-[var(--text-muted)]">Recommended Action: </span>
                          <span class="text-[var(--text-primary)]">{f.recommendation}</span>
                        </div>
                      </div>
                    </div>
                  );
                }}
              </For>
            </section>
          </>
        )}
      </Show>
      <section class="mt-4">
        <UpdatesDiagnosticsBox />
      </section>
    </div>
  );
}
