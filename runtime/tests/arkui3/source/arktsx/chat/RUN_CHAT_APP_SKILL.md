# Run Chat App on OHOS Device

# Execution Initialization Rules
If the skill is invoked via the slash command `/ohos-ui-automator` perform the following instructions.

# Complete setup steps

**Perform every step below (skipping is not allowed), reporting it:**

0. Perform initial steps
1. Verify device connection and set up USB port forwarding
2. Verify app storage settings
3. Start servers: grasp + SMARTY
4. Build and run chat app on OHOS device
5. Verify connection and accept permissions
6. Request AI to tell a story
7. Test camera and vision (image recognition)

## 0. Perform initial steps

**Uninstall the app first:**
Use the `ohos-app-runner` skill to uninstall the app from the device. This ensures a clean state for storage and connectivity.

**Run `ohos-hdc` grasp server client to interract with system UI on the device:**
1. First check if it's already running:
```bash
ps aux | grep "grasp/server/ohos-hdc" | grep -v grep
```
2. If running, kill'em all (including parent bash shells and tsx children):
```bash
pkill -f "grasp/server/ohos-hdc"
# Verify they're gone
ps aux | grep "grasp/server/ohos-hdc" | grep -v grep
```
3. Start it:
```bash
cd <root>/grasp/server/ohos-hdc
npm run start
```

## 1. Verify device connection and set up port forwarding

All traffic goes over USB via `hdc rport` — the device and host don't need to be on the same network.

**Verify device is connected:**
```bash
hdc list targets
```

**Set up reverse port forwarding over USB:**
```bash
hdc rport tcp:4001 tcp:4001  # grasp (UI-control / MCP device bridge)
hdc rport tcp:4002 tcp:4002  # SMARTY (LLM proxy)
```

Tunnel verification is implicit — once grasp starts, the `ohos-hdc` client connects through port 4001. Once the app starts, SMARTY hits port 4002. If either fails, the problem is the tunnel.

## 2. Verify app storage settings

**Uninstall the app first:**
Use the `ohos-app-runner` skill.
Uninstall to clean the app storage on the device.

**Show the app storage info:**
```bash
cd <root>/arktsx/chat
# will show storage.json that will be pushed to device on app install and more info
node scripts/push_storage.mjs -a chat -s
```
**The following keys MUST be provided (warn if any is missing):**
- `apiKey` — for LLM provider (text)
- `glmVisionKey` — for GLM vision features (image recognition)
- `mcpProxy` — SMARTY server proxy (e.g., `arkts-chat@127.0.0.1:4002`)
- `graspProxy` — grasp UI-control proxy (e.g., `arkts-chat@127.0.0.1:4001`)
- `fastModel` — must be a model on the configured provider (e.g., `deepseek-chat` for DeepSeek)

The app storage keys are set by the following priority (see `<root>/arktsx/chat/scripts/push_storage.mjs`):
- env variables (via `arkui3_app_storage_<key>` prefix)
- desktop app storage (created after launching desktop chat app, find location in `push_storage.mjs`)

Since using USB rport, all proxy host addresses must be `127.0.0.1` — the device reaches
the host via the forwarded ports.

**Ask user to set apiKey if not set:**
```bash
export DEEPSEEK_API_KEY="your_key"
# AND
export GLM_API_KEY="your_key"
```

**Or route everything through the internal LiteLLM proxy (default provider since pp/lite_llm):**
```bash
export LITELLM_API_KEY="your_team_key"
```
With `LITELLM_API_KEY` set, `push_storage.mjs` automatically derives
`provider=litellm` and `apiUrl=https://llm-proxy.nn.bz-openlab.ru:10443/v1/chat/completions`.
Notes:
- Text models must carry the `UIF/` team prefix (e.g. `UIF/deepseek-v4-pro[1m]`,
  `UIF/deepseek-v4-flash`) — the proxy rejects bare model names with 403.
- Vision also works through the proxy: model `UIF/deepseek-v4-flash-vision-exp`
  is routed by the SMARTY server to the proxy's Anthropic-format route
  `/v1/messages` (the OpenAI chat route drops image content for this model).
  No GLM vision key is needed — the vision key falls back to the main `apiKey`.

> **WARNING: GLM key required for vision (non-liteLLM setups).** If `DEEPSEEK_API_KEY` is set but
> `GLM_API_KEY` is NOT, the app will only work with text — picture recognition,
> image generation, and any vision-related features will silently fail because
> GLM (`glmVisionKey`) handles all vision tasks. Provide both keys for full
> functionality: DeepSeek for text, GLM for vision.
> (Does not apply when using the LiteLLM proxy — vision then goes through the proxy with the team key.)

