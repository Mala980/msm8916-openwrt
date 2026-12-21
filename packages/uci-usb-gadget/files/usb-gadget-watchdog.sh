#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# usb-gadget-watchdog - one-shot boot-time recovery for the USB gadget.
#
# Runs once at boot (S99 after usb-gadget). It only acts when a USB link is
# detected at boot and the bound UDC stays stuck in an intermediate state
# (powered/default/addressed) instead of reaching "configured", or was left
# unbound while the gadget exists. In that case it restarts usb-gadget once,
# waits briefly for the host to enumerate, and then exits. If no USB link is
# detected at boot, or the UDC is already configured, it exits without
# restarting anything. It never loops in the background after boot.
#
# Configuration (uci):
#   usbgadget.usb.enabled        must be 1
#   usbgadget.usb.auto_recover   default 1 (0 disables recovery)
#   usbgadget.usb.gadget_name    default g1

GADGET_ROOT="${USB_GADGET_ROOT:-/sys/kernel/config/usb_gadget}"
UDC_ROOT="${USB_UDC_ROOT:-/sys/class/udc}"
EXTCON_ROOT="${USB_EXTCON_ROOT:-/sys/class/extcon}"
UCI="${UCI_CMD:-uci}"
RESTART_CMD="${USB_GADGET_RESTART:-/etc/init.d/usb-gadget restart}"

INTERVAL="${WATCHDOG_INTERVAL:-2}"
STUCK_SECONDS="${WATCHDOG_STUCK_SECONDS:-12}"
POST_RESTART_SECONDS="${WATCHDOG_POST_RESTART_SECONDS:-15}"
DRY_RUN="${WATCHDOG_DRY_RUN:-0}"

log() {
	logger -t usb-gadget-watchdog "$*" 2>/dev/null || echo "usb-gadget-watchdog: $*" >&2
}

uci_get() {
	"$UCI" -q get "$1" 2>/dev/null
}

gadget_enabled() {
	[ "$(uci_get usbgadget.usb.enabled)" = "1" ]
}

auto_recover_enabled() {
	[ "$(uci_get usbgadget.usb.auto_recover)" != "0" ]
}

get_udc_state() {
	local udc state

	udc="$(cat "$GADGET_PATH/UDC" 2>/dev/null)"
	if [ -n "$udc" ]; then
		state="$(cat "$UDC_ROOT/$udc/state" 2>/dev/null)"
		echo "${state:-unknown}"
	else
		echo "unbound"
	fi
}

usb_link_present() {
	local f state

	# Prefer the board PMIC/extcon VBUS report when available.
	for f in "$EXTCON_ROOT"/*/state; do
		[ -f "$f" ] || continue
		grep -qx 'USB=1' "$f" 2>/dev/null && return 0
	done

	# Fallback to the UDC state: any state except "not attached" means a
	# host/VBUS session is present at boot.
	state="$(get_udc_state)"
	case "$state" in
		powered|default|addressed|configured|suspended) return 0 ;;
		*) return 1 ;;
	esac
}

GADGET_NAME="$(uci_get usbgadget.usb.gadget_name)"
[ -n "$GADGET_NAME" ] || GADGET_NAME="g1"
GADGET_PATH="$GADGET_ROOT/$GADGET_NAME"

trap 'exit 0' TERM INT

if ! gadget_enabled; then
	log "USB gadget disabled; boot auto-recover skipped"
	exit 0
fi

if ! auto_recover_enabled; then
	log "auto-recover disabled; boot auto-recover skipped"
	exit 0
fi

# usb-gadget runs right before this service (both S99). Give it a moment to
# finish building the gadget before deciding there is nothing to check.
wait=0
while [ ! -d "$GADGET_PATH" ] && [ "$wait" -lt 5 ]; do
	sleep 1
	wait=$((wait + 1))
done

if [ ! -d "$GADGET_PATH" ]; then
	log "gadget $GADGET_NAME not built; boot auto-recover skipped"
	exit 0
fi

if ! usb_link_present; then
	log "no USB link detected at boot; boot auto-recover skipped"
	exit 0
fi

log "USB link detected at boot; checking UDC state"

elapsed=0
while :; do
	state="$(get_udc_state)"
	case "$state" in
		configured)
			log "UDC configured at boot"
			exit 0
			;;
		suspended|"not attached")
			log "USB link not active at boot (state '$state'); skipping"
			exit 0
			;;
	esac

	if [ "$elapsed" -ge "$STUCK_SECONDS" ]; then
		break
	fi
	sleep "$INTERVAL"
	elapsed=$((elapsed + INTERVAL))
done

udc="$(cat "$GADGET_PATH/UDC" 2>/dev/null)"
log "UDC ${udc:-<unbound>} stuck in '$state' for ${elapsed}s at boot; restarting usb-gadget once"
if [ "$DRY_RUN" != "1" ]; then
	sh -c "$RESTART_CMD" >/dev/null 2>&1
fi

elapsed=0
while [ "$elapsed" -lt "$POST_RESTART_SECONDS" ]; do
	sleep "$INTERVAL"
	elapsed=$((elapsed + INTERVAL))
	state="$(get_udc_state)"
	case "$state" in
		configured)
			log "UDC configured again"
			exit 0
			;;
		suspended|"not attached")
			log "USB link lost after boot restart (state '$state')"
			exit 0
			;;
	esac
done

log "UDC still '$state' after boot restart; giving up until next boot"
exit 0
