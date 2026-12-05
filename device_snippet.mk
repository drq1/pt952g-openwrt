
define Device/youhua_pt952g
  DEVICE_VENDOR := Youhua
  DEVICE_MODEL := PT952G
  DEVICE_DTS := en7526f_youhua_pt952g
  KERNEL_INITRAMFS := kernel-bin | append-dtb
  DEVICE_PACKAGES := kmod-usb3 kmod-usb-storage kmod-fs-ext4 kmod-fs-vfat kmod-mt7603 wpad-basic-mbedtls luci
endef
TARGET_DEVICES += youhua_pt952g
