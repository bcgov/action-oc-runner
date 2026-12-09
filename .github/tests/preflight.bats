#!/usr/bin/env bats
# oc-runner preflight.sh: /version parsing and cache key generation (curl stubbed).

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/../../scripts/preflight.sh"
  STUBS="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "$STUBS"
  export SCRIPT STUBS
  export PATH="${STUBS}:${PATH}"
  export GITHUB_OUTPUT="${BATS_TEST_TMPDIR}/github_output"
  : > "$GITHUB_OUTPUT"
  export SERVER_URL="https://api.silver.devops.gov.bc.ca:6443"
  export RUNNER_OS="Linux"
  export RUNNER_ARCH="X64"
  export STUB_BODY='{"major":"1","minor":"31","gitVersion":"v1.31.14"}'
  export STUB_RC=0

  cat > "${STUBS}/curl" <<'STUB'
#!/usr/bin/env bash
[ "$STUB_RC" -eq 0 ] || exit "$STUB_RC"
printf '%s\n' "$STUB_BODY"
STUB
  chmod +x "${STUBS}/curl"
}

@test "valid /version response sets preflight_ok, cluster_oc_version, and cache_key" {
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qx 'preflight_ok=true' "$GITHUB_OUTPUT"
  grep -qx 'cluster_oc_version=4.18' "$GITHUB_OUTPUT"
  grep -qx 'cache_key=oc-cli-api.silver.devops.gov.bc.ca-v1.31.14-Linux-X64' "$GITHUB_OUTPUT"
}

@test "cluster upgrade bumps minor and cache_key automatically" {
  export STUB_BODY='{"major":"1","minor":"32","gitVersion":"v1.32.3"}'
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qx 'cluster_oc_version=4.19' "$GITHUB_OUTPUT"
  grep -qx 'cache_key=oc-cli-api.silver.devops.gov.bc.ca-v1.32.3-Linux-X64' "$GITHUB_OUTPUT"
}

@test "unreachable API exits 0 with empty outputs so login.sh handles reporting" {
  export STUB_RC=28
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qx 'preflight_ok=false' "$GITHUB_OUTPUT"
  grep -qx 'cluster_oc_version=' "$GITHUB_OUTPUT"
  grep -qx 'cache_key=' "$GITHUB_OUTPUT"
}

@test "invalid SERVER_URL exits 0 with empty outputs" {
  export SERVER_URL="not-a-url"
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qx 'preflight_ok=false' "$GITHUB_OUTPUT"
  grep -qx 'cache_key=' "$GITHUB_OUTPUT"
}
