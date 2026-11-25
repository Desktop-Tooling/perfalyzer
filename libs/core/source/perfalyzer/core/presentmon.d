module perfalyzer.core.presentmon;

import std.algorithm : sort, startsWith, canFind;
import std.array : split;
import std.conv : to, ConvException;
import std.file : readText;
import std.format : format;
import std.math : fabs;
import std.string : strip, toLower, lineSplitter;

import perfalyzer.core.types;
import perfalyzer.core.metrics;

/// Parse a PresentMon CSV (supports both PresentMon v1 and v2 column naming).
PresentMonSample[] parsePresentMonCsvText(string csvText) {
    PresentMonSample[] samples;
    bool headerParsed = false;

    ptrdiff_t colApp = -1;
    ptrdiff_t colTime = -1;
    ptrdiff_t colMsBetweenPresents = -1;
    ptrdiff_t colMsBetweenDisplay = -1;
    ptrdiff_t colMsUntilRender = -1;
    ptrdiff_t colMsUntilDisplayed = -1;
    ptrdiff_t colCpuBusy = -1;
    ptrdiff_t colGpuBusy = -1;
    ptrdiff_t colDropped = -1;
    ptrdiff_t colPresentMode = -1;

    size_t idx = 0;
    foreach (rawLine; csvText.lineSplitter) {
        string line = rawLine.strip();
        if (line.length == 0 || line.startsWith("//") || line.startsWith("#")) continue;

        auto cols = splitCsvLine(line);
        if (!headerParsed) {
            foreach (i, c; cols) {
                string key = c.strip().toLower();
                if (key == "application") colApp = i;
                else if (key == "timeinseconds" || key == "cpustarttime") colTime = i;
                else if (key == "msbetweenpresents" || key == "frametime") colMsBetweenPresents = i;
                else if (key == "msbetweendisplaychange" || key == "msbetweenappstart") colMsBetweenDisplay = i;
                else if (key == "msuntilrendercomplete") colMsUntilRender = i;
                else if (key == "msuntildisplayed") colMsUntilDisplayed = i;
                else if (key == "cpubusy" || key == "mscpubusy") colCpuBusy = i;
                else if (key == "gpubusy" || key == "msgpubusy") colGpuBusy = i;
                else if (key == "dropped" || key == "allowsTearing") {
                    if (key == "dropped") colDropped = i;
                } else if (key == "presentmode") colPresentMode = i;
            }
            headerParsed = true;
            continue;
        }

        if (colMsBetweenPresents < 0 && colMsBetweenDisplay < 0) continue;

        PresentMonSample s;
        s.index = idx++;
        if (colApp >= 0 && colApp < cols.length) s.application = cols[colApp].strip();
        if (colTime >= 0 && colTime < cols.length) s.timeSec = parseDoubleOr(cols[colTime], 0.0);
        if (colMsBetweenPresents >= 0 && colMsBetweenPresents < cols.length)
            s.msBetweenPresents = parseDoubleOr(cols[colMsBetweenPresents], 0.0);
        if (colMsBetweenDisplay >= 0 && colMsBetweenDisplay < cols.length)
            s.msBetweenDisplayChange = parseDoubleOr(cols[colMsBetweenDisplay], 0.0);
        if (colMsUntilRender >= 0 && colMsUntilRender < cols.length)
            s.msUntilRenderComplete = parseDoubleOr(cols[colMsUntilRender], 0.0);
        if (colMsUntilDisplayed >= 0 && colMsUntilDisplayed < cols.length)
            s.msUntilDisplayed = parseDoubleOr(cols[colMsUntilDisplayed], 0.0);
        if (colCpuBusy >= 0 && colCpuBusy < cols.length)
            s.msCpuBusy = parseDoubleOr(cols[colCpuBusy], 0.0);
        if (colGpuBusy >= 0 && colGpuBusy < cols.length)
            s.msGpuBusy = parseDoubleOr(cols[colGpuBusy], 0.0);
        if (colDropped >= 0 && colDropped < cols.length) {
            string d = cols[colDropped].strip().toLower();
            s.dropped = (d == "1" || d == "true");
        }
        if (colPresentMode >= 0 && colPresentMode < cols.length)
            s.presentMode = cols[colPresentMode].strip();

        if (s.msBetweenPresents > 0.0 || s.msBetweenDisplayChange > 0.0) {
            samples ~= s;
        }
    }
    return samples;
}

