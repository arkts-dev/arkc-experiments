/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import {
    ExtensionGenerator, ExtensionStore, ExtensionError,
    parseExtension, moduleAstToJson, moduleAstFromJson, looksLikeAstJson,
    detectInput, identifyExtensionText, ExtensionInput, AST_FORMAT_VERSION, ValueType,
} from "arktsx.capability"
import { hostAuthority, HOST_RECORD, arg1, arg2, arg3 } from "./support"

const SOURCE = `module astsource

extern maxOf(a: i32, b: i32) -> i32 = "${HOST_RECORD}.maxOf"

fn abs(x: i32) -> i32 {
  if x < 0 {
    return 0 - x
  }
  return x
}

fn weighted(a: i32, b: i32) -> i32 {
  let sum = a + b
  return maxOf(sum, abs(a - b))
}

fn half(x: f64) -> f64 {
  return x / 2.0
}
`

/**
 * The AST as a model or another front end would hand it over: no parser
 * involved, no source text. This literal doubles as the format's worked
 * example — `moduleAstToJson` prints the same shape.
 */
const HAND_WRITTEN_AST = `{
  "version": 1,
  "module": "handshape",
  "externs": [
    { "name": "maxOf", "symbol": "${HOST_RECORD}.maxOf",
      "params": [ {"name": "a", "type": "i32"}, {"name": "b", "type": "i32"} ],
      "returns": "i32" }
  ],
  "functions": [
    { "name": "biggest",
      "params": [ {"name": "a", "type": "i32"}, {"name": "b", "type": "i32"} ],
      "returns": "i32",
      "body": [
        { "kind": "let", "name": "winner", "value": {
            "kind": "call", "name": "maxOf",
            "args": [ {"kind": "name", "name": "a"}, {"kind": "name", "name": "b"} ] } },
        { "kind": "if",
          "condition": { "kind": "binary", "op": ">", "left": {"kind": "name", "name": "winner"},
                         "right": {"kind": "int", "value": 100} },
          "body": [ { "kind": "return", "value": {"kind": "int", "value": 100} } ],
          "else": [ { "kind": "return", "value": {"kind": "name", "name": "winner"} } ] }
      ] }
  ]
}`

function expectAstRejection(astJson: string, phase: string, fragment: string): void {
    const generator = new ExtensionGenerator(hostAuthority())
    try {
        const extension = generator.buildAst(astJson)
        Assert.fail(`expected '${phase}' rejection containing '${fragment}', but it compiled`)
    } catch (error) {
        if (!(error instanceof ExtensionError)) {
            throw error
        }
        Assert.equal(error.phase, phase)
        Assert.isTrue(error.message.includes(fragment), `error was: ${error.message}`)
    }
}

