/// Declarative DUI + Dew UI for the Perfalyzer desktop GUI.
module perfalyzer_gui.ui;

import std.algorithm : max, min;
import std.conv : to;
import std.format : format;
import std.math : isFinite;
import std.path : baseName;

import dew;
import dew.layout;
import dew.units : JustifyContent;
import dui;

import perfalyzer.core;
import perfalyzer.diagnostics;
import perfalyzer_gui.model;

enum string GUI_VERSION = "0.2.0";

struct ChartSlot
{
    NodeId node;
    const(ChartPoint)[] series;
    const(ChartPoint)[] seriesB;
    const(HitchEvent)[] events;
    string emptyText;
}

struct PerfalyzerGuiSession
{
    PerfalyzerGuiModel model = new PerfalyzerGuiModel();
    State!int tick = State!int(0);
    State!float diagScroll = State!float(0);
    State!float eventScroll = State!float(0);
    ChartSlot chart;
    void* hwnd; /// native window handle for dialogs (Windows)

    void delegate() @safe onBrowseVideo;
    void delegate() @safe onBrowsePmA;
    void delegate() @safe onBrowsePmB;
    void delegate() @safe onSaveReport;

    void bump() @safe
    {
        tick = tick.value + 1;
    }
}

void bindPerfalyzerStates(ref DuiApp app, ref PerfalyzerGuiSession s) @trusted
{
    app.bind(s.tick);
    app.bind(s.model.videoPath);
    app.bind(s.model.gameFps);
    app.bind(s.model.pmPathA);
    app.bind(s.model.pmPathB);
    app.bind(s.diagScroll);
    app.bind(s.eventScroll);
}

private string trunc(string t, size_t n) @safe
{
    if (t.length <= n || n < 4)
        return t;
    return t[0 .. n - 1] ~ "\u2026";
}

private string f1(double v) @safe
{
    return isFinite(v) ? format("%.1f", v) : "-";
}

private string f2(double v) @safe
{
    return isFinite(v) ? format("%.2f", v) : "-";
}

private string verdictLabel(Verdict v) @safe
{
    final switch (v)
    {
    case Verdict.smooth: return "Smooth";
    case Verdict.minorHitches: return "Minor hitches";
    case Verdict.stutterDetected: return "Stutter detected";
    case Verdict.severeStutter: return "Severe stutter";
    }
}

private ColorRgba verdictColor(Verdict v) @safe nothrow @nogc
{
    final switch (v)
    {
    case Verdict.smooth: return ColorRgba.rgb(34, 197, 94);
    case Verdict.minorHitches: return ColorRgba.rgb(234, 179, 8);
    case Verdict.stutterDetected: return ColorRgba.rgb(249, 115, 22);
    case Verdict.severeStutter: return ColorRgba.rgb(239, 68, 68);
    }
}

private ColorRgba severityColor(Severity v) @safe nothrow @nogc
{
    final switch (v)
    {
    case Severity.minor: return ColorRgba.rgb(234, 179, 8);
    case Severity.moderate: return ColorRgba.rgb(249, 115, 22);
    case Severity.severe: return ColorRgba.rgb(239, 68, 68);
    }
}

private ColorRgba findingColor(FindingSeverity v) @safe nothrow @nogc
{
    final switch (v)
    {
    case FindingSeverity.ok: return ColorRgba.rgb(34, 197, 94);
    case FindingSeverity.info: return ColorRgba.rgb(96, 165, 250);
    case FindingSeverity.warning: return ColorRgba.rgb(234, 179, 8);
    case FindingSeverity.suspect: return ColorRgba.rgb(239, 68, 68);
    }
}

private Widget navButton(string label, bool active, void delegate() @safe cb) @trusted
{
    return StyledButton(label, active ? ButtonVariant.accent : ButtonVariant.plain, cb)
        .width(Length.percent(100)).height(34);
}

private Widget statCard(string label, string value, string detail = null) @safe
{
    return MetricStatCard(label, value, detail).flexGrow(1).minWidth(0).clipContent(true);
}

