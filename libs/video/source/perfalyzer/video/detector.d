module perfalyzer.video.detector;

import std.algorithm : sort, min, max;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.format : format;
import std.math : fabs;

import perfalyzer.core.types;
import perfalyzer.core.metrics;
import perfalyzer.video.discovery;
import perfalyzer.video.ffprobe;
import perfalyzer.video.visual;

/// Tunable thresholds for 2-layer recording frame-timing analysis.
struct VideoDetectorOptions {
    double targetGameFps = 0.0;        /// Expected in-game FPS/refresh (e.g. 144) for caveat calibration
    double dupMadThreshold = 0.85;     /// Visual MAD <= this counts as a duplicate/frozen frame
    double dupHighDiffMax = 0.012;     /// High-diff pixel ratio <= this confirms duplicate (filters subtle animation)
    double motionMadThreshold = 2.2;   /// Surrounding rolling 75th-pct MAD >= this counts as active motion
    double vfrGapFactor = 1.55;        /// PTS delta >= nominal * this counts as VFR/encoder drop
    double maxFreezeSec = 2.5;         /// Duplicate runs longer than this without resumption are treated as static pauses
    int visualWidth = 320;
    bool ptsOnly = false;
    string ffprobePath = "";
    string ffmpegPath = "";
}

/// Run full end-to-end 2-layer analysis on a video recording file.
VideoAnalysisReport analyzeVideoFile(string videoPath, VideoDetectorOptions opts = VideoDetectorOptions.init) {
    auto sw = StopWatch(AutoStart.yes);
    auto env = probeEnvironment(opts.ffprobePath, opts.ffmpegPath);

    auto probe = runFfprobe(env.ffprobePath, videoPath);

    VisualFrameMetric[] visual;
    if (!opts.ptsOnly && probe.metadata.width > 0 && probe.metadata.height > 0) {
        VisualAnalysisOptions vopts;
        vopts.width = opts.visualWidth > 32 ? opts.visualWidth : 320;
        // Preserve aspect ratio (even height)
        int h = cast(int)((cast(double) vopts.width * cast(double) probe.metadata.height) / cast(double) probe.metadata.width);
        if (h % 2 != 0) h++;
        if (h < 32) h = 32;
        vopts.height = h;
        visual = extractVisualMetrics(env.ffmpegPath, videoPath, vopts);
    }

    auto report = fuseAndDetect(probe, visual, opts);
    sw.stop();
    report.analysisElapsedMs = cast(double) sw.peek.total!"usecs" / 1000.0;
    return report;
}

