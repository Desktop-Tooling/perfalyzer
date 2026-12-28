/// Settings shell view (Appearance, Recording & Startup, Updates & Diagnostics, What's new, Licenses).
module perfalyzer_gui.settings_view;

import std.algorithm : canFind;
import std.string : strip, toLower;

import dui;
import dui.whats_new : WhatsNewActions, WhatsNewCards;

import perfalyzer_gui.config;
import perfalyzer_gui.model : GuiPage;
import perfalyzer_gui.ui : GUI_VERSION, PerfalyzerGuiSession;
import perfalyzer_gui.whats_new_data : perfalyzerWhatsNewReleases;

private static immutable string embeddedPerfalyzerLicense = import("LICENSE");

struct ThirdPartyLicenseEntry
{
    string name;
    string license;
    string role;
}

private static immutable ThirdPartyLicenseEntry[] thirdPartyLicenses = [
    ThirdPartyLicenseEntry("dui", "BSL-1.0", "App-kit widgets, SettingsShell, UpdatesDiagnosticsSection, WhatsNewCards, COM file dialogs"),
    ThirdPartyLicenseEntry("dew", "BSL-1.0", "Cross-platform declarative UI layout, scene graph, and display list engine"),
    ThirdPartyLicenseEntry("vello-d / Vello", "MIT / Apache-2.0", "GPU 2D vector rendering backend"),
    ThirdPartyLicenseEntry("glfw-d / GLFW", "Zlib / BSL-1.0", "Cross-platform native window creation and input"),
    ThirdPartyLicenseEntry("tgc", "BSL-1.0", "Thread-local garbage collector (Tgc_default)"),
    ThirdPartyLicenseEntry("prohelp", "MIT", "CLI help rendering from help.kdl"),
    ThirdPartyLicenseEntry("app-essentials", "MIT", "Auto-update checker, rotating logs, redacted debug info & dump"),
    ThirdPartyLicenseEntry("Lucide icons", "ISC", "Embedded vector UI icons"),
    ThirdPartyLicenseEntry("Google Sans", "OFL-1.1", "Bundled UI typeface"),
];

SettingsCategorySpec[] perfalyzerSettingsCategories() @safe
{
    return [
        SettingsCategorySpec(
            "appearance",
            "Appearance",
            "Theme mode and native Windows title-bar frame synchronization.",
            lucidePalette(),
            "Filter appearance settings\u2026"
        ),
        SettingsCategorySpec(
            "recording",
            "Recording & Startup",
            "Default target FPS for new recordings and post-update What's new behavior.",
            lucideVideo(),
            "Filter recording & startup settings\u2026"
        ),
        SettingsCategorySpec(
            "updates",
            "Updates & Diagnostics",
            "Release feed checks, rotating logs, redacted debug info copy, and debug dump export.",
            lucideRefreshCw(),
            "Filter updates & diagnostics\u2026"
        ),
        SettingsCategorySpec(
            "whats-new",
            "What's new",
            "Release highlights bundled with Perfalyzer and links to full release notes.",
            lucideSparkles(),
            "Filter release notes\u2026"
        ),
        SettingsCategorySpec(
            "licenses",
            "Licenses & About",
            "Version metadata, project links, Perfalyzer MIT license, and third-party notices.",
            lucideShield(),
            "Filter license notices\u2026"
        ),
    ];
}

private static immutable string[string] categorySearchKeywords = [
    "appearance": "theme dark light system mode border frame chrome color appearance",
    "recording": "recording default fps game frame rate startup whats new changelog update popup",
    "updates": "update updates version check release diagnostics debug info dump log logs verbose folder copy report issue",
    "whats-new": "whats new changelog release notes highlights 0.3.0 0.2.1",
    "licenses": "license licenses mit bsl apache third party about github issues docs version toolkit tgc dui dew",
];