/// Analyze a PresentMon CSV file from disk.
PresentMonReport analyzePresentMonFile(string filePath) {
    string content = readText(filePath);
    auto samples = parsePresentMonCsvText(content);
    return analyzePresentMonSamples(samples, filePath);
}

/// Analyze parsed PresentMon samples into a structured report with hitch & PresentMode drop detection.
PresentMonReport analyzePresentMonSamples(const(PresentMonSample)[] samples, string filePath = "") {
    PresentMonReport report;
    report.filePath = filePath;

    if (samples.length == 0) {
        report.verdict = Verdict.smooth;
        report.verdictSummary = "No valid PresentMon samples found in CSV.";
        return report;
    }

    report.application = samples[0].application;
    double tStart = samples[0].timeSec;
    double tEnd = samples[$ - 1].timeSec;
    report.durationSec = tEnd > tStart ? (tEnd - tStart) : 0.0;

    // Prefer MsBetweenDisplayChange when valid, fall back to MsBetweenPresents.
    double[] frameTimes;
    frameTimes.reserve(samples.length);
    size_t[string] modeCounts;

    foreach (s; samples) {
        double ft = (s.msBetweenDisplayChange > 0.0 && !s.dropped)
            ? s.msBetweenDisplayChange
            : s.msBetweenPresents;
        if (ft > 0.0) frameTimes ~= ft;
        if (s.dropped) report.droppedFrames++;
        if (s.presentMode.length > 0) modeCounts[s.presentMode]++;
    }

    if (report.durationSec <= 0.0 && frameTimes.length > 0) {
        double sumMs = 0.0;
        foreach (f; frameTimes) sumMs += f;
        report.durationSec = sumMs / 1000.0;
    }

    foreach (mode, cnt; modeCounts) {
        report.presentModes ~= PresentModeCount(
            mode,
            cnt,
            (cast(double) cnt / cast(double) samples.length) * 100.0
        );
    }
    report.presentModes.sort!((a, b) => a.count > b.count);

    double baselineMedian = computeMedian(frameTimes);
    double spikeThreshold = baselineMedian > 0.0
        ? (baselineMedian * 2.15 > baselineMedian + 10.0 ? baselineMedian * 2.15 : baselineMedian + 10.0)
        : 20.0;

    // Detect frametime spikes & PresentMode drops (Hardware Independent Flip -> Composed)
    size_t nextEventId = 1;
    bool wasIndependentFlip = false;
    foreach (i, s; samples) {
        double ft = (s.msBetweenDisplayChange > 0.0 && !s.dropped)
            ? s.msBetweenDisplayChange
            : s.msBetweenPresents;

        if (ft >= spikeThreshold) {
            Severity sev = ft >= 60.0 ? Severity.severe
                : (ft >= 30.0 ? Severity.moderate : Severity.minor);
            string likely = "game_or_hook";
            if (s.msGpuBusy > 0.0 && s.msCpuBusy > 0.0) {
                if (s.msGpuBusy > s.msCpuBusy * 1.4) likely = "gpu_bound_or_encoder";
                else if (s.msCpuBusy > s.msGpuBusy * 1.4) likely = "cpu_or_hook_stall";
            }
            report.events ~= HitchEvent(
                nextEventId++,
                HitchKind.presentTimeSpike,
                sev,
                (s.timeSec - tStart) * 1000.0,
                (s.timeSec - tStart) * 1000.0 + ft,
                ft,
                i,
                i,
                0,
                0.96,
                format("Frametime spike: %.1f ms (baseline median %.1f ms, mode: %s)", ft, baselineMedian, s.presentMode),
                likely
            );
        }

        bool isIndFlip = s.presentMode.toLower().canFind("independent flip");
        bool isComposed = s.presentMode.toLower().canFind("composed") && !isIndFlip;
        if (wasIndependentFlip && isComposed) {
            report.presentModeDrops++;
            report.events ~= HitchEvent(
                nextEventId++,
                HitchKind.presentModeDrop,
                Severity.moderate,
                (s.timeSec - tStart) * 1000.0,
                (s.timeSec - tStart) * 1000.0 + ft,
                ft,
                i,
                i,
                0,
                0.95,
                format("Dropped out of Hardware Independent Flip into '%s' (overlay/alt-tab/DWM compositor).", s.presentMode),
                "compositor_dwm"
            );
        }
        wasIndependentFlip = isIndFlip;
    }

    report.stats = computeTimelineStats(frameTimes, report.events, 100.0);
    classifyVerdict(report.stats, report.durationSec, report.verdict, report.verdictSummary);

    // Downsample timeline to <= 1500 points (preserving max spike in each bucket!) for crisp UI charts.
    size_t maxPoints = 1500;
    if (samples.length <= maxPoints) {
        foreach (s; samples) {
            double ft = (s.msBetweenDisplayChange > 0.0 && !s.dropped)
                ? s.msBetweenDisplayChange
                : s.msBetweenPresents;
            report.timelineTimeSec ~= (s.timeSec - tStart);
            report.timelineFrameMs ~= ft;
        }
    } else {
        double bucketSize = cast(double) samples.length / cast(double) maxPoints;
        foreach (b; 0 .. maxPoints) {
            size_t lo = cast(size_t)(b * bucketSize);
            size_t hi = cast(size_t)((b + 1) * bucketSize);
            if (hi > samples.length) hi = samples.length;
            if (lo >= hi) continue;
            double maxFt = 0.0;
            double maxT = 0.0;
            foreach (k; lo .. hi) {
                double ft = (samples[k].msBetweenDisplayChange > 0.0 && !samples[k].dropped)
                    ? samples[k].msBetweenDisplayChange
                    : samples[k].msBetweenPresents;
                if (ft >= maxFt) {
                    maxFt = ft;
                    maxT = samples[k].timeSec - tStart;
                }
            }
            report.timelineTimeSec ~= maxT;
            report.timelineFrameMs ~= maxFt;
        }
    }

    return report;
}

