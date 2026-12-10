#! /bin/bash

set -euo pipefail

# shellcheck disable=SC2153
os="${PLATFORM%%/*}"
# $PLATFORM can be of the form <os>-<flavor>/<arch>,
# e.g. linux-d160-m2xlarge/arm64. Strip everything
# after the first hyphen.
os="${os%%-*}"
arch="${PLATFORM#*/}"
arch="${arch%%/*}"

# Image indexes record the OCI architecture
case "${arch}" in
  x86_64) oci_arch="amd64" ;;
  aarch64) oci_arch="arm64" ;;
  *) oci_arch="${arch}" ;;
esac

image_repo=$(echo -n "${IMAGE_URL}" | sed "s/\(.*\):.*/\1/")
image="${image_repo}@${IMAGE_DIGEST}"
platform="${os}/${oci_arch}"

echo "* Scanning ${PLATFORM} as ${platform} (${image})"

run() {
  if command -v retry >/dev/null 2>&1; then
    RETRY_MAX_TRIES=5 RETRY_BASE_DELAY=5 RETRY_FACTOR=2 retry "$@"
  else
    "$@"
  fi
}

extract_dir=$(mktemp -d -t check-payload.XXXXXXXX)

echo "* Extracting ${image}"
if ! run oc image extract "${image}" \
    --path="/:${extract_dir}" \
    --confirm \
    --filter-by-os="${platform}"; then
  echo "* oc image extract failed; trying again with skopeo and umoci"
  rm -rf "${extract_dir}"
  mkdir -p "${extract_dir}"
  oci_dir=$(mktemp -d -t check-payload-oci.XXXXXXXX)
  run skopeo copy --remove-signatures \
    --override-os "${os}" \
    --override-arch "${oci_arch}" \
    "docker://${image}" \
    "oci:${oci_dir}:latest"
  umoci raw unpack --rootless --image "${oci_dir}:latest" "${extract_dir}"
fi

echo "* Running check-payload against ${image}"
check-payload scan local --path "${extract_dir}"
