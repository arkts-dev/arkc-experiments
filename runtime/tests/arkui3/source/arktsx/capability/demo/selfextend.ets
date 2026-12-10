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

// A program that adds features to itself when prompted.
//
// It is the whole loop, in one file: a request in words goes to a model, the
// answer goes through the compiler's gates, a rejection goes back to the model
// as the next prompt, and only an accepted module is installed — and written to
// disk, so the feature is still there next launch with no model in the loop.
//
//   npm run demo                                    # the scripted story
//   CLI_ARGS="convert miles to kilometres" npm run demo
//
// The model here is `ScriptedModel`, a table of answers. That is deliberate: it
// makes the loop runnable, and testable, with no network and no credentials. A
// real model is the same one method — see `ExtensionModel` — and the line below
// that prints the prompt shows exactly what one would be asked.

import { Type } from "arkruntime";

import { Process } from "arktsx.io"
import {
    CapabilityRegistry, ExtensionHost, HostFunction, ScriptedModel,
    ExtensionStore, recordNameOfClass, extensionPrompt, AcquisitionResult, AcquiredFeature,
} from "arktsx.capability"
import { DemoTools } from "./demohost"

const STORE_DIR = "/tmp/arktsx-selfextend"

const FAHRENHEIT = `module fahrenheit_to_celsius

fn fahrenheitToCelsius(f: f64) -> f64 {
  return (f - 32.0) * 5.0 / 9.0
}
`

/** The first attempt calls a host function the host never granted. */
const FAHRENHEIT_WRONG = `module fahrenheit_to_celsius

fn fahrenheitToCelsius(f: f64) -> f64 {
  let exact = (f - 32.0) * 5.0 / 9.0
  return roundTo(exact, 2L)
}
`

const CART = `module cart_total

fn cartTotal(subtotal: i64, percentOff: i64) -> i64 {
  let discount = subtotal * percentOff / 100L
  return subtotal - discount
}
`

/** The same feature name, a better body — an upgrade, not a second feature. */
const CART_BETTER = `module cart_total

extern maxOf(a: i64, b: i64) -> i64 = "app.DemoTools.maxOf"

fn cartTotal(subtotal: i64, percentOff: i64) -> i64 {
  let discount = subtotal * percentOff / 100L
  return maxOf(subtotal - discount, 0L)
}
`

function appHost(): ExtensionHost {
    const record = recordNameOfClass(Type.of(new DemoTools()))
    return new ExtensionHost([
        new HostFunction("absOf", record, "absOf", ["i64"], "i64"),
        new HostFunction("maxOf", record, "maxOf", ["i64", "i64"], "i64"),
        new HostFunction("minOf", record, "minOf", ["i64", "i64"], "i64"),
        new HostFunction("roundTo", record, "roundTo", ["f64", "i64"], "f64"),
    ])
}

function model(): ScriptedModel {
    return new ScriptedModel()
        .replies("convert a fahrenheit temperature to celsius", [FAHRENHEIT_WRONG, FAHRENHEIT])
        .replies("the total of a cart given a subtotal in cents and a discount percent", [CART])
        .replies("the same cart total, but never below zero", [CART_BETTER])
}

function i64Args(values: long[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) {
        args[i] = values[i]
    }
    return args
}

function f64Args(values: double[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) {
        args[i] = values[i]
    }
    return args
}

function ask(registry: CapabilityRegistry, request: string): AcquiredFeature | undefined {
    console.log(`\n> ${request}`)
    const result = registry.acquire(request)
    const failure = result.failure
    if (failure !== undefined) {
        console.log(`  no feature after ${failure.attempts} attempt(s): ${failure.lastError}`)
        console.log("  the prompt a model would receive:")
        console.log(extensionPrompt(registry.host, request, failure.lastError).split("\n").map((line: string): string => `    ${line}`).join("\n"))
        return undefined
    }
    const feature = result.feature!
    for (const repair of feature.repairs) {
        console.log(`  attempt ${feature.attempts - feature.repairs.length} rejected: ${repair}`)
    }
    console.log(`  installed '${feature.name}' in ${feature.attempts} attempt(s): ${feature.functionNames.join(", ")}`)
    return feature
}

export function main(): void {
    const store = new ExtensionStore(STORE_DIR)
    const registry = new CapabilityRegistry(appHost(), model(), store)

    console.log("=== self-extending app ===")
    const already = registry.loadInstalled()
    console.log(already.length === 0
        ? "features at startup: none yet — this store is new"
        : `features at startup (written by an earlier run): ${registry.names().join(", ")}`)

    const requested = Process.current().getEnv("CLI_ARGS").trim()
    if (requested.length > 0) {
        ask(registry, requested)
    } else {
        ask(registry, "convert a fahrenheit temperature to celsius")
        ask(registry, "the total of a cart given a subtotal in cents and a discount percent")
        ask(registry, "the same cart total, but never below zero")
    }

    const fahrenheit = registry.feature("fahrenheit_to_celsius")
    if (fahrenheit !== undefined) {
        console.log(`\nfahrenheitToCelsius(212.0) = ${fahrenheit.invoke("fahrenheitToCelsius", f64Args([212.0])) as double}`)
        console.log(`fahrenheitToCelsius(98.6)  = ${fahrenheit.invoke("fahrenheitToCelsius", f64Args([98.6])) as double}`)
    }
    const cart = registry.feature("cart_total")
    if (cart !== undefined) {
        console.log(`cartTotal(2000, 10) = ${cart.invoke("cartTotal", i64Args([2000, 10])) as long}`)
        console.log(`cartTotal(500, 120) = ${cart.invoke("cartTotal", i64Args([500, 120])) as long}   // clamped, the upgrade's doing`)
    }

    console.log(`\nfeatures now: ${registry.names().join(", ")}`)
    console.log(`written to ${STORE_DIR}`)

    // The next launch: a registry with no model at all, reading what is on disk.
    const fresh = new CapabilityRegistry(appHost(), new ScriptedModel(), store)
    const remembered = fresh.loadInstalled()
    console.log(`\n--- next launch (no model, no compiler) ---`)
    console.log(`loaded: ${remembered.join(", ")}`)
    const reloaded = fresh.feature("cart_total")
    if (reloaded !== undefined) {
        console.log(`cartTotal(2000, 10) = ${reloaded.invoke("cartTotal", i64Args([2000, 10])) as long}`)
    }
}