/// Pure fusion & detection stage combining ffprobe PTS frames and visual frame-delta metrics.
/// Separated for deterministic unit testing without spawning external processes.
VideoAnalysisReport fuseAndDetect(
    const ref ProbeResult probe,
    const(VisualFrameMetric)[] visual,
    VideoDetectorOptions opts = VideoDetectorOptions.init
) {
    VideoAnalysisReport report;
    report.metadata = probe.metadata;
    report.targetGameFps = opts.targetGameFps;

    size_t n = probe.frames.length;
    if (n == 0) {
        report.verdict = Verdict.smooth;
        report.verdictSummary = "No video frames found in stream.";
        return report;
    }

    double nomMs = probe.metadata.nominalFrameMs > 0.0 ? probe.metadata.nominalFrameMs : 16.667;
    bool hasVisual = visual.length > 0;

    // Step 1: Build raw FrameSample array
    auto frames = new FrameSample[n];
    foreach (i; 0 .. n) {
        frames[i].index = i;
        frames[i].ptsMs = probe.frames[i].ptsMs;
        frames[i].ptsDeltaMs = probe.frames[i].deltaMs > 0.0 ? probe.frames[i].deltaMs : nomMs;
        frames[i].effectiveMs = frames[i].ptsDeltaMs;
        frames[i].pictType = probe.frames[i].pictType;
        frames[i].isVfrGap = (i > 0 && frames[i].ptsDeltaMs >= nomMs * opts.vfrGapFactor);

        if (hasVisual && i < visual.length) {
            frames[i].visualMad = visual[i].mad;
            frames[i].highDiffRatio = visual[i].highDiffRatio;
            frames[i].blockMotion = visual[i].blockMotion;
            if (i > 0) {
                frames[i].isDuplicate =
                    (visual[i].mad <= opts.dupMadThreshold && visual[i].highDiffRatio <= opts.dupHighDiffMax);
            }
        }
    }

    // Step 2: Compute rolling motion envelope (75th percentile of MAD in ±12 frame window)
    // Using 75th percentile means a 1-6 frame freeze inside an active camera pan does NOT
    // collapse its own motion envelope, while a genuinely static menu stays below threshold!
    enum ptrdiff_t halfWin = 12;
    size_t activeFrames = 0;
    if (hasVisual) {
        double[] winBuf;
        winBuf.reserve(halfWin * 2 + 1);
        foreach (i; 0 .. n) {
            winBuf.length = 0;
            ptrdiff_t lo = max(cast(ptrdiff_t) 1, cast(ptrdiff_t) i - halfWin);
            ptrdiff_t hi = min(cast(ptrdiff_t) n - 1, cast(ptrdiff_t) i + halfWin);
            for (ptrdiff_t k = lo; k <= hi; k++) {
                winBuf ~= frames[k].visualMad;
            }
            if (winBuf.length > 0) {
                winBuf.sort();
                frames[i].motionEnvelope = percentileSorted(winBuf, 75.0);
                frames[i].isActiveMotion = (frames[i].motionEnvelope >= opts.motionMadThreshold);
                if (frames[i].isActiveMotion) activeFrames++;
            }
        }
    } else {
        activeFrames = n;
    }

    HitchEvent[] events;
    size_t nextId = 1;

    // Step 3A: Detect VFR / Encoder PTS Gaps (Layer 1: ffprobe)
    foreach (i; 1 .. n) {
        if (frames[i].isVfrGap) {
            double gapMs = frames[i].ptsDeltaMs;
            Severity sev = gapMs >= 80.0 ? Severity.severe
                : (gapMs >= 45.0 ? Severity.moderate : Severity.minor);
            events ~= HitchEvent(
                nextId++,
                HitchKind.vfrTimestampGap,
                sev,
                frames[i - 1].ptsMs,
                frames[i].ptsMs,
                gapMs,
                i - 1,
                i,
                0,
                0.97,
                format("Container PTS gap of %.1f ms (nominal %.1f ms) — recorder/encoder dropped or delayed frame(s).", gapMs, nomMs),
                "recorder_or_encoder"
            );
        }
    }

    // Step 3B: Detect Motion-Gated Duplicate Hitches (Layer 2: visual diff on CFR/VFR)
    size_t maxFreezeFrames = cast(size_t)(opts.maxFreezeSec * (1000.0 / nomMs));
    if (maxFreezeFrames < 10) maxFreezeFrames = 10;

    // Effective displayed frame durations (merging duplicate runs into the displayed frame's hold time)
    double[] effectiveDisplayTimes;
    effectiveDisplayTimes.reserve(n);

    if (hasVisual) {
        size_t i = 1;
        while (i < n) {
            if (frames[i].isDuplicate) {
                size_t runStart = i;
                while (i < n && frames[i].isDuplicate) i++;
                size_t runEnd = i - 1;
                size_t dupCount = runEnd - runStart + 1;

                // Check active motion BOTH shortly before AND shortly after the freeze!
                // This prevents false positives when a user simply stops moving the camera or pauses.
                double madBefore = localMaxMad(frames, runStart > 10 ? runStart - 10 : 1, runStart);
                double madAfter = localMaxMad(frames, runEnd + 1, min(n, runEnd + 11));
                bool boundedByMotion = (madBefore >= opts.motionMadThreshold && madAfter >= opts.motionMadThreshold);

                double holdDurationMs = (frames[runEnd].ptsMs - frames[runStart - 1].ptsMs) + nomMs;
                if (holdDurationMs < cast(double)(dupCount + 1) * nomMs * 0.85) {
                    holdDurationMs = cast(double)(dupCount + 1) * nomMs;
                }

                if (boundedByMotion && dupCount <= maxFreezeFrames) {
                    // Mark effective hold duration on the run's end frame for timeline charting & pacing metrics
                    frames[runEnd].effectiveMs = holdDurationMs;
                    effectiveDisplayTimes ~= holdDurationMs;

                    Severity sev = holdDurationMs >= 80.0 ? Severity.severe
                        : (holdDurationMs >= 48.0 ? Severity.moderate : Severity.minor);
                    double conf = min(0.98, 0.72 + 0.04 * min(madBefore, madAfter) + 0.05 * cast(double) min(dupCount, 4));
                    events ~= HitchEvent(
                        nextId++,
                        HitchKind.gameDuplicateHitch,
                        sev,
                        frames[runStart - 1].ptsMs,
                        frames[runEnd].ptsMs,
                        holdDurationMs,
                        runStart - 1,
                        runEnd,
                        dupCount,
                        conf,
                        format(
                            "%d repeated frame(s) during active motion (~%.1f ms effective frame hold; surrounding motion MAD %.1f -> %.1f).",
                            dupCount, holdDurationMs, madBefore, madAfter
                        ),
                        "game_or_hook"
                    );
                } else {
                    // Static menu/idle pause (not bounded by motion): keep nominal PTS intervals so 1% low isn't skewed.
                    foreach (k; runStart .. runEnd + 1) {
                        effectiveDisplayTimes ~= frames[k].ptsDeltaMs;
                    }
                }
            } else {
                effectiveDisplayTimes ~= frames[i].ptsDeltaMs;
                i++;
            }
        }
    } else {
        foreach (i; 1 .. n) effectiveDisplayTimes ~= frames[i].ptsDeltaMs;
    }

    // Step 3C: Detect Sub-Target Cadence Zones (sustained <60 fps pacing -> periodic duplicates in active motion)
    if (hasVisual && n > 20) {
        size_t windowFrames = cast(size_t)(600.0 / nomMs); // ~0.6s window
        if (windowFrames < 12) windowFrames = 12;
        size_t zoneStart = 0;
        bool inZone = false;
        size_t zoneDups = 0;

        for (size_t i = 1; i + windowFrames < n; i += windowFrames / 2) {
            size_t dupTransitions = 0;
            size_t activeInWin = 0;
            foreach (k; i .. i + windowFrames) {
                if (frames[k].isActiveMotion) activeInWin++;
                if (frames[k].isDuplicate && !frames[k - 1].isDuplicate && frames[k].isActiveMotion) {
                    dupTransitions++;
                }
            }
            bool badCadence = (activeInWin >= (windowFrames * 3) / 4 && dupTransitions >= 4);
            if (badCadence && !inZone) {
                inZone = true;
                zoneStart = i;
                zoneDups = dupTransitions;
            } else if (badCadence && inZone) {
                zoneDups += dupTransitions;
            } else if (!badCadence && inZone) {
                inZone = false;
                size_t zoneEnd = i;
                double durMs = frames[zoneEnd].ptsMs - frames[zoneStart].ptsMs;
                events ~= HitchEvent(
                    nextId++,
                    HitchKind.subTargetCadenceZone,
                    durMs >= 1500.0 ? Severity.severe : Severity.moderate,
                    frames[zoneStart].ptsMs,
                    frames[zoneEnd].ptsMs,
                    durMs,
                    zoneStart,
                    zoneEnd,
                    zoneDups,
                    0.88,
                    format("Sustained sub-capture frame pacing for %.2fs (%d repeated-frame transitions during continuous motion).", durMs / 1000.0, zoneDups),
                    "pacing_collapse"
                );
            }
        }
    }

    // Step 3D: Detect Abnormal Motion-Jump / "Wave" Spikes during smooth panning
    if (hasVisual && n > 16) {
        foreach (i; 4 .. n - 4) {
            if (!frames[i].isActiveMotion || frames[i].isDuplicate || frames[i - 1].isDuplicate || frames[i].isVfrGap) {
                continue;
            }
            // Skip full scene cuts (e.g. death screen, shop open, alt-tab flash)
            if (frames[i].highDiffRatio > 0.82) continue;

            double env = frames[i].motionEnvelope;
            if (env >= opts.motionMadThreshold * 1.4 &&
                frames[i].visualMad >= env * 2.65 &&
                frames[i].blockMotion >= 2.2) {
                // Ensure neighbors aren't also spiking (isolates a sudden jump)
                if (frames[i - 1].visualMad < env * 1.6 && frames[i + 1].visualMad < env * 1.6) {
                    events ~= HitchEvent(
                        nextId++,
                        HitchKind.motionJumpAnomaly,
                        Severity.minor,
                        frames[i - 1].ptsMs,
                        frames[i].ptsMs,
                        frames[i].ptsDeltaMs,
                        i - 1,
                        i,
                        0,
                        0.72,
                        format("Sudden visual motion jump (MAD %.1f vs local %.1f, shift %.1f px) — possible skipped game frame or camera hitch.", frames[i].visualMad, env, frames[i].blockMotion),
                        "game_or_hook"
                    );
                }
            }
        }
    }

    // Sort events chronologically and re-number cleanly
    events.sort!((a, b) => a.startMs < b.startMs);
    foreach (idx, ref ev; events) ev.id = idx + 1;

    double activePct = n > 0 ? (cast(double) activeFrames / cast(double) n) * 100.0 : 0.0;
    report.events = events;
    report.stats = computeTimelineStats(effectiveDisplayTimes, events, activePct);
    classifyVerdict(report.stats, probe.metadata.durationSec, report.verdict, report.verdictSummary);

    // Build honest capture-rate notes
    report.captureNotes = buildCaptureNotes(probe.metadata, opts);

    // Keep timeline payload crisp for JSON/GUI (full frames if <= 2400, else peak-preserving downsample to 2400)
    report.frames = downsampleTimeline(frames, 2400);

    return report;
}