private string[] splitCsvLine(string line) pure @safe {
    string[] result;
    bool inQuotes = false;
    size_t start = 0;
    foreach (i, char c; line) {
        if (c == '"') {
            inQuotes = !inQuotes;
        } else if (c == ',' && !inQuotes) {
            result ~= unquote(line[start .. i]);
            start = i + 1;
        }
    }
    result ~= unquote(line[start .. $]);
    return result;
}

private string unquote(string s) pure @safe {
    string t = s.strip();
    if (t.length >= 2 && t[0] == '"' && t[$ - 1] == '"') {
        return t[1 .. $ - 1];
    }
    return t;
}

private double parseDoubleOr(string s, double fallback) pure @safe {
    string t = s.strip();
    if (t.length == 0 || t == "NA" || t == "N/A") return fallback;
    try {
        return to!double(t);
    } catch (ConvException) {
        return fallback;
    }
}

unittest {
    string sampleCsv =
        "Application,TimeInSeconds,MsBetweenPresents,MsBetweenDisplayChange,Dropped,PresentMode\n" ~
        "League of Legends.exe,0.000,6.94,6.94,0,Hardware: Independent Flip\n" ~
        "League of Legends.exe,0.007,6.95,6.95,0,Hardware: Independent Flip\n" ~
        "League of Legends.exe,0.014,6.92,6.92,0,Hardware: Independent Flip\n" ~
        "League of Legends.exe,0.021,34.50,34.50,0,Composed: Flip\n" ~
        "League of Legends.exe,0.056,6.94,6.94,0,Hardware: Independent Flip\n";

    auto samples = parsePresentMonCsvText(sampleCsv);
    assert(samples.length == 5);
    auto rep = analyzePresentMonSamples(samples, "test.csv");
    assert(rep.application == "League of Legends.exe");
    assert(rep.presentModeDrops == 1);
    assert(rep.stats.hitchCount == 2); // 1 frametime spike + 1 present mode drop
    assert(rep.stats.maxMs > 34.0);
}
