/// State and analysis jobs for the Perfalyzer DUI/Dew desktop GUI.
module perfalyzer_gui.model;

import core.atomic : atomicLoad, atomicStore;
import core.thread : Thread;
import std.conv : to;
import std.file : exists, write;
import std.format : format;
import std.path : baseName, extension;
import std.string : strip, toLower;

import dui : State, XYPoint;
import perfalyzer.core;
import perfalyzer.video;
import perfalyzer.diagnostics;

enum GuiPage : size_t
{
    recording = 0,
    presentMon = 1,
    diagnostics = 2,
    environment = 3,
    settings = 4,
}

/// One point of a frame-time chart: x is seconds, y is milliseconds.
alias ChartPoint = XYPoint;

final class PerfalyzerGuiModel
{
    GuiPage page = GuiPage.recording;

    // Recording analysis
    State!string videoPath = State!string("");
    State!string gameFps = State!string("144");
    private shared int videoBusyFlag;
    bool videoDone;
    string videoError;
    VideoAnalysisReport videoReport;
    ChartPoint[] videoChart;
    string videoMarkdown;

    // PresentMon
    State!string pmPathA = State!string("");
    State!string pmPathB = State!string("");
    private shared int pmBusyFlag;
    bool pmDone;
    bool pmCompared;
    string pmError;
    PresentMonReport pmA;
    PresentMonReport pmB;
    PresentMonComparison pmCmp;
    ChartPoint[] pmChartA;
    ChartPoint[] pmChartB;

    // Diagnostics
    private shared int diagBusyFlag;
    bool diagDone;
    string diagError;
    SystemDiagnosticReport diagReport;

    // Environment
    bool envDone;
    EnvironmentStatus env;

    string statusLine = "Ready. Pick a screen recording, a PresentMon CSV, or run the system diagnostics.";

    private shared int dirtyFlag;

    void markDirty() @trusted nothrow
    {
        atomicStore(dirtyFlag, 1);
    }

    bool isDirty() @trusted nothrow
    {
        return atomicLoad(dirtyFlag) != 0;
    }

    bool takeDirty() @trusted nothrow
    {
        if (atomicLoad(dirtyFlag) == 0)
            return false;
        atomicStore(dirtyFlag, 0);
        return true;
    }

    bool videoBusy() const @trusted nothrow { return atomicLoad(videoBusyFlag) != 0; }
    bool pmBusy() const @trusted nothrow { return atomicLoad(pmBusyFlag) != 0; }
    bool diagBusy() const @trusted nothrow { return atomicLoad(diagBusyFlag) != 0; }

    bool busy() const @safe nothrow
    {
        return (atomicLoad(videoBusyFlag) != 0) || (atomicLoad(pmBusyFlag) != 0) || (atomicLoad(diagBusyFlag) != 0);
    }

    double gameFpsValue() @trusted
    {
        try
            return to!double(gameFps.value.strip());
        catch (Exception)
            return 0.0;
    }

    void analyzeVideo() @trusted
    {
        const path = videoPath.value.strip();
        if ((atomicLoad(videoBusyFlag) != 0))
            return;
        if (path.length == 0 || !exists(path))
        {
            videoError = path.length == 0 ? "Choose a screen recording first." : "File not found: " ~ path;
            videoDone = false;
            statusLine = videoError;
            return;
        }
        videoBusyFlag.atomicStore(1);
        videoDone = false;
        videoError = "";
        statusLine = "Analyzing " ~ baseName(path) ~ " (ffprobe timestamps + ffmpeg visual pass)...";
        const fps = gameFpsValue();
        auto self = this;
        auto t = new Thread({
            try
            {
                VideoDetectorOptions opts;
                opts.targetGameFps = fps;
                auto rep = analyzeVideoFile(path, opts);
                ChartPoint[] chart;
                foreach (ref f; rep.frames)
                    chart ~= ChartPoint(f.ptsMs / 1000.0, f.effectiveMs > 0 ? f.effectiveMs : f.ptsDeltaMs);
                auto md = toMarkdownReport(rep);
                self.videoReport = rep;
                self.videoChart = chart;
                self.videoMarkdown = md;
                self.videoDone = true;
                self.statusLine = format("Recording analysis finished: %s, %d hitch event(s).",
                    cast(string) rep.verdict, rep.events.length);
            }
            catch (Exception e)
            {
                self.videoError = "Analysis failed: " ~ e.msg;
                self.statusLine = self.videoError;
            }
            self.videoBusyFlag.atomicStore(0);
            self.markDirty();
        });
        t.isDaemon = true;
        t.start();
    }

