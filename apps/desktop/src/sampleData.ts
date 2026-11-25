import {
  EnvironmentStatus,
  PresentMonComparison,
  SystemDiagnosticReport,
  VideoAnalysisReport,
} from "./types";

export function buildSampleVideoReport(): VideoAnalysisReport {
  const frames = [];
  const totalFrames = 600; // 10 seconds @ 60fps CFR
  const nomMs = 16.667;

  const hitchStarts = new Map<number, number>([
    [138, 3], // 66.7ms hitch @ 2.30s
    [282, 5], // 100.0ms shader/hook stall @ 4.70s
    [432, 2], // 50.0ms hitch @ 7.20s
  ]);

  let dupRemaining = 0;
  for (let i = 0; i < totalFrames; i++) {
    const ptsMs = i * nomMs;
    const isMenu = i >= 530;
    let isDuplicate = false;
    let visualMad = isMenu ? 0.08 : 7.8 + Math.sin(i * 0.14) * 2.1;
    let effectiveMs = nomMs;

    if (hitchStarts.has(i)) {
      dupRemaining = hitchStarts.get(i)!;
    }
    if (dupRemaining > 0) {
      isDuplicate = true;
      visualMad = 0.14;
      dupRemaining--;
      if (dupRemaining === 0) {
        const len = i === 140 ? 3 : i === 286 ? 5 : 2;
        effectiveMs = (len + 1) * nomMs;
      }
    }

    frames.push({
      index: i,
      ptsMs: Math.round(ptsMs * 100) / 100,
      ptsDeltaMs: 16.67,
      effectiveMs: Math.round(effectiveMs * 100) / 100,
      visualMad: Math.round(visualMad * 100) / 100,
      highDiffRatio: isDuplicate || isMenu ? 0.002 : 0.24,
      motionEnvelope: isMenu ? 0.15 : 8.2,
      blockMotion: isDuplicate || isMenu ? 0.0 : 2.1,
      pictType: i % 60 === 0 ? "I" : "P",
      isDuplicate,
      isActiveMotion: !isMenu,
      isVfrGap: false,
    });
  }

  return {
    schemaVersion: "1.0.0",
    metadata: {
      filePath: "sample://league-1080p60-hevc-medal.mp4",
      codec: "hevc",
      width: 1920,
      height: 1080,
      durationSec: 10.0,
      nominalFps: 60.0,
      avgFps: 60.0,
      nominalFrameMs: 16.667,
      frameCount: 600,
      isVfr: false,
      captureRateMode: "CFR",
      bitrateMbps: 10.2,
    },
    targetGameFps: 144,
    verdict: "severe_stutter",
    verdictSummary:
      "Severe frame-timing instability: 3 hitch event(s) (worst 100.0 ms, 18.0/min).",
    stats: {
      sampleCount: 590,
      meanMs: 16.95,
      medianMs: 16.67,
      p95Ms: 16.67,
      p99Ms: 33.33,
      p999Ms: 100.0,
      maxMs: 100.0,
      avgFps: 59.0,
      onePercentLowFps: 21.4,
      pointOnePercentLowFps: 10.0,
      hitchCount: 3,
      gameDuplicateHitches: 3,
      vfrGapHitches: 0,
      cadenceZones: 0,
      motionJumpCount: 0,
      totalHitchMs: 216.67,
      worstHitchMs: 100.0,
      activeMotionPercent: 88.3,
    },
    events: [
      {
        id: 1,
        kind: "game_duplicate_hitch",
        severity: "moderate",
        startMs: 2283.33,
        endMs: 2333.33,
        durationMs: 66.67,
        startFrame: 137,
        endFrame: 140,
        duplicateFrames: 3,
        confidence: 0.94,
        summary:
          "3 repeated frame(s) during active motion (~66.7 ms effective frame hold; surrounding motion MAD 8.4 -> 8.1).",
        likelySource: "game_or_hook",
      },
      {
        id: 2,
        kind: "game_duplicate_hitch",
        severity: "severe",
        startMs: 4683.33,
        endMs: 4766.67,
        durationMs: 100.0,
        startFrame: 281,
        endFrame: 286,
        duplicateFrames: 5,
        confidence: 0.97,
        summary:
          "5 repeated frame(s) during active motion (~100.0 ms effective frame hold; surrounding motion MAD 9.2 -> 8.8).",
        likelySource: "game_or_hook",
      },
      {
        id: 3,
        kind: "game_duplicate_hitch",
        severity: "moderate",
        startMs: 7183.33,
        endMs: 7216.67,
        durationMs: 50.0,
        startFrame: 431,
        endFrame: 433,
        duplicateFrames: 2,
        confidence: 0.91,
        summary:
          "2 repeated frame(s) during active motion (~50.0 ms effective frame hold; surrounding motion MAD 7.9 -> 8.0).",
        likelySource: "game_or_hook",
      },
    ],
    frames,
    captureNotes: [
      "Capture rate (60.0 FPS) is lower than target game rate (144 FPS): human-visible hitches >= ~33 ms and pacing collapses are reliably detected, while sub-16.7 ms micro-jitters require live Windows ETW / PresentMon capture.",
      "Recording is Constant Frame Rate (CFR): steady ffprobe PTS intervals do not imply smooth gameplay — game-side freezes surface as motion-gated visual duplicate frames.",
    ],
    analysisElapsedMs: 312.4,
  };
}

