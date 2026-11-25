import { invoke, convertFileSrc } from "@tauri-apps/api/core";
import { open, save } from "@tauri-apps/plugin-dialog";
import {
  EnvironmentStatus,
  PresentMonComparison,
  PresentMonReport,
  SystemDiagnosticReport,
  VideoAnalysisReport,
} from "./types";
import {
  buildSampleDiagnostics,
  buildSamplePresentMonComparison,
  buildSampleVideoReport,
  SAMPLE_ENV,
} from "./sampleData";

export function isTauriRuntime(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

export function mediaUrlForPath(filePath: string): string | null {
  if (!filePath || filePath.startsWith("sample://")) return null;
  if (!isTauriRuntime()) return null;
  return convertFileSrc(filePath);
}

export async function pickVideoFile(): Promise<string | null> {
  if (!isTauriRuntime()) return "sample://league-1080p60-hevc-medal.mp4";
  const selected = await open({
    multiple: false,
    title: "Select a screen recording",
    filters: [
      {
        name: "Video Recordings",
        extensions: ["mp4", "mkv", "mov", "webm", "avi", "flv", "ts"],
      },
    ],
  });
  return typeof selected === "string" ? selected : null;
}

export async function pickCsvFile(title = "Select PresentMon CSV"): Promise<string | null> {
  if (!isTauriRuntime()) return "sample://league-no-medal.csv";
  const selected = await open({
    multiple: false,
    title,
    filters: [{ name: "PresentMon CSV", extensions: ["csv"] }],
  });
  return typeof selected === "string" ? selected : null;
}

export async function checkEnvironment(): Promise<EnvironmentStatus> {
  if (!isTauriRuntime()) return SAMPLE_ENV;
  return invoke<EnvironmentStatus>("check_environment");
}

export async function analyzeVideo(
  path: string,
  opts: {
    targetGameFps?: number;
    dupMad?: number;
    motionMad?: number;
    ptsOnly?: boolean;
  } = {}
): Promise<VideoAnalysisReport> {
  if (!isTauriRuntime() || path.startsWith("sample://")) {
    return buildSampleVideoReport();
  }
  return invoke<VideoAnalysisReport>("analyze_video", {
    path,
    targetGameFps: opts.targetGameFps ?? null,
    dupMad: opts.dupMad ?? null,
    motionMad: opts.motionMad ?? null,
    ptsOnly: opts.ptsOnly ?? false,
  });
}

export async function exportMarkdownReport(
  videoPath: string,
  targetGameFps: number | undefined,
  fallbackReport: VideoAnalysisReport
): Promise<string> {
  let md: string;
  if (isTauriRuntime() && !videoPath.startsWith("sample://")) {
    md = await invoke<string>("export_video_markdown", {
      path: videoPath,
      targetGameFps: targetGameFps ?? null,
    });
    const dest = await save({
      title: "Save Markdown Evidence Report",
      defaultPath: "perfalyzer-report.md",
      filters: [{ name: "Markdown", extensions: ["md"] }],
    });
    if (dest) {
      await invoke("write_text_file", { path: dest, content: md });
      return `Saved Markdown report to ${dest}`;
    }
    return "Export cancelled.";
  }

  md = `# Perfalyzer Evidence Report\n\n- Verdict: ${fallbackReport.verdictSummary}\n- Hitches: ${fallbackReport.stats.hitchCount}\n- Worst hitch: ${fallbackReport.stats.worstHitchMs} ms\n`;
  await navigator.clipboard?.writeText(md);
  return "Copied Markdown evidence summary to clipboard.";
}

export async function runDiagnostics(): Promise<SystemDiagnosticReport> {
  if (!isTauriRuntime()) return buildSampleDiagnostics();
  return invoke<SystemDiagnosticReport>("run_diagnostics");
}

export async function analyzePresentMon(
  csvPath: string,
  comparePath?: string
): Promise<PresentMonReport | PresentMonComparison> {
  if (!isTauriRuntime() || csvPath.startsWith("sample://")) {
    return buildSamplePresentMonComparison();
  }
  return invoke<PresentMonReport | PresentMonComparison>("analyze_presentmon", {
    csvPath,
    comparePath: comparePath || null,
  });
}
