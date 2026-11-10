import { Assert, suite, test } from "@koalaui/harness"
import { PointerEvent, MultiPointerEvent, PointerEventType, MouseEventButton } from "arktsx.graphics"

export function main(): void {
    suite("Pointer event overrides") {
        test("copy preserves unspecified fields") {
            const original = new PointerEvent(1, 2, 3, 4, 5, 6, PointerEventType.Move, MouseEventButton.ButtonLeft, 7)
            const copy = original.copy({ x: 20 })
            Assert.equal(copy.x, 20)
            Assert.equal(copy.y, 2)
            Assert.equal(copy.componentGlobalX, 3)
            Assert.equal(copy.timestamp, 7)
            Assert.equal(original.x, 1)
            Assert.equal(original.copy().x, 1)
        }
        test("multi-pointer copy clones coordinate arrays") {
            const original = new MultiPointerEvent([1], [2], 3, 4, [5], [6], 0, PointerEventType.Move, 7)
            const copy = original.copy({ xValues: [20], y: 30 })
            Assert.equal(copy.xValues[0], 20)
            Assert.equal(copy.y, 30)
            Assert.equal(copy.yValues[0], 2)
            copy.yValues[0] = 40
            Assert.equal(original.yValues[0], 2)
        }
    }
}
