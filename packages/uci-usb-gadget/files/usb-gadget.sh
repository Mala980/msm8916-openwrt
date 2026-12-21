#!/bin/sh
# Universal USB Gadget Manager for OpenWrt
# Compatible with ash/busybox sh

set -e

# Load UCI library
. /lib/functions.sh

# ============================================================================
# Configuration
# ============================================================================

CFG_ENABLED=""
CFG_GADGET_NAME=""
CFG_GADGET_PATH=""
CFG_CONFIG_PATH=""
CFG_FUNCTIONS_PATH=""

CFG_VENDOR_ID=""
CFG_PRODUCT_ID=""
CFG_DEVICE_VERSION=""
CFG_MANUFACTURER=""
CFG_PRODUCT=""
CFG_UDC_DEVICE=""
CFG_AUTO_RECOVER="1"

CFG_RNDIS=""
CFG_ECM=""
CFG_NCM=""
CFG_ACM=""
CFG_UMS=""
CFG_ADB=""
CFG_HID=""

CFG_ACM_SHELL=""

CFG_HID_TYPE=""
CFG_HID_REPORT_DESC=""
CFG_HID_REPORT_LENGTH=""
CFG_HID_SUBCLASS=""
CFG_HID_PROTOCOL=""

# FunctionFS instance used by adbd (android-tools-adbd). The name must match
# the configfs function "ffs.adb" and the mount source "adb".
ADB_FFS_MOUNT="/dev/usb-ffs/adb"
ADB_FFS_INSTANCE="adb"

CFG_UMS_IMAGE=""
CFG_UMS_SIZE=""
CFG_UMS_READONLY=""

load_config() {
    config_load usbgadget
    
    # Global enable/disable
    config_get_bool CFG_ENABLED usb enabled 1
    
    # Gadget name
    config_get CFG_GADGET_NAME usb gadget_name "g1"
    
    # Paths
    CFG_GADGET_PATH="/sys/kernel/config/usb_gadget/${CFG_GADGET_NAME}"
    CFG_CONFIG_PATH="${CFG_GADGET_PATH}/configs/c.1"
    CFG_FUNCTIONS_PATH="${CFG_GADGET_PATH}/functions"
    
    # USB Device IDs
    config_get CFG_VENDOR_ID usb vendor_id "0x1d6b"
    config_get CFG_PRODUCT_ID usb product_id "0x0104"
    config_get CFG_DEVICE_VERSION usb device_version "0x0100"
    config_get CFG_MANUFACTURER usb manufacturer "OpenWrt"
    config_get CFG_PRODUCT usb product "USB Gadget"
    config_get CFG_UDC_DEVICE usb udc_device ""
    config_get_bool CFG_AUTO_RECOVER usb auto_recover 1
    
    # Functions (boolean)
    config_get_bool CFG_RNDIS rndis enabled 0
    config_get_bool CFG_ECM ecm enabled 0
    config_get_bool CFG_NCM ncm enabled 0
    config_get_bool CFG_ACM acm enabled 0
    config_get_bool CFG_UMS ums enabled 0
    config_get_bool CFG_ADB adb enabled 0
    config_get_bool CFG_HID hid enabled 0
    
    # ACM options
    config_get_bool CFG_ACM_SHELL acm shell 1
    
    # UMS options
    config_get CFG_UMS_IMAGE ums image_path "/var/lib/usb-gadget/storage.img"
    config_get CFG_UMS_SIZE ums image_size "512M"
    config_get_bool CFG_UMS_READONLY ums readonly 0

    # HID options (only used for type=custom)
    config_get CFG_HID_TYPE hid type "keyboard"
    config_get CFG_HID_REPORT_DESC hid report_desc ""
    config_get CFG_HID_REPORT_LENGTH hid report_length ""
    config_get CFG_HID_SUBCLASS hid subclass ""
    config_get CFG_HID_PROTOCOL hid protocol ""
}

# ============================================================================
# Logging
# ============================================================================

log() {
    logger -t usb-gadget "$*"
    echo "[$(date '+%H:%M:%S')] $*" >&2
}

error() {
    log "ERROR: $*"
    exit 1
}

# ============================================================================
# Utilities
# ============================================================================