> NOTE: The storage key is `glmVisionKey` (with "Key" suffix), NOT `glmVision`.

## 3. Start servers on host

**Two servers needed on separate ports:**
1. Grasp server (device connection, MCP tools, screen/click/type) — port 4001
2. SMARTY server (LLM proxy, vision, plugins) — port 4002

**Build everything first:**
```bash
cd <root>
npm run compile:grasp-server
npm run compile:smarty
```

**Start SMARTY server on port 4002:**
```bash
cd <root>/smarty
PROXY_PORT=4002 SMARTY_PLUGINS_DIR=<root>/smarty/dist/plugins node dist/smarty-server.js start --port 4002 &
```

**Start grasp server on port 4001:**
```bash
cd <root>/grasp/server
npm run run &
```

**Verify both are listening:**
```bash
ss -tlnp | grep -E "4001|4002"
```
Should show both: `*:4001` and `*:4002`.

## 4. Build and run chat app on OHOS device

**Before building**, check if conflicting environment variables are present and unset them:
```bash
unset PANDA_SDK_PATH
unset LD_LIBRARY_PATH
```

**Build and run**:
```bash
cd <root>/arktsx/chat
npm run ohos:all
```

`ohos:run` builds, installs, launches, and asserts the USB port forwards. It does
**not** write the device's storage: an install should not overwrite what the
device is configured with, and `push_storage.mjs` derives its values from the
host file — running it on every build is how a device silently reverts to the
host's provider and models.

**Configure the app over grasp instead**, once it is up. The app applies the JSON
through its `OnGrasp` handler and writes it to its own storage:
```bash
cd <root>/arktsx/chat
./scripts/push-llm-config.sh                                         # endpoint/key/models from ~/deepseek-nn.sh
./scripts/push-llm-config.sh --mcp-proxy arkts-chat@127.0.0.1:4002   # + the SMARTY proxy
```

`mcpProxy` is what points the app at SMARTY; without it there is no server to
talk to and the chat falls back to direct LLM calls. It is *not* a key
`push_storage.mjs` manages, so a stale value there survives every reinstall —
check it first when the app reports "Not connected".

A settings push reaches the running app but **not** the stream it already
opened: the LLM config travels at connect time, so a changed model or proxy
takes effect on restart. `arkui3 run -p ohos -l` only resumes a running process,
so force-stop first:
```bash
hdc shell aa force-stop com.huawei.arkui3.chat && arkui3 run -p ohos -l
```

**Read the device's storage** (`-s` shows it without writing):
```bash
cd <root>/arktsx/chat
node scripts/push_storage.mjs -a chat -s
```

## 4b. Keep the device awake

The app now holds the screen itself: `onInitApp` calls
`DeviceInfo.keepScreenOn(0, true)` (see `arktsx/device`), which on OHOS is
`OH_WindowManager_SetWindowKeepScreenOn` — a property of the app's window, so it
survives a reboot and needs no shell access. Two things must be in place for that
call to do anything (it returns `UNSUPPORTED` silently otherwise):

* the device package's OHOS HAR + hook (`arktsx/device/platforms/ohos`,
  `arktsx/device/hook/build.yml`) — without them the `.so` is built but never
  delivered into the app's `entry/libs/`;
* `arktsx.device` in the app's `arkts.yml` dependencies.

For a device that still locks (an older build, or a screen that dims before the
call lands), the shell overrides are:

```bash
hdc shell "power-shell timeout -o 600000"   # screen-off time, ms (NOT restored by -r for every caller)
hdc shell "power-shell wakeup"              # turn the screen on
hdc shell "uitest uiInput swipe 320 400 320 200 500"   # swipe up to unlock
```

`power-shell setmode 602` is the wake+unlock companion to `wakeup`, and the swipe-up
dismisses the lock screen. Device sleep was undocumented before this note.

## 5. Verify connection and accept permissions

**Run grasp-cli and report connected clients list:**

**Accept permission dialogs (MUST do BEFORE any interaction):**

IMPORTANT: The permission dialogs are system UI, not part of the chat app, so we should interact with them via the `ohos-hdc` client (device: `my-ohos:0`)

