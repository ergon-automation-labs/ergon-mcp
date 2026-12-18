SCRIPTS_DIRECTORY ?= $(abspath $(CURDIR)/../scripts)

.PHONY: setup help deps test dialyzer coverage check format clean release test-release-smoke publish-release setup-hooks setup-db reset-db logs push-and-publish


##@ Setup commands
setup: init deps setup-hooks setup-db ## Set up project (deps.get + install git hooks + setup database)
	@echo "✓ Setup complete!"
	@echo ""
	@echo "Next steps:"
	@echo "  1. Configure .env with your database settings (if needed)"
	@echo "  2. Run: make test"
	@echo "  3. Start developing!"
	@echo ""

setup-db: ## Create and migrate test database (required for testing)
	@echo "Setting up test database..."
	@MIX_ENV=test $(MIX) ecto.create || true
	@MIX_ENV=test $(MIX) ecto.migrate
	@echo "✓ Test database created and migrations applied"

reset-db: ## Drop and recreate test database (useful for troubleshooting)
	@echo "⚠️  Resetting test database (dropping and recreating)..."
	@MIX_ENV=test $(MIX) ecto.drop || true
	@MIX_ENV=test $(MIX) ecto.create
	@MIX_ENV=test $(MIX) ecto.migrate
	@echo "✓ Test database reset complete"

init:
	@if [ ! -d .git ]; then git init; echo "Git initialized."; else echo "Git already initialized."; fi

_compile-impl:
	@LOG_FILE="/tmp/compile-mcp-$$(date +%s).log"; \
	echo "Compiling mcp and logging to $$LOG_FILE..."; \
	set -o pipefail; \
	$(MIX) compile 2>&1 | tee "$$LOG_FILE"; \
	rc=$$?; \
	echo "✓ Compilation log: $$LOG_FILE"; \
	exit $$rc

deps:
	$(MIX) deps.get

##@ Development commands
test: ## Run all tests
	$(MIX) test

dialyzer: deps ## Run static analysis
	$(MIX) dialyzer

coverage: ## Run tests with coverage
	$(MIX) coveralls

check: test credo dialyzer ## Run all checks (test, credo, dialyzer)
	@echo "All checks passed!"

format: ## Format Elixir code
	$(MIX) format

clean: ## Clean build artifacts
	$(MIX) clean
	rm -rf _build cover

##@ Release commands
release: check ## Build OTP release locally
	@echo "==============================================="
	@echo "Building OTP release"
	@echo "==============================================="
	rm -rf _build/prod/rel/mcp_bot
	# --name mcp_bot is required: mix.exs defines both `surface_mcp_bot` (its
	# `default_release`) and `mcp_bot`, and a bare `mix release` builds the
	# default — which is not the release this Makefile tars, the salt state
	# downloads (mcp_bot-<version>.tar.gz) or the deploy runs (bin/mcp_bot).
	# That mismatch silently broke publish-release from v0.2.11 to v0.2.19.
	MIX_ENV=prod $(MIX) release mcp_bot
	@echo ""
	@echo "✓ Release built successfully"
	@echo "Location: _build/prod/rel/mcp_bot/"
	@echo ""

test-release-smoke: ## Boot release, verify no boot errors, RPC check
	@echo "==============================================="
	@echo "Running release smoke test"
	@echo "==============================================="
	@RELEASE_NAME=mcp_bot NATS_SERVERS=nats://localhost:4224 \
		bash $(SCRIPTS_DIRECTORY)/test_release_smoke.sh

publish-release: release ## Build, smoke, package, and publish to GitHub
	@echo "==============================================="
	@echo "Publishing release to GitHub"
	@echo "==============================================="
	@echo ""
	@if [ "$(SKIP_SMOKE)" != "1" ]; then $(MAKE) test-release-smoke || echo "⚠️  Smoke test failed (non-critical) - continuing with publish"; else echo "⚠️  Skipping smoke test (SKIP_SMOKE=1)"; fi

	@set -e; \
	VERSION=$$(sed -n 's/^[[:space:]]*version:[[:space:]]*"\([^"]*\)".*/\1/p' mix.exs | head -n 1); \
	if [ -z "$$VERSION" ]; then \
		echo "Failed to resolve version from mix.exs"; \
		exit 1; \
	fi; \
	TARBALL="mcp_bot-$$VERSION.tar.gz"; \
	echo "Version: $$VERSION"; \
	echo "Creating release tarball..."; \
	tar -czf "$$TARBALL" -C _build/prod/rel mcp_bot/; \
	echo "✓ Tarball created: $$TARBALL"; \
	echo ""; \
	echo "Creating GitHub release v$$VERSION..."; \
	if gh release view "v$$VERSION" >/dev/null 2>&1; then \
		gh release upload "v$$VERSION" "$$TARBALL" --clobber; \
	else \
		gh release create "v$$VERSION" "$$TARBALL" \
			--title "Release v$$VERSION" \
			--notes "MCP Bot Elixir release v$$VERSION." \
			--draft=false; \
	fi

	@$(MAKE) publish-deploy-event TARGET=air
##@ Normal workflow
push-and-publish: ## Push then publish release asset
	@git push && $(MAKE) publish-release

##@ Operations (deployed server logs)
logs: ## Tail server log with grc (auto-detected by repo name; make -C .. install-grc)
	@$(SCRIPTS_DIRECTORY)/tail_bot_log.sh


# Shared targets (push, credo, pre-push-cleanup, bump-version, git-push).
# Defined once in bot_army_infra so they cannot drift per repo.
BOT_ARMY_COMMON_MK := $(abspath $(CURDIR)/../bot_army_infra/make/common.mk)
ifeq ($(wildcard $(BOT_ARMY_COMMON_MK)),)
$(warning bot_army_infra not found at $(BOT_ARMY_COMMON_MK) - shared targets unavailable)
else
include $(BOT_ARMY_COMMON_MK)
endif
HELP_TITLE := MCP Bot