get_serial_number() {
    if [ -f /etc/machine-id ]; then
        sha256sum < /etc/machine-id 2>/dev/null | cut -d' ' -f1 | cut -c1-16
        return
    fi
    echo "$(date +%s)-$(( $$ + 1000 ))"
}

generate_mac() {
    local prefix="$1"
    local serial="$(get_serial_number)"
    local hash="$(echo "${serial}${prefix}" | md5sum | cut -c1-12)"
    
    # Extract bytes
    local b1="$(echo "$hash" | cut -c1-2)"
    local b2="$(echo "$hash" | cut -c3-4)"
    local b3="$(echo "$hash" | cut -c5-6)"
    local b4="$(echo "$hash" | cut -c7-8)"
    local b5="$(echo "$hash" | cut -c9-10)"
    local b6="$(echo "$hash" | cut -c11-12)"
    
    # Set locally administered, unicast
    b1="$(printf '%02x' $((0x${b1} & 0xfe | 0x02)))"
    
    echo "${b1}:${b2}:${b3}:${b4}:${b5}:${b6}"
}

find_udc() {
    # Return configured UDC if set
    if [ -n "$CFG_UDC_DEVICE" ]; then
        echo "$CFG_UDC_DEVICE"
        return
    fi
    
    # Auto-detect UDC - works on ALL hardware
    local udc="$(ls /sys/class/udc/ 2>/dev/null | head -1)"
    
    if [ -z "$udc" ]; then
        error "No UDC device found. Is USB gadget support enabled?"
    fi
    
    echo "$udc"
}

sysfs_write() {
    local path="$1"
    local value="$2"
    echo "$value" > "$path" || error "Failed to write '$value' to $path"
}

# ============================================================================
# USB Functions Setup
# ============================================================================

setup_rndis() {
    log "Enabling RNDIS"
    local func="${CFG_FUNCTIONS_PATH}/rndis.usb0"
    
    mkdir -p "$func"
    sysfs_write "${func}/host_addr" "$(generate_mac rndis-host)"
    sysfs_write "${func}/dev_addr" "$(generate_mac rndis-dev)"
    ln -sf "$func" "${CFG_CONFIG_PATH}/"
    
    # Windows compatibility
    sysfs_write "${CFG_GADGET_PATH}/os_desc/use" "1"
    sysfs_write "${CFG_GADGET_PATH}/os_desc/b_vendor_code" "0xcd"
    sysfs_write "${CFG_GADGET_PATH}/os_desc/qw_sign" "MSFT100"
    sysfs_write "${func}/os_desc/interface.rndis/compatible_id" "RNDIS"
    sysfs_write "${func}/os_desc/interface.rndis/sub_compatible_id" "5162001"
    ln -sf "${CFG_CONFIG_PATH}" "${CFG_GADGET_PATH}/os_desc/"
    
    echo "+RNDIS"
}

setup_ecm() {
    log "Enabling ECM"
    local func="${CFG_FUNCTIONS_PATH}/ecm.usb0"
    
    mkdir -p "$func"
    sysfs_write "${func}/host_addr" "$(generate_mac ecm-host)"
    sysfs_write "${func}/dev_addr" "$(generate_mac ecm-dev)"
    ln -sf "$func" "${CFG_CONFIG_PATH}/"
    
    echo "+ECM"
}

setup_ncm() {
    log "Enabling NCM"
    local func="${CFG_FUNCTIONS_PATH}/ncm.usb0"
    
    mkdir -p "$func"
    sysfs_write "${func}/host_addr" "$(generate_mac ncm-host)"
    sysfs_write "${func}/dev_addr" "$(generate_mac ncm-dev)"
    ln -sf "$func" "${CFG_CONFIG_PATH}/"
    
    echo "+NCM"
}

