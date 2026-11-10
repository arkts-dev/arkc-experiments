/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { readdirSync, readFileSync, statSync } from 'node:fs'
import { join } from 'node:path'
import { argv } from 'node:process'
import { BridgesMap, parseBridgeFile, parseNativeModuleFile } from './parseBridgeFiles'

const kTypesMap = new Map<string, string[]>([
    ['pointer', ['KNativePointer']],
    ['float32', ['KFloat']],
    ['boolean', ['KBoolean']],
    ['object', ['KVMObjectHandle']],
    ['int32', ['KInt', 'KUInt']],
    ['String', ['KStringPtr']],
    ['String|undefined', ['KStringPtr']],
    ['Array<String>', ['KStringList']],
    ['FixedArray<float>', ['KFloat*']],
    ['FixedArray<int>', ['KInt*']],
    ['ArrayBuffer', ['KInteropBuffer']],
    ['ArrayBuffer|undefined', ['KInteropBuffer']],
    ['FixedArray<int>|undefined', ['KInt*']],
    ['FixedArray<float>|undefined', ['KFloat*']],
    ['FixedArray<float32>', ['KFloat*']],
])

function main(nativeModulePath: string, bridgesPath: string) {
    const nmFile = readFileSync(nativeModulePath, 'utf-8')
    const files = readdirSync(bridgesPath, { recursive: true })
        .flatMap(filePath => {
            filePath = join(bridgesPath, filePath as string)
            if (statSync(filePath).isDirectory()) {
                return []
            }
            return [readFileSync(filePath, 'utf-8')]
        })

    const nmBridgesSignatures: Map<string, BridgesMap> = parseNativeModuleFile(nmFile)
    const ccBridgesSignatures: BridgesMap = new Map()
    files.forEach(it => parseBridgeFile(it, ccBridgesSignatures))

    let nmBridgesNumber = 0
    let ccImplemented = 0
    let ccWrongSignature = 0
    for (const [className, methodsMap] of nmBridgesSignatures) {
        for (const [methodName, methodDeclaration] of methodsMap) {
            nmBridgesNumber++;
            const methodFQName = methodDeclaration.functionName.fqName
            const methodSignature = methodDeclaration.functionSignature

            const functionImplementation = ccBridgesSignatures.get(methodFQName)
            if (!functionImplementation) {
                console.error("Not implemented cc bridge for: " + methodFQName)
                continue
            }

            ccImplemented++

            if (functionImplementation.functionSignature.numArgs != methodSignature.numArgs) {
                ccWrongSignature++
                console.error("Different number of args for: " + methodFQName)
                continue
            }

            const signatureErrors: string[] = []
            for (let i = 0; i < methodDeclaration.functionSignature.args.length; ++i) {
                const nmArg = methodDeclaration.functionSignature.args[i]
                const ccArg = functionImplementation.functionSignature.args[i]
                const mappings = kTypesMap.get(nmArg.type)
                if ((mappings && mappings.every(m => m !== ccArg.type)) || (!mappings && nmArg.type !== ccArg.type)) {
                    signatureErrors.push(`argument ${i}: ${nmArg.type} /= ${ccArg.type}`)
                }
            }
            if (signatureErrors.length) {
                console.error("Signature is not correct for: " + methodFQName)
                signatureErrors.forEach(err => {
                    console.error('  ' + err)
                })
                ccWrongSignature++
            }
        }
    }

    console.log('\n-----------------')
    console.log('Results:')
    console.log(`Implemented cc bridges: ${ccImplemented}/${nmBridgesNumber} (${(100 * ccImplemented / nmBridgesNumber).toFixed(2)} %)`)
    console.log(`Implemented cc bridges with right signatures: ${ccImplemented - ccWrongSignature}/${ccImplemented} (${(100 * (ccImplemented - ccWrongSignature) / ccImplemented).toFixed(2)} %)`)
    console.log('-----------------')

    if (ccWrongSignature || (nmBridgesNumber - ccImplemented)) {
        process.exitCode = -1
    }
}

main(argv[2], argv[3])