private double localMaxMad(const(FrameSample)[] frames, size_t lo, size_t hi) pure nothrow @safe {
    double best = 0.0;
    if (hi > frames.length) hi = frames.length;
    for (size_t k = lo; k < hi; k++) {
        if (!frames[k].isDuplicate && frames[k].visualMad > best) {
            best = frames[k].visualMad;
        }
    }
    return best;
}

private string[] buildCaptureNotes(const ref VideoMetadata meta, const ref VideoDetectorOptions opts) pure @safe {
    string[] notes;
    if (opts.ptsOnly) {
        notes ~= "Visual frame-delta decoding was skipped (--pts-only). CFR game freezes where the recorder encoded duplicate frames will NOT be detected without visual analysis.";
    }
    if (meta.nominalFps > 0.0 && opts.targetGameFps > meta.nominalFps * 1.15) {
        double minDetectMs = 2000.0 / meta.nominalFps;
        notes ~= format(
            "Capture rate (%.1f FPS) is lower than target game rate (%.0f FPS): human-visible hitches >= ~%.0f ms and pacing collapses are reliably detected, while sub-%.1f ms micro-jitters require live Windows ETW / PresentMon capture.",
            meta.nominalFps, opts.targetGameFps, minDetectMs, meta.nominalFrameMs
        );
    }
    if (!meta.isVfr) {
        notes ~= "Recording is Constant Frame Rate (CFR): steady ffprobe PTS intervals do not imply smooth gameplay — game-side freezes surface as motion-gated visual duplicate frames.";
    } else {
        notes ~= "Recording is Variable Frame Rate (VFR): ffprobe PTS gaps indicate capture/encoder drops, while motion-gated duplicates indicate game-side stalls.";
    }
    return notes;
}

