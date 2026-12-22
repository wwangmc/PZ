ARCHS = arm64
TARGET = iphone:clang:14.5:13.0
THEOS_PACKAGE_SCHEME =
FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = ReceiptBatch
ReceiptBatch_FILES = Sources/main.m Sources/RBSupport.m Sources/RBAltSign.m Sources/RBRunner.m Sources/RBViewController.m
ReceiptBatch_FRAMEWORKS = UIKit Foundation Security
ReceiptBatch_CFLAGS = -fobjc-arc -Wall -Wextra -fmodules-cache-path=$(THEOS_PROJECT_DIR)/.theos/ModuleCache
ReceiptBatch_LDFLAGS = -Wl,-rpath,@executable_path/Frameworks
ReceiptBatch_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk

after-stage::
	chmod 755 $(THEOS_STAGING_DIR)/Applications/ReceiptBatch.app/Frameworks/AltSign.framework/AltSign
	ldid -S $(THEOS_STAGING_DIR)/Applications/ReceiptBatch.app/Frameworks/AltSign.framework/AltSign