Widget buildPerfalyzerRoot(ref PerfalyzerGuiSession s) @trusted
{
    s.chart = ChartSlot.init;
    auto sp = &s;
    auto m = s.model;

    Widget[] nav = [
        Label("PERFALYZER", LabelStyle.title3).height(26),
        Label("Frame-timing & display diagnostics", LabelStyle.caption).height(16),
        Spacer().height(10),
    ];
    static immutable string[4] labels = ["Recording analysis", "PresentMon A/B", "System diagnostics", "Environment"];
    foreach (i, lab; labels)
    {
        const idx = cast(GuiPage) i;
        nav ~= navButton(lab, m.page == idx, () @trusted {
            sp.model.page = idx;
            if (idx == GuiPage.environment && !sp.model.envDone)
                sp.model.probeEnv();
            sp.bump();
        });
    }
    nav ~= Spacer();
    nav ~= Label("D + DUI / Dew + tgc", LabelStyle.caption).height(16);
    nav ~= Label("v" ~ GUI_VERSION, LabelStyle.caption).height(16);

    auto sidebar = hintSurface(
        VStack(nav).spacing(6).justifyContent(JustifyContent.Start).padding(14).width(220).height(Length.percent(100)).alignItems(AlignItems.Stretch),
        SurfaceRole.muted);

    Widget page;
    final switch (m.page)
    {
    case GuiPage.recording: page = buildRecordingPage(s); break;
    case GuiPage.presentMon: page = buildPresentMonPage(s); break;
    case GuiPage.diagnostics: page = buildDiagnosticsPage(s); break;
    case GuiPage.environment: page = buildEnvironmentPage(s); break;
    }

    auto status = hintSurface(
        HStack(
            Label(trunc(m.statusLine, 150), LabelStyle.caption).height(16),
            Spacer(),
            Label(m.busy() ? "Working\u2026" : "Idle", LabelStyle.caption).height(16)
        ).padding(6).width(Length.percent(100)).height(28).alignItems(AlignItems.Center),
        SurfaceRole.muted);

    auto right = VStack(page, status).width(Length.percent(100)).height(Length.percent(100))
        .alignItems(AlignItems.Stretch).flexGrow(1);

    return hintSurface(
        HStack(sidebar, right).width(Length.percent(100)).height(Length.percent(100)).alignItems(AlignItems.Stretch),
        SurfaceRole.window);
}

private Widget chartWell(ref PerfalyzerGuiSession s, const(ChartPoint)[] a, const(ChartPoint)[] b,
    const(HitchEvent)[] events, string emptyText, float h = 190) @trusted
{
    auto well = Container().width(Length.percent(100)).height(h);
    s.chart.node = well.id;
    s.chart.series = a;
    s.chart.seriesB = b;
    s.chart.events = events;
    s.chart.emptyText = emptyText;
    return hintSurface(well, SurfaceRole.card, true, 8f).clipContent(true);
}

