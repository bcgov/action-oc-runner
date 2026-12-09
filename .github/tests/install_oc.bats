#!/usr/bin/env bats
# oc-runner install_oc.sh: mirror channel fallback and the pinned, checksummed last resort.
# wget and sha256sum are stubbed; tar is real, against a fake archive holding an "oc" file.

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/../../scripts/install_oc.sh"
  STUBS="${BATS_TEST_TMPDIR}/bin"
  WORK="${BATS_TEST_TMPDIR}/work"
  mkdir -p "$STUBS" "$WORK" "${BATS_TEST_TMPDIR}/src"
  echo fake-oc > "${BATS_TEST_TMPDIR}/src/oc"
  tar -czf "${BATS_TEST_TMPDIR}/fake.tar.gz" -C "${BATS_TEST_TMPDIR}/src" oc
  tar -cf "${BATS_TEST_TMPDIR}/fake.tar" -C "${BATS_TEST_TMPDIR}/src" oc
  export SCRIPT STUBS WORK
  export PATH="${STUBS}:${PATH}"
  export FAKE_ARCHIVE="${BATS_TEST_TMPDIR}/fake.tar.gz"
  export FAKE_TAR="${BATS_TEST_TMPDIR}/fake.tar"
  export WGET_CALLS="${BATS_TEST_TMPDIR}/wget_calls"
  : > "$WGET_CALLS"
  export OC_VERSION=4.18
  export TRY_CLUSTER_CONSOLE=false
  export SERVER_URL="https://api.silver.devops.gov.bc.ca:6443"
  export GITHUB_OUTPUT="${BATS_TEST_TMPDIR}/github_output"
  : > "$GITHUB_OUTPUT"
  # Space-separated mirror paths (channel or release) that download; anything else fails like a 404
  export STUB_OK="stable-4.18"
  # Mirror paths that answer 200 with a body that is not a tar.gz
  export STUB_HTML=""
  export STUB_SHA=ok

  cat > "${STUBS}/wget" <<'STUB'
#!/usr/bin/env bash
out="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -qO) out="$2"; shift ;;
    https://*) url="$1" ;;
  esac
  shift
done
echo "$url" >> "$WGET_CALLS"
path="${url#https://mirror.openshift.com/pub/openshift-v4/clients/ocp/}"
path="${path%%/*}"
if [[ "$url" == *"/amd64/linux/oc.tar" ]]; then
  path="console"
fi
for bad in $STUB_HTML; do
  if [ "$bad" = "$path" ]; then echo '<html>File not found</html>' > "$out"; exit 0; fi
done
for ok in $STUB_OK; do
  if [ "$ok" = "$path" ]; then
    if [ "$path" = console ]; then cp "$FAKE_TAR" "$out"; else cp "$FAKE_ARCHIVE" "$out"; fi
    exit 0
  fi
done
: > "$out"
exit 8
STUB
  cat > "${STUBS}/sha256sum" <<'STUB'
#!/usr/bin/env bash
cat > /dev/null
[ "$STUB_SHA" = ok ]
STUB
  chmod +x "${STUBS}/wget" "${STUBS}/sha256sum"
}

run_script() {
  run bash -c 'cd "$WORK" && "$SCRIPT" 2>&1'
}

@test "stable channel works: one download, oc installed, archive removed" {
  run_script
  [ "$status" -eq 0 ]
  [ "$(cat "${WORK}/oc")" = fake-oc ]
  [ ! -e "${WORK}/oc.tar.gz" ]
  [ "$(wc -l < "$WGET_CALLS")" -eq 1 ]
  grep -qx 'https://mirror.openshift.com/pub/openshift-v4/clients/ocp/stable-4.18/openshift-client-linux.tar.gz' "$WGET_CALLS"
  [[ "$output" != *"::warning"* ]]
  grep -qx 'pinned=false' "$GITHUB_OUTPUT"
}

@test "stable channel missing: falls back to fast with a warning" {
  export STUB_OK="fast-4.18"
  run_script
  [ "$status" -eq 0 ]
  [ "$(cat "${WORK}/oc")" = fake-oc ]
  [[ "$output" == *"::warning::OpenShift CLI download or extract failed: https://mirror.openshift.com/pub/openshift-v4/clients/ocp/stable-4.18/"* ]]
  [[ "$output" == *"Installed OpenShift CLI from fast-4.18"* ]]
  [ "$(wc -l < "$WGET_CALLS")" -eq 2 ]
  grep -qx 'pinned=false' "$GITHUB_OUTPUT"
}

