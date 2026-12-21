#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# usb-gadget-watchdog - recover a USB gadget whose UDC is bound but stays in an
# intermediate state (powered/default/addressed) instead of "configured", or
# was left unbound while the gadget still exists. Normal states (configured,
# suspended, not attached) are left alone.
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

gadget_enabled() {
	[ "$(uci_get usbgadget.usb.enabled)" = "1" ]
}

auto_recover_enabled() {
	[ "$(uci_get usbgadget.usb.auto_recover)" != "0" ]
}

GADGET_NAME="$(uci_get usbgadget.usb.gadget_name)"
[ -n "$GADGET_NAME" ] || GADGET_NAME="g1"
GADGET_PATH="$GADGET_ROOT/$GADGET_NAME"

stuck_ticks=0
backoff=0
next_retry=0

trap 'exit 0' TERM INT

while :; do
	sleep "$INTERVAL"

	if ! gadget_enabled || ! auto_recover_enabled; then
		stuck_ticks=0
		continue
	fi

	# Gadget not built (service stopped or still starting): nothing to recover.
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
