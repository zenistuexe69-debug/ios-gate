# Theos build (jailbroken / TrollStore toolchain on a Mac or WSL).
#
#   git clone --recursive https://github.com/theos/theos.git ~/theos
#   export THEOS=~/theos
#   make            -> .theos/obj/arm64/knezigate.dylib
#
# No Theos? use ./build-plain.sh — same output, plain clang.

TARGET = iphone:clang:latest:14.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = knezigate
knezigate_FILES = src/KneziAuth.m src/KneziActivationUI.m src/KneziEntry.m
knezigate_FRAMEWORKS = UIKit Foundation Security
knezigate_CFLAGS = -fobjc-arc -Isrc
knezigate_INSTALL_PATH = /usr/lib

include $(THEOS_MAKE_PATH)/library.mk
