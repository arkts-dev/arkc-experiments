#!/bin/bash
# Assist Demo Automation Script
# Automates typing flight demo commands to grasp devices (or alternative pizza search demo)
# Sends each command to all devices before moving to next command
# Default: types "/flight Moscow Istanbul", "/show", "/map" with 1 second delay between commands
# Alternative: types "I want some pizza near Bund", wait 4s, "Show it on the map", wait 2s, Ctrl+Down x3
# Requires: koala-grasp server running, grasp-cli built
# Usage: ./assist-demo.sh device1 [device2 ...]
# Example: ./assist-demo.sh arkts-chat
# Example: ./assist-demo.sh all  # Process all connected devices

set -e  # Exit on error

# Configuration
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
GRASP_CMD="node $SCRIPT_DIR/../../grasp/cli/dist/bin/grasp.js"
# Default coordinates (fallback if detection fails)
INPUT_X=198
INPUT_Y=865
SEND_X=384
SEND_Y=864
MAP_X=210
MAP_Y=421
DELAY_BETWEEN_COMMANDS=1  # seconds
MAP_LOAD_DELAY=1  # seconds to wait for map to load

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Timeout for grasp commands (seconds)
# Can be overridden by environment variable GRASP_TIMEOUT
GRASP_TIMEOUT="${GRASP_TIMEOUT:-5}"

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1" >&2
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1" >&2
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

# Show help message
show_help() {
    cat << EOF
Assist Demo Automation Script

Automates typing flight demo commands to grasp devices.
Sends each command to all devices before moving to next command.
Types "/flight Moscow Istanbul", "/show", "/map" with 1 second delay between commands.
After map loads, clicks on map and performs zoom in (Ctrl+Up x2) and zoom out (Ctrl+Down x2).

Alternative script mode: types "I want some pizza near Bund", waits 4 seconds,
types "Show it on the map", waits 2 seconds, presses Ctrl+Down 3 times.

Usage: $0 [OPTIONS] device1 [device2 ...]

Options:
  --dry-run, -d    Dry run mode: check connectivity and devices only
  --detect-only, -t    Detect coordinates only (no commands sent)
  --alternative, -a   Use alternative script (pizza search demo)
  --help, -h       Show this help message

Examples:
  $0 arkts-chat
  $0 arkts-chat:0
  $0 all                           # Process all connected devices
  $0 --dry-run all                # Dry run with all devices
  $0 --detect-only arkts-chat:1   # Detect coordinates only for one device
  $0 arkts-chat:1 arkts-chat:2    # Process specific devices
  $0 --alternative arkts-chat      # Run alternative pizza search demo

Notes:
  - Use device name (e.g., 'arkts-chat') or deviceId (e.g., 'arkts-chat:0')
  - Special device name "all" processes all devices connected to grasp server
  - Requires koala-grasp server running (default port 4000)
  - Requires grasp-cli built: cd ../../grasp/cli && npm install && npm run build
  - Commands timeout after ${GRASP_TIMEOUT}s (set GRASP_TIMEOUT environment variable to adjust)

EOF
}

# Check if grasp is available and server is reachable
check_grasp() {
    # Check for grasp.js binary
    if [ ! -f "$SCRIPT_DIR/../../grasp/cli/dist/bin/grasp.js" ]; then
        log_error "grasp.js not found at $SCRIPT_DIR/../../grasp/cli/dist/bin/grasp.js"
        log_info "Please build grasp-cli first: cd $SCRIPT_DIR/../../grasp/cli && npm install && npm run build"
        exit 1
    fi

    # Check if grasp server is reachable
    log_info "Checking grasp server connectivity..."
    if ! timeout $GRASP_TIMEOUT $GRASP_CMD list >/dev/null 2>&1; then
        log_error "Failed to connect to grasp server."
        log_info "Ensure koala-grasp server is running (default port 4000)."
        log_info "You can connect via SSE: grasp --sse http://localhost:4000/sse list"
        exit 1
    fi
    log_info "Grasp server is reachable"
}

# Normalize device name (extract name from deviceId if colon present)
normalize_device_name() {
    local device="$1"
    # If device contains colon, use the part before colon as name
    # Example: "arkts-chat:0" -> "arkts-chat"
    if [[ "$device" == *":"* ]]; then
        echo "${device%%:*}"
    else
        echo "$device"
    fi
}

