#!/usr/bin/env bash
# GadgetCut 버전 관리 (project.yml이 정본, project.pbxproj는 생성물)
# Usage:
#   ./tools/version.sh                 # 현재 버전 표시
#   ./tools/version.sh 0.2.0           # 마케팅 버전 지정
#   ./tools/version.sh patch|minor|major  # 현재 버전에서 올리기
#   ./tools/version.sh --build-only    # 빌드 번호만 증가
# 동작: project.yml의 MARKETING_VERSION/CURRENT_PROJECT_VERSION을 갱신하고
#       xcodegen으로 프로젝트를 다시 생성한다.
set -euo pipefail

cd "$(dirname "$0")/.."
YML="project.yml"

current_marketing() {
  awk -F': *' '$1 ~ /MARKETING_VERSION/ {print $2; exit}' "$YML" | tr -d '" '
}
current_build() {
  awk -F': *' '$1 ~ /CURRENT_PROJECT_VERSION/ {print $2; exit}' "$YML" | tr -d '" '
}
git_build() {
  git rev-list --count HEAD 2>/dev/null || echo 0
}

set_versions() {
  local marketing="$1" build="$2"
  # macOS/BSD sed: -i ''
  sed -i '' -E "s/^([[:space:]]*MARKETING_VERSION: ).*/\1${marketing}/" "$YML"
  sed -i '' -E "s/^([[:space:]]*CURRENT_PROJECT_VERSION: ).*/\1${build}/" "$YML"
  if command -v xcodegen >/dev/null 2>&1; then
    echo "▸ xcodegen generate"
    xcodegen generate >/dev/null
  else
    echo "warning: xcodegen 없음 — project.pbxproj를 갱신하지 못했습니다" >&2
  fi
  echo "version ${marketing} (build ${build})"
}

next_build() {
  local cur gitc
  cur=$(current_build)
  gitc=$(git_build)
  if [[ "$gitc" -gt "$cur" ]]; then echo "$gitc"; else echo $((cur + 1)); fi
}

bump() {
  local cur major minor patch
  cur=$(current_marketing)
  IFS=. read -r major minor patch <<<"$cur"
  case "$1" in
    major) echo "$((major + 1)).0.0" ;;
    minor) echo "${major}.$((minor + 1)).0" ;;
    patch) echo "${major}.${minor}.$((patch + 1))" ;;
  esac
}

case "${1:-}" in
  "")
    echo "version $(current_marketing) (build $(current_build))"
    ;;
  --build-only)
    set_versions "$(current_marketing)" "$(next_build)"
    ;;
  patch|minor|major)
    set_versions "$(bump "$1")" "$(next_build)"
    ;;
  *)
    if [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      set_versions "$1" "$(next_build)"
    else
      echo "usage: $0 [X.Y.Z|patch|minor|major|--build-only]" >&2
      exit 1
    fi
    ;;
esac
