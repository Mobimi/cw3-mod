ARCHS = arm64
TARGET := iphone:clang:latest:12.0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = CW3Client
CW3Client_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

CW3Client_FILES = \
	src/Tweak.mm \
	src/CW3Logger.mm \
	src/CW3Config.mm \
	src/CW3Hooks.mm \
	src/CW3FluentUI.mm \
	src/CW3MenuUI.mm \
	src/DS3Config.mm \
	src/DS3Exploits.mm \
	src/DS3PanelUI.mm \
	src/DS3Link.mm \
	src/DS3Macro.mm

CW3Client_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-gnu-zero-variadic-macro-arguments
CW3Client_CCFLAGS = -std=gnu++17 -fobjc-arc -Wno-deprecated-declarations -Wno-gnu-zero-variadic-macro-arguments
CW3Client_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/library.mk