export function main(): void {
    suite("capability AST input") {
        test("the parser's AST round-trips through JSON and compiles to the same behaviour") {
            const generator = new ExtensionGenerator(hostAuthority())
            const astJson = moduleAstToJson(parseExtension(SOURCE))
            Assert.isTrue(looksLikeAstJson(astJson))
            Assert.isTrue(astJson.includes(`"version":${AST_FORMAT_VERSION}`))

            const fromSource = generator.build(SOURCE)
            const fromAst = generator.buildAst(astJson)
            Assert.equal(fromAst.invokeInt("abs", arg1(-5)), fromSource.invokeInt("abs", arg1(-5)))
            Assert.equal(fromAst.invokeInt("abs", arg1(7)), 7)
            Assert.equal(fromAst.invokeInt("weighted", arg2(3, 9)), 12)
            Assert.equal(fromAst.invokeInt("weighted", arg2(9, 3)), 12)
            Assert.equal(fromAst.invokeDouble("half", arg1(7.0)), 3.5)
            // Distinct texts, so distinct generations — never the same class.
            Assert.isTrue(fromAst.recordName !== fromSource.recordName)
        }

        test("a hand-written AST compiles, loads and runs") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.buildAst(HAND_WRITTEN_AST)
            Assert.equal(extension.moduleName, "handshape")
            Assert.equal(extension.invokeInt("biggest", arg2(3, 9)), 9)
            Assert.equal(extension.invokeInt("biggest", arg2(400, 9)), 100)
            Assert.isTrue(extension.has("biggest"))
        }

        test("the AST is the only input: a parsed AST need not come from our parser") {
            const generator = new ExtensionGenerator(hostAuthority())
            const reloaded = moduleAstFromJson(moduleAstToJson(parseExtension(SOURCE)))
            Assert.equal(reloaded.name, "astsource")
            Assert.equal(reloaded.functions.length, 3)
            Assert.equal(reloaded.externs.length, 1)
            Assert.equal(reloaded.functions[1].name, "weighted")
            Assert.equal(reloaded.functions[1].body.length, 2)
            Assert.equal(reloaded.functions[0].params[0].name, "x")
        }

        test("identity is a pure function of the text, in either format") {
            const generator = new ExtensionGenerator(hostAuthority())
            const astJson = moduleAstToJson(parseExtension(SOURCE))
            Assert.equal(detectInput(SOURCE), ExtensionInput.Source)
            Assert.equal(detectInput(astJson), ExtensionInput.AstJson)
            Assert.isFalse(looksLikeAstJson("  \n module m"))
            Assert.equal(identifyExtensionText(astJson).moduleName, "astsource")
            Assert.equal(identifyExtensionText(astJson).recordName,
                generator.compileAst(astJson).recordName)
        }

        test("an AST artifact persists and reloads from disk like any other") {
            const generator = new ExtensionGenerator(hostAuthority())
            const store = new ExtensionStore("/tmp/arktsx-capability-ast-store")
            const artifact = generator.compileAst(HAND_WRITTEN_AST)
            store.save(artifact)
            artifact.close()
            Assert.isTrue(store.has("handshape"))
            const reloaded = store.load("handshape")
            Assert.equal(reloaded.invokeInt("biggest", arg2(3, 9)), 9)
            Assert.equal(reloaded.invokeInt("biggest", arg2(400, 9)), 100)
        }

        test("malformed AST documents are rejected with their location") {
            expectAstRejection("{ not json", "ast", "not valid JSON")
            expectAstRejection(`{"version": 2, "module": "m", "functions": []}`, "ast", "this compiler reads 1")
            expectAstRejection(`{"module": "m", "functions": []}`, "ast", "missing 'version'")
            expectAstRejection(`{"version": 1, "module": "m"}`, "ast", "missing 'functions'")
            expectAstRejection(`{"version": 1, "module": "m", "functions": []}`, "ast", "empty")
            expectAstRejection(`{"version": 1, "module": "m", "functions": [
                {"name": "f", "returns": "i32", "body": [{"kind": "jump"}]}]}`,
                "ast", "root.functions[0].body[0]: unknown statement kind 'jump'")
            expectAstRejection(`{"version": 1, "module": "m", "functions": [
                {"name": "f", "returns": "i32", "body": [{"kind": "return",
                 "value": {"kind": "sum", "value": 1}}]}]}`,
                "ast", "unknown expression kind 'sum'")
            expectAstRejection(`{"version": 1, "module": "m", "functions": [
                {"name": "f", "returns": "i32", "body": [{"kind": "return",
                 "value": {"kind": "int", "value": "seven"}}]}]}`,
                "ast", "expected an integer")
            expectAstRejection(`{"version": 1, "module": "m", "functions": [
                {"name": "f", "returns": "i8", "body": [{"kind": "return", "value": {"kind": "int", "value": 1}}]}]}`,
                "ast", "unknown type 'i8'")
        }

        test("an AST faces the same check and authority gates as source") {
            const badType = `{"version": 1, "module": "m", "functions": [
                {"name": "f", "returns": "i32", "body": [{"kind": "return",
                 "value": {"kind": "float", "value": 1.5}}]}]}`
            expectAstRejection(badType, "check", "returns i32, returned f64")

            const unGranted = `{"version": 1, "module": "m",
                "externs": [{"name": "exit", "symbol": "std.core.System.exit",
                             "params": [], "returns": "i32"}],
                "functions": [{"name": "f", "returns": "i32", "body": [
                    {"kind": "return", "value": {"kind": "call", "name": "exit", "args": []}}]}]}`
            expectAstRejection(unGranted, "authority", "'exit' is not in the host's extension API")

            const wrongArity = `{"version": 1, "module": "m",
                "externs": [{"name": "maxOf", "symbol": "${HOST_RECORD}.maxOf",
                             "params": [{"name": "a", "type": "i32"}], "returns": "i32"}],
                "functions": [{"name": "f", "returns": "i32", "body": [
                    {"kind": "return", "value": {"kind": "call", "name": "maxOf", "args": []}}]}]}`
            expectAstRejection(wrongArity, "authority", "takes 2 argument(s), the declaration has 1")
        }
    }
}
