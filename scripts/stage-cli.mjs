import { copyFileSync, existsSync, mkdirSync, chmodSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, "..");
const isWin = process.platform === "win32";
const exeName = isWin ? "perfalyzer.exe" : "perfalyzer";
const srcBin = join(repoRoot, "bin", exeName);
const destDir = join(repoRoot, "apps", "desktop", "src-tauri", "resources", "bin");
const destBin = join(destDir, exeName);

mkdirSync(destDir, { recursive: true });

if (existsSync(srcBin)) {
  copyFileSync(srcBin, destBin);
  if (!isWin) {
    chmodSync(destBin, 0o755);
  }
  console.log(`[stage-cli] Staged ${srcBin} -> ${destBin}`);
} else {
  console.warn(
    `[stage-cli] Warning: ${srcBin} not found. Run 'dub build --compiler=ldc2 --build=release' first to bundle the native engine.`
  );
}
