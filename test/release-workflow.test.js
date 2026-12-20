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
    /gh api "repos\/\$GITHUB_REPOSITORY\/releases\?per_page=100"/,
  );
});

test("draft release details are read from the draft-visible releases list", () => {
  assert.match(
    workflow,
    /releases\?per_page=100".*--jq '\.\[\] \| select\(\.tag_name == env\.TAG and \.draft\)/s,
  );
  assert.doesNotMatch(workflow, /releases\/tags\/\$TAG/);
});
