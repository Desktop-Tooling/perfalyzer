/// Headless (CI/smoke/screenshot) and GPU windowed (GLFW + Vello) host for the Perfalyzer GUI.
module perfalyzer_gui.host;

import core.thread : Thread;
import core.time : msecs;
import std.file : exists, mkdirRecurse, write;
import std.path : dirName;
import std.stdio : stderr, writeln;
import std.string : toLower;

import dew;
import dui;

import perfalyzer_gui.model;
import perfalyzer_gui.ui;

version (Windows)
{
    import core.sys.windows.windows;
}

/// Native open/save file dialogs (Windows). Returns "" when cancelled or unsupported.
string pickOpenFile(void* hwnd, string title, string filter) @trusted
{
    version (Windows)
    {
        import core.sys.windows.commdlg : GetOpenFileNameW, OPENFILENAMEW, OFN_FILEMUSTEXIST, OFN_PATHMUSTEXIST, OFN_EXPLORER;
        import std.utf : toUTF16z, toUTF8;
        wchar[4096] buf;
        buf[0] = 0;
        OPENFILENAMEW ofn;
        ofn.lStructSize = OPENFILENAMEW.sizeof;
        ofn.hwndOwner = cast(HWND) hwnd;
        ofn.lpstrFilter = filter.toUTF16z;
        ofn.lpstrFile = buf.ptr;
        ofn.nMaxFile = buf.length;
        ofn.lpstrTitle = title.toUTF16z;
        ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_EXPLORER;
        if (GetOpenFileNameW(&ofn))
        {
            size_t n = 0;
            while (n < buf.length && buf[n] != 0)
                n++;
            return toUTF8(buf[0 .. n]);
        }
        return "";
    }
    else
        return "";
}

string pickSaveFile(void* hwnd, string title, string filter, string defaultName) @trusted
{
    version (Windows)
    {
        import core.sys.windows.commdlg : GetSaveFileNameW, OPENFILENAMEW, OFN_OVERWRITEPROMPT, OFN_PATHMUSTEXIST, OFN_EXPLORER;
        import std.utf : toUTF16z, toUTF8, toUTF16;
        wchar[4096] buf;
        buf[] = 0;
        auto dn = defaultName.toUTF16;
        if (dn.length < buf.length)
            buf[0 .. dn.length] = dn[];
        OPENFILENAMEW ofn;
        ofn.lStructSize = OPENFILENAMEW.sizeof;
        ofn.hwndOwner = cast(HWND) hwnd;
        ofn.lpstrFilter = filter.toUTF16z;
        ofn.lpstrFile = buf.ptr;
        ofn.nMaxFile = buf.length;
        ofn.lpstrTitle = title.toUTF16z;
        ofn.lpstrDefExt = "md"w.ptr;
        ofn.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_EXPLORER;
        if (GetSaveFileNameW(&ofn))
        {
            size_t n = 0;
            while (n < buf.length && buf[n] != 0)
                n++;
            return toUTF8(buf[0 .. n]);
        }
        return "";
    }
    else
        return "";
}

enum videoFilter = "Video recordings\0*.mp4;*.mkv;*.mov;*.avi;*.webm;*.ts\0All files\0*.*\0\0";
enum csvFilter = "PresentMon CSV\0*.csv\0All files\0*.*\0\0";
enum mdFilter = "Markdown report\0*.md\0All files\0*.*\0\0";

void wireDialogs(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    s.onBrowseVideo = () @trusted {
        auto p = pickOpenFile(sp.hwnd, "Choose a screen recording", videoFilter);
        if (p.length)
        {
            sp.model.videoPath = p;
            sp.model.analyzeVideo();
        }
        sp.bump();
    };
    s.onBrowsePmA = () @trusted {
        auto p = pickOpenFile(sp.hwnd, "Choose the baseline PresentMon CSV", csvFilter);
        if (p.length)
            sp.model.pmPathA = p;
        sp.bump();
    };
    s.onBrowsePmB = () @trusted {
        auto p = pickOpenFile(sp.hwnd, "Choose the comparison PresentMon CSV", csvFilter);
        if (p.length)
            sp.model.pmPathB = p;
        sp.bump();
    };
    s.onSaveReport = () @trusted {
        if (!sp.model.videoDone)
            return;
        auto p = pickSaveFile(sp.hwnd, "Save recording analysis report", mdFilter, "perfalyzer-report.md");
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
int runHeadless(string screenshotPath, GuiPage page, string input, string pmB, bool runDiag, bool darkTheme = true) @trusted
{
    PerfalyzerGuiSession s;
    s.model.page = page;
    wireDialogs(s);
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

    enum uint W = 1280;
    enum uint H = 820;
    auto backend = new SoftwareBackend(W, H);
    DuiApp app;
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
                // Ctrl shortcuts (select all, copy, paste, undo) arrive as control keys.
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
    int runWindowedApp(string input, GuiPage page, string screenshotPath, int settleMs, bool runDiag, string pmB = "", bool darkTheme = true) @trusted
    {
        if (!glfwInit())
        {
            stderr.writeln("glfwInit failed");
            return 1;
        }
        scope (exit)
            glfwTerminate();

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
        session.model.page = page;
        version (Windows)
            session.hwnd = cast(void*) glfwGetWin32Window(window);
        wireDialogs(session);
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

        import std.datetime.stopwatch : StopWatch, AutoStart;
        auto clock = StopWatch(AutoStart.yes);
        bool captured = false;
        int exitCode = 0;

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
                app.key(k);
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
    int runWindowedApp(string input, GuiPage page, string screenshotPath, int settleMs, bool runDiag, string pmB = "", bool darkTheme = true) @trusted
    {
        stderr.writeln("Built without GPU windowing (use dub build -c windowed). Running headless check.");
        return runHeadless(screenshotPath, page, input, pmB, runDiag, darkTheme);
    }
}
