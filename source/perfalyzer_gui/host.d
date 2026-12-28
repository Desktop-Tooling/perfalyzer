/// Headless (CI/smoke/screenshot) and GPU windowed (GLFW + Vello) host for the Perfalyzer GUI.
module perfalyzer_gui.host;

import core.thread : Thread;
import core.time : msecs;
import std.file : exists, mkdirRecurse, thisExePath, write;
import std.path : buildPath, dirName;
import std.stdio : stderr, writeln;

import app_essentials : AppEssentials, BuildInfo, openPathExternal;
import dew;
import dui;
import dui.window.file_dialog : FileDialogFilter, openFileDialog, saveFileDialog;
import dui.window.icon_apply : applyWindowIconFromResource;

import perfalyzer_gui.config;
import perfalyzer_gui.model;
import perfalyzer_gui.ui;

version (Windows)
{
    import core.sys.windows.windows;
}

private static immutable FileDialogFilter[] videoFilters = [
    FileDialogFilter("Video recordings", "*.mp4;*.mkv;*.mov;*.avi;*.webm;*.ts"),
    FileDialogFilter("All files", "*.*"),
];

private static immutable FileDialogFilter[] csvFilters = [
    FileDialogFilter("PresentMon CSV", "*.csv"),
    FileDialogFilter("All files", "*.*"),
];

private static immutable FileDialogFilter[] mdFilters = [
    FileDialogFilter("Markdown report", "*.md"),
    FileDialogFilter("All files", "*.*"),
];

private bool resolveDarkMode(string themePref, string themeOverride) @trusted
{
    if (themeOverride == "light")
        return false;
    if (themeOverride == "dark")
        return true;
    if (themePref == "light")
        return false;
    if (themePref == "system")
        return systemPrefersDark();
    return true;
}

private AppEssentials createAppEssentials(in PerfalyzerConfig cfg) @trusted
{
    BuildInfo bi;
    bi.appId = "perfalyzer";
    bi.appName = "Perfalyzer";
    bi.appVersion = GUI_VERSION;
    bi.buildId = GUI_VERSION;
    bi.toolkit = "D + DUI/Dew (Vello GPU)";
    bi.repoSlug = "Desktop-Tooling/perfalyzer";
    bi.wingetId = "DesktopTooling.Perfalyzer";
    bi.homepageUrl = "https://github.com/Desktop-Tooling/perfalyzer";
    bi.issuesUrl = "https://github.com/Desktop-Tooling/perfalyzer/issues";
    bi.logsDir = defaultPerfalyzerLogsDir();
    bi.configDir = defaultPerfalyzerDataDir();
    bi.dataDir = defaultPerfalyzerDataDir();
    auto ae = new AppEssentials(bi, cfg.verboseLogging);
    ae.setAutoCheck(cfg.autoCheckUpdates);
    return ae;
}

