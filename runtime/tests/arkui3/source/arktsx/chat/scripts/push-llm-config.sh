#!/usr/bin/env bash
#
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# Push an LLM configuration into the ArkTS chat app.
#
# Reads the endpoint, key and model from a Claude-Code-style env file (default
# ~/deepseek-nn.sh, i.e. ANTHROPIC_BASE_URL / ANTHROPIC_AUTH_TOKEN /
# ANTHROPIC_MODEL) and applies them to the app — either to a RUNNING app over
# grasp, or straight into its storage.json when the app is not up.
#
#   push-llm-config.sh                 # live push to a running app (grasp)
#   push-llm-config.sh --to-storage    # write storage.json (app restarted after)
#   push-llm-config.sh --dry-run       # show the payload, key redacted
#
# The app must be running with a grasp proxy for the live path
# (GRASP_PROXY=arkts-chat@localhost:4001). The token is never printed, and the
# payload travels in an HTTP body rather than an argv, so it stays out of `ps`.
# One thing does land in `ps`: -k/--key, which is this script's own argument and
# so is visible for as long as the push runs — leave the key to the env file
# when that matters.
#
set -euo pipefail

SOURCE="${HOME}/deepseek-nn.sh"
DEVICE="${GRASP_DEVICE:-arkts-chat}"
SERVER="${GRASP_SERVER:-http://localhost:4001}"
PROVIDER="custom"
ENDPOINT=""
KEY=""
FAST_MODEL=""
SMART_MODEL=""
VISION_MODEL=""
GEN_MODEL=""
VISION_ENDPOINT=""
GEN_ENDPOINT=""
MCP_PROXY=""
GRASP_PROXY_ARG=""
TEXT_ONLY=0
DRY_RUN=0
TO_STORAGE=0
STORAGE=""

usage() {
    sed -n '16,32p' "$0" | sed 's/^# \{0,1\}//'
    cat <<'USAGE'

Options:
  -s, --source FILE    env file to read (default ~/deepseek-nn.sh)
  -d, --device NAME    grasp device name (default $GRASP_DEVICE or arkts-chat)
      --server URL     grasp server (default $GRASP_SERVER or http://localhost:4001)
  -e, --endpoint URL   override ANTHROPIC_BASE_URL
  -k, --key KEY        override ANTHROPIC_AUTH_TOKEN
      --provider NAME  provider to store (default: custom)
      --fast-model M   fast text model (default: ANTHROPIC_MODEL)
      --smart-model M  smart text model (default: ANTHROPIC_MODEL)
      --vision-model M vision model to store (default: leave unchanged)
      --vision-endpoint URL  full vision request URL (default: derived from the
                       base + the vision model's protocol)
      --gen-model M    image-generation model to store (default: leave unchanged)
      --gen-endpoint URL  image-generation base URL (default: the base the
                       endpoint resolves to — the server appends
                       /images/generations to it)
      --text-only      touch only the text variants (leave vision/gen alone)
      --mcp-proxy P    SMARTY server proxy to store (e.g. arkts-chat@127.0.0.1:4002)
      --grasp-proxy P  grasp server proxy to store (e.g. arkts-chat@127.0.0.1:4001)
      --to-storage     write the app's storage.json instead of talking to a
                       live app (a timestamped backup is kept)
      --storage FILE   storage.json to write (default the app's XDG copy)
  -n, --dry-run        print what would be sent, with the key redacted
  -h, --help           this help

Notes:
  * Both --vision-endpoint and --gen-endpoint must be https and a public host.
    The server refuses a loopback or private address unless
    SMARTY_ALLOW_INSECURE_ENDPOINTS=1 is set on it, so a local proxy needs that
    variable (and an http:// URL) on the server side, not just here — otherwise
    the value is accepted into storage and refused at the first vision call.
  * A base URL is expanded to full endpoints: text uses …/v1/chat/completions,
    vision …/chat/completions (…/v1/messages for a UIF/ model — override with
    --vision-endpoint), image generation the base itself (the server appends
    /images/generations).
  * The vision route is derived from the vision model *in the storage file read
    here* (the host app's by default). Pushing to a device whose model differs
    needs --vision-model (or --vision-endpoint/--storage) so the route matches.
  * Vision and image generation keep their existing model names unless
    --vision-model / --gen-model is given — a text model name will not work for
    them, so pointing their endpoint at a proxy that lacks them is warned about.
  * Without --vision-model the vision route is derived from the model already in
    the app's storage, since that is the one the route has to match.
USAGE
}

while [ $# -gt 0 ]; do
    case "$1" in
        -s|--source)    SOURCE="$2"; shift 2 ;;
        -d|--device)    DEVICE="$2"; shift 2 ;;
        --server)       SERVER="$2"; shift 2 ;;
        -e|--endpoint)  ENDPOINT="$2"; shift 2 ;;
        -k|--key)       KEY="$2"; shift 2 ;;
        --provider)     PROVIDER="$2"; shift 2 ;;
        --fast-model)   FAST_MODEL="$2"; shift 2 ;;
        --smart-model)  SMART_MODEL="$2"; shift 2 ;;
        --vision-model) VISION_MODEL="$2"; shift 2 ;;
        --vision-endpoint) VISION_ENDPOINT="$2"; shift 2 ;;
        --gen-endpoint) GEN_ENDPOINT="$2"; shift 2 ;;
        --gen-model)    GEN_MODEL="$2"; shift 2 ;;
        --text-only)    TEXT_ONLY=1; shift ;;
        --mcp-proxy)    MCP_PROXY="$2"; shift 2 ;;
        --grasp-proxy)  GRASP_PROXY_ARG="$2"; shift 2 ;;
        --to-storage)   TO_STORAGE=1; shift ;;
        --storage)      STORAGE="$2"; shift 2 ;;
        -n|--dry-run)   DRY_RUN=1; shift ;;
        -h|--help)      usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

