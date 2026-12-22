module perfalyzer.video.ffprobe;

import std.algorithm : sort;
import std.array : split;
import std.conv : to, ConvException;
import std.exception : enforce;
import std.json : parseJSON, JSONValue, JSONType;
import std.math : fabs;
import std.process : execute, Config;
import std.string : strip;

import perfalyzer.core.types;
import perfalyzer.core.metrics : computeMedian;

/// Raw per-frame metadata extracted by ffprobe.
struct ProbeFrame {
    size_t index;
    double ptsMs = 0.0;
    double deltaMs = 0.0;
    double pktDurationMs = 0.0;
    string pictType;
    int repeatPict = 0;
}

/// Complete ffprobe result for a video file.
struct ProbeResult {
    VideoMetadata metadata;
    ProbeFrame[] frames;
}

/// Run ffprobe and extract video stream metadata + per-frame PTS timings.
ProbeResult runFfprobe(string ffprobePath, string videoPath) {
    enforce(ffprobePath.length > 0, "ffprobe executable not found. Run `perfalyzer doctor` or pass --ffprobe <path>.");

    string[] cmd = [
        ffprobePath,
        "-v", "error",
        "-select_streams", "v:0",
        "-show_streams",
        "-show_format",
        "-show_frames",
        "-show_entries",
        "stream=codec_name,width,height,r_frame_rate,avg_frame_rate,nb_frames,bit_rate,duration" ~
        ":format=duration,bit_rate" ~
        ":frame=best_effort_timestamp_time,pkt_dts_time,pkt_duration_time,duration_time,pict_type,repeat_pict",
        "-of", "json",
        videoPath
    ];

    auto res = execute(cmd, null, Config.suppressConsole);
    enforce(res.status == 0, "ffprobe failed (exit " ~ to!string(res.status) ~ "): " ~ res.output);

    return parseFfprobeJson(res.output, videoPath);
}

/// Parse ffprobe JSON output into structured VideoMetadata and ProbeFrame array.
ProbeResult parseFfprobeJson(string jsonText, string videoPath = "") {
    auto root = parseJSON(jsonText);
    ProbeResult outRes;
    outRes.metadata.filePath = videoPath;

    if ("streams" in root && root["streams"].type == JSONType.array && root["streams"].array.length > 0) {
        auto st = root["streams"].array[0];
        outRes.metadata.codec = getJsonString(st, "codec_name", "unknown");
        outRes.metadata.width = cast(int) getJsonLong(st, "width", 0);
        outRes.metadata.height = cast(int) getJsonLong(st, "height", 0);
        outRes.metadata.nominalFps = parseRationalFps(getJsonString(st, "r_frame_rate", ""));
        outRes.metadata.avgFps = parseRationalFps(getJsonString(st, "avg_frame_rate", ""));
        outRes.metadata.durationSec = getJsonDouble(st, "duration", 0.0);
        double streamBr = getJsonDouble(st, "bit_rate", 0.0);
        if (streamBr > 0.0) outRes.metadata.bitrateMbps = streamBr / 1_000_000.0;
    }

    if ("format" in root && root["format"].type == JSONType.object) {
        auto fmt = root["format"];
        if (outRes.metadata.durationSec <= 0.0) {
            outRes.metadata.durationSec = getJsonDouble(fmt, "duration", 0.0);
        }
        if (outRes.metadata.bitrateMbps <= 0.0) {
            double fmtBr = getJsonDouble(fmt, "bit_rate", 0.0);
            if (fmtBr > 0.0) outRes.metadata.bitrateMbps = fmtBr / 1_000_000.0;
        }
    }

    if ("frames" in root && root["frames"].type == JSONType.array) {
        auto arr = root["frames"].array;
        outRes.frames.reserve(arr.length);
        double firstPts = -1.0;
        foreach (i, f; arr) {
            ProbeFrame pf;
            pf.index = i;
            double ptsSec = getJsonDouble(f, "best_effort_timestamp_time", -1.0);
            if (ptsSec < 0.0) {
                ptsSec = getJsonDouble(f, "pkt_dts_time", -1.0);
            }
            if (ptsSec >= 0.0) {
                if (firstPts < 0.0) firstPts = ptsSec;
                pf.ptsMs = (ptsSec - firstPts) * 1000.0;
            } else if (outRes.metadata.nominalFps > 0.0) {
                pf.ptsMs = (cast(double) i / outRes.metadata.nominalFps) * 1000.0;
            }
            double durSec = getJsonDouble(f, "duration_time", -1.0);
            if (durSec < 0.0) durSec = getJsonDouble(f, "pkt_duration_time", 0.0);
            pf.pktDurationMs = durSec > 0.0 ? durSec * 1000.0 : 0.0;
            pf.pictType = getJsonString(f, "pict_type", "");
            pf.repeatPict = cast(int) getJsonLong(f, "repeat_pict", 0);
            outRes.frames ~= pf;
        }
    }

    outRes.metadata.frameCount = outRes.frames.length;

    // Calculate PTS deltas and derive nominal frame interval
    double[] positiveDeltas;
    positiveDeltas.reserve(outRes.frames.length);
    foreach (i; 1 .. outRes.frames.length) {
        double d = outRes.frames[i].ptsMs - outRes.frames[i - 1].ptsMs;
        if (d < 0.0) d = 0.0;
        outRes.frames[i].deltaMs = d;
        if (d > 0.0) positiveDeltas ~= d;
    }

    if (outRes.metadata.nominalFps <= 0.0 && outRes.metadata.avgFps > 0.0) {
        outRes.metadata.nominalFps = outRes.metadata.avgFps;
    }
    if (outRes.metadata.nominalFps <= 0.0 && positiveDeltas.length > 0) {
        double med = computeMedian(positiveDeltas);
        if (med > 0.0) outRes.metadata.nominalFps = 1000.0 / med;
    }
    if (outRes.metadata.avgFps <= 0.0 && outRes.metadata.durationSec > 0.0 && outRes.frames.length > 0) {
        outRes.metadata.avgFps = cast(double) outRes.frames.length / outRes.metadata.durationSec;
    }
    if (outRes.metadata.nominalFps > 0.0) {
        outRes.metadata.nominalFrameMs = 1000.0 / outRes.metadata.nominalFps;
    } else if (positiveDeltas.length > 0) {
        outRes.metadata.nominalFrameMs = computeMedian(positiveDeltas);
    }

    if (outRes.frames.length > 0 && outRes.frames[0].deltaMs <= 0.0) {
        outRes.frames[0].deltaMs = outRes.metadata.nominalFrameMs;
    }
    if (outRes.metadata.durationSec <= 0.0 && outRes.frames.length > 1) {
        outRes.metadata.durationSec = (outRes.frames[$ - 1].ptsMs + outRes.metadata.nominalFrameMs) / 1000.0;
    }

    // Determine CFR vs VFR
    size_t deviant = 0;
    double nom = outRes.metadata.nominalFrameMs;
    if (nom > 0.0 && positiveDeltas.length > 5) {
        foreach (d; positiveDeltas) {
            if (fabs(d - nom) / nom > 0.18) deviant++;
        }
        double devRatio = cast(double) deviant / cast(double) positiveDeltas.length;
        bool fpsMismatch = outRes.metadata.nominalFps > 0.0 && outRes.metadata.avgFps > 0.0
            && fabs(outRes.metadata.nominalFps - outRes.metadata.avgFps) / outRes.metadata.nominalFps > 0.03;
        outRes.metadata.isVfr = (devRatio > 0.02 || fpsMismatch);
    }
    outRes.metadata.captureRateMode = outRes.metadata.isVfr ? "VFR" : "CFR";

    return outRes;
}

