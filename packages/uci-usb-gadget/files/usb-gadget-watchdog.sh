#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# usb-gadget-watchdog - boot-gated auto-recovery for the USB gadget UDC state.
#
# At boot:
#   - If the UDC is already "configured", auto-recover is allowed to run
#     (unless usbgadget.usb.auto_recover is disabled, in which case it stays
#     off). While active it watches the UDC state and restarts usb-gadget if
#     the bound UDC gets stuck in an intermediate state (powered/default/
#     addressed) or becomes unbound instead of reaching "configured".
#   - If the UDC is anything other than "configured" at boot, auto-recover is
#     stopped and usbgadget.usb.auto_recover is turned off (if it was on), then
#     the service exits.
#
# Configuration (uci):
#   usbgadget.usb.enabled        must be 1
#   usbgadget.usb.auto_recover   default 1 (0 disables recovery)
#   usbgadget.usb.gadget_name    default g1

GADGET_ROOT="${USB_GADGET_ROOT:-/sys/kernel/config/usb_gadget}"
UDC_ROOT="${USB_UDC_ROOT:-/sys/class/udc}"
UCI="${UCI_CMD:-uci}"
RESTART_CMD="${USB_GADGET_RESTART:-/etc/init.d/usb-gadget restart}"

INTERVAL="${WATCHDOG_INTERVAL:-2}"
STUCK_SECONDS="${WATCHDOG_STUCK_SECONDS:-12}"
MAX_BACKOFF="${WATCHDOG_MAX_BACKOFF:-120}"
DRY_RUN="${WATCHDOG_DRY_RUN:-0}"

log() {
	logger -t usb-gadget-watchdog "$*" 2>/dev/null || echo "usb-gadget-watchdog: $*" >&2
}

uci_get() {
	"$UCI" -q get "$1" 2>/dev/null
}

auto_recover_value() {
	local v
	v="$(uci_get usbgadget.usb.auto_recover)"
	[ -n "$v" ] || v="1"
	echo "$v"
}

auto_recover_enabled() {
	[ "$(auto_recover_value)" != "0" ]
}

disable_auto_recover() {
	[ "$(auto_recover_value)" = "0" ] && return 0
	"$UCI" -q set usbgadget.usb.auto_recover=0 2>/dev/null || true
	"$UCI" -q commit usbgadget 2>/dev/null || true
	log "auto-recover turned off in UCI"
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

GADGET_NAME="$(uci_get usbgadget.usb.gadget_name)"
[ -n "$GADGET_NAME" ] || GADGET_NAME="g1"
GADGET_PATH="$GADGET_ROOT/$GADGET_NAME"

trap 'exit 0' TERM INT

if [ "$(uci_get usbgadget.usb.enabled)" != "1" ]; then
	log "USB gadget disabled; auto-recover skipped"
	exit 0
fi

# usb-gadget runs right before this service (both S99). Give it a moment to
# finish building the gadget before checking the initial UDC state.
wait=0
while [ ! -d "$GADGET_PATH" ] && [ "$wait" -lt 5 ]; do
	sleep 1
	wait=$((wait + 1))
done

initial_state="$(get_udc_state)"
if [ "$initial_state" != "configured" ]; then
	log "UDC state '$initial_state' is not configured at boot; stopping auto-recover"
	disable_auto_recover
	exit 0
fi

if ! auto_recover_enabled; then
	log "UDC configured at boot but auto-recover is off; staying off"
	exit 0
fi

log "UDC configured at boot; starting auto-recover"

stuck_ticks=0
backoff=0
next_retry=0

while :; do
	sleep "$INTERVAL"

	if [ "$(uci_get usbgadget.usb.enabled)" != "1" ]; then
		log "USB gadget disabled; stopping auto-recover"
		break
	fi

	if ! auto_recover_enabled; then
		log "auto-recover disabled by configuration; stopping"
		break
	fi

	# Gadget not built (service stopped or restarting): wait for it.
	[ -d "$GADGET_PATH" ] || { stuck_ticks=0; continue; }

	now="$(date +%s 2>/dev/null || echo 0)"
	if [ "$next_retry" -gt 0 ] && [ "$now" -lt "$next_retry" ]; then
		continue
	fi

	udc="$(cat "$GADGET_PATH/UDC" 2>/dev/null)"
	if [ -n "$udc" ]; then
		state="$(cat "$UDC_ROOT/$udc/state" 2>/dev/null)"
		[ -n "$state" ] || state="unknown"
	else
		state="unbound"
	fi

	case "$state" in
		configured)
			if [ "$backoff" -ne 0 ]; then
				log "UDC configured again"
			fi
			stuck_ticks=0
			backoff=0
			next_retry=0
			;;
		suspended|"not attached")
			# Host asleep or cable unplugged: not a stuck enumeration.
			stuck_ticks=0
			backoff=0
			next_retry=0
			;;
		*)
			stuck_ticks=$((stuck_ticks + 1))
			if [ $((stuck_ticks * INTERVAL)) -ge "$STUCK_SECONDS" ]; then
				log "UDC ${udc:-<unbound>} stuck in '$state' for $((stuck_ticks * INTERVAL))s; restarting usb-gadget"
				if [ "$DRY_RUN" != "1" ]; then
					sh -c "$RESTART_CMD" >/dev/null 2>&1
				fi
				if [ "$backoff" -eq 0 ]; then
					backoff=30
				else
					backoff=$((backoff * 2))
					[ "$backoff" -le "$MAX_BACKOFF" ] || backoff="$MAX_BACKOFF"
				fi
				next_retry=$(( $(date +%s 2>/dev/null || echo 0) + backoff ))
				stuck_ticks=0
			fi
			;;
	esac
done
