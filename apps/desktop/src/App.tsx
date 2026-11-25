import { createSignal, onMount, Show } from "solid-js";
import { Activity, Film, Gauge, ShieldAlert } from "lucide-solid";
import { checkEnvironment, isTauriRuntime } from "./api";
import { EnvironmentStatus } from "./types";
import RecordingAnalyzer from "./components/RecordingAnalyzer";
import SystemDiagnostics from "./components/SystemDiagnostics";
import PresentMonCompare from "./components/PresentMonCompare";

type TabId = "recording" | "diagnostics" | "presentmon";

export default function App() {
  const [tab, setTab] = createSignal<TabId>("recording");
  const [env, setEnv] = createSignal<EnvironmentStatus | null>(null);

  onMount(async () => {
    try {
      setEnv(await checkEnvironment());
    } catch {
      // ignore initial probe error in non-tauri preview
    }
  });

  const navItems: { id: TabId; label: string; icon: typeof Film }[] = [
    { id: "recording", label: "Recording Analyzer", icon: Film },
    { id: "diagnostics", label: "Live Culprit Scan", icon: ShieldAlert },
    { id: "presentmon", label: "PresentMon A/B", icon: Gauge },
  ];

  return (
    <div class="flex h-full flex-col bg-[var(--surface-primary)] text-[var(--text-primary)]">
      {/* Top application header */}
      <header class="flex items-center justify-between border-b border-[var(--border-subtle)] bg-[var(--surface-muted)] px-5 py-3">
        <div class="flex items-center gap-6">
          <div class="flex items-center gap-2.5">
            <Activity class="h-5 w-5 text-[var(--accent-primary)]" />
            <span class="text-base font-bold tracking-tight">Perfalyzer</span>
            <span class="rounded-[var(--radius-control)] border border-[var(--border-subtle)] bg-[var(--surface-primary)] px-1.5 py-0.5 font-mono-data text-[10px] text-[var(--text-muted)]">
              D + Tauri
            </span>
          </div>

          <nav class="flex items-center gap-1">
            {navItems.map((item) => {
              const Icon = item.icon;
              const active = () => tab() === item.id;
              return (
                <button
                  onClick={() => setTab(item.id)}
                  class={`inline-flex cursor-pointer items-center gap-2 rounded-[var(--radius-control)] px-3 py-1.5 text-xs font-medium transition ${
                    active()
                      ? "bg-[var(--surface-elevated)] text-[var(--text-primary)] ring-1 ring-[var(--border-strong)]"
                      : "text-[var(--text-muted)] hover:bg-[var(--surface-elevated)] hover:text-[var(--text-secondary)]"
                  }`}
                >
                  <Icon class="h-3.5 w-3.5" />
                  {item.label}
                </button>
              );
            })}
          </nav>
        </div>

        <div class="flex items-center gap-3 font-mono-data text-[11px] text-[var(--text-muted)]">
          <Show when={env()}>
            {(e) => (
              <span class="inline-flex items-center gap-1.5">
                <span
                  class="h-2 w-2 rounded-full"
                  style={{
                    background:
                      e().ffprobeFound && e().ffmpegFound
                        ? "var(--accent-ok)"
                        : "var(--accent-danger)",
                  }}
                />
                {e().ffprobeFound && e().ffmpegFound
                  ? "ffprobe + ffmpeg ready"
                  : "ffprobe/ffmpeg missing"}
              </span>
            )}
          </Show>
          <span class="rounded-[var(--radius-control)] bg-[var(--surface-primary)] px-2 py-0.5">
            {isTauriRuntime() ? "Desktop Native" : "Web Preview"}
          </span>
        </div>
      </header>

      {/* Workspace body */}
      <main class="flex-1 overflow-y-auto p-5">
        <div class="mx-auto max-w-[1440px]">
          <Show when={tab() === "recording"}>
            <RecordingAnalyzer />
          </Show>
          <Show when={tab() === "diagnostics"}>
            <SystemDiagnostics />
          </Show>
          <Show when={tab() === "presentmon"}>
            <PresentMonCompare />
          </Show>
        </div>
      </main>
    </div>
  );
}