export function buildSampleDiagnostics(): SystemDiagnosticReport {
  return {
    schemaVersion: "1.0.0",
    platform: "windows (preview sample)",
    collectedAtIso: new Date().toISOString(),
    displays: [
      {
        deviceName: "\\\\.\\DISPLAY1",
        monitorName: "Primary 144 Hz FreeSync Panel",
        width: 2560,
        height: 1440,
        refreshHz: 144,
        isPrimary: true,
      },
      {
        deviceName: "\\\\.\\DISPLAY2",
        monitorName: "Secondary 60 Hz Display",
        width: 1920,
        height: 1080,
        refreshHz: 60,
        isPrimary: false,
      },
    ],
    detectedCaptureApps: ["Medal.tv", "AMD Adrenalin Software"],
    findings: [
      {
        id: "active-capture-hooks",
        category: "capture_overlay",
        severity: "suspect",
        title: "Active game capture software detected",
        summary:
          "Background capture and replay buffers hook the DXGI Present chain and copy GPU render surfaces, which can cause 15-40 ms frametime spikes even when the in-game FPS counter stays steady.",
        evidence: "Running: Medal.tv, AMD Adrenalin Software",
        recommendation:
          "Disable in-game overlays (Medal 'Enable Overlay', Discord/AMD overlays) first, and run a 2-minute PresentMon A/B comparison with the capture app exited.",
      },
      {
        id: "mixed-refresh-monitors",
        category: "display_vrr",
        severity: "warning",
        title: "Mixed multi-monitor refresh rates detected (144 Hz and 60 Hz)",
        summary:
          "Animated windows on a 60 Hz secondary monitor can kick borderless games out of Hardware Independent Flip after alt-tabbing.",
        evidence: "2 active displays, range 60 Hz - 144 Hz",
        recommendation:
          "Cap FPS at 141 FPS (via AMD FRTC, not dynamic Radeon Chill) and confirm Hardware: Independent Flip in PresentMon.",
      },
      {
        id: "whea-clean",
        category: "hardware_health",
        severity: "ok",
        title: "0 WHEA hardware errors in the last 30 days",
        summary:
          "No Windows Hardware Error Architecture events were found — strong evidence that CPU and RAM are NOT failing.",
        evidence: "System Event Log: 0 Microsoft-Windows-WHEA-Logger events (30d)",
        recommendation:
          "Focus troubleshooting on capture hooks, overlays, GPU driver state, and VRR/DWM pacing.",
      },
    ],
  };
}