update_inittab_ttygs0() {
    local want_shell="$1"
    local line="ttyGS0::askfirst:/usr/libexec/login.sh"
    local tmp
    if [ "$want_shell" = "1" ]; then
        if grep -qxF "$line" /etc/inittab 2>/dev/null && \
           [ "$(grep -c 'ttyGS0' /etc/inittab 2>/dev/null || echo 0)" -eq 1 ]; then
            return 0
        fi
        log "Enabling serial shell on ttyGS0"
        tmp="/etc/inittab.tmp.$$"
        grep -v 'ttyGS0' /etc/inittab 2>/dev/null > "$tmp" || true
        echo "$line" >> "$tmp"
    else
        grep -q 'ttyGS0' /etc/inittab 2>/dev/null || return 0
        log "ACM in raw TTY mode (removing shell from inittab)"
        tmp="/etc/inittab.tmp.$$"
        grep -v 'ttyGS0' /etc/inittab 2>/dev/null > "$tmp" || true
    fi
    mv -f "$tmp" /etc/inittab
    sync
    kill -HUP 1 2>/dev/null || true
}

setup_acm() {
    log "Enabling ACM"
    local func="${CFG_FUNCTIONS_PATH}/acm.GS0"
    
    mkdir -p "$func"
    ln -sf "$func" "${CFG_CONFIG_PATH}/"
    
    update_inittab_ttygs0 "$CFG_ACM_SHELL"
    
    echo "+ACM"
}

# Generic HID keyboard/mouse via the configfs "hid" function (f_hid).
# The report descriptor must be written *before* the function is linked into
# the configuration: once linked, f_hid bumps its refcnt and configfs rejects
# report_desc writes with EBUSY.
# The descriptors below are the standard 63-byte boot keyboard and a 52-byte
# 3-button/wheel mouse. "custom" reads a binary descriptor from report_desc.
setup_hid() {
    log "Enabling HID ($CFG_HID_TYPE)"
    local func="${CFG_FUNCTIONS_PATH}/hid.usb0"
    local subclass protocol report_length desc_bytes=""

    mkdir -p "$func"

    case "$CFG_HID_TYPE" in
        keyboard)
            subclass=1
            protocol=1
            report_length=8
            desc_bytes='\005\001\011\006\241\001\005\007\031\340\051\347\025\000\045\001\165\001\225\010\201\002\225\001\165\010\201\001\225\005\165\001\005\010\031\001\051\005\221\002\225\001\165\003\221\001\225\006\165\010\025\000\045\145\005\007\031\000\051\145\201\000\300'
            ;;
        mouse)
            subclass=0
            protocol=0
            report_length=4
            desc_bytes='\005\001\011\002\241\001\011\001\241\000\005\011\031\001\051\003\025\000\045\001\225\003\165\001\201\002\225\001\165\005\201\001\005\001\011\060\011\061\011\070\025\201\045\177\165\010\225\003\201\006\300\300'
            ;;
        custom)
            [ -n "$CFG_HID_REPORT_DESC" ] || \
                error "usbgadget.hid.report_desc is required when type=custom"
            [ -f "$CFG_HID_REPORT_DESC" ] || \
                error "HID report descriptor not found: $CFG_HID_REPORT_DESC"
            [ -n "$CFG_HID_REPORT_LENGTH" ] || \
                error "usbgadget.hid.report_length is required when type=custom"
            subclass="${CFG_HID_SUBCLASS:-0}"
            protocol="${CFG_HID_PROTOCOL:-0}"
            report_length="$CFG_HID_REPORT_LENGTH"
            ;;
        *)
            error "Unknown usbgadget.hid.type '$CFG_HID_TYPE' (expected keyboard, mouse or custom)"
            ;;
    esac

    if [ "$CFG_HID_TYPE" = "custom" ]; then
        local desc_size
        desc_size="$(wc -c < "$CFG_HID_REPORT_DESC")"
        [ "$desc_size" -gt 0 ] && [ "$desc_size" -le 4096 ] || \
            error "HID report descriptor must be 1..4096 bytes (got $desc_size)"
        cat "$CFG_HID_REPORT_DESC" > "${func}/report_desc" || \
            error "Failed to write custom HID report descriptor"
    else
        printf '%b' "$desc_bytes" > "${func}/report_desc" || \
            error "Failed to write built-in HID report descriptor"
    fi

    sysfs_write "${func}/subclass" "$subclass"
    sysfs_write "${func}/protocol" "$protocol"
    sysfs_write "${func}/report_length" "$report_length"
    # IN endpoint only; host OUTPUT reports (e.g. keyboard LEDs) still use ep0.
    sysfs_write "${func}/no_out_endpoint" "1"

    # Link only after all attributes are set (see comment above).
    ln -sf "$func" "${CFG_CONFIG_PATH}/"

    echo "+HID"
}

