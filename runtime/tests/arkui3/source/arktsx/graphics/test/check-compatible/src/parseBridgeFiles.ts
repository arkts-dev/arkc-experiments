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

interface BridgeFQName {
    fqName: string,
    methodName: string,
    className: string,
    namespaceName?: string
}

interface BridgeSignature {
    numArgs: number,
    args: { name?: string, type: string }[],
    returnType: string
}

interface BridgeInfo {
    functionName: BridgeFQName,
    functionSignature: BridgeSignature
}

export type BridgesMap = Map<string, BridgeInfo>

export function parseNativeModuleFile(nmText: string): Map<string, BridgesMap> {
    const lines = nmText.split('\n')
    const bridgeSignatures: Map<string, BridgesMap> = new Map<string, BridgesMap>()

    const nmRegex = /static native ([a-zA-Z0-9_]+)\(/
    const brackets = new RegExp(`[\(\)]`)
    lines.forEach(line => {
        const result = nmRegex.exec(line)
        if (!result) {
            return
        }

        const functionReturnType = line.slice(line.lastIndexOf(':') + 1).trim()
        const functionArguments = line.split(brackets)[1]
        if (functionArguments) {
            const argsStr = functionArguments.trim().split(",")
            const args = argsStr.flatMap(it => {
                const res = it.replaceAll(" ", "").split(":");
                return { name: res[0], type: res[1] };
            })
            const functionName = result[1].substring(1)
            const fqName = functionName.split("_")
            const bridgeInfo: BridgeInfo = {
                functionName: {
                    fqName: functionName,
                    methodName: fqName.pop() ?? "",
                    className: fqName.pop() ?? "",
                    namespaceName: fqName.pop()
                },
                functionSignature: {
                    numArgs: argsStr.length,
                    args: args,
                    returnType: functionReturnType
                }
            }

            let tmp = bridgeSignatures.get(bridgeInfo.functionName.className)
            if (!tmp) {
                tmp = new Map()
            }
            tmp.set(bridgeInfo.functionName.methodName, bridgeInfo)
            bridgeSignatures.set(bridgeInfo.functionName.className, tmp)
        }
    })

    return bridgeSignatures
}

function parseInteropFunctionSignature(signatureStr: string): [boolean, number] {
    let argsNum = 0
    let isReturnVoid = false
    if (signatureStr.includes("CALL_VOID")) {
        argsNum = 3
        isReturnVoid = true
    } else {
        signatureStr = signatureStr.replaceAll("DIRECT_", "").replaceAll("CTX_", "")
        if (signatureStr.includes("V")) {
            isReturnVoid = true
            argsNum = parseInt(signatureStr.replaceAll("V", ""))
        } else {
            argsNum = parseInt(signatureStr)
        }
    }
    return [isReturnVoid, argsNum]
}

export function parseBridgeFile(bridgeText: string, ccBridgesSignatures: BridgesMap) {
    const lines = bridgeText.split('\n')
    const nmRegex = /KOALA_INTEROP_([a-zA-Z0-9_]+)\(/
    const brackets = new RegExp(`[\(\)]`)
    lines.forEach(line => {
        const resultArray = nmRegex.exec(line)
        if (!resultArray) {
            return
        }

        const [isReturnVoid, argsNum] = parseInteropFunctionSignature(resultArray[1])
        const result = line.replaceAll(" ", "").split(brackets)[1].split(",")
        if (!result) {
            return
        }
        const functionSignature: BridgeSignature = {
            numArgs: 0,
            args: [],
            returnType: ''
        }
        if (result.length > 1) {
            const functionReturnType = isReturnVoid ? "void" : result[1]
            const functionArguments = isReturnVoid ? result.slice(1) : result.slice(2)
            if (!(argsNum == functionArguments.length)) {
                console.warn("Wrong number of function arguments", result)
            }
            functionSignature.numArgs = argsNum
            functionSignature.args = functionArguments.map(it => { return { type: it } })
            functionSignature.returnType = functionReturnType
        }

        const functionName = result[0]
        const fqName = functionName.split("_")
        ccBridgesSignatures.set(functionName, {
            functionName: {
                fqName: functionName,
                methodName: fqName.pop() ?? "",
                className: fqName.pop() ?? "",
                namespaceName: fqName.pop()
            },
            functionSignature: functionSignature
        })
    })
}