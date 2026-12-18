.DEFAULT_GOAL := help
SHELL := bash

help: ## Show targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

setup: ## Interactive setup (on an existing install: updates it, keeps locations)
	@./setup.sh

reconfigure: ## Setup that also asks for install locations again
	@./setup.sh --reconfigure

update: ## Update an existing install with the saved settings, no questions
	@./setup.sh update

check: ## Compare repo with installed files (read-only); VERBOSE=1 for diffs
	@scripts/check.sh

diff: ## Show full diffs between repo and installed files (read-only)
	@VERBOSE=1 scripts/check.sh || true

dry-run: ## Show what install would change, without writing
	@DRY=1 scripts/install.sh

install: ## Install with the current settings (backs up any file it replaces)
	@scripts/install.sh

pull: ## Copy installed files back into the repo (after editing in place)
	@scripts/pull.sh

uninstall: ## Stop the watcher, remove installed files that match the repo (FORCE=1: edited ones too)
	@scripts/uninstall.sh

test: ## All self-tests (never touch installed files, terminals or the task queue)
	@scripts/test.sh

.PHONY: help setup reconfigure update check diff dry-run install pull uninstall test
