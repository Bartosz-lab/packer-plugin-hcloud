#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/build-release-assets.sh <version>

Builds Packer plugin release assets into dist/.

Examples:
  scripts/build-release-assets.sh v1.7.3
  PACKER_PLUGIN_TARGETS="linux/amd64/v1 linux/arm64" scripts/build-release-assets.sh 1.7.3

Environment:
  DIST_DIR                Output directory. Defaults to dist.
  PACKER_PLUGIN_TARGETS  Space-separated GOOS/GOARCH[/variant] targets.
                         Defaults to linux/amd64/v1.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 1
fi

version="${1#v}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "version must be semver, for example v1.7.3" >&2
  exit 1
fi

project_name="packer-plugin-hcloud"
module_path="$(go list -m)"
api_version="$(go run . describe | sed -n 's/.*"api_version":"\([^"]*\)".*/\1/p')"
if [[ -z "$api_version" ]]; then
  echo "could not determine plugin api_version" >&2
  exit 1
fi

dist_dir="${DIST_DIR:-dist}"
build_dir="$dist_dir/build"
targets="${PACKER_PLUGIN_TARGETS:-linux/amd64/v1}"
checksum_file="$dist_dir/${project_name}_v${version}_SHA256SUMS"

mkdir -p "$build_dir"
: > "$checksum_file"

for target in $targets; do
  IFS=/ read -r goos goarch variant <<<"$target"
  if [[ -z "${goos:-}" || -z "${goarch:-}" ]]; then
    echo "invalid target '$target'; expected GOOS/GOARCH[/variant]" >&2
    exit 1
  fi

  artifact_arch="$goarch"
  binary_name="${project_name}_v${version}_${api_version}_${goos}_${artifact_arch}"
  if [[ "$goos" == "windows" ]]; then
    binary_name="${binary_name}.exe"
  fi

  binary_path="$build_dir/$binary_name"
  archive_name="${project_name}_v${version}_${api_version}_${goos}_${artifact_arch}.zip"
  archive_path="$dist_dir/$archive_name"

  echo "building $target -> $archive_name"

  build_env=(
    "CGO_ENABLED=0"
    "GOOS=$goos"
    "GOARCH=$goarch"
  )
  case "$goarch" in
    amd64)
      build_env+=("GOAMD64=${variant:-v1}")
      ;;
    arm)
      build_env+=("GOARM=${variant:-6}")
      ;;
  esac

  env "${build_env[@]}" go build \
    -trimpath \
    -ldflags "-s -w -X ${module_path}/version.Version=${version} -X ${module_path}/version.VersionPrerelease=" \
    -o "$binary_path" \
    .

  zip -j -q -FS "$archive_path" "$binary_path"
  (
    cd "$dist_dir"
    sha256sum "$archive_name" >> "$(basename "$checksum_file")"
  )
done

echo
echo "created:"
find "$dist_dir" -maxdepth 1 -type f -name "${project_name}_v${version}_*" -print | sort
