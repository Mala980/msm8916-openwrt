# SPDX-License-Identifier: GPL-2.0-only
#
# adbd only, adapted from HandsomeMod handsomfeed utils/android-tools.
#
# uci-usb-gadget exposes a FunctionFS "adb" function; adbd is the device side
# that speaks the ADB protocol over it, so the stick can be reached with
# "adb shell" from a host without using the ACM serial console.

include $(TOPDIR)/rules.mk

PKG_NAME:=android-tools
# apk only accepts [0-9][a-z], _suffix, ~hex and -rN in versions: no '+' and no
# multi-letter words after a dot, so use OpenWrt's ~<short sha> form.
PKG_VERSION:=4.2.2~9a1d541
PKG_RELEASE:=1

# Fetch the pinned commit straight from codeload: the git/github_archive
# methods go through api.github.com, which is unauthenticated on CI runners
# and limits out (HTTP 403), and the clone-then-pack fallback produces a
# different tarball hash than the API archive.
PKG_SOURCE:=android-tools-9a1d541442f011d3a3d780ba5a5b650c7d7cad40.tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/HandsomeYingyan/android-tools/tar.gz
PKG_SOURCE_URL_FILE:=9a1d541442f011d3a3d780ba5a5b650c7d7cad40
PKG_HASH:=09f2b90bde251ad34752e28dd339e5c50c538eb665f1093e14abf8f5800ac206
# The codeload archive has a top-level android-tools-<sha>/ directory.
PKG_UNPACK=$(HOST_TAR) -C $(PKG_BUILD_DIR) --strip-components=1 -xzf $(DL_DIR)/$(PKG_SOURCE)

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