size_t[string] computeSettingsMatchCounts(string query) @safe
{
    const q = query.strip.toLower;
    size_t[string] counts;
    if (!q.length)
        return counts;
    foreach (cat; perfalyzerSettingsCategories())
    {
        size_t hits = 0;
        if (cat.label.toLower.canFind(q))
            hits++;
        if (cat.description.toLower.canFind(q))
            hits++;
        if (auto kw = cat.id in categorySearchKeywords)
        {
            if ((*kw).canFind(q))
                hits++;
        }
        counts[cat.id] = hits;
    }
    return counts;
}

private bool matchesPageFilter(string query, string text) @safe
{
    const q = query.strip.toLower;
    if (!q.length)
        return true;
    return text.toLower.canFind(q);
}

private Widget buildAppearanceCategory(ref PerfalyzerGuiSession s, string pageFilter) @trusted
{
    auto sp = &s;
    Widget[] cards;
    if (matchesPageFilter(pageFilter, "theme dark light follow system mode border frame chrome appearance"))
    {
        const cur = s.config.theme.length ? s.config.theme : "dark";
        auto makeThemeBtn = (string mode, string label) @trusted {
            const active = (cur == mode);
            return StyledButton(
                label,
                active ? ButtonVariant.accent : ButtonVariant.bordered,
                () @trusted { sp.applyThemePreference(mode); }
            ).height(34).width(140);
        };
        cards ~= Card(
            Label("Theme", LabelStyle.title3),
            Label("Choose Light, Dark, or follow your operating system setting. Windows title-bar borders update live.", LabelStyle.secondary)
                .wrap(true).width(Length.percent(100)),
            HStack(
                makeThemeBtn("dark", "Dark"),
                makeThemeBtn("light", "Light"),
                makeThemeBtn("system", "Follow system"),
            ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Center),
            Label("Active preference: " ~ cur ~ "  (config: " ~ defaultPerfalyzerConfigPath() ~ ")", LabelStyle.caption)
                .wrap(true).width(Length.percent(100))
        );
    }
    if (!cards.length)
        cards ~= Label("No appearance settings match this filter.", LabelStyle.secondary);
    return VStack(cards).spacing(12).width(Length.percent(100)).alignItems(AlignItems.Stretch);
}

private Widget buildRecordingSettingsCategory(ref PerfalyzerGuiSession s, string pageFilter) @trusted
{
    auto sp = &s;
    Widget[] cards;
    if (matchesPageFilter(pageFilter, "default game fps recording target frame rate"))
    {
        cards ~= Card(
            Label("Recording defaults", LabelStyle.title3),
            Label("Default target game FPS applied to new recording analyses and saved to config.kdl.", LabelStyle.secondary)
                .wrap(true).width(Length.percent(100)),
            HStack(
                Label("Default Game FPS", LabelStyle.headline).width(150),
                FieldBox(s.defaultGameFpsState, "144", 34).width(88),
                StyledButton("Save & apply", ButtonVariant.bordered, () @trusted {
                    sp.config.defaultGameFps = sp.defaultGameFpsState.value.strip.length
                        ? sp.defaultGameFpsState.value.strip : "144";
                    sp.model.gameFps = sp.config.defaultGameFps;
                    sp.persistConfig();
                    sp.model.statusLine = "Saved default Game FPS: " ~ sp.config.defaultGameFps;
                    sp.bump();
                }).height(34).width(120),
            ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Center)
        );
    }
    if (matchesPageFilter(pageFilter, "whats new changelog update startup show after update"))
    {
        cards ~= Card(
            Label("Startup", LabelStyle.title3),
            SwitchControl(s.showWhatsNewState, "Show What's new after an update"),
            Label("When enabled, Perfalyzer opens the What's new page once after upgrading to a new version.", LabelStyle.caption)
                .wrap(true).width(Length.percent(100)),
            HStack(
                StyledButton("Save startup preference", ButtonVariant.bordered, () @trusted {
                    sp.config.showWhatsNewAfterUpdate = sp.showWhatsNewState.value;
                    sp.persistConfig();
                    sp.model.statusLine = sp.config.showWhatsNewAfterUpdate
                        ? "What's new will show once after updates."
                        : "What's new popup after updates disabled.";
                    sp.bump();
                }).height(34)
            ).width(Length.percent(100))
        );
    }
    if (!cards.length)
        cards ~= Label("No recording or startup settings match this filter.", LabelStyle.secondary);
    return VStack(cards).spacing(12).width(Length.percent(100)).alignItems(AlignItems.Stretch);
}

