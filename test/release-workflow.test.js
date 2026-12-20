const test = require("node:test");
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");

const workflow = readFileSync(
  join(__dirname, "../.github/workflows/release.yml"),
  "utf8",
);

test("draft release commands target the repository without a checkout", () => {
  assert.match(
    workflow,
    /gh release create "\$TAG" "\$\{files\[@\]\}" \\\s+--repo "\$GITHUB_REPOSITORY"/,
  );
  assert.match(
    workflow,
    /gh release view "\$TAG" --repo "\$GITHUB_REPOSITORY"/,
  );
});