export function buildSamplePresentMonComparison(): PresentMonComparison {
  const mkCurve = (spiky: boolean) => {
    const t: number[] = [];
    const ms: number[] = [];
    for (let i = 0; i < 300; i++) {
      t.push(Math.round(i * 0.4 * 100) / 100);
      let v = 7.09 + Math.sin(i * 0.25) * 0.18;
      if (spiky && (i === 52 || i === 114 || i === 187 || i === 241)) {
        v = i === 187 ? 38.4 : 24.6;
      }
      ms.push(Math.round(v * 100) / 100);
    }
    return { t, ms };
  };

  const baseC = mkCurve(false);
  const candC = mkCurve(true);

  return {
    baseline: {
      filePath: "sample://league-no-medal.csv",
      application: "League of Legends.exe",
      durationSec: 120.0,
      verdict: "smooth",
      verdictSummary: "No human-visible frame-timing hitches or timestamp drops were detected.",
      stats: {
        sampleCount: 16920,
        meanMs: 7.09,
        medianMs: 7.09,
        p95Ms: 7.31,
        p99Ms: 7.82,
        p999Ms: 9.4,
        maxMs: 11.2,
        avgFps: 141.0,
        onePercentLowFps: 126.4,
        pointOnePercentLowFps: 105.1,
        hitchCount: 0,
        gameDuplicateHitches: 0,
        vfrGapHitches: 0,
        cadenceZones: 0,
        motionJumpCount: 0,
        totalHitchMs: 0,
        worstHitchMs: 0,
        activeMotionPercent: 100,
      },
      droppedFrames: 0,
      presentModeDrops: 0,
      presentModes: [{ mode: "Hardware: Independent Flip", count: 16920, percent: 100 }],
      events: [],
      timelineTimeSec: baseC.t,
      timelineFrameMs: baseC.ms,
    },
    candidate: {
      filePath: "sample://league-with-medal-overlay.csv",
      application: "League of Legends.exe",
      durationSec: 120.0,
      verdict: "stutter_detected",
      verdictSummary: "Human-visible stutter detected: 5 hitch event(s) (worst 38.4 ms).",
      stats: {
        sampleCount: 16810,
        meanMs: 7.14,
        medianMs: 7.09,
        p95Ms: 8.45,
        p99Ms: 19.8,
        p999Ms: 36.2,
        maxMs: 38.4,
        avgFps: 140.1,
        onePercentLowFps: 50.4,
        pointOnePercentLowFps: 27.6,
        hitchCount: 5,
        gameDuplicateHitches: 0,
        vfrGapHitches: 0,
        cadenceZones: 0,
        motionJumpCount: 0,
        totalHitchMs: 138.2,
        worstHitchMs: 38.4,
        activeMotionPercent: 100,
      },
      droppedFrames: 4,
      presentModeDrops: 1,
      presentModes: [
        { mode: "Hardware: Independent Flip", count: 15800, percent: 94.0 },
        { mode: "Composed: Flip", count: 1010, percent: 6.0 },
      ],
      events: [],
      timelineTimeSec: candC.t,
      timelineFrameMs: candC.ms,
    },
    avgFpsDelta: -0.9,
    onePercentLowDelta: -76.0,
    p99MsDelta: 11.98,
    hitchCountDelta: 5,
    verdict:
      "Candidate shows WORSE frame pacing than baseline (+5 hitches, +12.0 ms p99, -76.0 FPS 1% low) even though average FPS delta is only -0.9 FPS.",
  };
}

export const SAMPLE_ENV: EnvironmentStatus = {
  ffprobeFound: true,
  ffprobePath: "ffprobe (browser preview mode)",
  ffprobeVersion: "preview",
  ffmpegFound: true,
  ffmpegPath: "ffmpeg (browser preview mode)",
  ffmpegVersion: "preview",
  platform: "browser-preview",
};
