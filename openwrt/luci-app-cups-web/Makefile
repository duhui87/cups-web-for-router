# SPDX-License-Identifier: MIT

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-cups-web
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKG_MAINTAINER:=cups-web-for-router contributors

LUCI_TITLE:=LuCI support for CUPS Web
LUCI_DESCRIPTION:=Provides a LuCI configuration and status page for CUPS Web, a browser based CUPS print management interface.
LUCI_PKGARCH:=all
LUCI_DEPENDS:=+luci-compat +cups-web

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
