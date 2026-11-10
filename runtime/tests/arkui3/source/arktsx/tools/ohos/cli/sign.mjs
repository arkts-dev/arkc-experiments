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

import path from "path"
import fs from "fs"
import { EOL } from "os"
import { ensureExists, ohProjectConf, ohConfDefault, propagateOhosSdkEnv } from "./ohconf.mjs"
import { OH_SDK_COMPONENT, sdkInfo } from "./download.mjs"
import { execCmd, ensureEnvVarSet, assertExists } from "../../utils/system.mjs"
import { fileURLToPath } from "url"
import { lazy, parseJsonSync } from "../../utils/filesystem/files.mjs"
import { Message } from "../../utils/log/message.mjs"

const LZ_OHCONF = lazy(({ ohConfPath, projectRoot }) => ohProjectConf(ohConfPath, projectRoot))

const LZ_TOOLS_INFO = lazy(() => sdkInfo(LZ_OHCONF().sdkPath(), OH_SDK_COMPONENT.toolchains))
const LZ_TOOLS_LIB_PATH = lazy(() => ensureExists(path.join(LZ_TOOLS_INFO().path, "lib")))

const LZ_HAP_SIGN_TOOL = lazy(() => path.join(LZ_TOOLS_LIB_PATH(), "hap-sign-tool.jar"))

const LZ_KEYSTORE = lazy(() => path.join(LZ_TOOLS_LIB_PATH(), "OpenHarmony.p12"))
const LZ_SDK_PROFILE_CERT = lazy(() => path.join(LZ_TOOLS_LIB_PATH(), "OpenHarmonyProfileRelease.pem"))
const LZ_SDK_PROFILE_TEMPLATE = lazy(() => path.join(LZ_TOOLS_LIB_PATH(), "UnsgnedReleasedProfileTemplate.json"))

const LZ_OUTPUT = lazy(() => ensureExists(path.join(LZ_OHCONF().root, "generated/signature"), true))

const LZ_APP_BUNDLE_NAME = lazy(() => LZ_OHCONF().bundleName())
const LZ_APP_PROFILE_TEMPLATE = lazy(() => path.join(LZ_OUTPUT(), `${LZ_APP_BUNDLE_NAME()}.profile.json`))
const LZ_APP_SIGNED_PROFILE = lazy(() => process.env.OH_SIGN_PROFILE || path.join(LZ_OUTPUT(), `${LZ_APP_BUNDLE_NAME()}.p7b`))
// const LZ_APP_CERT = lazy(() => path.join(LZ_OUTPUT(), "KoalaApplicationRelease.pem"))
// from https://gitee.com/openharmony/developtools_hapsigner.git
// App signing defaults to the stock OpenHarmony test material.
// Developer-specific AGC release cert is required for AppGallery.
// Override via env (see arktsx/tools/ohos/README.md ### sign):
//   OH_SIGN_APP_CERT   — Huawei-issued release .cer (certChain)
//   OH_SIGN_KEYSTORE   — keystore (.p12/.jks) holding the release key
//   OH_SIGN_KEY_ALIAS  — key alias in the keystore
//   OH_SIGN_KEY_PWD / OH_SIGN_KEYSTORE_PWD — key/keystore passwords
//   OH_SIGN_PROFILE    — AGC-signed .p7b profile (falls back to
//                        generated/signature/<bundle>.p7b)
const LZ_APP_CERT = lazy(() => process.env.OH_SIGN_APP_CERT || path.join(CACERT_ROOT, "OpenHarmonyApplication.pem"))
const LZ_APP_KEYSTORE = lazy(() => process.env.OH_SIGN_KEYSTORE || LZ_KEYSTORE())
const SIGN_ALG = "SHA256withECDSA"
const MODE = "localSign"
const PWD = "123456"

// App signing key alias/passwords: default to the stock test key, override via
// env for a release key (paired with LZ_APP_CERT/LZ_APP_KEYSTORE above).
const APP_KEY_ALIAS = process.env.OH_SIGN_KEY_ALIAS || "OpenHarmony Application Release"
const APP_KEY_PWD = process.env.OH_SIGN_KEY_PWD || PWD
const APP_KEYSTORE_PWD = process.env.OH_SIGN_KEYSTORE_PWD || PWD

const SCRIPTS_DIR = path.dirname(fileURLToPath(import.meta.url))
const CACERT_ROOT = path.join(SCRIPTS_DIR, "../cacert")
const SUB_CA = path.join(CACERT_ROOT, "subCA.cer")
const ROOT_CA = path.join(CACERT_ROOT, "rootCA.cer")

// sign resolves hap-sign-tool.jar from <sdk>/toolchains/lib via ohConf.sdkPath(),
// which reads DEVECO_SDK_HOME. Default is resolved from '.ohconf.json'.
function ensureSignEnv(verbose = false) {
    propagateOhosSdkEnv()
    const conf = ohConfDefault(false)
    ensureEnvVarSet("DEVECO_SDK_HOME", conf.sdkPath(), verbose)
    assertExists(process.env.DEVECO_SDK_HOME)
}

const LZ_VERBOSE = lazy(verbose => verbose)

