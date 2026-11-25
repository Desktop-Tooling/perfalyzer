module perfalyzer.core.metrics;

import std.algorithm : sort, min, max;
import std.math : isNaN, isInfinity;
import perfalyzer.core.types;

/// Compute the percentile (0.0 .. 100.0) of a non-empty sorted slice using linear interpolation.
double percentileSorted(const(double)[] sorted, double p) pure nothrow @safe {
    if (sorted.length == 0) return 0.0;
    if (sorted.length == 1) return sorted[0];
    double clamped = p < 0.0 ? 0.0 : (p > 100.0 ? 100.0 : p);
    double rank = (clamped / 100.0) * cast(double)(sorted.length - 1);
    size_t lo = cast(size_t) rank;
    size_t hi = lo + 1 < sorted.length ? lo + 1 : sorted.length - 1;
    double frac = rank - cast(double) lo;
    return sorted[lo] * (1.0 - frac) + sorted[hi] * frac;
}

/// Compute the median of an arbitrary slice without mutating the caller's array.
double computeMedian(const(double)[] values) pure nothrow @safe {
    if (values.length == 0) return 0.0;
    double[] copy = values.dup;
    copy.sort();
    return percentileSorted(copy, 50.0);
}

/// Compute TimelineStats from a sequence of frame times (in ms) and detected events.
TimelineStats computeTimelineStats(const(double)[] frameTimesMs, const(HitchEvent)[] events, double activeMotionPercent = 100.0) pure nothrow @safe {
    TimelineStats s;
    s.sampleCount = frameTimesMs.length;
    s.activeMotionPercent = activeMotionPercent;

    if (frameTimesMs.length > 0) {
        double[] valid;
        valid.reserve(frameTimesMs.length);
        double total = 0.0;
        double maxV = 0.0;
        foreach (v; frameTimesMs) {
            if (!isNaN(v) && !isInfinity(v) && v > 0.0) {
                valid ~= v;
                total += v;
                if (v > maxV) maxV = v;
            }
        }
        if (valid.length > 0) {
            valid.sort();
            s.meanMs = total / cast(double) valid.length;
            s.medianMs = percentileSorted(valid, 50.0);
            s.p95Ms = percentileSorted(valid, 95.0);
            s.p99Ms = percentileSorted(valid, 99.0);
            s.p999Ms = percentileSorted(valid, 99.9);
            s.maxMs = maxV;
            s.avgFps = s.meanMs > 0.0 ? 1000.0 / s.meanMs : 0.0;

            // Standard 1% low and 0.1% low FPS = 1000 / mean of slowest 1% (or 0.1%) frame times.
            s.onePercentLowFps = lowTailFps(valid, 0.01);
            s.pointOnePercentLowFps = lowTailFps(valid, 0.001);
        }
    }

    foreach (ev; events) {
        s.hitchCount++;
        s.totalHitchMs += ev.durationMs;
        if (ev.durationMs > s.worstHitchMs) {
            s.worstHitchMs = ev.durationMs;
        }
        final switch (ev.kind) {
            case HitchKind.gameDuplicateHitch:
                s.gameDuplicateHitches++;
                break;
            case HitchKind.vfrTimestampGap:
                s.vfrGapHitches++;
                break;
            case HitchKind.subTargetCadenceZone:
                s.cadenceZones++;
                break;
            case HitchKind.motionJumpAnomaly:
                s.motionJumpCount++;
                break;
            case HitchKind.presentTimeSpike:
            case HitchKind.presentModeDrop:
                break;
        }
    }

    return s;
}

private double lowTailFps(const(double)[] sortedAsc, double fraction) pure nothrow @safe {
    if (sortedAsc.length == 0) return 0.0;
    size_t tailCount = cast(size_t)(cast(double) sortedAsc.length * fraction);
    if (tailCount < 1) tailCount = 1;
    if (tailCount > sortedAsc.length) tailCount = sortedAsc.length;
    double sum = 0.0;
    foreach (v; sortedAsc[sortedAsc.length - tailCount .. $]) {
        sum += v;
    }
    double avgSlowMs = sum / cast(double) tailCount;
    return avgSlowMs > 0.0 ? 1000.0 / avgSlowMs : 0.0;
}

