module perfalyzer.core.json_io;

import std.array : appender;
import std.format : formattedWrite, format;
import std.json : JSONValue;

import perfalyzer.core.types;

/// Convert a TimelineStats struct to JSONValue.
JSONValue toJson(const ref TimelineStats s) {
    JSONValue j = JSONValue.emptyObject;
    j["sampleCount"] = cast(long) s.sampleCount;
    j["meanMs"] = round2(s.meanMs);
    j["medianMs"] = round2(s.medianMs);
    j["p95Ms"] = round2(s.p95Ms);
    j["p99Ms"] = round2(s.p99Ms);
    j["p999Ms"] = round2(s.p999Ms);
    j["maxMs"] = round2(s.maxMs);
    j["avgFps"] = round2(s.avgFps);
    j["onePercentLowFps"] = round2(s.onePercentLowFps);
    j["pointOnePercentLowFps"] = round2(s.pointOnePercentLowFps);
    j["hitchCount"] = cast(long) s.hitchCount;
    j["gameDuplicateHitches"] = cast(long) s.gameDuplicateHitches;
    j["vfrGapHitches"] = cast(long) s.vfrGapHitches;
    j["cadenceZones"] = cast(long) s.cadenceZones;
    j["motionJumpCount"] = cast(long) s.motionJumpCount;
    j["totalHitchMs"] = round2(s.totalHitchMs);
    j["worstHitchMs"] = round2(s.worstHitchMs);
    j["activeMotionPercent"] = round2(s.activeMotionPercent);
    return j;
}

/// Convert a HitchEvent struct to JSONValue.
JSONValue toJson(const ref HitchEvent ev) {
    JSONValue j = JSONValue.emptyObject;
    j["id"] = cast(long) ev.id;
    j["kind"] = cast(string) ev.kind;
    j["severity"] = cast(string) ev.severity;
    j["startMs"] = round2(ev.startMs);
    j["endMs"] = round2(ev.endMs);
    j["durationMs"] = round2(ev.durationMs);
    j["startFrame"] = cast(long) ev.startFrame;
    j["endFrame"] = cast(long) ev.endFrame;
    j["duplicateFrames"] = cast(long) ev.duplicateFrames;
    j["confidence"] = round2(ev.confidence);
    j["summary"] = ev.summary;
    j["likelySource"] = ev.likelySource;
    return j;
}

/// Convert a FrameSample struct to JSONValue.
JSONValue toJson(const ref FrameSample f) {
    JSONValue j = JSONValue.emptyObject;
    j["index"] = cast(long) f.index;
    j["ptsMs"] = round2(f.ptsMs);
    j["ptsDeltaMs"] = round2(f.ptsDeltaMs);
    j["effectiveMs"] = round2(f.effectiveMs);
    j["visualMad"] = round2(f.visualMad);
    j["highDiffRatio"] = round3(f.highDiffRatio);
    j["motionEnvelope"] = round2(f.motionEnvelope);
    j["blockMotion"] = round2(f.blockMotion);
    j["pictType"] = f.pictType;
    j["isDuplicate"] = f.isDuplicate;
    j["isActiveMotion"] = f.isActiveMotion;
    j["isVfrGap"] = f.isVfrGap;
    return j;
}

