# Emacs Plus Development Makefile
#
# Usage:
#   make test                     Run all unit tests
#   make validate                 Validate build.yml config
#   make formula-30               Build Emacs 30 formula
#   make formula-31 --HEAD        Build with extra brew args
#   make cask                     Install cask (test local changes)
#   make cask@master              Install cask@master (test local changes)
#   make postinstall-formula      Simulate formula post-install (icon only)
#   make postinstall-cask         Re-run cask postflight

.PHONY: test validate postinstall-formula postinstall-cask cask cask@next cask@master help

# Capture extra args (everything after the target)
EXTRA_ARGS := $(wordlist 2,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
# Turn extra args into do-nothing targets so make doesn't complain
$(eval $(EXTRA_ARGS):;@:)

# Default target
help:
	@echo "Emacs Plus Development"
	@echo ""
	@echo "Testing:"
	@echo "  make test                     Run all unit tests"
	@echo "  make validate                 Validate build.yml for formula & cask"
	@echo ""
	@echo "Formula (build from source):"
	@echo "  make formula-VERSION [ARGS]   Build formula (VERSION: 29, 30, 31, 32)"
	@echo "  make formula-30               Build Emacs 30 (stable release)"
	@echo "  make formula-30 --HEAD        Build Emacs 30 from emacs-30 branch HEAD"
	@echo "  make formula-31               Build Emacs 31 (always from emacs-31 branch HEAD)"
	@echo "  make formula-32               Build Emacs 32 (always from master HEAD)"
	@echo ""
	@echo "Cask (pre-built binary, tests local Cask/ and Library/ changes):"
	@echo "  make cask                     Install emacs-plus-app cask"
	@echo "  make cask@next                Install emacs-plus-app@next cask"
	@echo "  make cask@master              Install emacs-plus-app@master cask"
	@echo ""
	@echo "Post-install (test on existing installation):"
	@echo "  make postinstall-formula      Simulate formula post-install (icon only)"
	@echo "  make postinstall-cask         Re-run cask postflight scripts"

#
# Testing
#

test:
	@echo "==> Running unit tests"
	@for test in tests/test_*.rb; do \
		echo "Running $$test..."; \
		ruby "$$test" || exit 1; \
	done
	@echo "==> All tests passed"

validate:
	@ruby -e ' \
		$$LOAD_PATH.unshift "."; \
		require "Library/BuildConfig"; \
		result = BuildConfig.load_config; \
		if result[:source]; \
			puts "==> Loaded build config from: #{result[:source]}"; \
			puts; \
			puts "Formula context:"; \
			BuildConfig.print_config(result[:config], result[:source], context: :formula, output: method(:puts)); \
			puts; \
			puts "Cask context:"; \
			BuildConfig.print_config(result[:config], result[:source], context: :cask, output: method(:puts)); \
			puts; \
			puts "==> Config is valid"; \
		else; \
			puts "==> No build config found"; \
		end \
	'

#
# Formula builds
#

# Homebrew 7.0.14 dropped installing formulae from a file path, so the copy is
# installed through a temporary tap that links to this checkout. The tap, its
# trust entry and the copy are removed when the target exits.
LOCAL_TAP := d12frosted-local/emacs-plus

formula-%:
	@echo "==> Building emacs-plus@$*"
	@VERSION=$*; \
	SOURCE_FILE="Formula/emacs-plus@$$VERSION.rb"; \
	TARGET_FILE="Formula/emacs-plus-local.rb"; \
	TAP_DIR="$$(brew --repository)/Library/Taps/d12frosted-local/homebrew-emacs-plus"; \
	if [ ! -f "$$SOURCE_FILE" ]; then \
		echo "Error: $$SOURCE_FILE not found"; \
		echo "Valid versions: 29, 30, 31, 32"; \
		exit 1; \
	fi; \
	if [ -e "$$TAP_DIR" ] && [ ! -L "$$TAP_DIR" ]; then \
		echo "Error: $$TAP_DIR exists and is not a symlink"; \
		exit 1; \
	fi; \
	cleanup() { \
		rm -f "$$TARGET_FILE"; \
		brew untrust --formula "$(LOCAL_TAP)/emacs-plus-local" >/dev/null 2>&1; \
		rm -f "$$TAP_DIR"; \
		rmdir "$$(dirname "$$TAP_DIR")" 2>/dev/null; \
		true; \
	}; \
	trap cleanup EXIT INT TERM; \
	cp "$$SOURCE_FILE" "$$TARGET_FILE"; \
	case $$VERSION in \
		29) sed -i '' 's/class EmacsPlusAT29/class EmacsPlusLocal/g' "$$TARGET_FILE" ;; \
		30) sed -i '' 's/class EmacsPlusAT30/class EmacsPlusLocal/g' "$$TARGET_FILE" ;; \
		31) sed -i '' 's/class EmacsPlusAT31/class EmacsPlusLocal/g' "$$TARGET_FILE" ;; \
		32) sed -i '' 's/class EmacsPlusAT32/class EmacsPlusLocal/g' "$$TARGET_FILE" ;; \
	esac; \
	export HOMEBREW_EMACS_PLUS_MODE=local; \
	export HOMEBREW_NO_INSTALL_UPGRADE=true; \
	export HOMEBREW_NO_AUTO_UPDATE=true; \
	mkdir -p "$$(dirname "$$TAP_DIR")"; \
	ln -sfn "$$PWD" "$$TAP_DIR"; \
	brew trust --formula "$(LOCAL_TAP)/emacs-plus-local" >/dev/null || exit 1; \
	brew uninstall emacs-plus-local 2>/dev/null || true; \
	HOMEBREW_DEVELOPER=1 brew install --formula "$(LOCAL_TAP)/emacs-plus-local" $(EXTRA_ARGS)