private Widget buildRecordingPage(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    auto m = s.model;
    Widget[] rows = [
        PageHeader("Recording analysis", "Find human-visible hitches in a screen recording: timestamp gaps, motion-gated duplicate frames, and cadence zones."),
        HStack(
            Container(FieldBox(m.videoPath, "Path to a screen recording (.mp4, .mkv, .mov) or drop a file on the window", 34,
                () @trusted { sp.model.analyzeVideo(); sp.bump(); })).flexGrow(1).minWidth(0),
        ).spacing(8).width(Length.percent(100)).height(36).alignItems(AlignItems.Center),
        HStack(
            StyledButton("Browse\u2026", ButtonVariant.bordered, () @trusted {
                if (sp.onBrowseVideo !is null) sp.onBrowseVideo();
            }).width(100).height(34),
            Label("Game FPS", LabelStyle.secondary).height(20),
            FieldBox(m.gameFps, "144", 34).width(64),
            StyledButton(m.videoBusy ? "Analyzing\u2026" : "Analyze", ButtonVariant.accent, () @trusted {
                sp.model.analyzeVideo();
                sp.bump();
            }, m.videoBusy).width(110).height(34),
            StyledButton("Save report\u2026", ButtonVariant.bordered, () @trusted {
                if (sp.onSaveReport !is null) sp.onSaveReport();
            }, !m.videoDone).width(120).height(34),
        ).spacing(8).width(Length.percent(100)).height(36).alignItems(AlignItems.Center),
    ];

    if (m.videoError.length)
        rows ~= Label(m.videoError, LabelStyle.body).height(20);

    if (m.videoDone)
    {
        auto r = m.videoReport;
        rows ~= HStack(
            statCard("Verdict", verdictLabel(r.verdict), trunc(r.verdictSummary, 48)),
            statCard("Stream", format("%dx%d @ %s fps", r.metadata.width, r.metadata.height, f1(r.metadata.nominalFps)),
                format("%s, %s, %.1fs, %d frames", r.metadata.codec, r.metadata.captureRateMode, r.metadata.durationSec, r.metadata.frameCount)),
            statCard("Median frame", f2(r.stats.medianMs) ~ " ms", "p99 " ~ f2(r.stats.p99Ms) ~ " ms, max " ~ f2(r.stats.maxMs) ~ " ms"),
            statCard("1% low", f1(r.stats.onePercentLowFps) ~ " FPS", "0.1% low " ~ f1(r.stats.pointOnePercentLowFps) ~ " FPS"),
            statCard("Hitches", to!string(r.events.length),
                format("%d duplicates, %d VFR gaps, %d cadence", r.stats.gameDuplicateHitches, r.stats.vfrGapHitches, r.stats.cadenceZones)),
        ).spacing(10).width(Length.percent(100)).alignItems(AlignItems.Stretch);
    }

    rows ~= chartWell(s, m.videoDone ? m.videoChart : null, null,
        m.videoDone ? m.videoReport.events : null,
        m.videoBusy ? "Analyzing recording\u2026" : "Frame-time timeline appears here after analysis");

    Widget[] evRows = [Label("DETECTED EVENTS", LabelStyle.caption).height(16)];
    if (m.videoDone && m.videoReport.events.length == 0)
        evRows ~= Label("No hitch events detected.", LabelStyle.secondary).height(20);
    if (m.videoDone)
    {
        foreach (ev; m.videoReport.events)
        {
            evRows ~= HStack(
                Label(format("#%02d", ev.id), LabelStyle.secondary).width(40).height(18),
                Label(format("@ %.2fs", ev.startMs / 1000.0), LabelStyle.body).width(90).height(18),
                Label(format("%.1f ms", ev.durationMs), LabelStyle.body).width(80).height(18),
                Label(cast(string) ev.severity, LabelStyle.body).width(80).height(18),
                Label(cast(string) ev.kind, LabelStyle.secondary).width(190).height(18),
                Label(trunc(ev.summary, 90), LabelStyle.secondary).flexGrow(1).height(18),
            ).spacing(6).width(Length.percent(100)).height(22).alignItems(AlignItems.Center);
        }
        foreach (n; m.videoReport.captureNotes)
            evRows ~= Label("Note: " ~ n, LabelStyle.caption).height(16);
    }
    else if (!m.videoBusy)
        evRows ~= Label("Nothing analyzed yet.", LabelStyle.secondary).height(20);

    rows ~= ScrollPanel(s.eventScroll, 160,
        hintSurface(VStack(evRows).spacing(4).padding(12).width(Length.percent(100)).alignItems(AlignItems.Stretch),
            SurfaceRole.card, true, 8f))
        .width(Length.percent(100)).flexGrow(1);

    return VStack(rows).spacing(12).padding(16).width(Length.percent(100)).flexGrow(1).alignItems(AlignItems.Stretch);
}

private Widget pmSummaryCard(string title, const ref PresentMonReport r) @trusted
{
    Widget[] kids = [
        Label(title, LabelStyle.caption).height(16),
        Label(trunc(baseName(r.filePath), 40) ~ (r.application.length ? "  (" ~ r.application ~ ")" : ""), LabelStyle.headline).height(22),
        KeyValueRow("Average FPS", f1(r.stats.avgFps)),
        KeyValueRow("1% low FPS", f1(r.stats.onePercentLowFps)),
        KeyValueRow("Median / p99 frame", f2(r.stats.medianMs) ~ " / " ~ f2(r.stats.p99Ms) ~ " ms"),
        KeyValueRow("Hitches", to!string(r.stats.hitchCount)),
        KeyValueRow("Dropped frames", to!string(r.droppedFrames)),
        KeyValueRow("Present-mode drops", to!string(r.presentModeDrops)),
        Label(trunc(r.verdictSummary, 80), LabelStyle.secondary).height(18),
    ];
    return hintSurface(VStack(kids).spacing(4).padding(12).flexGrow(1).alignItems(AlignItems.Stretch),
        SurfaceRole.card, true, 8f).clipContent(true);
}