The app may show multiple permission dialogs for: camera, microphone, pasteboard (clipboard). Accept ALL of them. **This is critical — permissions only appear on first launch. If you restart the app without approving, the dialogs will NOT reappear, and features that need those permissions (camera, mic, clipboard) will silently fail.**

1. Capture the system UI:
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen my-ohos
```
2. Check if any permission dialog is shown with text like "Allow ... to use the camera", "Allow ... to use the microphone", or "Allow ... clipboard"
3. If shown, find the button with text "Allow" and click it:
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse click my-ohos <center-x> <center-y>
```
4. Repeat steps 1-3 until no more permission dialogs appear
(for raw hdc commands see: <root>/grasp/server/ohos-accessibility/HDC_MCP.md)
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse list
```

Expected output:
```json
[{
  "deviceId": "arkts-chat:5",
  "name": "arkts-chat",
  "type": "arkts",
  "status": "connected"
}]
```

(`arkts-chat` is the client name from `GRASP_PROXY`)

**Check app logs (additional verification):**
```bash
hdc shell hilog -x | grep "arkui3.*MCP"
```

Look for: `State transition: Connected -> Running`

## 6. Request AI to tell a story

**Capture the chat app UI:**
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen arkts-chat
```

**Find the input field (type `TextFieldCore`) and click it:**
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse click arkts-chat <center-x> <center-y>
```

**Check soft keyboard appeared:**
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen my-ohos
# find soft keyboard
```
If not, click again on the input field until it appears.

**IMPORTANT:** The keyboard pushes the app layout up. After the keyboard appears,
**re-capture the chat screen** to get updated element positions before typing or clicking:
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen arkts-chat
```
Use the updated positions for all subsequent clicks.

**Type in the input field:**
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse type arkts-chat "Tell me the story of Raccoons in the Ancient China"
```

**Check the typed text appeared in the input field:**
```bash
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen arkts-chat
# check the input field has the typed text
```
If not, click above the input field, check soft keyboard is hidden, and repeat the above steps until the text appears.

Find the blue send button (type `Button`) and press it:
```bash
# find the button
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen arkts-chat
# click it
node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse click arkts-chat <center-x> <center-y>
```

(for more details on using grasp-cli see: `<root>/grasp/cli/README.md`)

## 7. Test camera and vision

**Send an image with a text prompt (tests GLM vision):**

Ask the user: *"Take a photo using the camera button, then type 'Describe this image' and send it."*

1. Ensure the input field is empty (camera button is only visible when no text is present)
2. Re-capture the chat screen to find the camera button (type `Button`, near the input field):
   ```bash
   node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen arkts-chat
   ```
3. Click the camera button:
   ```bash
   node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse click arkts-chat <center-x> <center-y>
   ```
4. Wait for the user to take the photo and type the text
5. After they send, check the app logs:
   ```bash
   hdc shell hilog -b E -x | grep "A03D00.*arkui3"
   ```
   Expected: `[Camera] onCapture: size=...`, `[ChatStreamedApp] sendContentDropAction`
6. Verify the response appears in the chat UI:
   ```bash
   node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen arkts-chat
   ```

# Quick Reference

| Task | Command |
|------|---------|
| List HDC devices | `hdc list targets` |
| Reverse port forward | `hdc rport tcp:4001 tcp:4001 && hdc rport tcp:4002 tcp:4002` |
| Show storage info | `cd <root>/arktsx/chat && node scripts/push_storage.mjs -a chat -s` |
| Check API keys | `echo "DEEPSEEK: \${DEEPSEEK_API_KEY:+(set)} GLM: \${GLM_API_KEY:+(set)} LITELLM: \${LITELLM_API_KEY:+(set)}"` |
| Check device storage | `hdc shell "cat /data/app/el2/100/base/com.huawei.arkui3.chat/files/storage.json"` |
| Check servers | `ss -tlnp \| grep -E "4001\|4002"` |
| Check app logs | `hdc shell hilog -r && hdc shell hilog -p off && hdc shell hilog -b E -x \| grep "A03D00.*arkui3"` |
| List connected clients | `node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse list` |
| Screen (system UI) | `node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen my-ohos` |
| Screen (chat app) | `node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse screen arkts-chat` |
| Click | `node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse click arkts-chat <x> <y>` |
| Type text | `node <root>/grasp/cli/dist/bin/grasp.js --sse http://127.0.0.1:4001/sse type arkts-chat "<text>"` |
| Build + run | `cd <root>/arktsx/chat && <env vars> npm run ohos:all` |
