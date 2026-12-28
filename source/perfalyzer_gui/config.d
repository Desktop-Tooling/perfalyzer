/// Persistent desktop GUI preferences stored as KDL in the user's app data directory.
module perfalyzer_gui.config;

import std.file : exists, mkdirRecurse, readText, write;
import std.path : buildPath, dirName;
import std.process : environment;
import std.string : indexOf, splitLines, startsWith, strip, toLower;

struct PerfalyzerConfig
{
    string theme = "dark"; /// "dark" | "light" | "system"
    string defaultGameFps = "144";
    string lastSeenChangelogVersion = "";
    bool showWhatsNewAfterUpdate = true;
    bool autoCheckUpdates = true;
    bool verboseLogging = false;
}

string defaultPerfalyzerDataDir() @safe
{
    version (Windows)
    {
        auto home = environment.get("USERPROFILE", `C:\Users\Default`);
        auto localAppData = environment.get("LOCALAPPDATA", buildPath(home, "AppData", "Local"));
        return buildPath(localAppData, "Desktop-Tooling", "Perfalyzer");
    }
    else version (OSX)
    {
        auto home = environment.get("HOME", "/tmp");
        return buildPath(home, "Library", "Application Support", "Perfalyzer");
    }
    else
    {
        auto home = environment.get("HOME", "/tmp");
        auto cfgHome = environment.get("XDG_CONFIG_HOME", buildPath(home, ".config"));
        return buildPath(cfgHome, "perfalyzer");
    }
}

string defaultPerfalyzerLogsDir() @safe
{
    version (Windows)
    {
        return buildPath(defaultPerfalyzerDataDir(), "logs");
    }
    else version (OSX)
    {
        auto home = environment.get("HOME", "/tmp");
        return buildPath(home, "Library", "Logs", "Perfalyzer");
    }
    else
    {
        auto home = environment.get("HOME", "/tmp");
        auto stateHome = environment.get("XDG_STATE_HOME", buildPath(home, ".local", "state"));
        return buildPath(stateHome, "perfalyzer", "logs");
    }
}

string defaultPerfalyzerConfigPath() @safe
{
    return buildPath(defaultPerfalyzerDataDir(), "config.kdl");
}

private string unquoteKdl(string raw) @safe pure
{
    auto s = raw.strip;
    auto i = s.indexOf('"');
    if (i < 0)
        return s;
    char[] buf;
    bool esc = false;
    for (size_t idx = cast(size_t)(i + 1); idx < s.length; idx++)
    {
        char c = s[idx];
        if (esc)
        {
            if (c == 'n') buf ~= '\n';
            else if (c == 'r') buf ~= '\r';
            else if (c == 't') buf ~= '\t';
            else buf ~= c;
            esc = false;
        }
        else if (c == '\\')
            esc = true;
        else if (c == '"')
            break;
        else
            buf ~= c;
    }
    return buf.idup;
}

private string escapeKdl(string s) @safe pure
{
    char[] buf;
    foreach (char c; s)
    {
        if (c == '\\') buf ~= `\\`;
        else if (c == '"') buf ~= `\"`;
        else if (c == '\n') buf ~= `\n`;
        else if (c == '\r') buf ~= `\r`;
        else if (c == '\t') buf ~= `\t`;
        else buf ~= c;
    }
    return buf.idup;
}

private bool parseBoolKdl(string raw, bool fallback) @safe pure
{
    auto s = raw.strip.toLower;
    if (s == "true" || s == "#true" || s == "1")
        return true;
    if (s == "false" || s == "#false" || s == "0")
        return false;
    return fallback;
}