# Check if device is available and return appropriate identifier
check_device() {
    local device="$1"
    local normalized_device
    normalized_device=$(normalize_device_name "$device")
    local matched_identifier="$normalized_device"  # default to normalized name

    log_info "Checking if device '$device' (normalized: '$normalized_device') is available..."
    local device_list
    local device_found=false
    local matched_by="none"

    # Get device list
    if ! device_list=$($GRASP_CMD list 2>/dev/null); then
        log_warn "Failed to get device list from grasp server"
    else
        # Check if device list is empty
        if [ "$device_list" = "[]" ] || [ -z "$device_list" ]; then
            log_warn "No devices connected to grasp server"
        else
            if command -v jq >/dev/null 2>&1; then
                # Use jq to check both name and deviceId
                # Check if device matches deviceId (exact match)
                if echo "$device_list" | jq -r '.[].deviceId' 2>/dev/null | grep -q "^${device}$"; then
                    device_found=true
                    matched_by="deviceId"
                    matched_identifier="$device"
                    log_info "Device '$device' found by deviceId"
                # Check if device matches name
                elif echo "$device_list" | jq -r '.[].name' 2>/dev/null | grep -q "^${normalized_device}$"; then
                    device_found=true
                    matched_by="name"
                    matched_identifier="$normalized_device"
                    log_info "Device '$normalized_device' found by name"
                fi
            fi

            # Fallback to grep if jq not available or parsing failed
            if [ "$device_found" = false ]; then
                # Check for deviceId in JSON
                if echo "$device_list" | grep -q "\"deviceId\": \"$device\""; then
                    device_found=true
                    matched_by="deviceId"
                    matched_identifier="$device"
                    log_info "Device '$device' found by deviceId (grep)"
                # Check for name in JSON
                elif echo "$device_list" | grep -q "\"name\": \"$normalized_device\""; then
                    device_found=true
                    matched_by="name"
                    matched_identifier="$normalized_device"
                    log_info "Device '$normalized_device' found by name (grep)"
                fi
            fi
        fi
    fi

    if [ "$device_found" = true ]; then
        # Return matched identifier via stdout for calling function
        echo "$matched_identifier"
        return 0
    else
        log_warn "Device '$device' not found in grasp list. Continuing anyway..."
        # Still return matched identifier for attempt
        echo "$matched_identifier"
        return 1
    fi
}

# Run grasp command with timeout in background
# Usage: grasp_background <device> <command> [args...]
# Returns: PID of the background process
grasp_background() {
    local device="$1"
    shift
    local args=("$@")

    # Run command with timeout in background
    timeout $GRASP_TIMEOUT $GRASP_CMD "${args[@]}" &
    local pid=$!
    echo $pid
}

# Run grasp command with timeout and capture output
# Usage: grasp_capture <device> <command> [args...]
# Returns: Command output via stdout
grasp_capture() {
    local device="$1"
    shift
    local args=("$@")

    # Run command with timeout and capture output
    timeout $GRASP_TIMEOUT $GRASP_CMD "${args[@]}" 2>/dev/null
    local ret=$?

    if [ $ret -eq 124 ]; then
        log_warn "Command timeout after ${GRASP_TIMEOUT}s: $GRASP_CMD ${args[*]}"
        return 124
    elif [ $ret -ne 0 ]; then
        log_warn "Command failed with code $ret: $GRASP_CMD ${args[*]}"
        return $ret
    fi
    return 0
}