async function generateAppCert() {
    await execCmd("java", [
        "-jar",
        `"${LZ_HAP_SIGN_TOOL()}"`, '"generate-app-cert"',
        "-keyAlias", '"OpenHarmony Application Release"',
        "-signAlg", SIGN_ALG,
        "-issuer", '"C=CN, O=OpenHarmony, OU=OpenHarmony Team, CN=OpenHarmony Application CA"',
        "-issuerKeyAlias", '"OpenHarmony Application CA"',
        "-subject", '"C=CN, O=OpenHarmony, OU=OpenHarmony Team, CN=OpenHarmony Application Release"',
        "-keystoreFile", `"${LZ_KEYSTORE()}"`,
        "-subCaCertFile", `"${SUB_CA}"`,
        "-rootCaCertFile", `"${ROOT_CA}"`,
        "-outForm", "certChain",
        "-outFile", `"${LZ_APP_CERT()}"`,
        "-keyPwd", PWD,
        "-keystorePwd", PWD,
        "-issuerKeyPwd", PWD
    ], { instantLogging: true, logCmdArgs: LZ_VERBOSE() })
}

function copyProfileTemplate(systemCore) {
    const data = parseJsonSync(LZ_SDK_PROFILE_TEMPLATE())
    data["bundle-info"]["bundle-name"] = LZ_APP_BUNDLE_NAME()

    if (systemCore) {
        data["bundle-info"]["apl"] = "system_core"
        data["bundle-info"]["app-feature"] = "hos_system_app"
        data["acls"]["allowed-acls"] = ["ohos.permission.WRITE_ACCESSIBILITY_CONFIG", "ohos.permission.READ_ACCESSIBILITY_CONFIG", "ohos.permission.QUERY_ACCESSIBILITY_CONFIG", "ohos.permission.READ_PASTEBOARD"]
    } else {
        // default sign level
        data["bundle-info"]["apl"] = "system_basic"
        data["acls"]["allowed-acls"] = ["ohos.permission.READ_PASTEBOARD"]
    }
    
    const content = JSON.stringify(data, null, 4) + EOL
    fs.writeFileSync(LZ_APP_PROFILE_TEMPLATE(), content, { encoding: "utf-8" })
}

async function signProfile() {
    await execCmd("java", [
        "-jar",
        `"${LZ_HAP_SIGN_TOOL()}"`, '"sign-profile"',
        "-keyAlias", '"OpenHarmony Application Profile Release"',
        "-signAlg", SIGN_ALG,
        "-mode", MODE,
        "-profileCertFile", `"${LZ_SDK_PROFILE_CERT()}"`,
        "-inFile", `"${LZ_APP_PROFILE_TEMPLATE()}"`,
        "-keystoreFile", `"${LZ_KEYSTORE()}"`,
        "-outFile", `"${LZ_APP_SIGNED_PROFILE()}"`,
        "-keyPwd", PWD,
        "-keystorePwd", PWD
    ], { instantLogging: true, logCmdArgs: LZ_VERBOSE() })
}

async function signHap(signedHap, unsignedHap) {
    await execCmd("java", [
        "-jar",
        `"${LZ_HAP_SIGN_TOOL()}"`, "sign-app",
        "-keyAlias", `"${APP_KEY_ALIAS}"`,
        "-signAlg", SIGN_ALG,
        "-mode", MODE,
        "-appCertFile", `"${LZ_APP_CERT()}"`,
        "-profileFile", `"${LZ_APP_SIGNED_PROFILE()}"`,
        "-keystoreFile", `"${LZ_APP_KEYSTORE()}"`,
        "-inFile", `"${unsignedHap}"`,
        "-outFile", `"${signedHap}"`,
        "-keyPwd", APP_KEY_PWD,
        "-keystorePwd", APP_KEYSTORE_PWD
    ], { instantLogging: true, logCmdArgs: LZ_VERBOSE() })
}

/**
 * Signs the .app container itself (the outer zip), in place. This is a SECOND,
 * independent signature from the inner-HAP signature: `sign-app -inForm zip`
 * appends a Hap Signing Block to the .app zip and deliberately does NOT touch
 * the inner hap (it logs "no need to sign code for :app"). A fully-signed App
 * Pack therefore needs BOTH signatures — signHap() on the inner hap plus this
 * on the container. Verify each with:
 *   verify-app -inForm zip -inFile <pack>.app     # container
 *   verify-app -inFile <inner>.hap                # inner hap
 */
async function signAppContainer(signedAppPath) {
    const tmpOut = `${signedAppPath}.signing`
    if (fs.existsSync(tmpOut)) fs.unlinkSync(tmpOut)
    await execCmd("java", [
        "-jar",
        `"${LZ_HAP_SIGN_TOOL()}"`, "sign-app",
        "-keyAlias", `"${APP_KEY_ALIAS}"`,
        "-signAlg", SIGN_ALG,
        "-mode", MODE,
        "-appCertFile", `"${LZ_APP_CERT()}"`,
        "-profileFile", `"${LZ_APP_SIGNED_PROFILE()}"`,
        "-keystoreFile", `"${LZ_APP_KEYSTORE()}"`,
        "-inForm", "zip",
        "-inFile", `"${signedAppPath}"`,
        "-outFile", `"${tmpOut}"`,
        "-keyPwd", APP_KEY_PWD,
        "-keystorePwd", APP_KEYSTORE_PWD
    ], { instantLogging: true, logCmdArgs: LZ_VERBOSE() })
    fs.renameSync(tmpOut, signedAppPath)
}