private Widget buildPresentMonPage(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    auto m = s.model;
    Widget[] rows = [
        PageHeader("PresentMon A/B comparison", "Sub-millisecond frametime percentiles from PresentMon CSVs, with present-mode transition detection."),
        HStack(
            Label("Baseline (A)", LabelStyle.secondary).width(90).height(20),
            Container(FieldBox(m.pmPathA, "PresentMon CSV", 34, () @trusted { sp.model.analyzePresentMon(); sp.bump(); })).flexGrow(1).minWidth(0)
        ).spacing(8).width(Length.percent(100)).height(36).alignItems(AlignItems.Center),
        HStack(
            Label("Compare (B)", LabelStyle.secondary).width(90).height(20),
            Container(FieldBox(m.pmPathB, "Optional second CSV, e.g. with overlay on", 34,
                () @trusted { sp.model.analyzePresentMon(); sp.bump(); })).flexGrow(1).minWidth(0)
        ).spacing(8).width(Length.percent(100)).height(36).alignItems(AlignItems.Center),
        HStack(
            StyledButton("Browse A\u2026", ButtonVariant.bordered, () @trusted {
                if (sp.onBrowsePmA !is null) sp.onBrowsePmA();
            }).width(100).height(34),
            StyledButton("Browse B\u2026", ButtonVariant.bordered, () @trusted {
                if (sp.onBrowsePmB !is null) sp.onBrowsePmB();
            }).width(100).height(34),
            StyledButton(m.pmBusy ? "Reading\u2026" : "Analyze", ButtonVariant.accent, () @trusted {
                sp.model.analyzePresentMon();
                sp.bump();
            }, m.pmBusy).width(110).height(34),
        ).spacing(8).width(Length.percent(100)).height(36).alignItems(AlignItems.Center),
    ];
    if (m.pmError.length)
        rows ~= Label(m.pmError, LabelStyle.body).height(20);

    if (m.pmDone)
    {
        Widget[] cards = [pmSummaryCard("BASELINE (A)", m.pmA)];
        if (m.pmCompared)
        {
            cards ~= pmSummaryCard("CANDIDATE (B)", m.pmB);
            Widget[] cmp = [
                Label("COMPARISON", LabelStyle.caption).height(16),
                KeyValueRow("Avg FPS delta", format("%+.1f", m.pmCmp.avgFpsDelta)),
                KeyValueRow("1% low delta", format("%+.1f", m.pmCmp.onePercentLowDelta)),
                KeyValueRow("p99 delta", format("%+.2f ms", m.pmCmp.p99MsDelta)),
                KeyValueRow("Hitch delta", format("%+d", m.pmCmp.hitchCountDelta)),
                Label(m.pmCmp.verdict, LabelStyle.headline).height(22),
            ];
            cards ~= hintSurface(VStack(cmp).spacing(4).padding(12).flexGrow(1).alignItems(AlignItems.Stretch),
                SurfaceRole.card, true, 8f).clipContent(true);
        }
        rows ~= HStack(cards).spacing(10).width(Length.percent(100)).alignItems(AlignItems.Stretch);
    }

    rows ~= chartWell(s, m.pmDone ? m.pmChartA : null, m.pmDone && m.pmCompared ? m.pmChartB : null,
        m.pmDone ? m.pmA.events : null,
        m.pmBusy ? "Reading PresentMon CSV\u2026" : "Frametime timeline appears here after analysis", 240);
    rows ~= Spacer();
    return VStack(rows).spacing(12).padding(16).width(Length.percent(100)).flexGrow(1).alignItems(AlignItems.Stretch);
}