@test "stable and fast missing: falls back to latest" {
  export STUB_OK="latest-4.18"
  run_script
  [ "$status" -eq 0 ]
  [[ "$output" == *"Installed OpenShift CLI from latest-4.18"* ]]
  [ "$(wc -l < "$WGET_CALLS")" -eq 3 ]
  grep -qx 'pinned=false' "$GITHUB_OUTPUT"
}

@test "every channel missing: pinned release with checksum and a titled warning" {
  export STUB_OK="4.18.62"
  run_script
  [ "$status" -eq 0 ]
  [ "$(cat "${WORK}/oc")" = fake-oc ]
  [[ "$output" == *"::warning title=oc fallback::No oc 4.18 channel could be downloaded; using pinned oc 4.18.62"* ]]
  grep -qx 'https://mirror.openshift.com/pub/openshift-v4/clients/ocp/4.18.62/openshift-client-linux.tar.gz' "$WGET_CALLS"
  [ "$(wc -l < "$WGET_CALLS")" -eq 4 ]
  grep -qx 'pinned=true' "$GITHUB_OUTPUT"
}

@test "pinned release fails its checksum: error, nothing installed" {
  export STUB_OK="4.18.62" STUB_SHA=bad
  run_script
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Pinned OpenShift CLI 4.18.62 failed its sha256 check."* ]]
  [[ "$output" == *"::error::Failed to install OpenShift CLI from every source"* ]]
  [ ! -e "${WORK}/oc" ]
  [ ! -s "$GITHUB_OUTPUT" ]
  [ ! -e "${WORK}/oc.tar.gz" ]
}

@test "every source fails: one error naming them all" {
  export STUB_OK=""
  run_script
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Failed to install OpenShift CLI from every source (stable-4.18 fast-4.18 latest-4.18, 4.18.62)."* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
  [ ! -e "${WORK}/oc" ]
  [ ! -e "${WORK}/oc.tar.gz" ]
}

@test "a channel serving a bad archive falls through to the next" {
  export STUB_HTML="stable-4.18" STUB_OK="fast-4.18"
  run_script
  [ "$status" -eq 0 ]
  [ "$(cat "${WORK}/oc")" = fake-oc ]
  [[ "$output" == *"Installed OpenShift CLI from fast-4.18"* ]]
  [ ! -e "${WORK}/oc.tar.gz" ]
  grep -qx 'pinned=false' "$GITHUB_OUTPUT"
}

@test "latest uses the unversioned channels" {
  export OC_VERSION=latest STUB_OK="fast"
  run_script
  [ "$status" -eq 0 ]
  diff "$WGET_CALLS" - <<EOF
https://mirror.openshift.com/pub/openshift-v4/clients/ocp/stable/openshift-client-linux.tar.gz
https://mirror.openshift.com/pub/openshift-v4/clients/ocp/fast/openshift-client-linux.tar.gz
EOF
}

@test "cluster console download succeeds when TRY_CLUSTER_CONSOLE=true" {
  export TRY_CLUSTER_CONSOLE=true STUB_OK="console"
  run_script
  [ "$status" -eq 0 ]
  [ "$(cat "${WORK}/oc")" = fake-oc ]
  [[ "$output" == *"Installed OpenShift CLI from silver console"* ]]
  grep -qx 'https://downloads-openshift-console.apps.silver.devops.gov.bc.ca/amd64/linux/oc.tar' "$WGET_CALLS"
  [ "$(wc -l < "$WGET_CALLS")" -eq 1 ]
  grep -qx 'pinned=false' "$GITHUB_OUTPUT"
}

@test "cluster console failure falls back to mirror channel" {
  export TRY_CLUSTER_CONSOLE=true STUB_OK="fast-4.18"
  run_script
  [ "$status" -eq 0 ]
  [ "$(cat "${WORK}/oc")" = fake-oc ]
  [[ "$output" == *"::warning::Cluster console download failed (https://downloads-openshift-console.apps.silver.devops.gov.bc.ca/amd64/linux/oc.tar); falling back to mirror.openshift.com (4.18)."* ]]
  [[ "$output" == *"Installed OpenShift CLI from fast-4.18"* ]]
  grep -qx 'pinned=false' "$GITHUB_OUTPUT"
}

@test "non-bcgov server skips cluster console and uses mirror" {
  export TRY_CLUSTER_CONSOLE=true SERVER_URL="https://api.example.com:6443" STUB_OK="stable-4.18"
  run_script
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$WGET_CALLS")" -eq 1 ]
  grep -qx 'https://mirror.openshift.com/pub/openshift-v4/clients/ocp/stable-4.18/openshift-client-linux.tar.gz' "$WGET_CALLS"
}

@test "bad OC_VERSION fails before any download" {
  export OC_VERSION="4.18; rm -rf /"
  run_script
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Invalid OC_VERSION"* ]]
  [ ! -s "$WGET_CALLS" ]
}