PerfalyzerConfig parsePerfalyzerConfigKdl(string text) @safe pure
{
    if (text.length >= 3 && text[0] == '\xEF' && text[1] == '\xBB' && text[2] == '\xBF')
        text = text[3 .. $];

    PerfalyzerConfig cfg;
    foreach (raw; text.splitLines())
    {
        auto line = raw.strip;
        if (!line.length || line.startsWith("//") || line.startsWith("#"))
            continue;
        if (line.startsWith("theme "))
        {
            auto t = unquoteKdl(line["theme ".length .. $]).toLower;
            if (t == "dark" || t == "light" || t == "system")
                cfg.theme = t;
        }
        else if (line.startsWith("default-game-fps "))
        {
            auto fps = unquoteKdl(line["default-game-fps ".length .. $]).strip;
            if (fps.length)
                cfg.defaultGameFps = fps;
        }
        else if (line.startsWith("last-seen-changelog-version "))
        {
            cfg.lastSeenChangelogVersion = unquoteKdl(line["last-seen-changelog-version ".length .. $]).strip;
        }
        else if (line.startsWith("show-whats-new-after-update "))
        {
            cfg.showWhatsNewAfterUpdate = parseBoolKdl(line["show-whats-new-after-update ".length .. $], true);
        }
        else if (line.startsWith("auto-check-updates "))
        {
            cfg.autoCheckUpdates = parseBoolKdl(line["auto-check-updates ".length .. $], true);
        }
        else if (line.startsWith("verbose-logging "))
        {
            cfg.verboseLogging = parseBoolKdl(line["verbose-logging ".length .. $], false);
        }
    }
    return cfg;
}

string formatPerfalyzerConfigKdl(in PerfalyzerConfig cfg) @safe pure
{
    return "// Perfalyzer desktop GUI configuration\n"
        ~ "theme \"" ~ escapeKdl(cfg.theme) ~ "\"\n"
        ~ "default-game-fps \"" ~ escapeKdl(cfg.defaultGameFps) ~ "\"\n"
        ~ "last-seen-changelog-version \"" ~ escapeKdl(cfg.lastSeenChangelogVersion) ~ "\"\n"
        ~ "show-whats-new-after-update " ~ (cfg.showWhatsNewAfterUpdate ? "true" : "false") ~ "\n"
        ~ "auto-check-updates " ~ (cfg.autoCheckUpdates ? "true" : "false") ~ "\n"
        ~ "verbose-logging " ~ (cfg.verboseLogging ? "true" : "false") ~ "\n";
}

PerfalyzerConfig loadPerfalyzerConfig(string pathOverride = null) @trusted
{
    const path = pathOverride.length ? pathOverride : defaultPerfalyzerConfigPath();
    try
    {
        if (!exists(path))
            return PerfalyzerConfig.init;
        return parsePerfalyzerConfigKdl(readText(path));
    }
    catch (Exception)
    {
        return PerfalyzerConfig.init;
    }
}

bool savePerfalyzerConfig(in PerfalyzerConfig cfg, string pathOverride = null) @trusted
{
    const path = pathOverride.length ? pathOverride : defaultPerfalyzerConfigPath();
    try
    {
        auto dir = dirName(path);
        if (dir.length && !exists(dir))
            mkdirRecurse(dir);
        write(path, formatPerfalyzerConfigKdl(cfg));
        return true;
    }
    catch (Exception)
    {
        return false;
    }
}

unittest
{
    import std.file : rmdirRecurse, tempDir;

    auto tmp = buildPath(tempDir(), "perfalyzer-cfg-test");
    if (exists(tmp))
        rmdirRecurse(tmp);
    scope (exit)
    {
        if (exists(tmp))
            rmdirRecurse(tmp);
    }
    const cfgFile = buildPath(tmp, "config.kdl");

    PerfalyzerConfig src;
    src.theme = "light";
    src.defaultGameFps = "240";
    src.lastSeenChangelogVersion = "0.2.1";
    src.showWhatsNewAfterUpdate = false;
    src.autoCheckUpdates = false;
    src.verboseLogging = true;

    assert(savePerfalyzerConfig(src, cfgFile));
    auto loaded = loadPerfalyzerConfig(cfgFile);
    assert(loaded.theme == "light");
    assert(loaded.defaultGameFps == "240");
    assert(loaded.lastSeenChangelogVersion == "0.2.1");
    assert(!loaded.showWhatsNewAfterUpdate);
    assert(!loaded.autoCheckUpdates);
    assert(loaded.verboseLogging);

    // Invalid theme falls back to dark default.
    auto fallback = parsePerfalyzerConfigKdl("theme \"sepia\"\ndefault-game-fps \"165\"\n");
    assert(fallback.theme == "dark");
    assert(fallback.defaultGameFps == "165");
}
