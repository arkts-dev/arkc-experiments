/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

import fs from "fs"
import { exit } from "process"
import { spawnSync } from "child_process"
import chalk from "chalk"
import path from "path"
import url from "url"

const __dirname = path.dirname(url.fileURLToPath(import.meta.url));

class Version {
    constructor(version) {
        let [major, minor, patch] = version.split(/\./).map(x => +x);
        this.major = major;
        this.minor = minor;
        this.patch = patch;
    }

    valueOf() {
        return this.major * 1000 + this.minor * 1000 + this.patch;
    }

    toString() {
        return `${this.major}.${this.minor}.${this.patch}`;
    }
}

export function toIniValue(value) {
    if (typeof value == "string") {
        value = value.replace("'", "\\'");
        return `'${value}'`;
    } else if (Array.isArray(value)) {
        let res = ''
        for (let i in value) {
            res += toIniValue(value[i]) + (i < value.length - 1 ? ', ' : '')
        }
        return '[' + res + ']';
    } else {
        return value.toString();
    }
}


export function CrossFile(target, root = path.join(__dirname, '..')) {
    let filename = target + '.ini';
    let filepath = path.join(root, filename);

    let lines = []
    return {
        section(name, values) {
            lines.push(`\n[${name}]\n`);
            if (values) {
                for (let prop in values) {
                    if (values.hasOwnProperty(prop)) {
                        this.property(prop, values[prop]);
                    }
                }
            }
            return this;
        },
        property(name, value) {
            value = toIniValue(value);
            lines.push(`${name} = ${value}\n`);
            return this;
        },
        comment(text) {
            for (const line of String(text).split('\n')) {
                lines.push(line ? `# ${line}\n` : '#\n');
            }
            return this;
        },
        close() {
            // Write only when the content differs, so a regenerate run that
            // changed nothing does not touch the file or its mtime.
            const content = lines.join('');
            if (!fs.existsSync(filepath) || fs.readFileSync(filepath, 'utf8') !== content) {
                fs.writeFileSync(filepath, content);
            }
        },
        get path() {
            return filepath;
        }
    }
}

class Meson {
    #version;

    constructor(version) {
        this.#version = new Version(version);
    }

    get version() {
        return this.#version;
    }

    configure(options) {
        let builddir = options.builddir;
        let crossFiles = options.crossFiles || [];
        let nativeFiles = options.nativeFiles || [];
        let defs = options.options || {};
        let dryRun = options.dryRun || false;

        let args = ["setup", builddir];
        if (options.prefix) {
            args.push("--prefix", options.prefix);
        }
        if (options.binDir) {
            args.push("--bindir", options.binDir);
        }
        if (options.libDir) {
            args.push("--libdir", options.libDir);
        }
        for (const file of crossFiles) {
            args.push("--cross-file", file);
        }
        for (const file of nativeFiles) {
            args.push("--native-file", file);
        }
        for (const def in defs) {
            let value = defs[def];
            if (defs.hasOwnProperty(def) && value != null) {
                args.push(`-D${def}=${value}`);
            }
        }
        if (options.wipe) {
            args.push("--wipe");
        }
        if (options.reconfigure) {
            args.push("--reconfigure");
        }
        if (options.vsenv) {
            // Force MSVC instead of clang
            args.push("--vsenv");
        }
        if (options.vm_kind) {
            args.push(`-Dvm_kind=${options.vm_kind}`);
        }
        if (dryRun) {
            console.log(`> meson ${args.join(' ')}`);
        } else {
            this.#run(args, options.verbose, "failed to configure");
        }
    }

    compile(options) {
        this.#run(["compile", "-C", options.builddir], options.verbose, "failed to compile");
    }

    install(options) {
        this.#run(["install", "-C", options.builddir], options.verbose, "failed to install");
    }

    #run(args, verbose, failure) {
        let stdio = verbose ? ['inherit', 'inherit', 'inherit'] : void 0;
        let meson = spawnSync("meson", args, { encoding: "utf8", stdio, env: process.env });
        if (meson.status != 0) {
            if (meson.stdout) process.stdout.write(meson.stdout);
            if (meson.stderr) process.stderr.write(meson.stderr);
            if (meson.error) throw meson.error;
            throw new Error(`${failure}: meson ${args.join(' ')}`);
        }
    }
}

export function findMeson() {
    try {
        let version = spawnSync("meson", ["-v"], { encoding: "utf8" }).output.join('').trim();
        console.log("Meson: " + chalk.green(version));
        return new Meson(version);
    } catch (err) {
        console.log("Meson: " + chalk.red("NOT FOUND"));
        exit(1);
    }
}

export function findNinja() {
    try {
        let version = spawnSync("ninja", ["--version"], { encoding: "utf8" }).output.join('').trim();
        console.log("Ninja: " + chalk.green(version));
        return { version: new Version(version) };
    } catch (err) {
        console.log("Ninja: " + chalk.red("NOT FOUND"));
        exit(1);
    }
}

export function findPython() {
    try {
        let version = spawnSync("python3", ["--version"], { encoding: "utf8" }).output.join('').trim();
        version = version.replace(/^Python\s*/i, "");
        console.log("Python: " + chalk.green(version));
        return { version: new Version(version) };
    } catch (err) {
        console.log("Python: " + chalk.red("NOT FOUND"));
        exit(1);
    }
}

export function requireEnv(name, description) {
    let value = process.env[name];
    if (value) {
        console.log(`${name}: ${chalk.green(value)}`);
        return value;
    } else {
        console.log(name + ": " + chalk.red("not found") + "\r\n" +
            chalk.gray(`  set environment variable ${name}=<${description}>`));
        exit(1);
    }
}

export function relativeToSourceRoot(abspath) {
    let sourceRoot = path.resolve(__dirname, "..");
    return path.relative(sourceRoot, abspath);
}

export function sourceRoot() {
    return path.resolve(__dirname, "..");
}

class CMake {
    #version;

    constructor(version) {
        this.#version = new Version(version);
    }

    get version() {
        return this.#version;
    }

    configure(options) {
        let builddir = options.builddir;
        let srcdir = options.srcdir
        let defs = options.defs;
        let dryRun = options.dryRun || false;

        let args = ['-GNinja', `-S${srcdir}`, `-B${builddir}`];
        for (const def in defs) {
            let value = defs[def];
            if (defs.hasOwnProperty(def) && value != null) {
                args.push(`-D${def}=${value}`);
            }
        }
        console.log(`> cmake ${args.join(' ')}`);
        if (dryRun) {
            console.log(`> cmake ${args.join(' ')}`);
        } else {
            let stdio = options.verbose ? ['inherit', 'inherit', 'inherit'] : void 0;
            let cmake = spawnSync("cmake", args, {
                encoding: "utf8",
                stdio
            });
            if (cmake.status != 0) {
                throw new Error("failed to configure");
            }
        }
    }
}

export function findCmake() {
    try {
        let version = spawnSync("cmake", ["--version"], { encoding: "utf8" }).output.join('').trim();
        console.log("CMake: " + chalk.green(version));
        return new CMake(version);
    } catch (err) {
        console.log("CMake: " + chalk.red("NOT FOUND"));
        exit(1);
    }
}
