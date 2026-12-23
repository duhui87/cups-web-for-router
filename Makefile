# Convenience wrapper around scripts/*.sh.
#
#   make                     build frontend, all binaries, cups-web IPKs and LuCI IPK
#   make ARCHES=x86_64 all   build only x86_64
#   make frontend            refresh the OpenWrt frontend tarball
#   make luci       build only the LuCI IPK
#   make cups       copy openwrt-musl-cups IPKs into dist/cups
#   make clean      remove build/ and dist/

ARCHES ?=

.PHONY: all frontend binary ipk luci cups clean

all:
	./scripts/build-all.sh $(ARCHES)

frontend:
	./scripts/build-frontend.sh

binary:
	./scripts/build-binary.sh $(ARCHES)

ipk:
	./scripts/build-ipk.sh $(ARCHES)

luci:
	./scripts/build-luci-ipk.sh

cups:
	./scripts/fetch-cups-ipks.sh

clean:
	rm -rf build dist
