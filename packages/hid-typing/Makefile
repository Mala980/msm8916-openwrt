# SPDX-License-Identifier: GPL-2.0-only

include $(TOPDIR)/rules.mk

PKG_NAME:=hid-typing
PKG_VERSION:=1.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-only

include $(INCLUDE_DIR)/package.mk

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src/* $(PKG_BUILD_DIR)/
endef

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) \
		-o $(PKG_BUILD_DIR)/hid-typing $(PKG_BUILD_DIR)/hid-typing.c
endef

define Package/hid-typing
	SECTION:=utils
	CATEGORY:=Utilities
	TITLE:=Send keyboard text and keys through a USB HID gadget
	DEPENDS:=@USB_GADGET_SUPPORT
endef

define Package/hid-typing/description
Sends keystrokes to a Linux USB HID gadget keyboard device (default
/dev/hidg0). Accepts text and named keys (enter, tab, backspace, arrows, ...)
and maps ASCII characters using a US keyboard layout.
endef

define Package/hid-typing/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/hid-typing $(1)/usr/bin/hid-typing
endef

$(eval $(call BuildPackage,hid-typing))
