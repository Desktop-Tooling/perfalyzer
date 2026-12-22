module perfalyzer.video.discovery;

import std.algorithm : startsWith;
import std.array : split;
import std.file : exists, isDir, dirEntries, SpanMode;
import std.path : buildPath, dirName;
import std.process : environment, execute, Config;
import std.string : strip, toLower, lineSplitter;

import perfalyzer.core.types : EnvironmentStatus;

/// Locate ffprobe or ffmpeg binary across explicit path, PATH, and standard Windows package manager locations.
string findMediaBinary(string baseName, string explicitOverride = "") {
    if (explicitOverride.length > 0 && exists(explicitOverride)) {
        return explicitOverride;
    }

    version (Windows) {
        string exeName = baseName.toLower().endsWith(".exe") ? baseName : baseName ~ ".exe";
        string pathSep = ";";
    } else {
        string exeName = baseName;
        string pathSep = ":";
    }

    // 1. Process PATH
    string envPath = environment.get("PATH", "");
    foreach (dir; envPath.split(pathSep)) {
        string d = dir.strip();
        if (d.length == 0) continue;
        string candidate = buildPath(d, exeName);
        if (exists(candidate)) return candidate;
    }

    version (Windows) {
        string localAppData = environment.get("LOCALAPPDATA", "");
        string userProfile = environment.get("USERPROFILE", "");

        // 2. Common Windows shims / installs (handles truncated process PATH cleanly)
        string[] directDirs = [
            localAppData.length > 0 ? buildPath(localAppData, "Microsoft", "WinGet", "Links") : "",
            userProfile.length > 0 ? buildPath(userProfile, "scoop", "shims") : "",
            `C:\ProgramData\chocolatey\bin`,
            `C:\ffmpeg\bin`,
            `C:\Program Files\ffmpeg\bin`,
        ];
        foreach (d; directDirs) {
            if (d.length == 0) continue;
            string candidate = buildPath(d, exeName);
            if (exists(candidate)) return candidate;
        }

        // 3. WinGet Packages directory scan (e.g. Gyan.FFmpeg / yt-dlp.FFmpeg)
        if (localAppData.length > 0) {
            string wingetPkgs = buildPath(localAppData, "Microsoft", "WinGet", "Packages");
            if (exists(wingetPkgs) && isDir(wingetPkgs)) {
                try {
                    foreach (pkg; dirEntries(wingetPkgs, SpanMode.shallow)) {
                        if (!pkg.isDir) continue;
                        string lowerName = pkg.name.toLower();
                        if (!lowerName.canFind("ffmpeg")) continue;
                        // Check nested <build>/bin/<exeName>
                        foreach (sub; dirEntries(pkg.name, SpanMode.breadth)) {
                            if (sub.isDir) continue;
                            if (sub.name.toLower().endsWith(`\` ~ exeName.toLower())) {
                                return sub.name;
                            }
                        }
                    }
                } catch (Exception) {
                    // Ignore inaccessible dirs
                }
            }
        }
    }

    return "";
}

/// Probe version string (first line of `<bin> -version`).
string queryBinaryVersion(string binaryPath) {
    if (binaryPath.length == 0 || !exists(binaryPath)) return "";
    try {
        auto res = execute([binaryPath, "-version"], null, Config.suppressConsole);
        if (res.status == 0) {
            foreach (line; res.output.lineSplitter) {
                string t = line.strip();
                if (t.length > 0) return t;
            }
        }
    } catch (Exception) {
    }
    return "";
}

/// Inspect system availability of ffprobe and ffmpeg.
EnvironmentStatus probeEnvironment(string ffprobeOverride = "", string ffmpegOverride = "") {
    EnvironmentStatus st;
    version (Windows) st.platform = "windows";
    else version (OSX) st.platform = "macos";
    else st.platform = "linux";

    st.ffprobePath = findMediaBinary("ffprobe", ffprobeOverride);
    st.ffprobeFound = st.ffprobePath.length > 0;
    if (st.ffprobeFound) {
        st.ffprobeVersion = queryBinaryVersion(st.ffprobePath);
    }

    // If ffprobe was found, prefer sibling ffmpeg in same directory first!
    string ffmpegHint = ffmpegOverride;
    if (ffmpegHint.length == 0 && st.ffprobeFound) {
        version (Windows) string sibling = buildPath(dirName(st.ffprobePath), "ffmpeg.exe");
        else string sibling = buildPath(dirName(st.ffprobePath), "ffmpeg");
        if (exists(sibling)) ffmpegHint = sibling;
    }

    st.ffmpegPath = findMediaBinary("ffmpeg", ffmpegHint);
    st.ffmpegFound = st.ffmpegPath.length > 0;
    if (st.ffmpegFound) {
        st.ffmpegVersion = queryBinaryVersion(st.ffmpegPath);
    }
    return st;
}

private bool endsWith(string haystack, string needle) pure nothrow @safe {
    if (needle.length > haystack.length) return false;
    return haystack[$ - needle.length .. $] == needle;
}

private bool canFind(string haystack, string needle) pure nothrow @safe {
    import std.algorithm : cf = canFind;
    return cf(haystack, needle);
}