/// Parse ffprobe rational strings like "60000/1001" or "60/1".
double parseRationalFps(string s) pure @safe {
    string t = s.strip();
    if (t.length == 0 || t == "0/0") return 0.0;
    auto parts = t.split("/");
    try {
        if (parts.length == 2) {
            double num = to!double(parts[0].strip());
            double den = to!double(parts[1].strip());
            return den > 0.0 ? num / den : 0.0;
        }
        return to!double(t);
    } catch (ConvException) {
        return 0.0;
    }
}

private string getJsonString(const ref JSONValue obj, string key, string fallback) {
    if (key !in obj) return fallback;
    auto v = obj[key];
    if (v.type == JSONType.string) return v.str;
    return fallback;
}

private long getJsonLong(const ref JSONValue obj, string key, long fallback) {
    if (key !in obj) return fallback;
    auto v = obj[key];
    if (v.type == JSONType.integer) return v.integer;
    if (v.type == JSONType.uinteger) return cast(long) v.uinteger;
    if (v.type == JSONType.string) {
        try return to!long(v.str.strip());
        catch (ConvException) return fallback;
    }
    return fallback;
}

private double getJsonDouble(const ref JSONValue obj, string key, double fallback) {
    if (key !in obj) return fallback;
    auto v = obj[key];
    if (v.type == JSONType.float_) return v.floating;
    if (v.type == JSONType.integer) return cast(double) v.integer;
    if (v.type == JSONType.uinteger) return cast(double) v.uinteger;
    if (v.type == JSONType.string) {
        try return to!double(v.str.strip());
        catch (ConvException) return fallback;
    }
    return fallback;
}

unittest {
    assert(fabs(parseRationalFps("60000/1001") - 59.9400599) < 0.001);
    assert(fabs(parseRationalFps("60/1") - 60.0) < 0.001);

    string mockJson = `{
        "streams": [{"codec_name":"hevc","width":1920,"height":1080,"r_frame_rate":"60/1","avg_frame_rate":"60/1","duration":"0.100"}],
        "frames": [
            {"best_effort_timestamp_time":"0.000000","pict_type":"I"},
            {"best_effort_timestamp_time":"0.016667","pict_type":"P"},
            {"best_effort_timestamp_time":"0.066667","pict_type":"P"}
        ]
    }`;
    auto res = parseFfprobeJson(mockJson, "clip.mp4");
    assert(res.metadata.codec == "hevc");
    assert(res.metadata.width == 1920);
    assert(res.frames.length == 3);
    assert(res.frames[2].deltaMs > 49.0 && res.frames[2].deltaMs < 51.0);
}