setup_ums() {
    local image="$CFG_UMS_IMAGE"
    
    # Create image if doesn't exist
    if [ ! -f "$image" ]; then
        log "Creating storage image: $image ($CFG_UMS_SIZE)"
        mkdir -p "$(dirname "$image")"
        truncate -s "$CFG_UMS_SIZE" "$image" || \
            dd if=/dev/zero of="$image" bs=1M count="${CFG_UMS_SIZE%M}"
    fi
    
    log "Enabling UMS"
    local func="${CFG_FUNCTIONS_PATH}/mass_storage.0"
    
    mkdir -p "$func"
    sysfs_write "${func}/lun.0/ro" "$CFG_UMS_READONLY"
    sysfs_write "${func}/lun.0/file" "$image"
    ln -sf "$func" "${CFG_CONFIG_PATH}/"
    
    echo "+UMS"
}

# ADB over FunctionFS. Mirrors what HandsomeMod's gc init does:
#   create functions/ffs.adb -> mount -t functionfs adb /dev/usb-ffs/adb
#   -> start adbd -> bind UDC
setup_adb() {
    log "Enabling ADB (FunctionFS)"

    local func="${CFG_FUNCTIONS_PATH}/ffs.${ADB_FFS_INSTANCE}"

    # The configfs function instance has to exist before the FunctionFS
    # mount, otherwise the mount and the function never get connected.
    mkdir -p "$func"

    mkdir -p "$ADB_FFS_MOUNT"
    if ! mountpoint -q "$ADB_FFS_MOUNT"; then
        mount -t functionfs "$ADB_FFS_INSTANCE" "$ADB_FFS_MOUNT" || \
            error "cannot mount functionfs at $ADB_FFS_MOUNT (kernel needs CONFIG_USB_F_FS)"
    fi

    ln -sf "$func" "${CFG_CONFIG_PATH}/"

    if [ ! -x /usr/bin/adbd ]; then
        log "WARNING: /usr/bin/adbd missing (android-tools-adbd) - ADB will not work"
        echo "+ADB(no daemon)"
        return 0
    fi

    # adbd writes the FunctionFS descriptors on ep0. Do that before the UDC
    # is bound so the ADB interface is usable on the first enumeration.
    /etc/init.d/adbd stop >/dev/null 2>&1 || true
    /etc/init.d/adbd start >/dev/null 2>&1 || true

    local i ready=0
    for i in 1 2 3 4 5; do
        ready="$(cat "$func/ready" 2>/dev/null || echo 0)"
        [ "$ready" = "1" ] && break
        sleep 1
    done

    log "adbd FunctionFS ready=${ready} pid=$(pidof adbd 2>/dev/null || echo none)"

    echo "+ADB"
}

# ============================================================================
# Network Configuration
# ============================================================================

bring_up_iface() {
    local ifname_file="$1"
    [ -f "$ifname_file" ] || return
    local iface="$(cat "$ifname_file")"
    [ -n "$iface" ] || return
    ip link set "$iface" up 2>/dev/null || ifconfig "$iface" up 2>/dev/null || true
}

BRIDGE_UCI_CHANGED=0

add_to_bridge() {
    local ifname_file="$1"
    
    [ -f "$ifname_file" ] || return
    
    local iface="$(cat "$ifname_file")"
    [ -n "$iface" ] || return
    log "Adding $iface to bridge"
    
    # Ensure interface is administrative UP so carrier is signalled to host
    ip link set "$iface" up 2>/dev/null || ifconfig "$iface" up 2>/dev/null || true

    local dev_sec=""
    for s in $(uci -q show network | grep -E '\.name=.br-lan.' | cut -d. -f2); do
        dev_sec="$s"
        break
    done
    [ -z "$dev_sec" ] && dev_sec="@device[0]"

    # Only mutate UCI / overlay when the port is not already in br-lan
    local cur_ports=" $(uci -q get "network.${dev_sec}.ports" 2>/dev/null || true) "
    case "$cur_ports" in
        *" $iface "*) ;;
        *)
            uci -q del_list "network.${dev_sec}.ports=$iface" 2>/dev/null || true
            uci add_list "network.${dev_sec}.ports=$iface"
            BRIDGE_UCI_CHANGED=1
            ;;
    esac

    # Immediately attach to kernel bridge
    ip link set "$iface" master br-lan 2>/dev/null || brctl addif br-lan "$iface" 2>/dev/null || true
}

