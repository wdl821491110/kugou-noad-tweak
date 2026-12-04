ARCHS = arm64
TARGET = iphone:clang:16.5:14.0
export TARGET

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = kugou_noad_v10c
kugou_noad_v10c_FILES = src/Tweak.xm
kugou_noad_v10c_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
