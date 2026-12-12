module app;

import std.algorithm : startsWith;
import std.conv : to, ConvException;
import std.file : exists, write;
import std.format : format;
import std.stdio : writeln, writefln, stderr;
import std.string : strip, toLower;

import prohelp.intercept : intercept, interceptHelp;
import prohelp.config : InterceptConfig;
import tgc.gcobj;

import perfalyzer.core;
import perfalyzer.video;
import perfalyzer.diagnostics;

private immutable string embeddedHelpSdl = import("help.sdl");

int main(string[] args) {
    auto helpCfg = InterceptConfig.fromContent(embeddedHelpSdl, "help.sdl");

    // OpenShellOrg CLI Help (CH-n): bare invocation and ?, help, --help, -h render help.sdl via prohelp.
    if (args.length < 2) {
        intercept([args[0], "-help"], helpCfg);
        return 0;
    }
    auto helpResult = interceptHelp(args, helpCfg);
    if (helpResult.consumed) {
        return helpResult.exitCode;
    }

    string cmd = args[1].strip().toLower();
    string[] rest = args.length > 2 ? args[2 .. $] : [];

    try {
        switch (cmd) {
            case "analyze":
                return runAnalyzeCommand(rest);
            case "presentmon":
                return runPresentMonCommand(rest);
            case "diagnose":
                return runDiagnoseCommand(rest);
            case "doctor":
                return runDoctorCommand(rest);
            default:
                stderr.writefln("Unknown command '%s'. Run `perfalyzer ?` for usage.", cmd);
                return 2;
        }
    } catch (Exception e) {
        stderr.writefln("perfalyzer error: %s", e.msg);
        return 1;
    }
}

private int runAnalyzeCommand(string[] args) {
    string videoPath;
    bool asJson = false;
    bool asMarkdown = false;
    string outPath;
    VideoDetectorOptions opts;

    for (size_t i = 0; i < args.length; i++) {
        string a = args[i];
        if (a == "--json") {
            asJson = true;
        } else if (a == "--markdown" || a == "--md") {
            asMarkdown = true;
        } else if (a == "--pts-only") {
            opts.ptsOnly = true;
        } else if (a == "--out" && i + 1 < args.length) {
            outPath = args[++i];
        } else if (a == "--fps-game" && i + 1 < args.length) {
            opts.targetGameFps = parseDoubleArg(args[++i], "--fps-game");
        } else if (a == "--dup-mad" && i + 1 < args.length) {
            opts.dupMadThreshold = parseDoubleArg(args[++i], "--dup-mad");
        } else if (a == "--motion-mad" && i + 1 < args.length) {
            opts.motionMadThreshold = parseDoubleArg(args[++i], "--motion-mad");
        } else if (a == "--width" && i + 1 < args.length) {
            opts.visualWidth = cast(int) parseDoubleArg(args[++i], "--width");
        } else if (a == "--ffprobe" && i + 1 < args.length) {
            opts.ffprobePath = args[++i];
        } else if (a == "--ffmpeg" && i + 1 < args.length) {
            opts.ffmpegPath = args[++i];
        } else if (!a.startsWith("-") && videoPath.length == 0) {
            videoPath = a;
        } else {
            stderr.writefln("Unknown or incomplete option: %s", a);
            return 2;
        }
    }

    if (videoPath.length == 0) {
        stderr.writeln("Missing <video-path>. Example: perfalyzer analyze clip.mp4 --fps-game 144");
        return 2;
    }
    if (!exists(videoPath)) {
        stderr.writefln("File not found: %s", videoPath);
        return 1;
    }

    auto report = analyzeVideoFile(videoPath, opts);

    string rendered;
    if (asJson) {
        rendered = toJson(report).toPrettyString();
    } else if (asMarkdown) {
        rendered = toMarkdownReport(report);
    } else {
        rendered = formatVideoSummaryHuman(report);
    }

    if (outPath.length > 0) {
        write(outPath, rendered);
        if (!asJson) {
            writefln("Wrote report to %s", outPath);
        }
    }
    writeln(rendered);
    return 0;
}

private int runPresentMonCommand(string[] args) {
    string csvA;
    string csvB;
    bool asJson = false;

    for (size_t i = 0; i < args.length; i++) {
        string a = args[i];
        if (a == "--json") {
            asJson = true;
        } else if (a == "--compare" && i + 1 < args.length) {
            csvB = args[++i];
        } else if (!a.startsWith("-") && csvA.length == 0) {
            csvA = a;
        } else {
            stderr.writefln("Unknown or incomplete option: %s", a);
            return 2;
        }
    }

    if (csvA.length == 0) {
        stderr.writeln("Missing <csv-path>. Example: perfalyzer presentmon baseline.csv --compare with-medal.csv");
        return 2;
    }

    auto repA = analyzePresentMonFile(csvA);
    if (csvB.length > 0) {
        auto repB = analyzePresentMonFile(csvB);
        auto cmp = comparePresentMonReports(repA, repB);
        if (asJson) {
            writeln(toJson(cmp).toPrettyString());
        } else {
            writefln("PresentMon A/B Comparison");
            writefln("  Baseline : %s (avg %.1f FPS, 1%% low %.1f FPS, p99 %.2f ms, %d hitches)",
                repA.filePath, repA.stats.avgFps, repA.stats.onePercentLowFps, repA.stats.p99Ms, repA.stats.hitchCount);
            writefln("  Candidate: %s (avg %.1f FPS, 1%% low %.1f FPS, p99 %.2f ms, %d hitches)",
                repB.filePath, repB.stats.avgFps, repB.stats.onePercentLowFps, repB.stats.p99Ms, repB.stats.hitchCount);
            writefln("  Verdict  : %s", cmp.verdict);
        }
    } else {
        if (asJson) {
            writeln(toJson(repA).toPrettyString());
        } else {
            writefln("PresentMon Analysis: %s (%s)", repA.application, repA.filePath);
            writefln("  Duration : %.2fs | Samples: %d | Dropped: %d | PresentMode drops: %d",
                repA.durationSec, repA.stats.sampleCount, repA.droppedFrames, repA.presentModeDrops);
            writefln("  FPS      : Avg %.1f | 1%% low %.1f | 0.1%% low %.1f",
                repA.stats.avgFps, repA.stats.onePercentLowFps, repA.stats.pointOnePercentLowFps);
            writefln("  Frametime: Median %.2f ms | p99 %.2f ms | Max %.2f ms",
                repA.stats.medianMs, repA.stats.p99Ms, repA.stats.maxMs);
            writefln("  Verdict  : %s", repA.verdictSummary);
        }
    }
    return 0;
}

