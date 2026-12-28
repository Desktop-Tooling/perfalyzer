/// Perfalyzer desktop GUI entry point (D + DUI/Dew + tgc).
module gui_main;

import std.conv : to;
import std.stdio : stderr, writeln;
import std.string : startsWith;

import tgc.gcobj;

import perfalyzer_gui.host;
import perfalyzer_gui.model;
import perfalyzer_gui.ui;

int main(string[] args)
{
    bool headless = false;
    string screenshot;
    string input;
    string pmB;
    bool runDiag = false;
    string themeOverride;
    string settingsCategory;
    bool explicitPage = false;
    int settleMs = 2500;
    GuiPage page = GuiPage.recording;

    for (size_t i = 1; i < args.length; i++)
    {
        auto a = args[i];
        if (a == "--headless")
            headless = true;
        else if (a == "--screenshot" && i + 1 < args.length)
            screenshot = args[++i];
        else if (a == "--presentmon-b" && i + 1 < args.length)
            pmB = args[++i];
        else if (a == "--diagnose")
            runDiag = true;
        else if (a == "--theme" && i + 1 < args.length)
            themeOverride = args[++i];
        else if (a == "--settings-cat" && i + 1 < args.length)
            settingsCategory = args[++i];
        else if (a == "--settle-ms" && i + 1 < args.length)
            settleMs = to!int(args[++i]);
        else if (a == "--page" && i + 1 < args.length)
        {
            explicitPage = true;
            switch (args[++i])
            {
            case "recording": page = GuiPage.recording; break;
            case "presentmon": page = GuiPage.presentMon; break;
            case "diagnostics": page = GuiPage.diagnostics; break;
            case "environment": page = GuiPage.environment; break;
            case "settings": page = GuiPage.settings; break;
            default: break;
            }
        }
        else if (a == "--version")
        {
            writeln("perfalyzer-gui ", GUI_VERSION);
            return 0;
        }
        else if (a == "--help" || a == "-h" || a == "help" || a == "?")
        {
            writeln("perfalyzer-gui ", GUI_VERSION, " - Perfalyzer desktop GUI (D + DUI/Dew + tgc)");
            writeln("Usage: perfalyzer-gui [file] [--page recording|presentmon|diagnostics|environment|settings]");
            writeln("       perfalyzer-gui --headless [--screenshot out.png] [--page ...] [--settings-cat ...] [file]");
            writeln("       perfalyzer-gui --screenshot out.png [--settle-ms 2500]   (windowed build: opens, captures, exits)");
            writeln("Options: --presentmon-b <csv>  --diagnose  --theme light|dark  --settings-cat <id>  --version");
            return 0;
        }
        else if (!a.startsWith("-") && input.length == 0)
            input = a;
        else
        {
            stderr.writeln("Unknown option: ", a);
            return 2;
        }
    }

    if (headless)
        return runHeadless(screenshot, page, input, pmB, runDiag, themeOverride, settingsCategory);
    return runWindowedApp(input, page, screenshot, settleMs, runDiag, pmB, themeOverride, explicitPage, settingsCategory);
}