    void analyzePresentMon() @trusted
    {
        const a = pmPathA.value.strip();
        const b = pmPathB.value.strip();
        if ((atomicLoad(pmBusyFlag) != 0))
            return;
        if (a.length == 0 || !exists(a))
        {
            pmError = a.length == 0 ? "Choose a PresentMon CSV (baseline) first." : "File not found: " ~ a;
            statusLine = pmError;
            return;
        }
        if (b.length && !exists(b))
        {
            pmError = "Comparison file not found: " ~ b;
            statusLine = pmError;
            return;
        }
        pmBusyFlag.atomicStore(1);
        pmDone = false;
        pmError = "";
        statusLine = "Reading PresentMon capture " ~ baseName(a) ~ "...";
        auto self = this;
        auto t = new Thread({
            try
            {
                auto ra = analyzePresentMonFile(a);
                ChartPoint[] ca;
                foreach (i, v; ra.timelineFrameMs)
                    ca ~= ChartPoint(i < ra.timelineTimeSec.length ? ra.timelineTimeSec[i] : cast(double) i, v);
                self.pmA = ra;
                self.pmChartA = ca;
                self.pmCompared = false;
                self.pmChartB = null;
                if (b.length)
                {
                    auto rb = analyzePresentMonFile(b);
                    ChartPoint[] cb;
                    foreach (i, v; rb.timelineFrameMs)
                        cb ~= ChartPoint(i < rb.timelineTimeSec.length ? rb.timelineTimeSec[i] : cast(double) i, v);
                    self.pmB = rb;
                    self.pmChartB = cb;
                    self.pmCmp = comparePresentMonReports(ra, rb);
                    self.pmCompared = true;
                }
                self.pmDone = true;
                self.statusLine = self.pmCompared
                    ? "PresentMon A/B comparison finished: " ~ self.pmCmp.verdict
                    : format("PresentMon analysis finished: avg %.1f FPS, %d hitch(es).", ra.stats.avgFps, ra.stats.hitchCount);
            }
            catch (Exception e)
            {
                self.pmError = "PresentMon analysis failed: " ~ e.msg;
                self.statusLine = self.pmError;
            }
            self.pmBusyFlag.atomicStore(0);
            self.markDirty();
        });
        t.isDaemon = true;
        t.start();
    }

    void runDiagnostics() @trusted
    {
        if ((atomicLoad(diagBusyFlag) != 0))
            return;
        diagBusyFlag.atomicStore(1);
        diagError = "";
        statusLine = "Running Vanguard-safe user-mode diagnostics...";
        auto self = this;
        auto t = new Thread({
            try
            {
                self.diagReport = runSystemDiagnostics();
                self.diagDone = true;
                self.statusLine = format("Diagnostics finished: %d finding(s).", self.diagReport.findings.length);
            }
            catch (Exception e)
            {
                self.diagError = "Diagnostics failed: " ~ e.msg;
                self.statusLine = self.diagError;
            }
            self.diagBusyFlag.atomicStore(0);
            self.markDirty();
        });
        t.isDaemon = true;
        t.start();
    }

    void probeEnv() @trusted
    {
        try
        {
            env = probeEnvironment();
        }
        catch (Exception e)
        {
            env = EnvironmentStatus.init;
        }
        envDone = true;
    }

    /// Save the recording report as Markdown next to a chosen path.
    bool saveVideoMarkdown(string path) @trusted
    {
        if (!videoDone || path.length == 0)
            return false;
        try
        {
            write(path, videoMarkdown);
            statusLine = "Saved report to " ~ path;
            return true;
        }
        catch (Exception e)
        {
            statusLine = "Could not save report: " ~ e.msg;
            return false;
        }
    }
}

/// Classify a dropped/opened file by extension.
bool isCsvPath(string p) @safe
{
    return p.extension.toLower() == ".csv";
}
