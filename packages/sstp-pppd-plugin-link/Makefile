# SPDX-License-Identifier: GPL-2.0-only

include $(TOPDIR)/rules.mk

PKG_NAME:=sstp-pppd-plugin-link
PKG_VERSION:=1.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-only

include $(INCLUDE_DIR)/package.mk

define Build/Compile
endef

define Package/sstp-pppd-plugin-link
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=VPN
  TITLE:=Expose sstp-client's pppd plugin in pppd's plugin directory
  DEPENDS:=+sstp-client
endef

define Package/sstp-pppd-plugin-link/description
sstpc invokes pppd with the bare plugin name sstp-pppd-plugin.so, while
sstp-client installs the plugin as /usr/lib/sstp-pppd-plugin.so. pppd 2.5.2
searches /usr/lib/pppd/2.5.2, so install a relative symlink there.
endef

define Package/sstp-pppd-plugin-link/install
	$(INSTALL_DIR) $(1)/usr/lib/pppd/2.5.2
	ln -sf ../../sstp-pppd-plugin.so \
		$(1)/usr/lib/pppd/2.5.2/sstp-pppd-plugin.so
endef

$(eval $(call BuildPackage,sstp-pppd-plugin-link))