/// Derive a human-readable Verdict and summary from TimelineStats and duration.
void classifyVerdict(const ref TimelineStats stats, double durationSec, out Verdict verdict, out string summary) pure @safe {
    import std.format : format;

    double dur = durationSec > 1.0 ? durationSec : 1.0;
    double hitchesPerMin = (cast(double) stats.hitchCount / dur) * 60.0;

    if (stats.hitchCount == 0) {
        verdict = Verdict.smooth;
        summary = "No human-visible frame-timing hitches or timestamp drops were detected.";
    } else if (stats.worstHitchMs >= 100.0 || (stats.hitchCount >= 4 && hitchesPerMin >= 15.0) || stats.cadenceZones >= 3) {
        verdict = Verdict.severeStutter;
        summary = format(
            "Severe frame-timing instability: %d hitch event(s) (worst %.1f ms, %.1f/min).",
            stats.hitchCount, stats.worstHitchMs, hitchesPerMin
        );
    } else if (stats.worstHitchMs >= 45.0 || stats.hitchCount >= 3 || (stats.hitchCount >= 2 && hitchesPerMin >= 5.0)) {
        verdict = Verdict.stutterDetected;
        summary = format(
            "Human-visible stutter detected: %d hitch event(s) (worst %.1f ms, total %.0f ms stalled).",
            stats.hitchCount, stats.worstHitchMs, stats.totalHitchMs
        );
    } else {
        verdict = Verdict.minorHitches;
        summary = format(
            "Minor frame-timing hiccups detected: %d brief event(s) (worst %.1f ms).",
            stats.hitchCount, stats.worstHitchMs
        );
    }
}

/// Compare two PresentMon reports (baseline A vs candidate B) and summarize the delta.
PresentMonComparison comparePresentMonReports(PresentMonReport baseline, PresentMonReport candidate) pure @safe {
    import std.format : format;

    PresentMonComparison cmp;
    cmp.baseline = baseline;
    cmp.candidate = candidate;
    cmp.avgFpsDelta = candidate.stats.avgFps - baseline.stats.avgFps;
    cmp.onePercentLowDelta = candidate.stats.onePercentLowFps - baseline.stats.onePercentLowFps;
    cmp.p99MsDelta = candidate.stats.p99Ms - baseline.stats.p99Ms;
    cmp.hitchCountDelta = cast(long) candidate.stats.hitchCount - cast(long) baseline.stats.hitchCount;

    if (cmp.hitchCountDelta > 2 || cmp.p99MsDelta > 3.0 || cmp.onePercentLowDelta < -10.0) {
        cmp.verdict = format(
            "Candidate shows WORSE frame pacing than baseline (%+d hitches, %+.1f ms p99, %+.1f FPS 1%% low) even if average FPS delta is %+.1f FPS.",
            cmp.hitchCountDelta, cmp.p99MsDelta, cmp.onePercentLowDelta, cmp.avgFpsDelta
        );
    } else if (cmp.hitchCountDelta < -2 || cmp.p99MsDelta < -3.0 || cmp.onePercentLowDelta > 10.0) {
        cmp.verdict = format(
            "Candidate shows IMPROVED frame pacing over baseline (%+d hitches, %+.1f ms p99, %+.1f FPS 1%% low).",
            cmp.hitchCountDelta, cmp.p99MsDelta, cmp.onePercentLowDelta
        );
    } else {
        cmp.verdict = format(
            "No dramatic frame-pacing difference detected between captures (%+d hitches, %+.1f ms p99).",
            cmp.hitchCountDelta, cmp.p99MsDelta
        );
    }
    return cmp;
}

unittest {
    // 100 smooth frames at ~16.67ms + 1 huge 66.7ms hitch
    double[] frames;
    foreach (i; 0 .. 99) frames ~= 16.67;
    frames ~= 66.67;

    HitchEvent[] evs = [
        HitchEvent(1, HitchKind.gameDuplicateHitch, Severity.moderate, 1000.0, 1066.67, 66.67, 60, 63, 3, 0.92, "hitch", "game_or_hook")
    ];
    auto stats = computeTimelineStats(frames, evs, 90.0);
    assert(stats.sampleCount == 100);
    assert(stats.hitchCount == 1);
    assert(stats.gameDuplicateHitches == 1);
    assert(stats.maxMs > 66.0);
    assert(stats.onePercentLowFps > 14.0 && stats.onePercentLowFps < 16.0);
    assert(stats.medianMs > 16.5 && stats.medianMs < 16.8);

    Verdict v;
    string summary;
    classifyVerdict(stats, 10.0, v, summary);
    assert(v == Verdict.stutterDetected);
}
