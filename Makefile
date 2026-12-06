ARCHS = arm64
TARGET := iphone:clang:latest:12.0
INSTALL_TARGET_PROCESSES = CW3

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CW3Client

CW3Client_FILES = \
	src/Tweak.xm \
	src/CW3Logger.mm \
	src/CW3Config.mm \
	src/CW3Hooks.mm \
	src/CW3QoL.mm \
	src/CW3MenuUI.mm

CW3Client_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-gnu-zero-variadic-macro-arguments
CW3Client_CCFLAGS = -std=gnu++17 -fobjc-arc -Wno-deprecated-declarations -Wno-gnu-zero-variadic-macro-arguments
CW3Client_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