private Widget buildDiagnosticsPage(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    auto m = s.model;
    Widget[] rows = [
        HStack(
            PageHeader("System diagnostics", "Vanguard-safe user-mode checks: capture/overlay pipelines, Game DVR, DWM MPO, refresh/VRR, storage filters, WHEA errors."),
            Spacer(),
            StyledButton(m.diagBusy ? "Scanning\u2026" : "Run diagnostics", ButtonVariant.accent, () @trusted {
                sp.model.runDiagnostics();
                sp.bump();
            }, m.diagBusy).width(150).height(34),
        ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Center),
    ];
    if (m.diagError.length)
        rows ~= Label(m.diagError, LabelStyle.body).height(20);

    Widget[] items;
    if (m.diagDone)
    {
        auto rep = m.diagReport;
        if (rep.displays.length)
        {
            Widget[] chips;
            foreach (d; rep.displays)
                chips ~= hintSurface(Label(format("%s: %dx%d @ %d Hz%s", d.monitorName.length ? d.monitorName : d.deviceName,
                    d.width, d.height, d.refreshHz, d.isPrimary ? " (primary)" : ""), LabelStyle.secondary)
                    .padding(8).height(32), SurfaceRole.card, true, 8f).clipContent(true);
            items ~= HStack(chips).spacing(8).width(Length.percent(100));
        }
        foreach (f; rep.findings)
        {
            Widget[] kids = [
                HStack(
                    Label(cast(string) f.severity, LabelStyle.caption).width(64).height(18),
                    Label(f.title, LabelStyle.headline).flexGrow(1).height(20),
                    Label(cast(string) f.category, LabelStyle.caption).height(18),
                ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Center),
                Label(f.summary, LabelStyle.body).width(Length.percent(100)).height(20),
            ];
            if (f.evidence.length)
                kids ~= Label("Evidence: " ~ f.evidence, LabelStyle.secondary).width(Length.percent(100)).height(18);
            if (f.recommendation.length)
                kids ~= Label("Action: " ~ f.recommendation, LabelStyle.secondary).width(Length.percent(100)).height(18);
            items ~= hintSurface(VStack(kids).spacing(3).padding(12).width(Length.percent(100)).alignItems(AlignItems.Stretch),
                SurfaceRole.card, true, 8f).clipContent(true);
        }
    }
    else
        items ~= Label(m.diagBusy ? "Scanning\u2026" : "Press Run diagnostics to scan this machine.", LabelStyle.secondary).height(20);

    rows ~= ScrollPanel(s.diagScroll, 600,
        VStack(items).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Stretch))
        .width(Length.percent(100)).flexGrow(1);
    return VStack(rows).spacing(12).padding(16).width(Length.percent(100)).flexGrow(1).alignItems(AlignItems.Stretch);
}

private Widget envRow(string key, string value) @safe
{
    return HStack(
        Label(key, LabelStyle.headline).width(150).height(20),
        Label(value.length ? value : "—", LabelStyle.body).wrap(true).flexGrow(1).minWidth(0)
    ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Start);
}

private Widget buildEnvironmentPage(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    auto m = s.model;
    if (!m.envDone)
        m.probeEnv();
    auto e = m.env;
    Widget[] rows = [
        HStack(
            PageHeader("Environment", "Tools the recording analyzer needs, and where this GUI is installed."),
            Spacer(),
            StyledButton("Recheck", ButtonVariant.bordered, () @trusted {
                sp.model.probeEnv();
                sp.bump();
            }).width(100).height(34),
        ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Center),
    ];
    Widget[] kids = [
        envRow("ffprobe", e.ffprobeFound ? "OK  " ~ e.ffprobePath ~ (e.ffprobeVersion.length ? "  (" ~ e.ffprobeVersion ~ ")" : "") : "MISSING"),
        envRow("ffmpeg", e.ffmpegFound ? "OK  " ~ e.ffmpegPath ~ (e.ffmpegVersion.length ? "  (" ~ e.ffmpegVersion ~ ")" : "") : "MISSING"),
        envRow("Platform", e.platform),
        envRow("Garbage collector", "tgc (thread-local, Tgc_default)"),
        envRow("GUI toolkit", "DUI / Dew (native, Vello GPU backend)"),
    ];
    rows ~= hintSurface(VStack(kids).spacing(6).padding(14).width(Length.percent(100)).alignItems(AlignItems.Stretch),
        SurfaceRole.card, true, 8f).clipContent(true);
    rows ~= Spacer();
    return VStack(rows).spacing(12).padding(16).width(Length.percent(100)).flexGrow(1).alignItems(AlignItems.Stretch);
}

void renderPerfalyzerFrame(ref DuiApp app, ref PerfalyzerGuiSession s) @trusted
{
    if (app.needsRebuild)
        app.rebuild();
    if (app.dew.scaleSource !is null)
        app.dew.contentScale = app.dew.scaleSource.contentScale();

    layoutTree(app.dew.ui.store, app.dew.root, app.dew.width, app.dew.height);
    app.dew.list.clear();

    auto interaction = PaintInteractionState(app.dew.focused, app.hoveredNode, app.pressedNode);
    paintThemedTree(app.dew.ui.store, app.dew.root, app.dew.list, app.theme.current, app.paintHints, interaction);
    paintChart(app, s);

    app.dew.list.applyContentScale(app.dew.contentScale);
    if (app.dew.backend !is null)
        app.dew.backend.present(app.dew.list, cast(uint) app.dew.physicalWidth, cast(uint) app.dew.physicalHeight);
}

