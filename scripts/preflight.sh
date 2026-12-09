#!/usr/bin/env bash
# oc-runner pre-flight: query /version on the OpenShift API when oc_version is unset,
# so the oc cache key tracks the cluster's Kubernetes version and follows upgrades.
# Env: SERVER_URL, RUNNER_OS, RUNNER_ARCH.
# Writes preflight_ok=true|false, cluster_oc_version, and cache_key to $GITHUB_OUTPUT.
# Never fails the job: if /version cannot be read, outputs stay empty and login.sh handles reporting.

set -eo pipefail

GITHUB_OUTPUT="${GITHUB_OUTPUT:-/dev/null}"

write_empty() {
  {
    echo "preflight_ok=false"
    echo "cluster_oc_version="
    echo "cache_key="
  } >> "$GITHUB_OUTPUT"
}

if [ -z "${SERVER_URL:-}" ] || [[ ! "${SERVER_URL}" =~ ^https:// ]]; then
  write_empty
  exit 0
fi

BODY=$(curl -sS -4 --connect-timeout 10 --max-time 10 "${SERVER_URL}/version" 2>/dev/null) || {
  write_empty
  exit 0
}

git_version=$(sed -nE 's/.*"gitVersion"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p; t done; b; :done q' <<< "$BODY")
minor=$(sed -nE 's/.*"minor"[[:space:]]*:[[:space:]]*"([0-9]+)".*/\1/p; t done; b; :done q' <<< "$BODY")
cluster_host=$(sed -E 's#^https://##; s#[:/].*$##' <<< "${SERVER_URL}")

if [[ ! "$git_version" =~ ^[A-Za-z0-9._+-]+$ ]] || [[ ! "$cluster_host" =~ ^[A-Za-z0-9.-]+$ ]]; then
  write_empty
  exit 0
fi

cluster_oc_version=""
if [[ "$minor" =~ ^[0-9]+$ ]] && [ "$minor" -ge 13 ]; then
  cluster_oc_version="4.$((minor - 13))"
fi

{
  echo "preflight_ok=true"
  echo "cluster_oc_version=${cluster_oc_version}"
  echo "cache_key=oc-cli-${cluster_host}-${git_version}-${RUNNER_OS:-Linux}-${RUNNER_ARCH:-X64}"
} >> "$GITHUB_OUTPUT"
