import { InMemoryAbcLinker } from "arkruntime";

import { assemble } from "arktsx.assembler"

// Call stdlib std.core.Math.max:(f64,f64) -> 42.0
const PA = ".language eTS\n\n" +
    ".record std.core.Math <external>\n" +
    ".function f64 std.core.Math.max(f64 a0, f64 a1) <external>\n\n" +
    ".record Test {\n}\n\n" +
    ".function f64 Test.answer() <static, access.function=public> {\n" +
    "    fldai.64 40.0\n" +
    "    sta.64 v0\n" +
    "    fldai.64 42.0\n" +
    "    sta.64 v1\n" +
    "    lda.64 v0\n" +
    "    lda.64 v1\n" +
    "    call.acc.short std.core.Math.max:(f64,f64), v1, 0x1\n" +
    "    return.64\n" +
    "}\n"

export function main(): void {
    const abc = assemble(PA)
    const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
    const cls = linker.loadClass("Test", true)
    const method = cls.getStaticMethod("answer")
    console.log("STDLIB=" + (method!.invoke() as double).toString())
    abc.close()
}