/**
 * Produces a fully-signed App Pack. The inner module HAP is signed (same
 * hap-sign-tool.jar flow as target=hap) and zipped together with the pack.info
 * that assembleApp generated, then the resulting .app container is signed too.
 *
 * hap-sign-tool.jar's sign-app signs a .hap (default form) or, with
 * `-inForm zip`, the .app container. The two are independent signatures on
 * different layers, so a complete pack needs both:
 *   1. inner <module>-default.hap signed (device install / bm)
 *   2. the .app zip signed        (verify-app -inForm zip)
 * hvigor's own SignPackagesFromApp task does the same — unpack/sign/repack.
 */
async function signAppPack(mod) {
    const ohConf = LZ_OHCONF()
    const signedAppPath = ohConf.appPath()
    const packInfoPath = path.join(ohConf.root, "build/outputs/default/pack.info")

    if (!fs.existsSync(packInfoPath)) {
        Message.error(`pack.info not found: ${packInfoPath}\n` +
            `Run 'oh-tool build -t app' first.`)
        process.exit(1)
    }

    const signedHap = ohConf.hapPath(mod)
    const unsignedHap = signedHap.replace(/signed/g, "unsigned")
    if (!fs.existsSync(unsignedHap)) {
        Message.error(`Unsigned hap not found: ${unsignedHap}\n` +
            `Run 'oh-tool build -t app' first.`)
        process.exit(1)
    }

    // Fix releaseType in pack.info on the fly.
    // assembleApp writes Beta1 by default; AppGallery requires Release.
    Message.info("Patching pack.info releaseType Beta1→Release...")
    try {
        const packInfoRaw = fs.readFileSync(packInfoPath, "utf8")
        const packInfo = JSON.parse(packInfoRaw)
        let patched = false
        for (const mod of packInfo.summary?.modules || []) {
            if (mod.apiVersion?.releaseType === "Beta1") {
                mod.apiVersion.releaseType = "Release"
                patched = true
            }
        }
        if (patched) {
            fs.writeFileSync(packInfoPath, JSON.stringify(packInfo, null, 2) + "\n", "utf8")
        }
    } catch (e) {
        Message.warning(`could not patch pack.info: ${e.message}`)
    }

    Message.info("Signing hap for app pack...")
    await signHap(signedHap, unsignedHap)

    const tmpDir = path.join(ohConf.root, `build/outputs/default/.app-sign-${process.pid}`)
    if (fs.existsSync(tmpDir)) fs.rmSync(tmpDir, { recursive: true })
    fs.mkdirSync(tmpDir, { recursive: true })
    try {
        const hapNameInApp = path.basename(unsignedHap).replace(/-unsigned\.hap$/, ".hap")
        fs.copyFileSync(signedHap, path.join(tmpDir, hapNameInApp))
        fs.copyFileSync(packInfoPath, path.join(tmpDir, "pack.info"))

        if (fs.existsSync(signedAppPath)) fs.unlinkSync(signedAppPath)
        await execCmd("zip", [
            "-q", "-r", "-X", `"${signedAppPath}"`, "."
        ], { instantLogging: true, logCmdArgs: LZ_VERBOSE(), workdir: tmpDir })

        // Second, independent signature: sign the .app container itself.
        // Without it the pack fails `verify-app -inForm zip`.
        Message.info("Signing app pack container...")
        await signAppContainer(signedAppPath)

        Message.info(`Signed App Pack: ${signedAppPath}`)
    } finally {
        fs.rmSync(tmpDir, { recursive: true, force: true })
    }
}

export async function sign(options) {
    ensureSignEnv(options.verbose)
    LZ_OHCONF({ ohConfPath: options.conf, projectRoot: options.projectRoot })
    LZ_VERBOSE(options.verbose)

    // HAR (library) artifacts are not installed on device — no signing needed.
    if (options.target === "har") {
        return
    }

    if (
        fs.existsSync(LZ_APP_CERT()) &&
        fs.existsSync(LZ_APP_SIGNED_PROFILE()) &&
        path.parse(LZ_APP_SIGNED_PROFILE()).name === LZ_APP_BUNDLE_NAME())
    {
        Message.info("Previously generated certificates will be used to sign: " +
            `${LZ_APP_CERT()}, ${path.basename(LZ_APP_SIGNED_PROFILE())}\n`)
    } else {
        // Use stock OpenHarmonyApplication.pem
        // await generateAppCert()
        await copyProfileTemplate(options.systemCore)
        await signProfile()
    }

    if (options.target === "app") {
        await signAppPack(options.mod)
        return
    }

    const hap = LZ_OHCONF().hapPath(options.mod)
    const unsignedHap = hap.replace(/signed/g, "unsigned")
    await signHap(hap, unsignedHap)
}