/// Convert a VideoAnalysisReport to JSONValue.
JSONValue toJson(const ref VideoAnalysisReport r) {
    JSONValue j = JSONValue.emptyObject;
    j["schemaVersion"] = r.schemaVersion;

    JSONValue m = JSONValue.emptyObject;
    m["filePath"] = r.metadata.filePath;
    m["codec"] = r.metadata.codec;
    m["width"] = r.metadata.width;
    m["height"] = r.metadata.height;
    m["durationSec"] = round3(r.metadata.durationSec);
    m["nominalFps"] = round2(r.metadata.nominalFps);
    m["avgFps"] = round2(r.metadata.avgFps);
    m["nominalFrameMs"] = round3(r.metadata.nominalFrameMs);
    m["frameCount"] = cast(long) r.metadata.frameCount;
    m["isVfr"] = r.metadata.isVfr;
    m["captureRateMode"] = r.metadata.captureRateMode;
    m["bitrateMbps"] = round2(r.metadata.bitrateMbps);
    j["metadata"] = m;

    j["targetGameFps"] = round2(r.targetGameFps);
    j["verdict"] = cast(string) r.verdict;
    j["verdictSummary"] = r.verdictSummary;
    j["stats"] = toJson(r.stats);

    JSONValue[] evArr;
    evArr.reserve(r.events.length);
    foreach (ref ev; r.events) evArr ~= toJson(ev);
    j["events"] = JSONValue(evArr);

    JSONValue[] frameArr;
    frameArr.reserve(r.frames.length);
    foreach (ref f; r.frames) frameArr ~= toJson(f);
    j["frames"] = JSONValue(frameArr);

    JSONValue[] notesArr;
    foreach (n; r.captureNotes) notesArr ~= JSONValue(n);
    j["captureNotes"] = JSONValue(notesArr);

    j["analysisElapsedMs"] = round2(r.analysisElapsedMs);
    return j;
}

/// Convert PresentMonReport to JSONValue.
JSONValue toJson(const ref PresentMonReport r) {
    JSONValue j = JSONValue.emptyObject;
    j["filePath"] = r.filePath;
    j["application"] = r.application;
    j["durationSec"] = round3(r.durationSec);
    j["verdict"] = cast(string) r.verdict;
    j["verdictSummary"] = r.verdictSummary;
    j["stats"] = toJson(r.stats);
    j["droppedFrames"] = cast(long) r.droppedFrames;
    j["presentModeDrops"] = cast(long) r.presentModeDrops;

    JSONValue[] modes;
    foreach (pm; r.presentModes) {
        JSONValue m = JSONValue.emptyObject;
        m["mode"] = pm.mode;
        m["count"] = cast(long) pm.count;
        m["percent"] = round2(pm.percent);
        modes ~= m;
    }
    j["presentModes"] = JSONValue(modes);

    JSONValue[] evs;
    foreach (ref ev; r.events) evs ~= toJson(ev);
    j["events"] = JSONValue(evs);

    JSONValue[] ts;
    foreach (t; r.timelineTimeSec) ts ~= JSONValue(round3(t));
    j["timelineTimeSec"] = JSONValue(ts);

    JSONValue[] fms;
    foreach (fm; r.timelineFrameMs) fms ~= JSONValue(round2(fm));
    j["timelineFrameMs"] = JSONValue(fms);
    return j;
}

/// Convert PresentMonComparison to JSONValue.
JSONValue toJson(const ref PresentMonComparison c) {
    JSONValue j = JSONValue.emptyObject;
    j["baseline"] = toJson(c.baseline);
    j["candidate"] = toJson(c.candidate);
    j["avgFpsDelta"] = round2(c.avgFpsDelta);
    j["onePercentLowDelta"] = round2(c.onePercentLowDelta);
    j["p99MsDelta"] = round2(c.p99MsDelta);
    j["hitchCountDelta"] = c.hitchCountDelta;
    j["verdict"] = c.verdict;
    return j;
}

/// Convert SystemDiagnosticReport to JSONValue.
JSONValue toJson(const ref SystemDiagnosticReport r) {
    JSONValue j = JSONValue.emptyObject;
    j["schemaVersion"] = r.schemaVersion;
    j["platform"] = r.platform;
    j["collectedAtIso"] = r.collectedAtIso;

    JSONValue[] disp;
    foreach (d; r.displays) {
        JSONValue o = JSONValue.emptyObject;
        o["deviceName"] = d.deviceName;
        o["monitorName"] = d.monitorName;
        o["width"] = d.width;
        o["height"] = d.height;
        o["refreshHz"] = d.refreshHz;
        o["isPrimary"] = d.isPrimary;
        disp ~= o;
    }
    j["displays"] = JSONValue(disp);

    JSONValue[] apps;
    foreach (a; r.detectedCaptureApps) apps ~= JSONValue(a);
    j["detectedCaptureApps"] = JSONValue(apps);

    JSONValue[] finds;
    foreach (f; r.findings) {
        JSONValue o = JSONValue.emptyObject;
        o["id"] = f.id;
        o["category"] = cast(string) f.category;
        o["severity"] = cast(string) f.severity;
        o["title"] = f.title;
        o["summary"] = f.summary;
        o["evidence"] = f.evidence;
        o["recommendation"] = f.recommendation;
        finds ~= o;
    }
    j["findings"] = JSONValue(finds);
    return j;
}

