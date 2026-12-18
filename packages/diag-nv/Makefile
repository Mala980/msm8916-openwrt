# SPDX-License-Identifier: GPL-2.0-only

include $(TOPDIR)/rules.mk

PKG_NAME:=diag-nv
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
		-o $(PKG_BUILD_DIR)/diag_nv.bin $(PKG_BUILD_DIR)/diag_nv.c
endef

define Package/diag-nv
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Read or write a modem NV item by ID over the SMD DIAG channel
  DEPENDS:=+diag-bind
endef

define Package/diag-nv/description
Reads or writes a Qualcomm modem NV item by number over /dev/rpmsg0 using
DIAG NV_READ_F (0x26) and NV_WRITE_F (0x27). The /usr/sbin/diag_nv wrapper
invokes the compiled /usr/libexec/diag_nv.bin.
endef

define Package/diag-nv/install
	$(INSTALL_DIR) $(1)/usr/libexec
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/diag_nv.bin $(1)/usr/libexec/diag_nv.bin
endef

$(eval $(call BuildPackage,diag-nv))
