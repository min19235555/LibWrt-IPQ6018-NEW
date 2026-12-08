include $(TOPDIR)/rules.mk

PKG_NAME:=qmodem-cn5100-led
PKG_VERSION:=1.0
PKG_RELEASE:=1
PKGARCH:=all

include $(INCLUDE_DIR)/package.mk

define Package/qmodem-cn5100-led
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=QModem LED profile for ZMTel CN5100
  DEPENDS:=+qmodem
  PKGARCH:=all
endef

define Package/qmodem-cn5100-led/description
  CN5100 status LED profile for QModem. The red LED blinks during boot,
  stays solid while the modem is not usable, and turns blue once the
  modem is registered with a valid signal.
endef

define Build/Compile
endef

define Package/qmodem-cn5100-led/install
	$(INSTALL_DIR) $(1)/usr/share/qmodem/led_scripts
	$(INSTALL_BIN) ./files/cn5100.sh $(1)/usr/share/qmodem/led_scripts/cn5100.sh
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/90-qmodem-led-cn5100 $(1)/etc/uci-defaults/90-qmodem-led-cn5100
endef

$(eval $(call BuildPackage,qmodem-cn5100-led))