private Widget buildUpdatesCategory(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    // Sync switch changes into persisted config / AppEssentials
    s.syncTogglePrefsIfChanged();

    UpdatesDiagnosticsModel m = s.buildUpdatesModel();
    UpdatesDiagnosticsActions acts;
    acts.onCheckForUpdates = () @trusted {
        if (sp.onCheckForUpdates !is null) sp.onCheckForUpdates();
    };
    acts.onInstallUpdate = () @trusted {
        if (sp.onInstallUpdate !is null) sp.onInstallUpdate();
    };
    acts.onOpenReleaseNotes = () @trusted {
        if (sp.onOpenUrl !is null && m.releaseNotesUrl.length)
            sp.onOpenUrl(m.releaseNotesUrl);
    };
    acts.onCopyDebugInfo = () @trusted {
        if (sp.onCopyDebugInfo !is null) sp.onCopyDebugInfo();
    };
    acts.onExportDebugDump = () @trusted {
        if (sp.onExportDebugDump !is null) sp.onExportDebugDump();
    };
    acts.onOpenLogFile = () @trusted {
        if (sp.onOpenLogFile !is null) sp.onOpenLogFile();
    };
    acts.onOpenLogsFolder = () @trusted {
        if (sp.onOpenLogsFolder !is null) sp.onOpenLogsFolder();
    };
    acts.onSendFeedback = () @trusted {
        if (sp.onOpenUrl !is null)
            sp.onOpenUrl("https://github.com/Desktop-Tooling/perfalyzer/issues");
    };

    return UpdatesDiagnosticsSection(m, acts, s.autoCheckUpdatesState, s.verboseLoggingState);
}

private Widget buildWhatsNewCategory(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    WhatsNewActions acts;
    acts.onOpenUrl = (string url) @safe {
        if (sp.onOpenUrl !is null)
            sp.onOpenUrl(url);
    };
    acts.onOpenSetting = (string target) @safe {
        sp.settingsState.selectCategory(target);
        sp.bump();
    };
    return WhatsNewCards("Perfalyzer", perfalyzerWhatsNewReleases(), acts);
}

private Widget buildLicensesCategory(ref PerfalyzerGuiSession s, string pageFilter) @trusted
{
    auto sp = &s;
    Widget[] cards;
    if (matchesPageFilter(pageFilter, "about perfalyzer version github issues docs desktop tooling tgc dui dew vello"))
    {
        cards ~= Card(
            HStack(
                Label("Perfalyzer", LabelStyle.title3),
                Spacer(),
                Badge("v" ~ GUI_VERSION, BadgeVariant.accent),
                Badge("MIT", BadgeVariant.outline),
            ).spacing(6).width(Length.percent(100)).alignItems(AlignItems.Center),
            Label("Modular frame-timing analyzer and Vanguard-safe display diagnostics.", LabelStyle.secondary)
                .wrap(true).width(Length.percent(100)),
            KeyValueRow("Publisher", "Desktop-Tooling"),
            KeyValueRow("Toolkit", "D + DUI / Dew (Vello GPU backend)"),
            KeyValueRow("Runtime GC", "tgc (thread-local, Tgc_default)"),
            HStack(
                Hyperlink("GitHub Repository", () @safe {
                    if (sp.onOpenUrl !is null)
                        sp.onOpenUrl("https://github.com/Desktop-Tooling/perfalyzer");
                }),
                Hyperlink("Report an Issue", () @safe {
                    if (sp.onOpenUrl !is null)
                        sp.onOpenUrl("https://github.com/Desktop-Tooling/perfalyzer/issues");
                }),
                Hyperlink("Releases", () @safe {
                    if (sp.onOpenUrl !is null)
                        sp.onOpenUrl("https://github.com/Desktop-Tooling/perfalyzer/releases");
                }),
            ).spacing(16).width(Length.percent(100)).alignItems(AlignItems.Center)
        );
    }

    if (matchesPageFilter(pageFilter, "third party dependencies licenses dui dew vello glfw tgc prohelp app-essentials lucide google sans"))
    {
        Widget[] depRows = [Label("Third-Party Open-Source Licenses", LabelStyle.title3)];
        foreach (ref dep; thirdPartyLicenses)
        {
            depRows ~= HStack(
                Label(dep.name, LabelStyle.headline).width(165),
                Badge(dep.license, BadgeVariant.secondary).width(120),
                Label(dep.role, LabelStyle.secondary).wrap(true).flexGrow(1).minWidth(0),
            ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Center);
        }
        cards ~= Card(depRows);
    }

    if (matchesPageFilter(pageFilter, "mit license copyright permission software desktop tooling"))
    {
        cards ~= Card(
            Label("Perfalyzer License (MIT)", LabelStyle.title3),
            Label(embeddedPerfalyzerLicense, LabelStyle.caption).wrap(true).width(Length.percent(100)),
        );
    }

    if (!cards.length)
        cards ~= Label("No license notices match this filter.", LabelStyle.secondary);
    return VStack(cards).spacing(12).width(Length.percent(100)).alignItems(AlignItems.Stretch);
}

