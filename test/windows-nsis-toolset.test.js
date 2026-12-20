"use strict";

const assert = require("node:assert/strict");
const {
  access,
  mkdir,
  mkdtemp,
  readFile,
  rm,
  stat,
  writeFile,
} = require("node:fs/promises");
const { tmpdir } = require("node:os");
const { dirname, join } = require("node:path");
const test = require("node:test");
const { withNativeNsisBundle } = require("../scripts/build-windows-release");

test("Windows packaging stages the direct NSIS compiler and removes it on failure", async () => {
  const bundlePath = await mkdtemp(join(tmpdir(), "utsav-nsis-fixture-"));
  const files = [
    ["windows/Bin/makensis.exe", "compiler"],
    ["windows/Plugins/x86-unicode/nsisunz.dll", "plugin"],
    ["windows/Contrib/Graphics/Wizard/nsis3-metro.bmp", "wizard"],
    ["elevate.exe", "elevation helper"],
    ["makensis.cmd", "wrapper"],
  ];
  let stagedPath;

  try {
    for (const [file, contents] of files) {
      const filePath = join(bundlePath, file);
      await mkdir(dirname(filePath), { recursive: true });
      await writeFile(filePath, contents);
    }

    await assert.rejects(
      withNativeNsisBundle(
        join(bundlePath, "makensis.cmd"),
        async (directory) => {
          stagedPath = directory;
          for (const [file, contents] of files.slice(0, -1)) {
            assert.equal(
              await readFile(
                join(directory, file.replace(/^windows\//, "")),
                "utf8",
              ),
              contents,
            );
          }
          await access(join(directory, "Bin", "makensis.exe"));
          await access(join(directory, "elevate.exe"));
          await assert.rejects(stat(join(directory, "makensis.cmd")), {
            code: "ENOENT",
          });
          throw new Error("simulated packaging failure");
        },
      ),
      /simulated packaging failure/,
    );

    await assert.rejects(stat(stagedPath), { code: "ENOENT" });
  } finally {
    await rm(bundlePath, { recursive: true, force: true });
  }
});

test("Windows packaging leaves an already-native NSIS compiler unchanged", async () => {
  await withNativeNsisBundle("makensis.exe", async (directory) => {
    assert.equal(directory, null);
  });
});