/// Convert EnvironmentStatus to JSONValue.
JSONValue toJson(const ref EnvironmentStatus s) {
    JSONValue j = JSONValue.emptyObject;
    j["ffprobeFound"] = s.ffprobeFound;
    j["ffprobePath"] = s.ffprobePath;
    j["ffprobeVersion"] = s.ffprobeVersion;
    j["ffmpegFound"] = s.ffmpegFound;
    j["ffmpegPath"] = s.ffmpegPath;
    j["ffmpegVersion"] = s.ffmpegVersion;
    j["platform"] = s.platform;
    return j;
}

/// Generate a clean Markdown evidence report suitable for pasting into bug reports (e.g. Medal/game support).
string toMarkdownReport(const ref VideoAnalysisReport r) {
    auto buf = appender!string();
    buf.formattedWrite("# Perfalyzer Frame-Timing Evidence Report\n\n");
    buf.formattedWrite("- **File:** `%s`\n", r.metadata.filePath);
    buf.formattedWrite("- **Stream:** %dx%d %s @ %.2f FPS (%s, %.2fs, %d frames)\n",
        r.metadata.width, r.metadata.height, r.metadata.codec,
        r.metadata.nominalFps, r.metadata.captureRateMode,
        r.metadata.durationSec, r.metadata.frameCount);
    if (r.targetGameFps > 0.0) {
        buf.formattedWrite("- **Target Game Refresh / FPS:** %.0f Hz\n", r.targetGameFps);
    }
    buf.formattedWrite("- **Verdict:** `%s` — %s\n\n", cast(string) r.verdict, r.verdictSummary);

    buf.formattedWrite("## Summary Metrics\n\n");
    buf.formattedWrite("| Metric | Value |\n|---|---|\n");
    buf.formattedWrite("| Effective Median Frame Time | %.2f ms |\n", r.stats.medianMs);
    buf.formattedWrite("| 99th Percentile Frame Time | %.2f ms |\n", r.stats.p99Ms);
    buf.formattedWrite("| 1%% Low Effective FPS | %.1f FPS |\n", r.stats.onePercentLowFps);
    buf.formattedWrite("| Hitch Events Total | %d (Game duplicates: %d, VFR/encoder gaps: %d, Cadence zones: %d) |\n",
        r.stats.hitchCount, r.stats.gameDuplicateHitches, r.stats.vfrGapHitches, r.stats.cadenceZones);
    buf.formattedWrite("| Worst Hitch | %.1f ms |\n", r.stats.worstHitchMs);
    buf.formattedWrite("| Active Motion Coverage | %.1f%% |\n\n", r.stats.activeMotionPercent);

    if (r.events.length > 0) {
        buf.formattedWrite("## Detected Frame-Timing Events\n\n");
        buf.formattedWrite("| # | Time | Duration | Kind | Severity | Likely Source | Details |\n");
        buf.formattedWrite("|---|---|---|---|---|---|---|\n");
        foreach (ev; r.events) {
            buf.formattedWrite("| %d | %.2fs | %.1f ms | `%s` | `%s` | `%s` | %s |\n",
                ev.id, ev.startMs / 1000.0, ev.durationMs,
                cast(string) ev.kind, cast(string) ev.severity, ev.likelySource, ev.summary);
        }
        buf.formattedWrite("\n");
    }

    if (r.captureNotes.length > 0) {
        buf.formattedWrite("## Capture-Rate Notes\n\n");
        foreach (n; r.captureNotes) {
            buf.formattedWrite("- %s\n", n);
        }
    }
    return buf.data;
}

private double round2(double v) pure nothrow @safe {
    import std.math : floor;
    return floor(v * 100.0 + 0.5) / 100.0;
}

private double round3(double v) pure nothrow @safe {
    import std.math : floor;
    return floor(v * 1000.0 + 0.5) / 1000.0;
}