# --- read the env file -------------------------------------------------------
# Parsed, not sourced: a config file must not be able to run anything. Values
# are taken literally after the first '='; no expansion is performed.
read_env_file() {
    local file="$1"
    sed -nE 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$/\2=\3/p' "$file" |
    while IFS='=' read -r name value; do
        value="${value%\"}"; value="${value#\"}"
        value="${value%\'}"; value="${value#\'}"
        value="${value%%[[:space:]]#*}"
        printf '%s\t%s\n' "$name" "$value"
    done
}

ENV_DUMP=""
if [ -r "$SOURCE" ]; then
    ENV_DUMP="$(read_env_file "$SOURCE")"
fi
lookup() { printf '%s\n' "$ENV_DUMP" | awk -F'\t' -v k="$1" '$1==k {print $2; exit}'; }

[ -n "$ENDPOINT" ] || ENDPOINT="$(lookup ANTHROPIC_BASE_URL)"
[ -n "$ENDPOINT" ] || ENDPOINT="$(lookup BASE_URL)"
[ -n "$KEY" ]      || KEY="$(lookup ANTHROPIC_AUTH_TOKEN)"
[ -n "$KEY" ]      || KEY="$(lookup AUTH_TOKEN)"
SRC_MODEL="$(lookup ANTHROPIC_MODEL)"
[ -n "$SRC_MODEL" ] || SRC_MODEL="$(lookup MODEL)"
[ -n "$FAST_MODEL" ]  || FAST_MODEL="$SRC_MODEL"
[ -n "$SMART_MODEL" ] || SMART_MODEL="$SRC_MODEL"

if [ -z "$ENDPOINT" ]; then
    echo "error: no endpoint — $SOURCE has no ANTHROPIC_BASE_URL (pass -e URL)" >&2
    exit 1
fi
if [ -z "$KEY" ]; then
    echo "error: no key — $SOURCE has no ANTHROPIC_AUTH_TOKEN (pass -k KEY)" >&2
    exit 1
fi

# --- derive the endpoints ----------------------------------------------------
BASE="${ENDPOINT%/}"
case "$BASE" in
    */chat/completions) BASE="${BASE%/chat/completions}" ;;
    */v1/messages)      BASE="${BASE%/v1/messages}" ;;
    */completions)      BASE="${BASE%/completions}" ;;
esac
if printf '%s' "$BASE" | grep -qE '/v[0-9]+$'; then
    TEXT_ENDPOINT="$BASE/chat/completions"          # the base already carries the API version
else
    TEXT_ENDPOINT="$BASE/v1/chat/completions"
fi

# The app's own storage, same path push_storage.mjs resolves for the host.
[ -n "$STORAGE" ] || STORAGE="${HOME}/.local/share/Harmony Assist/storage.json"