private void wireEssentials(ref PerfalyzerGuiSession s, AppEssentials ae, ref DuiApp* appPtrRef) @trusted
{
    auto sp = &s;
    auto aep = ae;

    s.updatesModelProvider = () @trusted {
        auto snap = aep.snapshot();
        UpdatesDiagnosticsModel m;
        m.appName = snap.appName;
        m.currentVersion = snap.currentVersion;
        m.buildId = snap.buildId;
        m.installChannel = snap.installChannel;
        m.updatePolicy = snap.updatePolicy;
        m.updateStatus = snap.updateStatus;
        m.statusMessage = snap.statusMessage;
        m.latestVersion = snap.latestVersion;
        m.managedCommand = snap.managedCommand;
        m.releaseNotesUrl = snap.releaseNotesUrl;
        m.canApply = snap.canApply;
        m.busy = snap.busy;
        m.osVersion = snap.osVersion;
        m.toolkit = snap.toolkit;
        m.daemonStatus = snap.daemonStatus;
        m.configDir = snap.configDir;
        m.dataDir = snap.dataDir;
        m.executablePath = snap.executablePath;
        m.logFilePath = snap.logFilePath;
        m.logsDir = snap.logsDir;
        return m;
    };

    s.onCheckForUpdates = () @trusted {
        sp.model.statusLine = "Checking for Perfalyzer updates\u2026";
        auto t = new Thread({
            auto snap = aep.checkForUpdates();
            sp.model.statusLine = snap.statusMessage;
            sp.model.markDirty();
        });
        t.isDaemon = true;
        t.start();
    };

    s.onInstallUpdate = () @trusted {
        sp.model.statusLine = "Downloading and verifying update\u2026";
        auto t = new Thread({
            auto snap = aep.installUpdate();
            sp.model.statusLine = snap.statusMessage;
            sp.model.markDirty();
        });
        t.isDaemon = true;
        t.start();
    };

    s.onCopyDebugInfo = () @trusted {
        const ok = aep.copyDebugInfo();
        sp.model.statusLine = ok ? "Copied redacted debug info to clipboard." : "Could not copy debug info to clipboard.";
        sp.bump();
    };

    s.onExportDebugDump = () @trusted {
        auto dest = saveFileDialog(sp.hwnd, "Export redacted debug dump",
            "perfalyzer-debug-dump.md", mdFilters, "md");
        if (!dest.length)
            return;
        try
        {
            auto written = aep.exportDebugDumpFile(dest);
            sp.model.statusLine = "Exported debug dump to " ~ written;
        }
        catch (Exception e)
        {
            sp.model.statusLine = "Debug dump export failed: " ~ e.msg;
        }
        sp.bump();
    };

    s.onOpenLogFile = () @trusted {
        if (!aep.openLogFile())
            sp.model.statusLine = "Log file is not available yet: " ~ aep.logger.logFilePath;
        sp.bump();
    };

    s.onOpenLogsFolder = () @trusted {
        if (!aep.openLogsFolder())
            sp.model.statusLine = "Could not open logs folder: " ~ aep.logsDir;
        sp.bump();
    };

    s.onOpenUrl = (string url) @trusted {
        if (!url.length)
            return;
        if (!openPathExternal(url))
            sp.model.statusLine = "Could not open URL: " ~ url;
        sp.bump();
    };

    s.onAutoCheckChanged = (bool enabled) @trusted {
        aep.setAutoCheck(enabled);
    };

    s.onVerboseLoggingChanged = (bool enabled) @trusted {
        aep.setVerboseLogging(enabled);
    };

    s.onThemePrefChanged = (string pref) @trusted {
        const dark = resolveDarkMode(pref, "");
        sp.resolvedDarkMode = dark;
        if (appPtrRef !is null)
        {
            appPtrRef.theme.setMode(dark ? ThemeMode.dark : ThemeMode.light);
            appPtrRef.requestRebuild();
        }
    };
}

void wireDialogs(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    s.onBrowseVideo = () @trusted {
        auto p = openFileDialog(sp.hwnd, "Choose a screen recording", videoFilters);
        if (p.length)
        {
            sp.model.videoPath = p;
            sp.model.analyzeVideo();
        }
        sp.bump();
    };
    s.onBrowsePmA = () @trusted {
        auto p = openFileDialog(sp.hwnd, "Choose the baseline PresentMon CSV", csvFilters);
        if (p.length)
            sp.model.pmPathA = p;
        sp.bump();
    };
    s.onBrowsePmB = () @trusted {
        auto p = openFileDialog(sp.hwnd, "Choose the comparison PresentMon CSV", csvFilters);
        if (p.length)
            sp.model.pmPathB = p;
        sp.bump();
    };
    s.onSaveReport = () @trusted {
        if (!sp.model.videoDone)
            return;
        auto p = saveFileDialog(sp.hwnd, "Save recording analysis report",
            "perfalyzer-report.md", mdFilters, "md");
        if (p.length)
            sp.model.saveVideoMarkdown(p);
        sp.bump();
    };
}