setup_network() {
    sleep 1
    BRIDGE_UCI_CHANGED=0
    
    [ "$CFG_RNDIS" = "1" ] && add_to_bridge "${CFG_FUNCTIONS_PATH}/rndis.usb0/ifname"
    [ "$CFG_ECM" = "1" ] && add_to_bridge "${CFG_FUNCTIONS_PATH}/ecm.usb0/ifname"
    [ "$CFG_NCM" = "1" ] && add_to_bridge "${CFG_FUNCTIONS_PATH}/ncm.usb0/ifname"
    
    if [ "$BRIDGE_UCI_CHANGED" = "1" ]; then
        uci commit network
        sync
        /etc/init.d/network reload
        /etc/init.d/dnsmasq restart 2>/dev/null || true
        /etc/init.d/odhcpd restart 2>/dev/null || true
        /etc/init.d/firewall reload 2>/dev/null || true
    fi

    # Post-reload bringup check
    [ "$CFG_RNDIS" = "1" ] && bring_up_iface "${CFG_FUNCTIONS_PATH}/rndis.usb0/ifname"
    [ "$CFG_ECM" = "1" ] && bring_up_iface "${CFG_FUNCTIONS_PATH}/ecm.usb0/ifname"
    [ "$CFG_NCM" = "1" ] && bring_up_iface "${CFG_FUNCTIONS_PATH}/ncm.usb0/ifname"
}

# ============================================================================
# Main Gadget Management
# ============================================================================

setup_gadget() {
    # Load configuration
    load_config
    
    # Check if gadget is enabled
    if [ "$CFG_ENABLED" != "1" ]; then
        log "USB Gadget is disabled in config (usb.enabled=0)"
        log "USB port available for host mode"
        return 0
    fi
    
    log "Setting up USB gadget"
    log "Gadget name: $CFG_GADGET_NAME"
    log "Gadget path: $CFG_GADGET_PATH"
    
    # Prepare system
    if ! lsmod | grep -q "^libcomposite "; then
        modprobe libcomposite 2>/dev/null || true
    fi
    
    if ! mountpoint -q /sys/kernel/config; then
        log "Mounting configfs"
        mount -t configfs none /sys/kernel/config
    fi
    
    # Create gadget directory
    mkdir -p "$CFG_GADGET_PATH" || error "Failed to create gadget directory"
    cd "$CFG_GADGET_PATH" || error "Cannot change directory"
    
    # Device descriptors
    sysfs_write idVendor "$CFG_VENDOR_ID"
    sysfs_write idProduct "$CFG_PRODUCT_ID"
    sysfs_write bcdDevice "$CFG_DEVICE_VERSION"
    
    # Composite device class
    sysfs_write bDeviceClass "0xEF"
    sysfs_write bDeviceSubClass "0x02"
    sysfs_write bDeviceProtocol "0x01"
    
    # Strings (USB descriptors)
    mkdir -p strings/0x409
    sysfs_write strings/0x409/serialnumber "$(get_serial_number)"
    sysfs_write strings/0x409/manufacturer "$CFG_MANUFACTURER"
    sysfs_write strings/0x409/product "$CFG_PRODUCT"
    
    # Configuration
    mkdir -p "${CFG_CONFIG_PATH}/strings/0x409"
    
    local config_string=""
    local has_wakeup=0
    
    # Setup enabled functions in order
    # RNDIS must be first for Windows compatibility
    if [ "$CFG_RNDIS" = "1" ]; then
        config_string="${config_string}$(setup_rndis)"
        has_wakeup=1
    fi
    
    if [ "$CFG_ACM" = "1" ]; then
        config_string="${config_string}$(setup_acm)"
    fi
    
    if [ "$CFG_ECM" = "1" ] && [ "$CFG_NCM" != "1" ]; then
        config_string="${config_string}$(setup_ecm)"
        has_wakeup=1
    fi
    
    if [ "$CFG_NCM" = "1" ]; then
        config_string="${config_string}$(setup_ncm)"
        has_wakeup=1
    fi
    
    if [ "$CFG_HID" = "1" ]; then
        config_string="${config_string}$(setup_hid)"
    fi

    if [ "$CFG_UMS" = "1" ]; then
        config_string="${config_string}$(setup_ums)"
    fi

    if [ "$CFG_ADB" = "1" ]; then
        config_string="${config_string}$(setup_adb)"
    fi

    # Check if any function was enabled
    if [ -z "$config_string" ]; then
        log "WARNING: No USB functions enabled"
        log "Enable at least one function (rndis, ecm, ncm, acm, ums, adb, or hid)"
        cd /sys/kernel/config/usb_gadget
        rmdir "$CFG_GADGET_NAME" 2>/dev/null || true
        return 1
    fi
    
    # Configuration attributes
    if [ "$has_wakeup" = "1" ]; then
        sysfs_write "${CFG_CONFIG_PATH}/bmAttributes" "0xe0"
    else
        sysfs_write "${CFG_CONFIG_PATH}/bmAttributes" "0xc0"
    fi
    
    sysfs_write "${CFG_CONFIG_PATH}/MaxPower" "250"
    
    # Set configuration string (remove leading +)
    config_string="$(echo "$config_string" | sed 's/^+//')"
    sysfs_write "${CFG_CONFIG_PATH}/strings/0x409/configuration" "$config_string"
    
    # Find and enable UDC
    local udc="$(find_udc)"
    log "Enabling UDC: $udc"
    sysfs_write UDC "$udc"
    
    # Configure network
    setup_network
    
    log "USB Gadget setup complete"
}

