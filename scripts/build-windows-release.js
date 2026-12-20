"use strict";

const { copyFile, cp, mkdtemp, rm, access } = require("node:fs/promises");
const { spawnSync } = require("node:child_process");
const { tmpdir } = require("node:os");
const { basename, dirname, join } = require("node:path");
const { build } = require("../package.json");
const { getMakeNsisPath } = require("app-builder-lib/out/toolsets/windows");

async function withNativeNsisBundle(makensisPath, run) {
  if (basename(makensisPath).toLowerCase() !== "makensis.cmd") {
    return run(null);
  }

  const bundlePath = dirname(makensisPath);
  const windowsPath = join(bundlePath, "windows");
  await access(join(windowsPath, "Bin", "makensis.exe"));
  await access(join(bundlePath, "elevate.exe"));

  const stagedPath = await mkdtemp(join(tmpdir(), "utsav-nsis-"));
  try {
    await cp(windowsPath, stagedPath, { recursive: true });
    await copyFile(
      join(bundlePath, "elevate.exe"),
      join(stagedPath, "elevate.exe"),
    );
    return await run(stagedPath);
  } finally {
    await rm(stagedPath, { recursive: true, force: true });
  }
}

async function main() {
  const { path: makensisPath } = await getMakeNsisPath(build.toolsets.nsis);
  const result = await withNativeNsisBundle(makensisPath, (nsisDirectory) => {
    const env = { ...process.env };
    if (nsisDirectory) {
      env.ELECTRON_BUILDER_NSIS_DIR = nsisDirectory;
    }

    return spawnSync(
      process.execPath,
      [require.resolve("electron-builder/cli.js"), ...process.argv.slice(2)],
      { env, stdio: "inherit" },
    );
  });

  if (result.error) {
    throw result.error;
  }
  process.exitCode = result.status === 0 ? 0 : 1;
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error);
    process.exitCode = 1;
  });
}

module.exports = { withNativeNsisBundle };
