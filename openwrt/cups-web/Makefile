# SPDX-License-Identifier: MIT
#
# cups-web for OpenWrt.
#
# This source package expects an OpenWrt SDK/buildroot whose golang/host
# package is Go 1.26.1 or newer. cups-web currently uses
# http.NewCrossOriginProtection (Go 1.25+) and its go.mod asks for Go 1.26.
#
# The upstream frontend needs Node >= 20.19 and is not built inside the
# OpenWrt buildroot. A prebuilt dist/ tarball is shipped in files/ and is
# extracted into the source tree during Build/Prepare. Refresh it with
# scripts/build-frontend.sh in the cups-web-for-router repository.

include $(TOPDIR)/rules.mk

PKG_NAME:=cups-web
PKG_VERSION:=0.2.29
PKG_RELEASE:=1

# Pin the v0.2.29 tag commit so the source package is reproducible.
PKG_SOURCE_PROTO:=git
PKG_SOURCE_URL:=https://github.com/hanxi/cups-web.git
PKG_SOURCE_VERSION:=dc9f56b2afe5ae1c70ee084ffaf9e07802e89767
PKG_MIRROR_HASH:=skip

PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE
PKG_MAINTAINER:=cups-web-for-router contributors

PKG_BUILD_PARALLEL:=1
PKG_BUILD_DEPENDS:=golang/host

PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

GO_PKG:=cups-web
GO_PKG_BUILD_PKG:=cups-web/cmd/server

PKG_BUILD_TIME:=$(shell TZ=Asia/Shanghai date '+%Y-%m-%d_%H:%M:%S')
GO_PKG_LDFLAGS_X:= \
	main.Version=v$(PKG_VERSION)-router \
	main.BuildChannel=router \
	main.BuildCommit=$(PKG_BUILD_TIME)

include $(INCLUDE_DIR)/package.mk
include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk

define Package/cups-web
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Web based CUPS print management
  URL:=https://github.com/hanxi/cups-web
  DEPENDS:=$(GO_ARCH_DEPENDS) +ca-bundle
endef

define Package/cups-web/description
  CUPS Web is a browser based print management interface for CUPS.
  It supports multi-user login, document upload, print options, print
  history, scheduled photo printing and optional scanning. It talks to
  cupsd over IPP; install a CUPS package separately on OpenWrt.
endef

define Package/cups-web/conffiles
/etc/config/cups-web
endef

define Package/cups-web/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	[ -x /etc/init.d/cups-web ] && /etc/init.d/cups-web enable >/dev/null 2>&1
	if [ -x /etc/uci-defaults/90-cups-web ]; then
		/etc/uci-defaults/90-cups-web >/dev/null 2>&1
		rm -f /etc/uci-defaults/90-cups-web
	fi
	[ "$$(uci -q get cups-web.main.enabled 2>/dev/null)" = "1" ] && \
		/etc/init.d/cups-web restart >/dev/null 2>&1
}
exit 0
endef

define Package/cups-web/prerm
#!/bin/sh
[ -x /etc/init.d/cups-web ] && /etc/init.d/cups-web stop >/dev/null 2>&1
exit 0
endef

define Build/Prepare
	$(call Build/Prepare/Default)
	mkdir -p $(PKG_BUILD_DIR)/frontend
	tar -xzf $(CURDIR)/files/frontend-dist.tar.gz -C $(PKG_BUILD_DIR)/frontend
endef

define Package/cups-web/install
	$(call GoPackage/Package/Install/Bin,$(1))
	mv $(1)/usr/bin/server $(1)/usr/bin/cups-web
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) $(CURDIR)/files/cups-web.init $(1)/etc/init.d/cups-web
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) $(CURDIR)/files/cups-web.config $(1)/etc/config/cups-web
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) $(CURDIR)/files/90-cups-web $(1)/etc/uci-defaults/90-cups-web
endef

$(eval $(call BuildPackage,cups-web))