# Run same grasp command on multiple devices in parallel
# Usage: grasp_parallel <command> <arg1> <arg2> ... --devices <device1> <device2> ...
# Example: grasp_parallel click 100 200 --devices dev1 dev2
grasp_parallel() {
    local pids=()
    local devices=()
    local args=()
    local collecting_devices=false

    # Parse arguments: everything before --devices goes to args, after goes to devices
    for arg in "$@"; do
        if [ "$arg" = "--devices" ]; then
            collecting_devices=true
        elif [ "$collecting_devices" = true ]; then
            devices+=("$arg")
        else
            args+=("$arg")
        fi
    done

    if [ ${#devices[@]} -eq 0 ]; then
        log_error "No devices specified for parallel execution"
        return 1
    fi

    log_info "Running '${args[*]}' in parallel on ${#devices[@]} device(s)..."

    # Run command on each device in background
    for device in "${devices[@]}"; do
        timeout $GRASP_TIMEOUT $GRASP_CMD "${args[@]}" "$device" &
        pids+=($!)
    done

    # Wait for all background processes
    local failed=0
    for pid in "${pids[@]}"; do
        if wait $pid; then
            log_info "Command completed successfully for PID $pid"
        else
            log_warn "Command failed for PID $pid"
            failed=$((failed + 1))
        fi
    done

    if [ $failed -gt 0 ]; then
        log_warn "$failed command(s) failed in parallel execution"
        return 1
    fi

    return 0
}

# Get all device IDs from grasp list
get_all_device_ids() {
    local device_list
    if ! device_list=$(timeout $GRASP_TIMEOUT $GRASP_CMD list 2>/dev/null); then
        log_error "Failed to get device list from grasp server"
        return 1
    fi

    if [ "$device_list" = "[]" ] || [ -z "$device_list" ]; then
        log_warn "No devices connected to grasp server"
        return 1
    fi

    # Try to extract deviceId using jq if available
    if command -v jq >/dev/null 2>&1; then
        echo "$device_list" | jq -r '.[].deviceId' 2>/dev/null
        return $?
    else
        # Fallback to grep/sed extraction
        echo "$device_list" | grep -o '"deviceId": "[^"]*"' | sed 's/"deviceId": "//g; s/"//g'
        return $?
    fi
}

# Click at coordinates
click_at() {
    local device="$1"
    local x="$2"
    local y="$3"
    log_info "Clicking at ($x, $y) on device '$device'..."
    timeout $GRASP_TIMEOUT $GRASP_CMD click "$device" "$x" "$y"
    sleep 0.3
}

# Type text at coordinates
type_text() {
    local device="$1"
    local text="$2"
    local x="$3"
    local y="$4"
    log_info "Typing: '$text' at ($x, $y) on device '$device'..."
    timeout $GRASP_TIMEOUT $GRASP_CMD type "$device" "$text" --x "$x" --y "$y"
    sleep 0.5
}

# Press key with optional modifiers
press_key() {
    local device="$1"
    local key="$2"
    local modifiers="${3:-0}"
    log_info "Pressing key '$key' with modifiers $modifiers on device '$device'..."
    timeout $GRASP_TIMEOUT $GRASP_CMD key "$device" "$key" --modifiers "$modifiers"
    sleep 0.2
}

# Detect input field and send button coordinates dynamically
detect_coordinates() {
    local device="$1"
    local ui_file

    # Reset to default coordinates before detection
    INPUT_X=198
    INPUT_Y=865
    SEND_X=384
    SEND_Y=864

    # Create temporary file for UI snapshot
    ui_file=$(mktemp)

    log_info "Detecting UI coordinates for device '$device'..."

    # Capture UI hierarchy
    if ! timeout $GRASP_TIMEOUT $GRASP_CMD screen "$device" --output "$ui_file" >/dev/null 2>&1; then
        log_warn "Failed to capture UI for device '$device', using default coordinates"
        rm -f "$ui_file"
        return 1
    fi

    # Check if jq is available
    if ! command -v jq >/dev/null 2>&1; then
        log_warn "jq not found, using default coordinates"
        rm -f "$ui_file"
        return 1
    fi

    # Try to find TextField (type may be "Flow,TextField" or "TextField")
    local textfield_bounds
    textfield_bounds=$(jq -c '.. | select(.type? == "Flow,TextField" or .type? == "TextField") | .bounds' "$ui_file" 2>/dev/null | head -1)

    if [ -n "$textfield_bounds" ] && [ "$textfield_bounds" != "null" ]; then
        # Parse bounds and calculate center
        INPUT_X=$(echo "$textfield_bounds" | jq '.x + .width/2 | floor')
        INPUT_Y=$(echo "$textfield_bounds" | jq '.y + .height/2 | floor')
        log_info "Detected TextField at center: ($INPUT_X, $INPUT_Y)"
    else
        log_warn "TextField not found, using default coordinates"
    fi

    # Try to find Button
    local button_bounds
    button_bounds=$(jq -c '.. | select(.type? == "Button") | .bounds' "$ui_file" 2>/dev/null | head -1)

    if [ -n "$button_bounds" ] && [ "$button_bounds" != "null" ]; then
        # Parse bounds and calculate center
        SEND_X=$(echo "$button_bounds" | jq '.x + .width/2 | floor')
        SEND_Y=$(echo "$button_bounds" | jq '.y + .height/2 | floor')
        log_info "Detected Button at center: ($SEND_X, $SEND_Y)"
    else
        log_warn "Button not found, using default coordinates"
    fi

    rm -f "$ui_file"
}

# Send a command (clear input, type, send) - sequential for one device
send_command() {
    local device="$1"
    local command="$2"
    local input_x="$3"
    local input_y="$4"
    local send_x="$5"
    local send_y="$6"

    # Double click input field to clear any previous text
    click_at "$device" $input_x $input_y
    click_at "$device" $input_x $input_y

    # Type command
    type_text "$device" "$command" $input_x $input_y

    # Click send button
    click_at "$device" $send_x $send_y

    log_info "Command sent: '$command' to device '$device'"
}

# Run click operation in parallel on all devices
parallel_click_all_devices() {
    local devices_array_name="$1"
    local xs_array_name="$2"
    local ys_array_name="$3"
    local devices=()
    local xs=()
    local ys=()
    local pids=()

    # Use eval to get array values
    eval "devices=(\"\${$devices_array_name[@]}\")"
    eval "xs=(\"\${$xs_array_name[@]}\")"
    eval "ys=(\"\${$ys_array_name[@]}\")"

    log_info "Clicking in parallel on ${#devices[@]} device(s)..."

    # Start all clicks in background
    for i in "${!devices[@]}"; do
        local device="${devices[$i]}"
        local x="${xs[$i]}"
        local y="${ys[$i]}"
        timeout $GRASP_TIMEOUT $GRASP_CMD click "$device" "$x" "$y" &
        pids+=($!)
    done

    # Wait for all clicks to complete
    local failed=0
    for pid in "${pids[@]}"; do
        if wait $pid; then
            :
        else
            log_warn "Click failed for PID $pid"
            failed=$((failed + 1))
        fi
    done

    sleep 0.3
    return $failed
}

# Run type operation in parallel on all devices
parallel_type_all_devices() {
    local devices_array_name="$1"
    local text="$2"          # Text to type (same for all devices)
    local xs_array_name="$3"
    local ys_array_name="$4"
    local devices=()
    local xs=()
    local ys=()
    local pids=()

    # Use eval to get array values
    eval "devices=(\"\${$devices_array_name[@]}\")"
    eval "xs=(\"\${$xs_array_name[@]}\")"
    eval "ys=(\"\${$ys_array_name[@]}\")"

    log_info "Typing '$text' in parallel on ${#devices[@]} device(s)..."

    # Start all typing in background
    for i in "${!devices[@]}"; do
        local device="${devices[$i]}"
        local x="${xs[$i]}"
        local y="${ys[$i]}"
        timeout $GRASP_TIMEOUT $GRASP_CMD type "$device" "$text" --x "$x" --y "$y" &
        pids+=($!)
    done

    # Wait for all typing to complete
    local failed=0
    for pid in "${pids[@]}"; do
        if wait $pid; then
            :
        else
            log_warn "Type failed for PID $pid"
            failed=$((failed + 1))
        fi
    done

    sleep 0.5
    return $failed
}

# Run key press operation in parallel on all devices
parallel_press_key_all_devices() {
    local devices_array_name="$1"
    local key="$2"           # Key to press
    local modifiers="${3:-0}" # Modifiers
    local devices=()
    local pids=()

    # Use eval to get array values
    eval "devices=(\"\${$devices_array_name[@]}\")"

    log_info "Pressing key '$key' with modifiers $modifiers in parallel on ${#devices[@]} device(s)..."

    # Start all key presses in background
    for device in "${devices[@]}"; do
        timeout $GRASP_TIMEOUT $GRASP_CMD key "$device" "$key" --modifiers "$modifiers" &
        pids+=($!)
    done

    # Wait for all key presses to complete
    local failed=0
    for pid in "${pids[@]}"; do
        if wait $pid; then
            :
        else
            log_warn "Key press failed for PID $pid"
            failed=$((failed + 1))
        fi
    done

    sleep 0.2
    return $failed
}


# Main function
main() {
    # Cleanup function to kill background processes on exit/interrupt
    cleanup() {
        log_info "Cleaning up background processes..."
        kill $(jobs -p) 2>/dev/null || true
    }
    trap cleanup EXIT INT TERM

    check_grasp

    # Parse command line options
    local DRY_RUN=false
    local DETECT_ONLY=false
    local ALTERNATIVE_MODE=false
    local devices=()

    while [ $# -gt 0 ]; do
        case "$1" in
            --dry-run|-d)
                DRY_RUN=true
                shift
                ;;
            --detect-only|-t)
                DETECT_ONLY=true
                shift
                ;;
            --alternative|-a)
                ALTERNATIVE_MODE=true
                shift
                ;;
            --help|-h)
                show_help
                exit 0
                ;;
            -*)
                log_error "Unknown option: $1"
                show_help
                exit 1
                ;;
            *)
                devices+=("$1")
                shift
                ;;
        esac
    done

    # Handle special device name "all"
    if printf '%s\n' "${devices[@]}" | grep -q "^all$"; then
        # Warn if other devices specified along with "all"
        if [ ${#devices[@]} -gt 1 ]; then
            log_warn "Device 'all' specified along with other devices - using all connected devices (ignoring others)"
        fi
        log_info "Special device 'all' specified - fetching all connected devices..."
        local all_devices
        if ! all_devices=$(get_all_device_ids); then
            log_error "Failed to get list of all devices"
            exit 1
        fi
        # Read device IDs into array
        devices=()
        while IFS= read -r device_id; do
            if [ -n "$device_id" ]; then
                devices+=("$device_id")
            fi
        done <<< "$all_devices"
        if [ ${#devices[@]} -eq 0 ]; then
            log_error "No devices available from grasp server"
            exit 1
        fi
        log_info "Found ${#devices[@]} device(s): ${devices[*]}"
    fi

    if [ ${#devices[@]} -eq 0 ]; then
        log_error "No devices specified."
        show_help
        exit 1
    fi

    if [ "$DETECT_ONLY" = true ]; then
        log_info "DETECT ONLY MODE - Detecting coordinates only"
        for device in "${devices[@]}"; do
            local device_identifier
            device_identifier=$(check_device "$device") || true
            detect_coordinates "$device_identifier"
            log_info "Device '$device_identifier' coordinates: INPUT=($INPUT_X,$INPUT_Y) SEND=($SEND_X,$SEND_Y)"
        done
        exit 0
    fi

    if [ "$DRY_RUN" = true ]; then
        log_info "DRY RUN MODE - No commands will be sent"
    fi

    # Collect device identifiers and detect coordinates for each
    local device_identifiers=()
    declare -A input_x
    declare -A input_y
    declare -A send_x
    declare -A send_y

    for device in "${devices[@]}"; do
        local device_identifier
        device_identifier=$(check_device "$device") || true
        device_identifiers+=("$device_identifier")

        if [ "$DRY_RUN" = false ]; then
            # Detect coordinates for this device
            detect_coordinates "$device_identifier"
            # Store coordinates in associative arrays
            input_x["$device_identifier"]=$INPUT_X
            input_y["$device_identifier"]=$INPUT_Y
            send_x["$device_identifier"]=$SEND_X
            send_y["$device_identifier"]=$SEND_Y
            log_info "Device '$device_identifier' coordinates: INPUT=(${input_x[$device_identifier]},${input_y[$device_identifier]}) SEND=(${send_x[$device_identifier]},${send_y[$device_identifier]})"
        fi
    done

    if [ "$DRY_RUN" = true ]; then
        for device_identifier in "${device_identifiers[@]}"; do
            log_info "Dry run: Would process device '$device_identifier'"
        done
        if [ "$ALTERNATIVE_MODE" = true ]; then
            log_info "Dry run: Would send commands: 'I want some pizza near Bund', wait 4s, 'Show it on the map', wait 2s, Ctrl+Down x3"
        else
            log_info "Dry run: Would send commands: /flight Moscow Istanbul, /show, /map"
            log_info "Dry run: Would perform zoom operations: click map, Ctrl+Up x2, Ctrl+Down x2"
        fi
    else
        if [ "$ALTERNATIVE_MODE" = true ]; then
            # Alternative script: pizza search demo
            local commands=(
                "I want some pizza near Bund"
                "Show it on the map"
            )

            # Send each command to all devices before moving to next command
            for cmd_idx in "${!commands[@]}"; do
                cmd="${commands[$cmd_idx]}"
                log_info "Sending command '$cmd' to all devices in parallel..."

                # Build arrays for parallel operations
                local input_x_vals=()
                local input_y_vals=()
                local send_x_vals=()
                local send_y_vals=()

                for device_identifier in "${device_identifiers[@]}"; do
                    input_x_vals+=("${input_x["$device_identifier"]}")
                    input_y_vals+=("${input_y["$device_identifier"]}")
                    send_x_vals+=("${send_x["$device_identifier"]}")
                    send_y_vals+=("${send_y["$device_identifier"]}")
                done

                # 1. Double click input field on all devices (parallel)
                parallel_click_all_devices device_identifiers input_x_vals input_y_vals
                parallel_click_all_devices device_identifiers input_x_vals input_y_vals

                # 2. Type command on all devices (parallel)
                parallel_type_all_devices device_identifiers "$cmd" input_x_vals input_y_vals

                # 3. Click send button on all devices (parallel)
                parallel_click_all_devices device_identifiers send_x_vals send_y_vals

                # Custom delays for alternative script
                if [ $cmd_idx -eq 0 ]; then
                    # After first command, wait 4 seconds
                    log_info "Waiting 4 seconds before next command..."
                    sleep 6
                elif [ $cmd_idx -eq 1 ]; then
                    # After second command, wait 2 seconds before Ctrl+Down
                    log_info "Waiting 2 seconds before Ctrl+Down operations..."
                    sleep 4
                fi
            done

            # Press Ctrl+Down 3 times (parallel each press)
            for i in 1 2 3; do
                log_info "Ctrl+Down #$i on all devices in parallel..."
                parallel_press_key_all_devices device_identifiers "down" 2
                sleep 0.6
            done

        else
            # Default script: flight demo
            local commands=(
                "/flight Moscow Istanbul"
                "/show"
                "/map"
            )

            # Send each command to all devices before moving to next command
            for cmd in "${commands[@]}"; do
                log_info "Sending command '$cmd' to all devices in parallel..."

                # Build arrays for parallel operations
                local input_x_vals=()
                local input_y_vals=()
                local send_x_vals=()
                local send_y_vals=()

                for device_identifier in "${device_identifiers[@]}"; do
                    input_x_vals+=("${input_x["$device_identifier"]}")
                    input_y_vals+=("${input_y["$device_identifier"]}")
                    send_x_vals+=("${send_x["$device_identifier"]}")
                    send_y_vals+=("${send_y["$device_identifier"]}")
                done

                # 1. Double click input field on all devices (parallel)
                parallel_click_all_devices device_identifiers input_x_vals input_y_vals
                parallel_click_all_devices device_identifiers input_x_vals input_y_vals

                # 2. Type command on all devices (parallel)
                parallel_type_all_devices device_identifiers "$cmd" input_x_vals input_y_vals

                # 3. Click send button on all devices (parallel)
                parallel_click_all_devices device_identifiers send_x_vals send_y_vals

                # Sleep between commands (not between devices)
                if [ "$cmd" != "${commands[-1]}" ]; then
                    log_info "Waiting $DELAY_BETWEEN_COMMANDS seconds before next command..."
                    sleep $DELAY_BETWEEN_COMMANDS
                fi
            done

            # Zoom operations on map (after /map command)
            log_info "Waiting $MAP_LOAD_DELAY seconds for map to load..."
            sleep $MAP_LOAD_DELAY

            log_info "Performing zoom operations on all devices in parallel..."

            # Click on map to focus it (parallel)
            # Build arrays with same MAP_X, MAP_Y for all devices
            local map_x_vals=()
            local map_y_vals=()
            for device_identifier in "${device_identifiers[@]}"; do
                map_x_vals+=("$MAP_X")
                map_y_vals+=("$MAP_Y")
            done
            parallel_click_all_devices device_identifiers map_x_vals map_y_vals

            # Wait a bit for map focus
            sleep 0.8

            # Zoom in: Ctrl+Up twice (parallel each press)
            for i in 1 2; do
                log_info "Zoom in (Ctrl+Up) #$i on all devices in parallel..."
                parallel_press_key_all_devices device_identifiers "up" 2
                sleep 0.6
            done

            # Zoom out: Ctrl+Down twice (parallel each press)
            for i in 1 2; do
                log_info "Zoom out (Ctrl+Down) #$i on all devices in parallel..."
                parallel_press_key_all_devices device_identifiers "down" 2
                sleep 0.6
            done
        fi
    fi

    if [ "$DRY_RUN" = true ]; then
        log_info "Dry run completed - no actual commands sent"
    else
        log_info "All devices processed successfully"
    fi
}

# Run main with all arguments
main "$@"
