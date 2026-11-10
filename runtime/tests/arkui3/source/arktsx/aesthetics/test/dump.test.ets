/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { Assert, suite, test } from "@koalaui/harness"
import { AestheticAxis, assessDump, dumpToBoxes } from "arktsx.aesthetics"

// A minimal ComponentHierarchyDumper fixture (DUMP_SCHEMA_VERSION 1). The text
// node's `backgroundColor` is its *text* color (the dumper copies style.color,
// and a TextCoreNode's style.color is its text color) — the parser must treat
// it as foreground and inherit the container's fill as background.
const DUMP = `{
  "id": "n_1",
  "type": "Component",
  "visible": false,
  "bounds": { "x": 0, "y": 0, "width": 0, "height": 0 },
  "children": [
    {
      "id": "n_2",
      "type": "Window",
      "visible": true,
      "backgroundColor": "ffffff",
      "bounds": { "x": 0, "y": 0, "width": 400, "height": 300 },
      "children": [
        {
          "id": "n_3",
          "type": "Container",
          "visible": true,
          "backgroundColor": "161a26",
          "foregroundColor": "ebf0f8",
          "bounds": { "x": 0, "y": 0, "width": 400, "height": 60 },
          "children": [
            {
              "id": "n_4",
              "type": "text",
              "visible": true,
              "text": "Title",
              "backgroundColor": "ebf0f8",
              "bounds": { "x": 16, "y": 16, "width": 100, "height": 28 }
            }
          ]
        }
      ]
    }
  ],
  "schemaVersion": 1
}`

export function main(): void {
    suite("Hierarchy dump parsing (offline L0)") {
        test("dumpToBoxes reconstructs geometry and text-vs-background contrast") {
            const boxes = dumpToBoxes(DUMP)
            Assert.equal(boxes.length, 4)
            const textBoxes = boxes.filter((b) => b.hasText)
            Assert.equal(textBoxes.length, 1)
            const title = textBoxes[0]
            Assert.equal(title.text, "Title")
            // Text color (mislabeled backgroundColor) becomes the foreground;
            // the nearest non-text ancestor fill (the dark container) is the
            // background — so the light-on-dark title is high contrast.
            Assert.equal(title.foreground, "ebf0f8")
            Assert.equal(title.background, "161a26")
            Assert.isTrue(title.contrast > 4.5)
            Assert.equal(title.x, 16)
            Assert.equal(title.width, 100)
        }
        test("assessDump scores a serialized tree with no live component walk") {
            const report = assessDump(DUMP, "dump-case", [4, 8, 12, 16, 24, 32])
            Assert.isTrue(report !== undefined)
            const r = report!
            // The single text pair passes AA, so contrast is 1.0; alignment is
            // assessed (two boxes share an edge); spacing is honestly -1 — the
            // fixture has no sibling gaps to measure.
            Assert.equal(r.scoreFor(AestheticAxis.CONTRAST), 1.0)
            Assert.isTrue(r.scoreFor(AestheticAxis.ALIGNMENT) >= 0.0)
            Assert.equal(r.scoreFor(AestheticAxis.SPACING), -1.0)
        }
    }
}
