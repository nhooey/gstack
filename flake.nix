{
  description = "gstack — Garry's Stack: Claude Code skills + fast headless browser";

  inputs = {
    # gstack tracks recent Bun + Node releases, so we pin to the rolling
    # `nixos-unstable` channel rather than a numbered stable release. Switch to
    # `nixos-XX.YY` if you'd rather have boring upgrades.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    systems.url = "github:nix-systems/default";

    devshell = {
      url = "github:numtide/devshell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-parts,
      systems,
      devshell,
      treefmt-nix,
      ...
    }@inputs:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = import systems;

      imports = [
        devshell.flakeModule
        treefmt-nix.flakeModule
      ];

      perSystem =
        {
          config,
          pkgs,
          lib,
          system,
          ...
        }:
        let
          # Single source of truth for the project toolchain. Override these and
          # every consumer (dev shell, checks, future package outputs) picks the
          # change up automatically.
          bun = pkgs.bun;
          nodejs = pkgs.nodejs_22;
          garnixApps = import ./nix/garnix.nix { inherit pkgs system; };
        in
        {
          inherit (garnixApps) apps;

          treefmt = {
            projectRootFile = "flake.nix";
            # Only nixfmt for now. Adding shfmt / prettier / etc. would mass-rewrite
            # existing shell scripts, CHANGELOG.md, and generated SKILL.md files —
            # opt those in deliberately in follow-up PRs once excludes are dialled in.
            programs.nixfmt.enable = true;
            settings.global.excludes = [
              "browse/dist/**"
              "design/dist/**"
              "make-pdf/dist/**"
              "bin/gstack-global-discover"
              "node_modules/**"
              "**/*.lock"
              "**/*.lockb"
            ];
          };

          devshells.default = {
            name = "gstack";
            motd = ''
              {bold}{14}🥞 Entering gstack dev shell{reset}
              Run {bold}menu{reset} to list available commands.
            '';
            packages = [
              bun
              nodejs
              pkgs.actionlint
              pkgs.gh
              pkgs.git
              pkgs.jq
              pkgs.ripgrep
              pkgs.shellcheck
            ];
            # Uncomment to use the Nix-provided Playwright browsers (heavy closure,
            # ~1.5GB) instead of letting `bun install` download its own:
            #
            # env = [
            #   { name = "PLAYWRIGHT_BROWSERS_PATH"; value = "${pkgs.playwright-driver.browsers}"; }
            #   { name = "PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD"; value = "1"; }
            # ];
            commands = [
              # build
              {
                category = "build";
                name = "build";
                help = "Build all binaries (browse, design, make-pdf, find-browse) and regenerate SKILL.md files";
                command = "bun run build";
              }
              {
                category = "build";
                name = "gen-skill-docs";
                help = "Regenerate SKILL.md files from their .tmpl templates";
                command = "bun run gen:skill-docs";
              }

              # ci
              {
                category = "ci";
                name = "check";
                help = "Run `nix flake check` (formatting + flake eval)";
                command = "nix flake check";
              }
              {
                category = "ci";
                name = "fmt";
                help = "Format every supported filetype via treefmt (Nix, shell)";
                command = "nix fmt";
              }
              {
                category = "ci";
                name = "fmt-check";
                help = "Verify formatting without writing changes";
                command = "nix fmt -- --ci";
              }

              # dev
              {
                category = "dev";
                name = "dev";
                help = "Run the browse CLI in dev mode, e.g. `dev goto https://example.com`";
                command = ''bun run dev "$@"'';
              }
              {
                category = "dev";
                name = "server";
                help = "Start the local browse daemon (sidebar / MCP / agent connections)";
                command = "bun run server";
              }
              {
                category = "dev";
                name = "skill-watch";
                help = "Watch + auto-regenerate SKILL.md files on template changes";
                command = "bun run dev:skill";
              }

              # eval
              {
                category = "eval";
                name = "eval-compare";
                help = "Compare two eval runs (auto-picks the most recent pair)";
                command = ''bun run eval:compare "$@"'';
              }
              {
                category = "eval";
                name = "eval-list";
                help = "List eval runs stored under ~/.gstack-dev/evals/";
                command = "bun run eval:list";
              }
              {
                category = "eval";
                name = "eval-select";
                help = "Show which tests would run based on the current diff";
                command = "bun run eval:select";
              }
              {
                category = "eval";
                name = "eval-summary";
                help = "Aggregate stats across every eval run";
                command = "bun run eval:summary";
              }

              # lint
              # `actionlint` and `shellcheck` are on PATH directly via `packages`
              # below; devshell command wrappers with the same name would collide
              # on `bin/<tool>`. The `shellcheck-all` wrapper picks a non-clashing
              # name so it can call shellcheck under the hood.
              {
                category = "lint";
                name = "shellcheck-all";
                help = "Run shellcheck against every tracked *.sh file";
                command = ''
                  git ls-files -z '*.sh' \
                    | xargs -0 -r shellcheck
                '';
              }
              {
                category = "lint";
                name = "slop";
                help = "Run slop-scan across the whole repo";
                command = "bun run slop";
              }
              {
                category = "lint";
                name = "slop-diff";
                help = "Run slop-scan against files changed on this branch only";
                command = "bun run slop:diff";
              }

              # test
              {
                category = "test";
                name = "test";
                help = "Run free tests (browse + snapshot + skill validation), <2s";
                command = "bun test";
              }
              {
                category = "test";
                name = "test-e2e";
                help = "Run E2E tests, diff-based (~\\$3.85/run max). Needs ANTHROPIC_API_KEY";
                command = ''bun run test:e2e "$@"'';
              }
              {
                category = "test";
                name = "test-evals";
                help = "Run paid evals: LLM judge + E2E (diff-based, ~\\$4/run max)";
                command = ''bun run test:evals "$@"'';
              }
              {
                category = "test";
                name = "test-gate";
                help = "Run gate-tier tests only (CI default — blocks merge)";
                command = "bun run test:gate";
              }
              {
                category = "test";
                name = "test-periodic";
                help = "Run periodic-tier tests (weekly cron / manual)";
                command = "bun run test:periodic";
              }

              # update
              {
                category = "update";
                name = "update-deps";
                help = "Refresh JS/TS dependencies via bun";
                command = "bun update";
              }
              {
                category = "update";
                name = "update-flake";
                help = "Refresh every flake input to its latest revision";
                command = "nix flake update";
              }
            ];
          };
        };
    };
}