private void paintChart(ref DuiApp app, ref PerfalyzerGuiSession s) @trusted
{
    if (!s.chart.node.valid)
        return;
    ref Node n = app.dew.ui.store[s.chart.node];
    auto list = &app.dew.list;
    const float padL = 44, padR = 12, padT = 12, padB = 22;
    const float x0 = n.x + padL, y0 = n.y + padT;
    const float w = n.w - padL - padR, h = n.h - padT - padB;
    if (w <= 10 || h <= 10)
        return;

    const dark = app.theme.mode == ThemeMode.dark;
    const axis = dark ? ColorRgba.rgb(90, 100, 116) : ColorRgba.rgb(160, 168, 180);
    const text = dark ? ColorRgba.rgb(170, 180, 194) : ColorRgba.rgb(80, 88, 100);
    const lineA = ColorRgba.rgb(56, 189, 248);
    const lineB = ColorRgba.rgb(244, 114, 182);

    if (s.chart.series.length < 2 && s.chart.seriesB.length < 2)
    {
        list.textRun(n.x + n.w / 2 - s.chart.emptyText.length * 3.2f, n.y + n.h / 2, 13, false, s.chart.emptyText, text);
        return;
    }

    double tMax = 0, msMax = 0;
    foreach (p; s.chart.series)
    {
        if (isFinite(p.tSec)) tMax = max(tMax, p.tSec);
        if (isFinite(p.ms)) msMax = max(msMax, p.ms);
    }
    foreach (p; s.chart.seriesB)
    {
        if (isFinite(p.tSec)) tMax = max(tMax, p.tSec);
        if (isFinite(p.ms)) msMax = max(msMax, p.ms);
    }
    if (tMax <= 0) tMax = 1;
    // Cap the vertical scale at the 99.5th visual max so one huge spike doesn't flatten the chart.
    double scale = msMax;
    if (scale <= 0) scale = 1;
    double nice = 16.7;
    while (nice < scale) nice *= 2;

    list.clipPush(n.x, n.y, n.w, n.h);
    foreach (i; 0 .. 5)
    {
        const frac = i / 4.0f;
        const y = y0 + h - h * frac;
        list.line(x0, y, x0 + w, y, 1, axis);
        list.textRun(n.x + 4, y + 4, 10, false, format("%.0f", nice * frac), text);
    }
    list.textRun(n.x + 4, n.y + n.h - 6, 10, false, "ms", text);
    list.textRun(x0, n.y + n.h - 6, 10, false, "0s", text);
    list.textRun(x0 + w - 40, n.y + n.h - 6, 10, false, format("%.1fs", tMax), text);

    // Hitch markers
    foreach (ev; s.chart.events)
    {
        const fx = cast(float) ((ev.startMs / 1000.0) / tMax);
        const x = x0 + fx * w;
        auto c = severityColor(ev.severity);
        list.fillRect(x - 1, y0, 2, h, ColorRgba.rgba(c.r, c.g, c.b, 120));
    }

    void plot(const(ChartPoint)[] pts, ColorRgba c)
    {
        if (pts.length < 2)
            return;
        const size_t maxSeg = cast(size_t) max(1.0f, w * 2);
        const size_t step = pts.length > maxSeg ? pts.length / maxSeg : 1;
        float px = 0, py = 0;
        bool have = false;
        for (size_t i = 0; i < pts.length; i += step)
        {
            // Peak within the bucket keeps spikes visible when downsampling.
            double peak = pts[i].ms;
            for (size_t j = i; j < min(pts.length, i + step); j++)
                if (isFinite(pts[j].ms) && pts[j].ms > peak)
                    peak = pts[j].ms;
            if (!isFinite(peak) || !isFinite(pts[i].tSec))
                continue;
            const x = x0 + cast(float) (pts[i].tSec / tMax) * w;
            const y = y0 + h - cast(float) min(1.0, peak / nice) * h;
            if (have)
                list.line(px, py, x, y, 1.4f, c);
            px = x;
            py = y;
            have = true;
        }
    }
    plot(s.chart.series, lineA);
    plot(s.chart.seriesB, lineB);
    if (s.chart.seriesB.length)
    {
        list.textRun(x0 + w - 150, y0 + 12, 11, false, "A baseline", lineA);
        list.textRun(x0 + w - 80, y0 + 12, 11, false, "B candidate", lineB);
    }
    list.clipPop();
}