# The vision channel is used VERBATIM (its two protocols — the LiteLLM proxy's
# Anthropic /v1/messages body vs. OpenAI-shaped image blocks — are told apart by
# the URL), so the full request URL is derived here and has to carry the route
# the model in effect actually speaks; smarty passes the URL through untouched
# (resolveVisionEndpoint in smarty/src/smarty/plugins/vision/index.ts). Image
# generation instead accepts a base and appends /images/generations itself.
vision_endpoint_for() {
    case "$1" in
        UIF/*) printf '%s\n' "$BASE/v1/messages" ;;     # LiteLLM proxy, Anthropic route
        *)     printf '%s\n' "$BASE/chat/completions" ;;
    esac
}

# The model the route has to match: --vision-model wins, else whatever the app
# already stores — a plain run leaves the model alone, so that is the only place
# the protocol can be read from. Handles both shapes the app writes.
stored_vision_model() {
    [ -f "$STORAGE" ] || return 0
    python3 - "$STORAGE" <<'PY_STORED_VISION_MODEL'
import json, sys
try:
    with open(sys.argv[1]) as fh:
        data = json.load(fh)
except Exception:
    raise SystemExit(0)
if isinstance(data, list):
    data = {e.get("key"): e.get("value") for e in data if isinstance(e, dict)}
model = data.get("visionModel") if isinstance(data, dict) else None
print(model if isinstance(model, str) else "")
PY_STORED_VISION_MODEL
}

# The image-generation model matters for the same reason the vision route does:
# a stored model the endpoint cannot serve fails only at request time, as a
# spinner in the app. Read what is in effect so the default can be corrected
# instead of guessed.
stored_storage_value() {
    [ -f "$STORAGE" ] || return 0
    python3 - "$STORAGE" "$1" <<'PY_STORED_VALUE'
import json, sys
try:
    with open(sys.argv[1]) as fh:
        data = json.load(fh)
except Exception:
    raise SystemExit(0)
if isinstance(data, list):
    data = {e.get("key"): e.get("value") for e in data if isinstance(e, dict)}
value = data.get(sys.argv[2]) if isinstance(data, dict) else None
print(value if isinstance(value, str) else "")
PY_STORED_VALUE
}

if [ "$TEXT_ONLY" -eq 0 ]; then
    if [ -z "$VISION_ENDPOINT" ]; then
        ROUTED_VISION_MODEL="$VISION_MODEL"
        [ -n "$ROUTED_VISION_MODEL" ] || ROUTED_VISION_MODEL="$(stored_vision_model)"
        if [ -z "$ROUTED_VISION_MODEL" ]; then
            echo "error: no vision model to derive a route from — $STORAGE has none and" >&2
            echo "       no --vision-model was given. Pass --vision-endpoint URL (or" >&2
            echo "       --vision-model M), or --text-only to leave vision alone." >&2
            exit 1
        fi
        VISION_ENDPOINT="$(vision_endpoint_for "$ROUTED_VISION_MODEL")"
    fi
    [ -n "$GEN_ENDPOINT" ] || GEN_ENDPOINT="$BASE"
fi

WARN=""
if [ "$TEXT_ONLY" -eq 0 ]; then
    # The internal UIF proxy serves only its own models (its team is restricted
    # to UIF/*), so a stored Zhipu/OpenAI-style name — cogview-3-flash, the app
    # default — is rejected with 403 at request time. Point the model at the
    # proxy's own image model rather than leaving a pair that cannot work.
    EFFECTIVE_GEN_MODEL="$GEN_MODEL"
    [ -n "$EFFECTIVE_GEN_MODEL" ] || EFFECTIVE_GEN_MODEL="$(stored_storage_value imageGenModel)"
    case "$BASE" in
        *llm-proxy*)
            case "$EFFECTIVE_GEN_MODEL" in
                UIF/*|openrouter/*|'')
                    if [ -z "$EFFECTIVE_GEN_MODEL" ] && [ -z "$GEN_MODEL" ]; then
                        GEN_MODEL="UIF/glm-image"
                    fi ;;
                *)  if [ -z "$GEN_MODEL" ]; then
                        WARN="note: image-generation model '$EFFECTIVE_GEN_MODEL' is not served by ${BASE} — using UIF/glm-image instead (pass --gen-model to choose another)."
                        GEN_MODEL="UIF/glm-image"
                    fi ;;
            esac ;;
    esac
fi

# --- build the settings message ---------------------------------------------
PAYLOAD="$(
    BASE="$BASE" TEXT_ENDPOINT="$TEXT_ENDPOINT" KEY="$KEY" PROVIDER="$PROVIDER" \
    FAST_MODEL="$FAST_MODEL" SMART_MODEL="$SMART_MODEL" \
    VISION_MODEL="$VISION_MODEL" GEN_MODEL="$GEN_MODEL" TEXT_ONLY="$TEXT_ONLY" \
    VISION_ENDPOINT="$VISION_ENDPOINT" GEN_ENDPOINT="$GEN_ENDPOINT" \
    MCP_PROXY="$MCP_PROXY" GRASP_PROXY_ARG="$GRASP_PROXY_ARG" \
    python3 - <<'PY_PAYLOAD'
import json, os

def env(name):
    return os.environ.get(name, "")

settings = {}

def put(key, value):
    if value:
        settings[key] = value

put("provider", env("PROVIDER"))
put("apiUrl", env("TEXT_ENDPOINT"))        # fast text pair
put("smartApiUrl", env("TEXT_ENDPOINT"))   # smart text pair
put("apiKey", env("KEY"))
put("fastModel", env("FAST_MODEL"))
put("smartModel", env("SMART_MODEL"))
if env("TEXT_ONLY") != "1":
    # The vision URL is complete and used verbatim; the image-gen one is a base
    # the server appends /images/generations to.
    put("visionApiUrl", env("VISION_ENDPOINT"))
    put("imageGenApiUrl", env("GEN_ENDPOINT"))
    put("glmVisionKey", env("KEY"))
    put("glmImageGenKey", env("KEY"))
# The proxies the app talks to; only sent when asked, so a push never silently
# re-points a working session at another server.
put("mcpProxy", env("MCP_PROXY"))
put("graspProxy", env("GRASP_PROXY_ARG"))
put("visionModel", env("VISION_MODEL"))
put("imageGenModel", env("GEN_MODEL"))
print(json.dumps(settings, indent=2, sort_keys=True))
PY_PAYLOAD
)"

redact() {
    python3 -c '
import json, sys

# Same rule as redactProxyKey() in arktsx/chat/lib/config.ets: an endpoint may
# carry credentials in its userinfo, and a dry run prints to a terminal or a log.
def redact_url(value):
    if not isinstance(value, str):
        return value
    scheme = value.find("://")
    start = scheme + 3 if scheme >= 0 else 0
    end = value.find("/", start)
    if end < 0:
        end = len(value)
    at = value.rfind("@", start, end)
    colon = value.find(":", start)
    if at < 0 or colon < 0 or colon > at:
        return value
    return value[:colon + 1] + "****" + value[at:]

def redact(key, value):
    if "Key" in key or key == "apiKey":
        return "sk-***"
    if key in ("visionApiUrl", "imageGenApiUrl"):
        return redact_url(value)
    return value

d = json.load(sys.stdin)
print(json.dumps({k: redact(k, v) for k, v in d.items()}, indent=2, sort_keys=True))
'
}

if [ "$DRY_RUN" -eq 1 ]; then
    echo "# would apply to device '${DEVICE}' (live) or to the app's storage:"
    printf '%s' "$PAYLOAD" | redact
    [ -n "$WARN" ] && echo "# $WARN"
    exit 0
fi

# --- storage path: no running app --------------------------------------------
if [ "$TO_STORAGE" -eq 1 ]; then
    [ -f "$STORAGE" ] || { echo "error: no storage file at $STORAGE" >&2; exit 1; }
    BACKUP="${STORAGE}.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$STORAGE" "$BACKUP"
    PAYLOAD="$PAYLOAD" STORAGE="$STORAGE" python3 - <<'PY_STORAGE'
import json, os, tempfile

path = os.environ["STORAGE"]
added = json.loads(os.environ["PAYLOAD"])
with open(path) as fh:
    data = json.load(fh)
before = {k: data.get(k) for k in added}
data.update(added)
# atomic replace: a half-written storage.json breaks the next app launch
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
with os.fdopen(fd, "w") as fh:
    json.dump(data, fh, indent=4)
    fh.write("\n")
os.replace(tmp, path)
changed = sorted(k for k, v in before.items() if v != added[k])
print("updated " + path)
print("  changed: " + (", ".join(changed) if changed else "(no changes)"))
PY_STORAGE
    echo "  backup:  $BACKUP"
    [ -n "$WARN" ] && echo "$WARN"
    echo "note: the app reads this file at launch — restart it, or run this script"
    echo "      without --to-storage while it is running to apply it live."
    exit 0
fi

# --- live path: hand the settings to the running app over grasp ---------------
# The body reaches curl on stdin, never as an argv: /proc/<pid>/cmdline is
# world-readable, so a token passed as an argument is readable by every local
# user for as long as the command runs. The pipeline status (pipefail) is what
# makes a curl failure visible here.
BODY="$(PAYLOAD="$PAYLOAD" DEVICE="$DEVICE" python3 -c '
import json, os
print(json.dumps({"tool": "send_json",
                  "args": {"device": os.environ["DEVICE"],
                           "data": json.loads(os.environ["PAYLOAD"])}}))
')"

if ! RESPONSE="$(printf '%s' "$BODY" | curl -sS -m 30 -X POST "$SERVER/api/call" \
        -H 'Content-Type: application/json' --data-binary @- 2>&1)"; then
    echo "error: cannot reach the grasp server at $SERVER — is it running?" >&2
    echo "$RESPONSE" >&2
    exit 1
fi

printf '%s' "$RESPONSE" | python3 -c '
import json, sys
raw = sys.stdin.read()
try:
    data = json.loads(raw)
except Exception:
    print(raw); raise SystemExit(0)
if isinstance(data, dict) and data.get("error"):
    print("error:", data["error"]); raise SystemExit(1)
print(json.dumps(data, indent=2, sort_keys=True) if isinstance(data, (dict, list)) else raw)
if isinstance(data, dict) and isinstance(data.get("applied"), int):
    print("applied %d setting(s) to %s" % (data["applied"], data.get("device", "the app")))
'
[ -n "$WARN" ] && echo "$WARN"
exit 0