private Widget buildCategoryBody(ref PerfalyzerGuiSession s, string catId, string pageFilter) @trusted
{
    switch (catId)
    {
    case "appearance": return buildAppearanceCategory(s, pageFilter);
    case "recording": return buildRecordingSettingsCategory(s, pageFilter);
    case "updates": return buildUpdatesCategory(s);
    case "whats-new": return buildWhatsNewCategory(s);
    case "licenses": return buildLicensesCategory(s, pageFilter);
    default: return buildAppearanceCategory(s, pageFilter);
    }
}

Widget buildSettingsView(ref PerfalyzerGuiSession s) @trusted
{
    auto sp = &s;
    auto cats = perfalyzerSettingsCategories();
    if (!s.settingsState.activeCategoryId.length)
        s.settingsState.activeCategoryId = cats[0].id;

    const gq = s.settingsState.globalSearch.value.strip;
    const pq = s.settingsState.pageSearch.value.strip;
    auto matchCounts = computeSettingsMatchCounts(gq);

    Widget body;
    if (gq.length && s.settingsState.showAllResults)
    {
        Widget[] allSections;
        foreach (ref cat; cats)
        {
            if (auto p = cat.id in matchCounts)
            {
                if (*p == 0)
                    continue;
            }
            allSections ~= Label(cat.label, LabelStyle.headline);
            allSections ~= buildCategoryBody(s, cat.id, gq);
        }
        if (!allSections.length)
            allSections ~= Label("No settings match \"" ~ gq ~ "\".", LabelStyle.secondary);
        body = VStack(allSections).spacing(12).width(Length.percent(100)).alignItems(AlignItems.Stretch);
    }
    else
    {
        body = buildCategoryBody(s, s.settingsState.activeCategoryId, pq);
    }

    SettingsChromeActions chrome;
    chrome.title = "Settings";
    chrome.appBadge = "v" ~ GUI_VERSION;
    chrome.isDark = s.resolvedDarkMode;
    chrome.onBack = () @safe {
        sp.model.page = sp.previousPage == GuiPage.settings ? GuiPage.recording : sp.previousPage;
        sp.bump();
    };
    chrome.backLabel = "Back";
    chrome.onToggleLightDark = () @safe {
        sp.applyThemePreference(sp.resolvedDarkMode ? "light" : "dark");
    };

    return SettingsShell(
        cats,
        s.settingsState,
        body,
        chrome,
        (string catId) @safe { sp.bump(); },
        gq.length ? matchCounts : null,
        236f,
        true,
        true
    );
}
