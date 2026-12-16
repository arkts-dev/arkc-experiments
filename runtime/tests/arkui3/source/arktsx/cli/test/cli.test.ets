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
import { Cli, Command, Args, OptionDef, PositionalDef, ArgType } from "arktsx.cli"
import { parse } from "arktsx.cli"

export function main(): void {
    suite("Cli basic options") {

        test("flag parsing") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose output")
                .flag("quiet", "q", "Quiet mode")

            const result = cli.parse(["test", "--verbose", "-q"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isTrue(result.args.flag("verbose"), "verbose should be true")
            Assert.isTrue(result.args.flag("quiet"), "quiet should be true")
        }

        test("combined short flags") {
            const cli = new Cli("test")
                .flag("alpha", "a", "Alpha")
                .flag("beta", "b", "Beta")
                .flag("gamma", "c", "Gamma")

            const result = cli.parse(["test", "-abc"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isTrue(result.args.flag("alpha"), "alpha should be true")
            Assert.isTrue(result.args.flag("beta"), "beta should be true")
            Assert.isTrue(result.args.flag("gamma"), "gamma should be true")
        }

        test("flag default false") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")

            const result = cli.parse(["test"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isFalse(result.args.flag("verbose"), "verbose should default to false")
        }

        test("--no-flag negation") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")

            const result = cli.parse(["test", "--no-verbose"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isFalse(result.args.flag("verbose"), "verbose should be false after --no-verbose")
        }
    }

    suite("Cli typed options") {

        test("string option") {
            const cli = new Cli("test")
                .stringOption("host", "h", "Host address")
                .stringOption("name", "n", "Name", "default-name")

            const result = cli.parse(["test", "--host", "example.com"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.equal(result.args.getString("host")!, "example.com", "host should be example.com")
            Assert.equal(result.args.getString("name")!, "default-name", "name should use default")
        }

        test("string option with equals syntax") {
            const cli = new Cli("test")
                .stringOption("host", "h", "Host")

            const result = cli.parse(["test", "--host=localhost"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.equal(result.args.getString("host")!, "localhost", "host should be localhost")
        }

        test("int option") {
            const cli = new Cli("test")
                .intOption("port", "p", "Port number", 8080)
                .intOption("workers", "w", "Worker count")

            const result = cli.parse(["test", "--port", "3000", "--workers", "4"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.equal(result.args.getInt("port")!, 3000, "port should be 3000")
            Assert.equal(result.args.getInt("workers")!, 4, "workers should be 4")
        }

        test("int option with default via env") {
            const cli = new Cli("test")
                .intOption("port", "p", "Port", 8080)

            const result = cli.parse(["test"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.equal(result.args.getInt("port")!, 8080, "port should default to 8080")
        }

        test("float option") {
            const cli = new Cli("test")
                .floatOption("timeout", "t", "Timeout")
                .floatOption("factor", "f", "Factor", 1.5)

            const result = cli.parse(["test", "--timeout", "2.5"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isTrue(Math.abs(result.args.getFloat("timeout")! - 2.5) < 0.001, "timeout should be 2.5")
            Assert.isTrue(Math.abs(result.args.getFloat("factor")! - 1.5) < 0.001, "factor should default to 1.5")
        }
    }

    suite("Cli positional arguments") {

        test("required positional") {
            const cli = new Cli("test")
                .argument("input", "Input file")
                .argument("output", "Output file", false)

            const result = cli.parse(["test", "in.txt", "out.txt"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.equal(result.args.positional("input")!, "in.txt", "input should be in.txt")
            Assert.equal(result.args.positional("output")!, "out.txt", "output should be out.txt")
        }

        test("missing required positional") {
            const cli = new Cli("test")
                .argument("input", "Input file")

            const result = cli.parse(["test"])

            Assert.isTrue(result.error !== undefined, "Should have error for missing required arg")
        }

        test("positionalAt access") {
            const cli = new Cli("test")
                .argument("first", "First")
                .argument("second", "Second", false)

            const result = cli.parse(["test", "a", "b", "c"])

            Assert.equal(result.args.positionalAt(0)!, "a", "index 0 should be a")
            Assert.equal(result.args.positionalAt(1)!, "b", "index 1 should be b")
            Assert.equal(result.args.positionalAt(2)!, "c", "index 2 should be c")
        }
    }

    suite("Cli subcommands") {

        test("subcommand dispatch") {
            let buildCalled: boolean = false
            let buildTarget: string = ""

            const buildCmd = new Command("build", "Build the project")
                .stringOption("target", "t", "Build target", "release")
                .action((args: Args) => {
                    buildCalled = true
                    buildTarget = args.getString("target")!
                })

            const cli = new Cli("test")
                .addCommand(buildCmd)

            const result = cli.parse(["test", "build", "--target", "debug"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isTrue(result.matchedCommand !== undefined, "Should match build command")
            Assert.isTrue(result.matchedCommand!.name === "build", "Should match build")

            const cmd = result.matchedCommand!
            // @SuppressWarnings("constant-condition")
            if (cmd !== undefined && cmd.hasAction()) {
                cmd.runAction(result.args)
            }
            Assert.isTrue(buildCalled, "Build action should be called")
            Assert.equal(buildTarget, "debug", "target should be debug")
        }

        test("subcommand with default options") {
            const serveCmd = new Command("serve", "Start server")
                .intOption("port", "p", "Port", 3000)
                .flag("debug", "d", "Debug mode")
                .action((_: Args) => {})

            const cli = new Cli("test")
                .addCommand(serveCmd)

            const result = cli.parse(["test", "serve"])

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.equal(result.args.getInt("port")!, 3000, "port should default to 3000")
            Assert.isFalse(result.args.flag("debug"), "debug should default to false")
        }

        test("subcommand with positional arguments") {
            const buildCmd = new Command("build", "Build")
                .argument("target", "Build target")
                .action((args: Args) => {})

            const cli = new Cli("test")
                .addCommand(buildCmd)

            const result = cli.parse(["test", "build", "release"])

            Assert.isTrue(result.error === undefined, "Should not error")
            Assert.isTrue(result.matchedCommand !== undefined, "Should match build")
            Assert.equal(result.args.positional("target")!, "release", "target should be release")
        }

        test("global options before subcommand") {
            const buildCmd = new Command("build", "Build")
                .stringOption("target", "t", "Target", "release")
                .action((_: Args) => {})

            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")
                .addCommand(buildCmd)

            const result = cli.parse(["test", "--verbose", "build", "--target", "debug"])

            Assert.isTrue(result.error === undefined, "Should not error")
            Assert.isTrue(result.args.flag("verbose"), "verbose should be true")
            Assert.isTrue(result.matchedCommand !== undefined, "Should match build")
            Assert.equal(result.args.getString("target")!, "debug", "target should be debug")
        }

        test("unknown subcommand error") {
            const buildCmd = new Command("build", "Build")
            const cli = new Cli("test")
                .addCommand(buildCmd)

            const result = cli.parse(["test", "unknown"])

            Assert.isTrue(result.error !== undefined, "Should have error for unknown subcommand")
        }
    }

    suite("Cli error handling") {

        test("unknown long option") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")

            const result = cli.parse(["test", "--unknown"])

            Assert.isTrue(result.error !== undefined, "Should have error for unknown option")
        }

        test("unknown short option") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")

            const result = cli.parse(["test", "-x"])

            Assert.isTrue(result.error !== undefined, "Should have error for unknown short option")
        }

        test("missing required option") {
            const cli = new Cli("test")
                .stringOption("config", "c", "Config file")

            const result = cli.parse(["test"])

            Assert.isTrue(result.error !== undefined,
                "Should have error for missing required --config")
        }
    }

    suite("Cli help generation") {

        test("help text includes options") {
            const cli = new Cli("mytool")
                .description("My tool")
                .version("2.0.0")
                .flag("verbose", "v", "Verbose output")
                .stringOption("host", "h", "Host address", "localhost")
                .intOption("port", "p", "Port number")
                .argument("input", "Input file")

            const help = cli.help()

            Assert.isTrue(help.includes("mytool"), "Help should include tool name")
            Assert.isTrue(help.includes("My tool"), "Help should include description")
            Assert.isTrue(help.includes("2.0.0"), "Help should include version")
            Assert.isTrue(help.includes("--verbose"), "Help should include verbose option")
            Assert.isTrue(help.includes("--host"), "Help should include host option")
            Assert.isTrue(help.includes("--port"), "Help should include port option")
            Assert.isTrue(help.includes("Verbose output"), "Help should include verbose description")
            Assert.isTrue(help.includes("localhost"), "Help should include default value")
            Assert.isTrue(help.includes("required"), "Help should mark required option")
            Assert.isTrue(help.includes("<input>"), "Help should include positional")
        }

        test("help text includes subcommands") {
            const cli = new Cli("mytool")

            const build = new Command("build", "Build the project")
            cli.addCommand(build)

            const serve = new Command("serve", "Start server")
            cli.addCommand(serve)

            const help = cli.help()
            Assert.isTrue(help.includes("build"), "Help should include build command")
            Assert.isTrue(help.includes("serve"), "Help should include serve command")
            Assert.isTrue(help.includes("Commands:"), "Help should have commands section")
        }
    }

    suite("Cli allowUnknownOptions") {

        test("unknown long option tolerated") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")
                .allowUnknownOptions()

            const result = cli.parse(["test", "--verbose", "--extra", "value", "--debug"])

            Assert.isTrue(result.error === undefined, "Should not error")
            Assert.isTrue(result.args.flag("verbose"), "verbose should be true")
            Assert.isTrue(result.args.hasUnknown(), "Should have unknown options")
            Assert.isTrue(result.args.unknownOptions().length === 3, "Should collect 3 unknown tokens")
        }

        test("unknown short option tolerated") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")
                .allowUnknownOptions()

            const result = cli.parse(["test", "-vx"])

            Assert.isTrue(result.error === undefined, "Should not error")
            Assert.isTrue(result.args.flag("verbose"), "verbose should be true")
            Assert.isTrue(result.args.hasUnknown(), "Should have unknown short flag")
        }

        test("default strict rejects unknown") {
            const cli = new Cli("test")
                .flag("verbose", "v", "Verbose")

            const result = cli.parse(["test", "--unknown"])

            Assert.isTrue(result.error !== undefined, "Should error on unknown")
        }

        test("allowUnknownOptions on subcommand") {
            const cmd = new Command("run", "Run something")
                .flag("verbose", "v", "Verbose")
                .allowUnknownOptions()
                .action((_: Args) => {})

            const cli = new Cli("test")
                .addCommand(cmd)

            const result = cli.parse(["test", "run", "--verbose", "--passthrough"])

            Assert.isTrue(result.error === undefined, "Should not error")
            Assert.isTrue(result.args.flag("verbose"), "verbose should be true")
            Assert.isTrue(result.args.hasUnknown(), "Should have unknown from subcommand")
        }

        test("explicit allowUnknownOptions(false) is strict") {
            const cli = new Cli("test")
                .allowUnknownOptions(true)
                .allowUnknownOptions(false)

            const result = cli.parse(["test", "--unknown"])

            Assert.isTrue(result.error !== undefined, "Should error after explicit false")
        }
    }

    suite("Parser standalone") {

        test("parse with flags and options") {
            const result = parse(
                ["tool", "--verbose", "--host", "test.com", "-p", "3000", "input.txt"],
                [
                    new OptionDef("verbose", "v", ArgType.FLAG, "Verbose", "false", true, false),
                    new OptionDef("host", "h", ArgType.STRING, "Host", "", false, true),
                    new OptionDef("port", "p", ArgType.INT, "Port", "8080", true, false)
                ],
                [
                    new PositionalDef("file", "Input file", true)
                ],
                [],
                false
            )

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isTrue(result.args.flag("verbose"), "verbose should be true")
            Assert.equal(result.args.getString("host")!, "test.com", "host should be test.com")
            Assert.equal(result.args.getInt("port")!, 3000, "port should be 3000")
            Assert.equal(result.args.positional("file")!, "input.txt", "file should be input.txt")
        }

        test("parse with -- terminator") {
            const result = parse(
                ["tool", "--verbose", "--", "--not-a-flag"],
                [
                    new OptionDef("verbose", "v", ArgType.FLAG, "Verbose", "false", true, false)
                ],
                [
                    new PositionalDef("extra", "Extra", false)
                ],
                [],
                false
            )

            Assert.isTrue(result.error === undefined, "Should not have error")
            Assert.isTrue(result.args.flag("verbose"), "verbose should be true")
            Assert.equal(result.args.positional("extra")!, "--not-a-flag",
                "extra should be --not-a-flag (treated as positional)")
        }
    }
}
