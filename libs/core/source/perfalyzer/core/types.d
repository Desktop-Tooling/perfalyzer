module perfalyzer.core.types;

/// Classification of a detected frame-timing anomaly.
enum HitchKind : string {
    gameDuplicateHitch = "game_duplicate_hitch",
    vfrTimestampGap = "vfr_timestamp_gap",
    subTargetCadenceZone = "sub_target_cadence_zone",
    motionJumpAnomaly = "motion_jump_anomaly",
    presentTimeSpike = "present_time_spike",
    presentModeDrop = "present_mode_drop",
}

/// Severity rating for human-visible impact.
enum Severity : string {
    minor = "minor",
    moderate = "moderate",
    severe = "severe",
}

/// Overall assessment verdict for an analyzed recording or capture.
enum Verdict : string {
    smooth = "smooth",
    minorHitches = "minor_hitches",
    stutterDetected = "stutter_detected",
    severeStutter = "severe_stutter",
}

/// Per-frame combined PTS and visual signal sample.
struct FrameSample {
    size_t index;
    double ptsMs = 0.0;            /// Presentation timestamp in milliseconds
    double ptsDeltaMs = 0.0;       /// Delta from previous frame PTS (ms)
    double effectiveMs = 0.0;      /// Estimated effective displayed frame duration (ms)
    double visualMad = 0.0;        /// Mean Absolute Difference vs previous frame (0..255 luma)
    double highDiffRatio = 0.0;    /// Fraction of pixels changing by > noise floor (0..1)
    double motionEnvelope = 0.0;   /// Rolling median visual MAD around this frame
    double blockMotion = 0.0;      /// Coarse block-shift motion magnitude estimate
    string pictType = "";          /// I, P, B from ffprobe
    bool isDuplicate = false;      /// Visually near-identical to previous frame
    bool isActiveMotion = false;   /// Part of an active-motion scene (not static menu/idle)
    bool isVfrGap = false;         /// Container PTS delta exceeded 1.5x nominal
}

/// A human-visible frame-timing anomaly event.
struct HitchEvent {
    size_t id;
    HitchKind kind;
    Severity severity;
    double startMs = 0.0;
    double endMs = 0.0;
    double durationMs = 0.0;        /// Effective stall / spike duration in ms
    size_t startFrame = 0;
    size_t endFrame = 0;
    size_t duplicateFrames = 0;     /// Number of repeated visual frames (if applicable)
    double confidence = 0.0;        /// 0.0 .. 1.0
    string summary;
    string likelySource;            /// "game_or_hook", "recorder_or_encoder", "compositor_dwm", "pacing_collapse"
}

/// Container and stream metadata from ffprobe.
struct VideoMetadata {
    string filePath;
    string codec;
    int width = 0;
    int height = 0;
    double durationSec = 0.0;
    double nominalFps = 0.0;
    double avgFps = 0.0;
    double nominalFrameMs = 0.0;
    size_t frameCount = 0;
    bool isVfr = false;
    string captureRateMode = "CFR"; // "CFR" or "VFR"
    double bitrateMbps = 0.0;
}

/// Percentile and pacing summary over a timeline.
struct TimelineStats {
    size_t sampleCount = 0;
    double meanMs = 0.0;
    double medianMs = 0.0;
    double p95Ms = 0.0;
    double p99Ms = 0.0;
    double p999Ms = 0.0;
    double maxMs = 0.0;
    double avgFps = 0.0;
    double onePercentLowFps = 0.0;
    double pointOnePercentLowFps = 0.0;
    size_t hitchCount = 0;
    size_t gameDuplicateHitches = 0;
    size_t vfrGapHitches = 0;
    size_t cadenceZones = 0;
    size_t motionJumpCount = 0;
    double totalHitchMs = 0.0;
    double worstHitchMs = 0.0;
    double activeMotionPercent = 0.0;
}

/// Complete report for an analyzed screen recording.
struct VideoAnalysisReport {
    string schemaVersion = "1.0.0";
    VideoMetadata metadata;
    double targetGameFps = 0.0;     /// User-supplied expected game Hz/FPS (0 if unspecified)
    Verdict verdict = Verdict.smooth;
    string verdictSummary;
    TimelineStats stats;
    HitchEvent[] events;
    FrameSample[] frames;           /// Full or downsampled timeline points for charting
    string[] captureNotes;          /// Honest caveats (e.g. 60fps capture of 144Hz game)
    double analysisElapsedMs = 0.0;
}

/// Single row parsed from a PresentMon CSV.
struct PresentMonSample {
    size_t index;
    string application;
    double timeSec = 0.0;
    double msBetweenPresents = 0.0;
    double msBetweenDisplayChange = 0.0;
    double msUntilRenderComplete = 0.0;
    double msUntilDisplayed = 0.0;
    double msCpuBusy = 0.0;
    double msGpuBusy = 0.0;
    bool dropped = false;
    string presentMode;
}

/// PresentMode breakdown item (e.g. Hardware: Independent Flip vs Composed: Flip).
struct PresentModeCount {
    string mode;
    size_t count;
    double percent;
}

/// Analysis report for a single PresentMon CSV capture.
struct PresentMonReport {
    string filePath;
    string application;
    double durationSec = 0.0;
    Verdict verdict = Verdict.smooth;
    string verdictSummary;
    TimelineStats stats;
    size_t droppedFrames = 0;
    size_t presentModeDrops = 0;    /// Transitions out of Hardware Independent Flip
    PresentModeCount[] presentModes;
    HitchEvent[] events;
    double[] timelineTimeSec;       /// Downsampled points for charting
    double[] timelineFrameMs;
}

/// Side-by-side comparison between baseline (A) and test/suspect (B) PresentMon runs.
struct PresentMonComparison {
    PresentMonReport baseline;
    PresentMonReport candidate;
    double avgFpsDelta = 0.0;
    double onePercentLowDelta = 0.0;
    double p99MsDelta = 0.0;
    long hitchCountDelta = 0;
    string verdict;
}

/// Severity of a live system diagnostic finding.
enum FindingSeverity : string {
    ok = "ok",
    info = "info",
    warning = "warning",
    suspect = "suspect",
}

/// Category of a system performance culprit.
enum CulpritCategory : string {
    captureOverlay = "capture_overlay",
    displayVrr = "display_vrr",
    windowsConfig = "windows_config",
    gpuDriver = "gpu_driver",
    storageFilter = "storage_filter",
    hardwareHealth = "hardware_health",
}

/// Single diagnostic check result from perfalyzer:diagnostics.
struct DiagnosticFinding {
    string id;
    CulpritCategory category;
    FindingSeverity severity;
    string title;
    string summary;
    string evidence;
    string recommendation;
}

/// Display monitor summary from Windows Display API.
struct DisplayInfo {
    string deviceName;
    string monitorName;
    int width = 0;
    int height = 0;
    int refreshHz = 0;
    bool isPrimary = false;
}

/// Full system diagnostic snapshot report.
struct SystemDiagnosticReport {
    string schemaVersion = "1.0.0";
    string platform;
    string collectedAtIso;
    DisplayInfo[] displays;
    string[] detectedCaptureApps;
    DiagnosticFinding[] findings;
}

/// Binary discovery status for doctor command.
struct EnvironmentStatus {
    bool ffprobeFound = false;
    string ffprobePath;
    string ffprobeVersion;
    bool ffmpegFound = false;
    string ffmpegPath;
    string ffmpegVersion;
    string platform;
}
