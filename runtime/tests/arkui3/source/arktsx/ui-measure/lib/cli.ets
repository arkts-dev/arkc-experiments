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

/**
 * The harness CLI. Args arrive via the CLI_ARGS env var (getArgv()) — the
 * workspace's standard for `arkts run` entries. The first token is the
 * program name (consumed like real argv), then the subcommand:
 *
 *   CLI_ARGS="ui-measure assess --profile profiles/jp.json \
 *             --case ../a2ui-browser/cases/01-buttons.json \
 *             --out build/measure/artifacts [--theme dark] [--judge]" \
 *   LD_LIBRARY_PATH=../.packages arkts run lib/main.ets --no-build
 *
 * Corpus-level workflows (measure/check/report) live in scripts/ — they shell
 * this assess command once per case file.
 */

import { Args, Cli, Command } from "arktsx.cli"
import { readFileSync } from "arktsx.io"
import { runAssess, runAssessImage, runAssessTree } from "./measureDriver"
import { ProfileError, MeasureProfile, parseMeasureProfile } from "./profileJson"

export function buildMeasureCli(): Cli {
    const cli = new Cli("ui-measure")
        .description("Aesthetics harness: a profile plus an a2ui case, a grasp-style tree dump, or a screenshot PNG in; an aesthetics verdict (feature vector, overall score, suggestions) out")

    const assess = new Command("assess")
        .description("Measure one input (case / tree dump / screenshot) and print its aesthetics verdict")
        .stringOption("profile", "", "Aesthetic profile JSON (profiles/us.json, eu, cn, jp)", "")
        .stringOption("case", "", "Path to the a2ui case file (.json/.jsonl)", "")
        .stringOption("tree", "", "Path to a grasp-style tree dump JSON (from `grasp screen`)", "")
        .stringOption("image", "", "Path to a screenshot PNG", "")
        .stringOption("out", "", "Directory for artifacts (PNG + hierarchy dump)", "build/measure/artifacts")
        .stringOption("theme", "", "Theme override: light or dark (default: the profile's theme)", "")
        .flag("judge", "", "Enable the L3 vision judge (wiring from env or the profile's judge block)")
        .action((args: Args) => { dispatchAssess(args) })
    cli.addCommand(assess)
    return cli
}

function dispatchAssess(args: Args): void {
    const profilePath = args.getString("profile")
    const casePath = args.getString("case")
    const treePath = args.getString("tree")
    const imagePath = args.getString("image")
    if (profilePath === undefined || profilePath.length === 0) {
        usageExit("assess: --profile <profile.json> is required")
    }
    const inputCount = (casePath !== undefined && casePath.length > 0 ? 1 : 0) +
        (treePath !== undefined && treePath.length > 0 ? 1 : 0) +
        (imagePath !== undefined && imagePath.length > 0 ? 1 : 0)
    if (inputCount !== 1) {
        usageExit("assess: exactly one of --case, --tree or --image is required")
    }
    const outDir = args.getString("out") ?? "build/measure/artifacts"
    const theme = args.getString("theme")
    const judge = args.flag("judge")

    let profile: MeasureProfile | undefined = undefined
    try {
        profile = parseMeasureProfile(readFileSync(profilePath!))
    } catch (failure) {
        if (failure instanceof ProfileError) {
            usageExit(`${profilePath}: ${failure.message}`)
        }
        usageExit(`assess: cannot read profile '${profilePath}': ${failure}`)
    }
    if (profile === undefined) {
        usageExit(`assess: profile '${profilePath}' failed to load`)
    }
    if (casePath !== undefined && casePath.length > 0) {
        runAssess(profile!, casePath, outDir, theme, judge)
    } else if (treePath !== undefined && treePath.length > 0) {
        runAssessTree(profile!, treePath, outDir, theme, judge)
    } else {
        runAssessImage(profile!, imagePath!, outDir, theme, judge)
    }
}

function usageExit(message: string): void {
    console.error(`[UI-MEASURE] usage error: ${message}`)
    new StdProcess.ProcessManager().exit(2)
}