teardown_gadget() {
    log "Tearing down USB gadget"
    
    # Load config to get paths
    load_config
    
    if [ ! -d "$CFG_GADGET_PATH" ]; then
        log "Gadget not found, nothing to tear down"
        return
    fi
    
    cd "$CFG_GADGET_PATH" || return
    
    # Disable gadget
    echo "" > UDC 2>/dev/null || true

    # Stop adbd and release FunctionFS before the ffs function is removed
    if [ -x /etc/init.d/adbd ]; then
        /etc/init.d/adbd stop >/dev/null 2>&1 || true
    fi
    if mountpoint -q "$ADB_FFS_MOUNT" 2>/dev/null; then
        umount "$ADB_FFS_MOUNT" 2>/dev/null || true
    fi
    
    # Remove from network bridge
    local removed=0
    for ifname in functions/*/ifname; do
        if [ -f "$ifname" ]; then
            local iface="$(cat "$ifname")"
            [ -n "$iface" ] || continue
            for dev_sec in $(uci -q show network | grep -E '\.name=.br-lan.' | cut -d. -f2) "@device[0]"; do
                if uci -q del_list "network.${dev_sec}.ports=$iface" 2>/dev/null; then
                    removed=1
                fi
            done
        fi
    done
    if [ "$removed" = "1" ] && [ -n "$(uci -q changes network 2>/dev/null)" ]; then
        uci commit network
        sync
        /etc/init.d/network reload
    fi
    
    # Remove configuration links
    rm -f configs/c.1/* 2>/dev/null || true
    rm -f os_desc/c.1 2>/dev/null || true
    rmdir configs/c.1/strings/0x409 2>/dev/null || true
    rmdir configs/c.1 2>/dev/null || true
    
    # Remove function directories
    for func in functions/*; do
        [ -d "$func" ] && rmdir "$func" 2>/dev/null || true
    done
    
    # Remove strings
    rmdir strings/0x409 2>/dev/null || true
    
    # Remove gadget
    cd /sys/kernel/config/usb_gadget
    rmdir "$CFG_GADGET_NAME" 2>/dev/null || true
    
    # Clean shell from inittab
    update_inittab_ttygs0 0
    
    log "Teardown complete"
    log "USB port available for host mode"
}

status() {
    load_config
    
    # Check if globally disabled
    if [ "$CFG_ENABLED" != "1" ]; then
        echo "USB Gadget: Disabled in configuration"
        echo "Status: Inactive (host mode available)"
        echo ""
        echo "To enable: uci set usbgadget.usb.enabled='1' && uci commit"
        return 1
    fi
    
    if [ -d "$CFG_GADGET_PATH" ] && [ -s "${CFG_GADGET_PATH}/UDC" ]; then
        local udc="$(cat "${CFG_GADGET_PATH}/UDC")"
        local udc_state="$(cat "/sys/class/udc/${udc}/state" 2>/dev/null)"
        [ -n "$udc_state" ] || udc_state="unknown"
        local auto_recover="disabled"
        [ "$CFG_AUTO_RECOVER" = "1" ] && auto_recover="enabled"
        echo "USB Gadget: $CFG_GADGET_NAME"
        echo "Status: Active (device mode)"
        echo "UDC: $udc"
        echo "UDC state: $udc_state"
        echo "Auto-recover (boot): $auto_recover"
        echo ""
        echo "Enabled functions:"
        for f in "$CFG_CONFIG_PATH"/*; do
            [ -L "$f" ] || continue
            echo "  - $(basename "$f")"
        done
        
        # Show ACM status
        if [ "$CFG_ACM" = "1" ]; then
            echo ""
            echo "Serial console:"
            if [ -c /dev/ttyGS0 ]; then
                if [ "$CFG_ACM_SHELL" = "1" ]; then
                    echo "  /dev/ttyGS0 - Available (with shell)"
                else
                    echo "  /dev/ttyGS0 - Available (raw TTY)"
                fi
            else
                echo "  /dev/ttyGS0 - Not found"
            fi
        fi
        
        # Show ADB status
        if [ "$CFG_ADB" = "1" ]; then
            echo ""
            echo "ADB (FunctionFS):"
            if mountpoint -q "$ADB_FFS_MOUNT" 2>/dev/null; then
                echo "  ${ADB_FFS_MOUNT} - mounted"
            else
                echo "  ${ADB_FFS_MOUNT} - not mounted"
            fi
            if pidof adbd >/dev/null 2>&1; then
                echo "  adbd - running (pid $(pidof adbd))"
            else
                echo "  adbd - stopped"
            fi
            echo "  host: adb devices"
        fi
        
        # Show HID status
        if [ "$CFG_HID" = "1" ]; then
            echo ""
            echo "HID ($CFG_HID_TYPE):"
            echo "  UDC state: $udc_state"
            if [ -c /dev/hidg0 ]; then
                echo "  /dev/hidg0 - available"
            else
                echo "  /dev/hidg0 - not found"
            fi
            echo "  type text: hid-typing 'hello'"
        fi
        
        # Show network interfaces
        echo ""
        echo "Network interfaces:"
        for ifname in "${CFG_FUNCTIONS_PATH}"/*/ifname; do
            if [ -f "$ifname" ]; then
                local iface="$(cat "$ifname")"
                local state="$(cat /sys/class/net/$iface/operstate 2>/dev/null || echo unknown)"
                echo "  - $iface ($state)"
            fi
        done
        
        return 0
    else
        echo "USB Gadget: $CFG_GADGET_NAME"
        echo "Status: Inactive"
        echo ""
        echo "Start with: /etc/init.d/usb-gadget start"
        return 1
    fi
}

# ============================================================================
# Main Entry Point
# ============================================================================

case "${1:-}" in
    start)
        teardown_gadget
        setup_gadget
        ;;
    stop)
        teardown_gadget
        ;;
    restart)
        teardown_gadget
        setup_gadget
        ;;
    status)
        status
        ;;
    -h|--help)
        cat <<'USAGE'
Usage: usb-gadget {start|stop|restart|status} | -h|--help

Build, tear down or inspect the USB gadget described by /etc/config/usbgadget.
All configuration lives in uci; this script only applies it.

Commands:
  start     (Re)build the gadget from the current uci config
  stop      Tear the gadget down
  restart   Tear down, then build again
  status    Show the configured functions and the live UDC state

Options:
  -h, --help   Show this help and exit

Configuration:
  uci show usbgadget
  uci set usbgadget.<section>.<option>=<value> && uci commit usbgadget

Service:  /etc/init.d/usb-gadget {start|stop|restart|status}
USAGE
        exit 0
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|status}  (see --help)" >&2
        exit 1
        ;;
esac