/// Apply a file given on the command line or dropped on the window.
void openInputPath(ref PerfalyzerGuiSession s, string path) @trusted
{
    if (path.length == 0 || !exists(path))
        return;
    if (isCsvPath(path))
    {
        s.model.page = GuiPage.presentMon;
        if (s.model.pmPathA.value.length == 0)
            s.model.pmPathA = path;
        else
            s.model.pmPathB = path;
        s.model.analyzePresentMon();
    }
    else
    {
        s.model.page = GuiPage.recording;
        s.model.videoPath = path;
        s.model.analyzeVideo();
    }
    s.bump();
}

void waitForJobs(ref PerfalyzerGuiSession s, int timeoutMs = 600_000) @trusted
{
    int waited = 0;
    while (s.model.busy() && waited < timeoutMs)
    {
        Thread.sleep(50.msecs);
        waited += 50;
    }
}

/// Render one page with the software backend and write a PNG. Used by CI and docs screenshots.
int runHeadless(string screenshotPath, GuiPage page, string input, string pmB, bool runDiag,
    string themeOverride = "", string settingsCategory = "") @trusted
{
    auto cfg = loadPerfalyzerConfig();
    const darkTheme = resolveDarkMode(cfg.theme, themeOverride);
    auto ae = createAppEssentials(cfg);

    PerfalyzerGuiSession s;
    s.initFromConfig(cfg, darkTheme);
    if (settingsCategory.length)
        s.settingsState.selectCategory(settingsCategory);
    s.model.page = page;
    wireDialogs(s);

    enum uint W = 1280;
    enum uint H = 820;
    auto backend = new SoftwareBackend(W, H);
    DuiApp app;
    DuiApp* appPtr = &app;
    wireEssentials(s, ae, appPtr);

    if (input.length)
        openInputPath(s, input);
    if (pmB.length)
    {
        s.model.pmPathB = pmB;
        s.model.analyzePresentMon();
    }
    if (runDiag || page == GuiPage.diagnostics)
        s.model.runDiagnostics();
    if (page == GuiPage.environment)
        s.model.probeEnv();
    waitForJobs(s);

    app.theme.reset(darkTheme ? ThemeMode.dark : ThemeMode.light);
    bindPerfalyzerStates(app, s);
    app.init((ref UiBuilder ui) { return buildPerfalyzerRoot(s); }, backend);
    app.theme.reset(darkTheme ? ThemeMode.dark : ThemeMode.light);
    app.dew.resize(W, H);
    renderPerfalyzerFrame(app, s);

    if (screenshotPath.length)
    {
        ubyte[] rgba;
        uint w, h;
        if (!backend.captureRgba(rgba, w, h))
        {
            stderr.writeln("screenshot capture failed");
            return 1;
        }
        auto png = encodeRgbaToPng(rgba, w, h);
        auto d = dirName(screenshotPath);
        if (d.length && d != "." && !exists(d))
            mkdirRecurse(d);
        write(screenshotPath, png);
        writeln("wrote ", screenshotPath);
    }
    writeln("headless OK; page=", cast(int) page, " cmds=", app.dew.list.cmds.length,
        " status=", s.model.statusLine);
    return 0;
}

