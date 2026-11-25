export type HitchKind =
  | "game_duplicate_hitch"
  | "vfr_timestamp_gap"
  | "sub_target_cadence_zone"
  | "motion_jump_anomaly"
  | "present_time_spike"
  | "present_mode_drop";

export type Severity = "minor" | "moderate" | "severe";
export type Verdict = "smooth" | "minor_hitches" | "stutter_detected" | "severe_stutter";
export type FindingSeverity = "ok" | "info" | "warning" | "suspect";

export interface FrameSample {
  index: number;
  ptsMs: number;
  ptsDeltaMs: number;
  effectiveMs: number;
  visualMad: number;
  highDiffRatio: number;
  motionEnvelope: number;
  blockMotion: number;
  pictType: string;
  isDuplicate: boolean;
  isActiveMotion: boolean;
  isVfrGap: boolean;
}

export interface HitchEvent {
  id: number;
  kind: HitchKind;
  severity: Severity;
  startMs: number;
  endMs: number;
  durationMs: number;
  startFrame: number;
  endFrame: number;
  duplicateFrames: number;
  confidence: number;
  summary: string;
  likelySource: string;
}

export interface VideoMetadata {
  filePath: string;
  codec: string;
  width: number;
  height: number;
  durationSec: number;
  nominalFps: number;
  avgFps: number;
  nominalFrameMs: number;
  frameCount: number;
  isVfr: boolean;
  captureRateMode: string;
  bitrateMbps: number;
}

export interface TimelineStats {
  sampleCount: number;
  meanMs: number;
  medianMs: number;
  p95Ms: number;
  p99Ms: number;
  p999Ms: number;
  maxMs: number;
  avgFps: number;
  onePercentLowFps: number;
  pointOnePercentLowFps: number;
  hitchCount: number;
  gameDuplicateHitches: number;
  vfrGapHitches: number;
  cadenceZones: number;
  motionJumpCount: number;
  totalHitchMs: number;
  worstHitchMs: number;
  activeMotionPercent: number;
}

export interface VideoAnalysisReport {
  schemaVersion: string;
  metadata: VideoMetadata;
  targetGameFps: number;
  verdict: Verdict;
  verdictSummary: string;
  stats: TimelineStats;
  events: HitchEvent[];
  frames: FrameSample[];
  captureNotes: string[];
  analysisElapsedMs: number;
}

export interface DisplayInfo {
  deviceName: string;
  monitorName: string;
  width: number;
  height: number;
  refreshHz: number;
  isPrimary: boolean;
}

export interface DiagnosticFinding {
  id: string;
  category: string;
  severity: FindingSeverity;
  title: string;
  summary: string;
  evidence: string;
  recommendation: string;
}

export interface SystemDiagnosticReport {
  schemaVersion: string;
  platform: string;
  collectedAtIso: string;
  displays: DisplayInfo[];
  detectedCaptureApps: string[];
  findings: DiagnosticFinding[];
}

export interface EnvironmentStatus {
  ffprobeFound: boolean;
  ffprobePath: string;
  ffprobeVersion: string;
  ffmpegFound: boolean;
  ffmpegPath: string;
  ffmpegVersion: string;
  platform: string;
}

export interface PresentModeCount {
  mode: string;
  count: number;
  percent: number;
}

export interface PresentMonReport {
  filePath: string;
  application: string;
  durationSec: number;
  verdict: Verdict;
  verdictSummary: string;
  stats: TimelineStats;
  droppedFrames: number;
  presentModeDrops: number;
  presentModes: PresentModeCount[];
  events: HitchEvent[];
  timelineTimeSec: number[];
  timelineFrameMs: number[];
}

export interface PresentMonComparison {
  baseline: PresentMonReport;
  candidate: PresentMonReport;
  avgFpsDelta: number;
  onePercentLowDelta: number;
  p99MsDelta: number;
  hitchCountDelta: number;
  verdict: string;
}
