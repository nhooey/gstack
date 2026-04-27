# Garnix Action bodies. Lives outside flake.nix so the action surface stays
# legible as it grows. See https://garnix.io/docs/actions/ for the runner
# semantics; the gotchas (no /dev/net/tun, /proc EPERM, ~4.5GB RAM ceiling)
# are documented in the gstack `garnix-ci` skill.
{
  pkgs,
  system ? "x86_64-linux",
}:
let
  inherit (pkgs) lib;

  # cache.garnix.io substituter creds. https://garnix.io/docs/ci/caching/
  cacheConfig = ''
    export NIX_CONFIG="experimental-features = nix-command flakes
    accept-flake-config = true
    extra-substituters = https://cache.garnix.io
    extra-trusted-public-keys = cache.garnix.io:CTFPyKSLcx5RMJKfLo5EEPUObbA78b0YQ2DTCJXqr9g="
  '';

  setupEnv = ''
    export HOME=$(mktemp -d)
    cd "$PWD"
    ${cacheConfig}
  '';

  withDiagnostics =
    name: body:
    pkgs.writeShellScript name ''
      set -uo pipefail
      cleanup() {
        local rc=$?
        # Flush stdout so the exit-code line lands after test output, not
        # interleaved with it.
        sync || true
        echo ""
        echo "--- exit code: $rc ---"
        exit $rc
      }
      trap cleanup EXIT

      ${body}
    '';

  bunTestScript = withDiagnostics "bun-test" ''
    ${setupEnv}
    export PATH="${
      lib.makeBinPath [
        pkgs.bun
        pkgs.nodejs_22
        pkgs.git
        pkgs.coreutils
        pkgs.findutils
        pkgs.gnugrep
        pkgs.gnused
        pkgs.gnutar
        pkgs.gzip
        pkgs.cacert
      ]
    }:$PATH"
    export NIX_SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    export SSL_CERT_FILE=$NIX_SSL_CERT_FILE

    echo "==> tool versions"
    bun --version
    node --version

    echo "==> bun install --frozen-lockfile"
    bun install --frozen-lockfile

    # Pure-suite slice: skill validation, gen-skill-docs quality, make-pdf
    # tests. Skips browse/test/ — those launch real Chromium via Playwright
    # and look for compiled binaries; covering them would either require
    # bundling pkgs.playwright-driver.browsers (heavy closure) or running
    # `bun run build` first. The existing .github/workflows/* pipelines
    # already cover the browse integration tests; keep that division here
    # to stay quick. Mirrors the package.json `test` script's --ignore set
    # for paid evals.
    echo "==> bun test test/ make-pdf/test/"
    bun test test/ make-pdf/test/ \
      --ignore 'test/skill-e2e-*.test.ts' \
      --ignore test/skill-llm-eval.test.ts \
      --ignore test/skill-routing-e2e.test.ts \
      --ignore test/codex-e2e.test.ts \
      --ignore test/gemini-e2e.test.ts
  '';
in
{
  apps.bun-test = {
    type = "app";
    program = toString bunTestScript;
  };
}