#
# Post-install simulation
#

postinstall-formula:
	@echo "==> Running formula post-install simulation"
	@ruby scripts/postinstall-formula.rb

postinstall-cask:
	@echo "==> Running cask postflight simulation"
	@ruby scripts/postinstall-cask.rb

#
# Cask installation (tests local Cask/ and Library/ changes)
#

# Casks must be in a tap, so we temporarily replace the tap's cask with our modified version
cask:
	@echo "==> Installing emacs-plus-app cask (with local Library/ changes)"
	@LOCAL_PATH=$$(pwd); \
	TAP_CASK="$$(brew --repository d12frosted/emacs-plus)/Casks/emacs-plus-app.rb"; \
	BACKUP="$$TAP_CASK.backup"; \
	cleanup() { [ -f "$$BACKUP" ] && mv "$$BACKUP" "$$TAP_CASK"; }; \
	trap cleanup EXIT INT TERM; \
	cp "$$TAP_CASK" "$$BACKUP"; \
	sed -e "s|tap = Tap.fetch.*|local_path = \"$$LOCAL_PATH\"|" \
	    -e 's|#{tap.path}|#{local_path}|g' \
	    "$$BACKUP" > "$$TAP_CASK"; \
	brew reinstall --cask emacs-plus-app $(EXTRA_ARGS)

cask@next:
	@echo "==> Installing emacs-plus-app@next cask (with local Library/ changes)"
	@LOCAL_PATH=$$(pwd); \
	TAP_CASK="$$(brew --repository d12frosted/emacs-plus)/Casks/emacs-plus-app@next.rb"; \
	BACKUP="$$TAP_CASK.backup"; \
	cleanup() { [ -f "$$BACKUP" ] && mv "$$BACKUP" "$$TAP_CASK"; }; \
	trap cleanup EXIT INT TERM; \
	cp "$$TAP_CASK" "$$BACKUP"; \
	sed -e "s|tap = Tap.fetch.*|local_path = \"$$LOCAL_PATH\"|" \
	    -e 's|#{tap.path}|#{local_path}|g' \
	    "$$BACKUP" > "$$TAP_CASK"; \
	brew reinstall --cask emacs-plus-app@next $(EXTRA_ARGS)

cask@master:
	@echo "==> Installing emacs-plus-app@master cask (with local Library/ changes)"
	@LOCAL_PATH=$$(pwd); \
	TAP_CASK="$$(brew --repository d12frosted/emacs-plus)/Casks/emacs-plus-app@master.rb"; \
	BACKUP="$$TAP_CASK.backup"; \
	cleanup() { [ -f "$$BACKUP" ] && mv "$$BACKUP" "$$TAP_CASK"; }; \
	trap cleanup EXIT INT TERM; \
	cp "$$TAP_CASK" "$$BACKUP"; \
	sed -e "s|tap = Tap.fetch.*|local_path = \"$$LOCAL_PATH\"|" \
	    -e 's|#{tap.path}|#{local_path}|g' \
	    "$$BACKUP" > "$$TAP_CASK"; \
	brew reinstall --cask emacs-plus-app@master $(EXTRA_ARGS)
