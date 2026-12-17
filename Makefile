.DEFAULT_GOAL := help
SHELL := bash

help: ## Show targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

setup: ## Interactive setup: asks what to install and which models, then installs
	@./setup.sh

check: ## Compare repo with installed files (read-only); VERBOSE=1 for diffs
	@scripts/check.sh

diff: ## Show full diffs between repo and installed files (read-only)
	@VERBOSE=1 scripts/check.sh || true

dry-run: ## Show what install would change, without writing
	@DRY=1 scripts/install.sh

install: ## Install into $$HOME (backs up any file it replaces)
	@scripts/install.sh

pull: ## Copy installed files back into the repo (after editing in place)
	@scripts/pull.sh

uninstall: ## Remove installed files that match the repo (FORCE=1 removes edited ones too)
	@scripts/uninstall.sh

test: ## Self-test: button script on a copy of main.js, shell syntax
	@scripts/test.sh

.PHONY: help setup check diff dry-run install pull uninstall test
