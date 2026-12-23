module perfalyzer.video.visual;

import std.algorithm : min, max;
import std.conv : to;
import std.exception : enforce;
import std.format : format;
import std.math : sqrt;
import std.process : pipeProcess, Redirect, wait, Config;

/// Per-frame visual change metrics computed directly in D from decoded grayscale frames.
struct VisualFrameMetric {
    size_t index;
    double mad = 0.0;            /// Mean Absolute Difference (0..255 luma)
    double highDiffRatio = 0.0;  /// Fraction of pixels changing by >= noiseFloor
    double blockMotion = 0.0;    /// Coarse block-shift displacement magnitude (pixels in downscaled space)
}

/// Configuration for streaming visual frame-delta computation.
struct VisualAnalysisOptions {
    int width = 320;
    int height = 180;
    ubyte pixelNoiseFloor = 8;   /// Luma delta threshold to filter codec quantization noise
    bool computeBlockMotion = true;
}

/// Stream decoded downscaled grayscale frames from ffmpeg over stdout pipe (zero temp files)
/// and compute native frame-to-frame visual change metrics in D.
VisualFrameMetric[] extractVisualMetrics(string ffmpegPath, string videoPath, VisualAnalysisOptions opts = VisualAnalysisOptions.init) {
    enforce(ffmpegPath.length > 0, "ffmpeg executable not found. Run `perfalyzer doctor` or pass --ffmpeg <path>.");
    enforce(opts.width >= 32 && opts.height >= 18, "Visual analysis dimensions too small.");

    string vf = format("scale=%d:%d:flags=area,format=gray", opts.width, opts.height);
    string[] cmd = [
        ffmpegPath,
        "-v", "error",
        "-i", videoPath,
        "-an", "-sn", "-dn",
        "-vf", vf,
        "-f", "rawvideo",
        "-pix_fmt", "gray",
        "pipe:1"
    ];

    auto pipes = pipeProcess(cmd, Redirect.stdout | Redirect.stderr, null, Config.suppressConsole);
    size_t frameBytes = cast(size_t) opts.width * cast(size_t) opts.height;
    auto prevBuf = new ubyte[frameBytes];
    auto currBuf = new ubyte[frameBytes];

    VisualFrameMetric[] metrics;
    size_t frameIndex = 0;
    bool hasPrev = false;

    auto outPipe = pipes.stdout;
    while (readExact(outPipe, currBuf)) {
        VisualFrameMetric m;
        m.index = frameIndex;
        if (hasPrev) {
            computePairMetrics(prevBuf, currBuf, opts.width, opts.height, opts.pixelNoiseFloor, opts.computeBlockMotion, m);
        }
        metrics ~= m;

        // Swap buffers with zero allocation
        auto tmp = prevBuf;
        prevBuf = currBuf;
        currBuf = tmp;
        hasPrev = true;
        frameIndex++;
    }

    string errOut;
    foreach (ubyte[] chunk; pipes.stderr.byChunk(4096)) {
        errOut ~= cast(string) chunk.dup;
    }
    int status = wait(pipes.pid);
    enforce(status == 0, "ffmpeg decode failed (exit " ~ to!string(status) ~ "): " ~ errOut);

    return metrics;
}

/// Pure, LLVM-vectorizable frame-pair difference & coarse block-motion kernel.
void computePairMetrics(
    const(ubyte)[] prev,
    const(ubyte)[] curr,
    int width,
    int height,
    ubyte noiseFloor,
    bool doBlockMotion,
    ref VisualFrameMetric outMetric
) pure nothrow @nogc {
    size_t n = prev.length;
    if (n == 0 || curr.length != n) return;

    ulong sumAbsDiff = 0;
    size_t highDiffCount = 0;
    int nf = cast(int) noiseFloor;

    for (size_t i = 0; i < n; i++) {
        int diff = cast(int) curr[i] - cast(int) prev[i];
        int ad = diff < 0 ? -diff : diff;
        sumAbsDiff += cast(ulong) ad;
        if (ad >= nf) highDiffCount++;
    }

    outMetric.mad = cast(double) sumAbsDiff / cast(double) n;
    outMetric.highDiffRatio = cast(double) highDiffCount / cast(double) n;

    if (doBlockMotion && outMetric.mad > 0.5 && width >= 64 && height >= 48) {
        outMetric.blockMotion = estimateCoarseBlockMotion(prev, curr, width, height);
    } else {
        outMetric.blockMotion = 0.0;
    }
}

