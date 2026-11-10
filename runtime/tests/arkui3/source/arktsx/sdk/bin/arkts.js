const fs = require("node:fs");

const candidates = [
  `${__dirname}/../node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/arkts/dist/arkts.cjs`,
  `${__dirname}/../../../node_modules/@idlizer/ui2abc/dest/node_modules/@koalaui/arkts/dist/arkts.cjs`
]

for (const candidate of candidates) {
  if (fs.existsSync(candidate)) {
    module.exports = require(candidate);
    return;
  }
}

throw new Error("Could not find arkts.cjs in any of the expected locations. Tried " + candidates.join(", "));