version (PerfalyzerWindowed)
{
    import glfw3.api;

    version (Windows)
    {
        extern (C) HWND glfwGetWin32Window(GLFWwindow* window);
    }

    private __gshared string[] gDropped;
    private __gshared string[] gPendingText;
    private __gshared KeyEvent[] gPendingKeys;
    private __gshared float gWheel;

    private extern (C) void dropThunk(GLFWwindow* win, int count, const(char)** paths) nothrow
    {
        try
        {
            import std.string : fromStringz;
            foreach (i; 0 .. count)
                gDropped ~= fromStringz(paths[i]).idup;
        }
        catch (Throwable)
        {
        }
    }

    private extern (C) void charThunk(GLFWwindow* win, uint codepoint) nothrow
    {
        try
        {
            import std.utf : encode;
            if (codepoint < 32 || codepoint == 127)
                return;
            char[4] buf;
            const n = encode(buf, cast(dchar) codepoint);
            gPendingText ~= buf[0 .. n].idup;
        }
        catch (Throwable)
        {
        }
    }

    private string glfwKeyName(int key) @trusted nothrow
    {
        switch (key)
        {
        case GLFW_KEY_BACKSPACE: return "Backspace";
        case GLFW_KEY_DELETE: return "Delete";
        case GLFW_KEY_ENTER: case GLFW_KEY_KP_ENTER: return "Enter";
        case GLFW_KEY_TAB: return "Tab";
        case GLFW_KEY_ESCAPE: return "Escape";
        case GLFW_KEY_LEFT: return "ArrowLeft";
        case GLFW_KEY_RIGHT: return "ArrowRight";
        case GLFW_KEY_UP: return "ArrowUp";
        case GLFW_KEY_DOWN: return "ArrowDown";
        case GLFW_KEY_HOME: return "Home";
        case GLFW_KEY_END: return "End";
        case GLFW_KEY_PAGE_UP: return "PageUp";
        case GLFW_KEY_PAGE_DOWN: return "PageDown";
        case GLFW_KEY_COMMA: return ",";
        default: return "";
        }
    }

    private extern (C) void keyThunk(GLFWwindow* win, int key, int scancode, int action, int mods) nothrow
    {
        try
        {
            if (action != GLFW_PRESS && action != GLFW_REPEAT)
                return;
            auto name = glfwKeyName(key);
            if (name.length == 0)
            {
                if ((mods & GLFW_MOD_CONTROL) && key >= GLFW_KEY_A && key <= GLFW_KEY_Z)
                    name = [cast(char) ('a' + (key - GLFW_KEY_A))];
                else
                    return;
            }
            KeyEvent ev;
            ev.phase = KeyPhase.Down;
            ev.key = name;
            ev.shift = (mods & GLFW_MOD_SHIFT) != 0;
            ev.ctrl = (mods & GLFW_MOD_CONTROL) != 0;
            ev.alt = (mods & GLFW_MOD_ALT) != 0;
            gPendingKeys ~= ev;
        }
        catch (Throwable)
        {
        }
    }

    private extern (C) void scrollThunk(GLFWwindow* win, double dx, double dy) nothrow
    {
        gWheel -= cast(float) dy * 40f;
    }

    private bool attachVelloBackend(VelloRenderBackend gpu, GLFWwindow* window, uint w, uint h) @trusted
    {
        version (Windows)
        {
            HWND hwnd = glfwGetWin32Window(window);
            HINSTANCE hinstance = GetModuleHandleA(null);
            gpu.attach(cast(void*) hwnd, cast(void*) hinstance, w, h);
            return gpu.attached;
        }
        else
            return false;
    }

    /// Run the window. When screenshotPath is set, capture the GPU frame after settleMs and exit.
    int runWindowedApp(string input, GuiPage page, string screenshotPath, int settleMs, bool runDiag,
        string pmB = "", string themeOverride = "", bool explicitPage = false, string settingsCategory = "") @trusted
    {
        if (!glfwInit())
        {
            stderr.writeln("glfwInit failed");
            return 1;
        }
        scope (exit)
            glfwTerminate();

        auto cfg = loadPerfalyzerConfig();
        const darkTheme = resolveDarkMode(cfg.theme, themeOverride);
        auto ae = createAppEssentials(cfg);

        glfwWindowHint(GLFW_CLIENT_API, GLFW_NO_API);
        glfwWindowHint(GLFW_VISIBLE, GLFW_FALSE);
        enum int winW = 1280;
        enum int winH = 820;
        auto window = glfwCreateWindow(winW, winH, "Perfalyzer \u2014 Frame-Timing & Display Diagnostics", null, null);
        if (window is null)
        {
            stderr.writeln("glfwCreateWindow failed");
            return 1;
        }
        scope (exit)
            glfwDestroyWindow(window);

        const initialMode = darkTheme ? ThemeMode.dark : ThemeMode.light;
        const initialTheme = darkTheme ? Theme.dark() : Theme.light();
        version (Windows)
        {
            HWND initialHwnd = glfwGetWin32Window(window);
            applyWindowIconFromResource(cast(void*) initialHwnd, 1,
                buildPath(dirName(thisExePath()), "perfalyzer.ico"));
            syncNativeWindowFrame(cast(void*) initialHwnd, initialMode, initialTheme.tokens.colors);
        }

        auto gpu = new VelloRenderBackend();
        if (!attachVelloBackend(gpu, window, winW, winH))
        {
            stderr.writeln("Vello GPU surface attach failed on this platform.");
            return 1;
        }
        scope (exit)
            gpu.shutdown();
        gpu.setBackgroundColor(initialTheme.tokens.colors.windowBackground);

        PerfalyzerGuiSession session;
        session.initFromConfig(cfg, darkTheme);
        if (settingsCategory.length)
            session.settingsState.selectCategory(settingsCategory);
        session.model.page = page;
        version (Windows)
            session.hwnd = cast(void*) glfwGetWin32Window(window);
        wireDialogs(session);

        // One-shot post-update What's new trigger (interactive launches only; never pops on first install).
        if (screenshotPath.length == 0)
        {
            const prevVer = cfg.lastSeenChangelogVersion;
            if (!explicitPage && input.length == 0 && prevVer.length && prevVer != GUI_VERSION && cfg.showWhatsNewAfterUpdate)
            {
                session.openSettings("whats-new");
            }
            if (prevVer != GUI_VERSION)
            {
                session.config.lastSeenChangelogVersion = GUI_VERSION;
                session.persistConfig();
            }
        }

        if (pmB.length)
            session.model.pmPathB = pmB;
        if (input.length)
            openInputPath(session, input);
        if (runDiag || page == GuiPage.diagnostics)
            session.model.runDiagnostics();
        if (page == GuiPage.environment)
            session.model.probeEnv();

        glfwSetDropCallback(window, cast(GLFWdropfun) &dropThunk);
        glfwSetCharCallback(window, cast(GLFWcharfun) &charThunk);
        glfwSetKeyCallback(window, cast(GLFWkeyfun) &keyThunk);
        glfwSetScrollCallback(window, cast(GLFWscrollfun) &scrollThunk);

        DuiApp app;
        DuiApp* appPtr = &app;
        wireEssentials(session, ae, appPtr);
        app.theme.reset(initialMode);
        bindPerfalyzerStates(app, session);
        app.init((ref UiBuilder ui) { return buildPerfalyzerRoot(session); }, gpu);
        app.theme.reset(initialMode);

        {
            int fbW, fbH;
            glfwGetFramebufferSize(window, &fbW, &fbH);
            if (fbW <= 0 || fbH <= 0)
            {
                fbW = winW;
                fbH = winH;
            }
            float sx, sy;
            glfwGetWindowContentScale(window, &sx, &sy);
            app.dew.syncFromFramebuffer(fbW, fbH, ScaleFactor(sx, sy));
        }
        renderPerfalyzerFrame(app, session);
        glfwShowWindow(window);
        version (Windows)
            syncNativeWindowFrame(session.hwnd, app.theme);

        // Optional background startup update check (interactive launches only).
        if (screenshotPath.length == 0 && cfg.autoCheckUpdates)
            session.onCheckForUpdates();

        import std.datetime.stopwatch : StopWatch, AutoStart;
        auto clock = StopWatch(AutoStart.yes);
        bool captured = false;
        int exitCode = 0;

        ThemeMode lastSyncedMode = initialMode;
        bool mouseWasDown;
        double lastMx = -1, lastMy = -1;
        while (!glfwWindowShouldClose(window))
        {
            glfwWaitEventsTimeout(0.033);

            if (gDropped.length)
            {
                foreach (p; gDropped)
                    openInputPath(session, p);
                gDropped = null;
                app.requestRebuild();
            }
            foreach (k; gPendingKeys)
            {
                if (k.ctrl && !k.alt && !k.shift && k.key == ",")
                {
                    session.openSettings();
                    app.requestRebuild();
                    continue;
                }
                if (session.model.page == GuiPage.settings
                    && handleSettingsHotkeys(k, session.settingsState, (string fk) @safe {
                        appPtr.dew.pointers.focusedKey = fk.idup;
                        appPtr.dew.restoreFocus();
                    }, () @safe {
                        session.model.page = session.previousPage == GuiPage.settings ? GuiPage.recording : session.previousPage;
                        session.bump();
                    }))
                {
                    app.requestRebuild();
                    continue;
                }
                app.key(k);
            }
            gPendingKeys = null;
            foreach (t; gPendingText)
            {
                TextInputEvent ev;
                ev.text = t;
                app.textInput(ev);
            }
            gPendingText = null;
            if (gWheel != 0)
            {
                WheelEvent we;
                we.dy = gWheel;
                app.wheel(we);
                gWheel = 0;
                app.requestRebuild();
            }
            if (session.model.takeDirty())
                app.requestRebuild();

            if (app.theme.mode != lastSyncedMode)
            {
                lastSyncedMode = app.theme.mode;
                session.resolvedDarkMode = (lastSyncedMode == ThemeMode.dark);
                gpu.setBackgroundColor(app.theme.targetTokens().colors.windowBackground);
                version (Windows)
                    syncNativeWindowFrame(session.hwnd, app.theme);
            }

            int fbW, fbH;
            glfwGetFramebufferSize(window, &fbW, &fbH);
            if (fbW <= 0 || fbH <= 0)
                continue;
            float sx, sy;
            glfwGetWindowContentScale(window, &sx, &sy);
            app.dew.syncFromFramebuffer(fbW, fbH, ScaleFactor(sx, sy));

            double mx, my;
            glfwGetCursorPos(window, &mx, &my);
            const down = glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_LEFT) == GLFW_PRESS;
            if (down != mouseWasDown || mx != lastMx || my != lastMy)
            {
                PointerEvent ev;
                ev.x = cast(float) mx;
                ev.y = cast(float) my;
                ev.kind = PointerKind.Mouse;
                ev.phase = (down != mouseWasDown)
                    ? (down ? PointerPhase.Down : PointerPhase.Up)
                    : PointerPhase.Move;
                ev.button = PointerButton.Left;
                ev.pressed = down;
                ev.primary = true;
                app.pointer(ev);
                if (down != mouseWasDown)
                    app.requestRebuild();
            }
            mouseWasDown = down;
            lastMx = mx;
            lastMy = my;

            app.frame(33);
            renderPerfalyzerFrame(app, session);

            if (screenshotPath.length && !captured && clock.peek.total!"msecs" >= settleMs
                && !session.model.busy() && !session.model.isDirty())
            {
                captured = true;
                ubyte[] rgba;
                uint w, h;
                if (gpu.captureRgba(rgba, w, h))
                {
                    auto png = encodeRgbaToPng(rgba, w, h);
                    auto d = dirName(screenshotPath);
                    if (d.length && d != "." && !exists(d))
                        mkdirRecurse(d);
                    write(screenshotPath, png);
                    writeln("wrote ", screenshotPath, " (", w, "x", h, ")");
                }
                else
                {
                    stderr.writeln("GPU screenshot readback failed");
                    exitCode = 1;
                }
                break;
            }
        }
        return exitCode;
    }
}
else
{
    int runWindowedApp(string input, GuiPage page, string screenshotPath, int settleMs, bool runDiag,
        string pmB = "", string themeOverride = "", bool explicitPage = false, string settingsCategory = "") @trusted
    {
        stderr.writeln("Built without GPU windowing (use dub build -c windowed). Running headless check.");
        return runHeadless(screenshotPath, page, input, pmB, runDiag, themeOverride, settingsCategory);
    }
}
