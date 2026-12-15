# SPDX-License-Identifier: GPL-2.0-only
#
# adbd only, adapted from HandsomeMod handsomfeed utils/android-tools.
#
# uci-usb-gadget exposes a FunctionFS "adb" function; adbd is the device side
# that speaks the ADB protocol over it, so the stick can be reached with
# "adb shell" from a host without using the ACM serial console.

include $(TOPDIR)/rules.mk

PKG_NAME:=android-tools
PKG_VERSION:=4.2.2+git20130218
PKG_RELEASE:=1

PKG_SOURCE_PROTO:=git
PKG_SOURCE_URL:=https://github.com/HandsomeYingyan/android-tools.git
PKG_SOURCE_VERSION:=9a1d541442f011d3a3d780ba5a5b650c7d7cad40
# Hash of the github-archive repack for this commit (same tarball the
# clone-then-pack fallback produces), so the source is verified.
PKG_MIRROR_HASH:=6641e274d2f6df5a21a4484a5272fe2c46726a775bd2a2058a2ea944c276dab1

PKG_BUILD_PARALLEL:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=HandsomeYingyan <handsomeyingyan@gmail.com>

include $(INCLUDE_DIR)/package.mk

define Package/android-tools-adbd
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Android Debug Bridge daemon (adbd)
  URL:=http://tools.android.com/
  DEPENDS:=+zlib +libopenssl +libpthread
endef

define Package/android-tools-adbd/description
 adbd is the device side of the Android Debug Bridge. It talks to the host
 over a FunctionFS interface ("/dev/usb-ffs/adb"), which uci-usb-gadget
 creates when the "adb" function is enabled.

 Note: this build is intentionally unauthenticated (BOARD_ALWAYS_INSECURE),
 the same behaviour as HandsomeMod's package. Only enable it on trusted
 hosts.
endef

# adbd.mk links against `pkg-config --libs libcrypto` and `-lcrypt`; musl has
# no libcrypt and adbd never calls crypt(), so pass the link line explicitly.
# files/compat provides the <sys/cdefs.h> that musl lacks (see the header).
define Build/Compile
	$(MAKE) -C $(PKG_BUILD_DIR) \
		$(TARGET_CONFIGURE_OPTS) \
		TARGET=Linux \
		CFLAGS="$(TARGET_CFLAGS) $(TARGET_CPPFLAGS) -I$(CURDIR)/files/compat" \
		LDFLAGS="$(TARGET_LDFLAGS) -Wl,-s" \
		LIBS="-lc -lpthread -lz -lcrypto" \
		-f $(PKG_BUILD_DIR)/adbd.mk
endef

define Package/android-tools-adbd/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/adbd $(1)/usr/bin/adbd
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/adbd.init $(1)/etc/init.d/adbd
endef

$(eval $(call BuildPackage,android-tools-adbd))
