#!/bin/bash
# Canvas Interaction Template
# Hover, drag and swipe on canvas/WebGL pages with the notte CLI
#
# Objects drawn on a <canvas> have no element IDs in `notte page observe`.
# Drive them with viewport coordinates read off a screenshot instead.
#
# Usage: ./canvas-interaction.sh [url]
#
# Prerequisites:
#   - notte CLI with `page mouse-move`, `page mouse-click` and `page drag`
#   - notte CLI installed and authenticated (notte auth login)
#   - NOTTE_API_KEY environment variable set
#   - jq installed (used to capture the explicit session ID)
#
# Workflow: run once with GESTURES empty (it only takes a screenshot), open
# 00-initial.jpg, read the coordinates of each object, fill GESTURES, run again.

set -euo pipefail

# Configuration
DEFAULT_URL="https://example.com"
TARGET_URL="${1:-$DEFAULT_URL}"

# Gestures to perform in order. Coordinates are CSS viewport pixels from the
# top-left, matching `notte page screenshot` at device scale 1.
# Format: "kind|args"
#   "hover|from_x from_y to_x to_y"   - sweep the pointer without pressing
#   "drag|from_x from_y to_x to_y"    - press, move, release (swipe)
#   "click|x y"                       - click at a point
# Empty by default: the first run only takes the screenshot to read them from.
GESTURES=(
    # "hover|300 400 980 400"
    # "drag|640 520 640 180"
    # "click|640 360"
)
STEPS=40            # 30-60 gives a smooth gesture; many sites ignore jumps
SETTLE_MS=800       # wait after each gesture for the animation
SCREENSHOT_DIR="./screenshots"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'
SESSION_ID=""

log_info() { echo -e "${GREEN}[INFO]${NC} $1" >&2; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1" >&2; }
log_error() { echo -e "${RED}[ERROR]${NC} $1" >&2; }

cleanup() {
    log_info "Cleaning up..."
    if [[ -n "$SESSION_ID" ]]; then
        notte sessions stop --session-id "$SESSION_ID" --yes 2>/dev/null || true
    fi
}

trap cleanup EXIT

screenshot() {
    notte page screenshot --session-id "$SESSION_ID" "$SCREENSHOT_DIR/$1.jpg"
}

main() {
    mkdir -p "$SCREENSHOT_DIR"

    log_info "Starting browser session..."
    SESSION_RESULT=$(notte sessions start -o json)
    if ! SESSION_ID=$(echo "$SESSION_RESULT" | jq -er '
        .session_id // .sessionId // .id
        | select(type == "string" and length > 0)
    '); then
        SESSION_ID=""
        log_error "Session start returned no valid session ID"
        exit 1
    fi
    log_info "Session started: $SESSION_ID"

    log_info "Navigating to: $TARGET_URL"
    notte page goto --session-id "$SESSION_ID" "$TARGET_URL"
    # WebGL scenes often load assets and play an intro after page load
    notte page wait --session-id "$SESSION_ID" 3000

    # Canvas bounds tell you where coordinates are valid
    CANVASES=$(notte page eval-js -o text --session-id "$SESSION_ID" \
        'JSON.stringify([...document.querySelectorAll("canvas")].map(c => c.getBoundingClientRect()))' \
        || true)
    log_info "Canvas rects: ${CANVASES:-none found}"

    screenshot "00-initial"

    if [[ ${#GESTURES[@]} -eq 0 ]]; then
        log_info "No gestures yet: read coordinates from $SCREENSHOT_DIR/00-initial.jpg, fill GESTURES, run again."
        return
    fi

    local i=0
    for gesture in "${GESTURES[@]}"; do
        i=$((i + 1))
        kind="${gesture%%|*}"
        read -r -a args <<< "${gesture#*|}"

        log_info "Gesture $i: $kind ${args[*]}"
        case "$kind" in
            hover)
                notte page mouse-move --session-id "$SESSION_ID" "${args[2]}" "${args[3]}" \
                    --from-x "${args[0]}" --from-y "${args[1]}" --steps "$STEPS"
                ;;
            drag)
                notte page drag --session-id "$SESSION_ID" \
                    "${args[0]}" "${args[1]}" "${args[2]}" "${args[3]}" --steps "$STEPS"
                ;;
            click)
                notte page mouse-click --session-id "$SESSION_ID" "${args[0]}" "${args[1]}"
                ;;
            *)
                log_warn "Unknown gesture kind: $kind, skipping"
                continue
                ;;
        esac

        notte page wait --session-id "$SESSION_ID" "$SETTLE_MS"
        screenshot "$(printf '%02d' "$i")-$kind"
    done

    log_info "Done. Compare the screenshots in $SCREENSHOT_DIR to confirm each gesture had an effect."
}

main "$@"