private FrameSample[] downsampleTimeline(FrameSample[] frames, size_t maxPoints) pure nothrow @safe {
    if (frames.length <= maxPoints) return frames;
    FrameSample[] outFrames;
    outFrames.reserve(maxPoints);
    double bucket = cast(double) frames.length / cast(double) maxPoints;
    foreach (b; 0 .. maxPoints) {
        size_t lo = cast(size_t)(b * bucket);
        size_t hi = cast(size_t)((b + 1) * bucket);
        if (hi > frames.length) hi = frames.length;
        if (lo >= hi) continue;

        // Preserve the most anomalous frame in each bucket so spikes never disappear when zoomed out!
        size_t pick = lo;
        double bestScore = -1.0;
        foreach (k; lo .. hi) {
            double score = frames[k].effectiveMs + (frames[k].isVfrGap ? 100.0 : 0.0) + (frames[k].isDuplicate && frames[k].isActiveMotion ? 50.0 : 0.0);
            if (score > bestScore) {
                bestScore = score;
                pick = k;
            }
        }
        outFrames ~= frames[pick];
    }
    return outFrames;
}

unittest {
    // Synthetic 60fps CFR stream (120 frames = 2.0s)
    // Active motion (MAD ~8.5) throughout, EXCEPT frames 40..42 are frozen duplicates (MAD ~0.1 -> ~66.7ms hitch!),
    // AND frames 90..119 are static idle menu (MAD ~0.0 -> MUST NOT trigger a false positive!).
    ProbeResult pr;
    pr.metadata.filePath = "synthetic.mp4";
    pr.metadata.width = 1920;
    pr.metadata.height = 1080;
    pr.metadata.nominalFps = 60.0;
    pr.metadata.avgFps = 60.0;
    pr.metadata.nominalFrameMs = 1000.0 / 60.0;
    pr.metadata.durationSec = 2.0;
    pr.metadata.captureRateMode = "CFR";
    pr.metadata.frameCount = 120;

    VisualFrameMetric[] vm;
    foreach (i; 0 .. 120) {
        ProbeFrame pf;
        pf.index = i;
        pf.ptsMs = cast(double) i * (1000.0 / 60.0);
        pf.deltaMs = 1000.0 / 60.0;
        pr.frames ~= pf;

        VisualFrameMetric m;
        m.index = i;
        if (i == 0) {
            m.mad = 0.0;
        } else if (i >= 40 && i <= 42) {
            // 3 duplicate frames -> ~66.7 ms freeze during active motion
            m.mad = 0.12;
            m.highDiffRatio = 0.001;
        } else if (i >= 90) {
            // User stopped moving camera (static menu at end) -> should NOT false-positive!
            m.mad = 0.05;
            m.highDiffRatio = 0.0;
        } else {
            m.mad = 8.5;
            m.highDiffRatio = 0.25;
            m.blockMotion = 2.0;
        }
        vm ~= m;
    }

    VideoDetectorOptions opts;
    opts.targetGameFps = 144.0;
    auto rep = fuseAndDetect(pr, vm, opts);

    assert(rep.stats.gameDuplicateHitches == 1);
    assert(rep.stats.vfrGapHitches == 0);
    assert(rep.events.length == 1);
    assert(rep.events[0].duplicateFrames == 3);
    assert(rep.events[0].durationMs > 60.0 && rep.events[0].durationMs < 72.0);
    assert(rep.verdict == Verdict.stutterDetected);
}
