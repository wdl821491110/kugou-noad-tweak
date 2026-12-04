ARCHS = arm64
TARGET = iphone:clang:16.5:14.0
export TARGET

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = kgvipaward

kgvipaward_FILES = src/VipAward.x
kgvipaward_CFLAGS = -fobjc-arc
kgvipaward_FRAMEWORKS = Security

include $(THEOS_MAKE_PATH)/tweak.mk