/// Fast coarse block-matching motion proxy over the central 70% playfield (ignores edge HUDs).
/// Returns average best-match displacement magnitude in downscaled pixels (0..6).
private double estimateCoarseBlockMotion(const(ubyte)[] prev, const(ubyte)[] curr, int w, int h) pure nothrow @nogc {
    enum int blockSize = 16;
    enum int searchRadius = 5;
    enum int stepX = 32;
    enum int stepY = 24;

    int xStart = max(searchRadius + 4, (w * 15) / 100);
    int xEnd = min(w - blockSize - searchRadius - 4, (w * 85) / 100);
    int yStart = max(searchRadius + 4, (h * 12) / 100);
    int yEnd = min(h - blockSize - searchRadius - 4, (h * 82) / 100);

    double totalDisp = 0.0;
    int activeBlocks = 0;

    for (int by = yStart; by < yEnd; by += stepY) {
        for (int bx = xStart; bx < xEnd; bx += stepX) {
            // Zero-shift SAD first; skip flat / static blocks
            uint zeroSad = blockSad(prev, curr, w, bx, by, 0, 0, blockSize);
            if (zeroSad < 180) continue; // Low change in this tile

            uint bestSad = zeroSad;
            int bestDx = 0;
            int bestDy = 0;

            // Coarse diamond/grid search (-searchRadius..+searchRadius step 2, then refine ±1)
            for (int dy = -searchRadius; dy <= searchRadius; dy += 2) {
                for (int dx = -searchRadius; dx <= searchRadius; dx += 2) {
                    if (dx == 0 && dy == 0) continue;
                    uint sad = blockSad(prev, curr, w, bx, by, dx, dy, blockSize);
                    if (sad + 32 < bestSad) {
                        bestSad = sad;
                        bestDx = dx;
                        bestDy = dy;
                    }
                }
            }

            // Only count displacement if shift actually explained a meaningful share of the change
            if (bestSad * 10 < zeroSad * 8) {
                totalDisp += sqrt(cast(double)(bestDx * bestDx + bestDy * bestDy));
                activeBlocks++;
            }
        }
    }

    return activeBlocks > 0 ? (totalDisp / cast(double) activeBlocks) : 0.0;
}

private uint blockSad(const(ubyte)[] prev, const(ubyte)[] curr, int stride, int bx, int by, int dx, int dy, int bsize) pure nothrow @nogc {
    uint sad = 0;
    for (int r = 0; r < bsize; r += 2) {
        size_t pRow = cast(size_t)(by + r) * cast(size_t) stride + cast(size_t) bx;
        size_t cRow = cast(size_t)(by + r + dy) * cast(size_t) stride + cast(size_t)(bx + dx);
        for (int c = 0; c < bsize; c += 2) {
            int d = cast(int) curr[cRow + c] - cast(int) prev[pRow + c];
            sad += cast(uint)(d < 0 ? -d : d);
        }
    }
    return sad;
}

private bool readExact(T)(ref T file, ubyte[] buf) {
    size_t got = 0;
    while (got < buf.length) {
        auto slice = file.rawRead(buf[got .. $]);
        if (slice.length == 0) return false;
        got += slice.length;
    }
    return true;
}

unittest {
    // Identical frames -> MAD == 0, highDiffRatio == 0
    auto a = new ubyte[64 * 48];
    auto b = new ubyte[64 * 48];
    foreach (i; 0 .. a.length) {
        a[i] = cast(ubyte)(i % 251);
        b[i] = a[i];
    }
    VisualFrameMetric m;
    computePairMetrics(a, b, 64, 48, 8, true, m);
    assert(m.mad == 0.0);
    assert(m.highDiffRatio == 0.0);

    // Horizontally shifted image by +2px -> high MAD and positive blockMotion
    foreach (y; 0 .. 48) {
        foreach (x; 0 .. 64) {
            int sx = (x >= 2) ? x - 2 : 0;
            a[y * 64 + x] = cast(ubyte)(((x * 13 + y * 7) % 200) + 20);
            b[y * 64 + x] = cast(ubyte)(((sx * 13 + y * 7) % 200) + 20);
        }
    }
    computePairMetrics(a, b, 64, 48, 8, true, m);
    assert(m.mad > 10.0);
    assert(m.blockMotion > 0.5);
}
