TARGET := iphone:clang:latest:12.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = LiquidGlass26Prefs
LiquidGlass26Prefs_FILES = LGRootListController.m
LiquidGlass26Prefs_CFLAGS = -fobjc-arc
LiquidGlass26Prefs_FRAMEWORKS = UIKit
LiquidGlass26Prefs_PRIVATE_FRAMEWORKS = Preferences
LiquidGlass26Prefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