private int runDiagnoseCommand(string[] args) {
    bool asJson = false;
    foreach (a; args) {
        if (a == "--json") asJson = true;
    }

    auto rep = runSystemDiagnostics();
    if (asJson) {
        writeln(toJson(rep).toPrettyString());
        return 0;
    }

    writefln("Perfalyzer Live System Diagnostics (%s)", rep.platform);
    if (rep.displays.length > 0) {
        writeln("\nDisplays:");
        foreach (d; rep.displays) {
            writefln("  - %s: %dx%d @ %d Hz%s", d.monitorName, d.width, d.height, d.refreshHz, d.isPrimary ? " (primary)" : "");
        }
    }
    writeln("\nFindings:");
    foreach (f; rep.findings) {
        writefln("  [%s] %s", cast(string) f.severity, f.title);
        writefln("      %s", f.summary);
        writefln("      Evidence: %s", f.evidence);
        writefln("      Action  : %s", f.recommendation);
    }
    return 0;
}

private int runDoctorCommand(string[] args) {
    bool asJson = false;
    foreach (a; args) {
        if (a == "--json") asJson = true;
    }
    auto env = probeEnvironment();
    if (asJson) {
        writeln(toJson(env).toPrettyString());
        return 0;
    }
    writefln("Perfalyzer Environment Doctor (%s)", env.platform);
    writefln("  gc     : tgc (thread-local GC via Tgc_default)");
    writefln("  ffprobe: %s%s", env.ffprobeFound ? "OK  -> " ~ env.ffprobePath : "MISSING",
        env.ffprobeVersion.length > 0 ? " (" ~ env.ffprobeVersion ~ ")" : "");
    writefln("  ffmpeg : %s%s", env.ffmpegFound ? "OK  -> " ~ env.ffmpegPath : "MISSING",
        env.ffmpegVersion.length > 0 ? " (" ~ env.ffmpegVersion ~ ")" : "");
    return (env.ffprobeFound && env.ffmpegFound) ? 0 : 1;
}

private string formatVideoSummaryHuman(const ref VideoAnalysisReport r) {
    import std.array : appender;
    import std.format : formattedWrite;

    auto b = appender!string();
    b.formattedWrite("Perfalyzer Recording Analysis\n");
    b.formattedWrite("  File     : %s\n", r.metadata.filePath);
    b.formattedWrite("  Stream   : %dx%d %s @ %.2f FPS (%s, %.2fs, %d frames)\n",
        r.metadata.width, r.metadata.height, r.metadata.codec,
        r.metadata.nominalFps, r.metadata.captureRateMode, r.metadata.durationSec, r.metadata.frameCount);
    b.formattedWrite("  Verdict  : [%s] %s\n", cast(string) r.verdict, r.verdictSummary);
    b.formattedWrite("  Pacing   : Median %.2f ms | p99 %.2f ms | Max %.2f ms | 1%% low %.1f FPS\n",
        r.stats.medianMs, r.stats.p99Ms, r.stats.maxMs, r.stats.onePercentLowFps);
    b.formattedWrite("  Hitches  : %d total (game duplicates: %d, VFR/encoder gaps: %d, cadence zones: %d, motion jumps: %d)\n",
        r.stats.hitchCount, r.stats.gameDuplicateHitches, r.stats.vfrGapHitches, r.stats.cadenceZones, r.stats.motionJumpCount);
    b.formattedWrite("  Motion   : %.1f%% active motion | analyzed in %.0f ms\n", r.stats.activeMotionPercent, r.analysisElapsedMs);

    if (r.events.length > 0) {
        b.formattedWrite("\nDetected Events:\n");
        foreach (ev; r.events) {
            b.formattedWrite("  #%02d  @%6.2fs  %6.1f ms  [%-8s] %-22s  %s\n",
                ev.id, ev.startMs / 1000.0, ev.durationMs,
                cast(string) ev.severity, cast(string) ev.kind, ev.summary);
        }
    }
    if (r.captureNotes.length > 0) {
        b.formattedWrite("\nNotes:\n");
        foreach (n; r.captureNotes) {
            b.formattedWrite("  - %s\n", n);
        }
    }
    return b.data;
}

private double parseDoubleArg(string raw, string flagName) {
    try {
        return to!double(raw.strip());
    } catch (ConvException) {
        throw new Exception("Invalid numeric value for " ~ flagName ~ ": " ~ raw);
    }
}
