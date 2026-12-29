#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENGINE_DIR="${ROOT_DIR}/engine"
HELPER_OUT="${ROOT_DIR}/macos/Runner/Resources/tunbridge-helper"
RELEASE_APP="${ROOT_DIR}/build/macos/Build/Products/Release/TunBridge.app"
DIST_DIR="${ROOT_DIR}/dist"

usage() {
  cat <<'EOF'
TunBridge 自动化脚本 (scripts/tunbridge.sh)

用法:
  ./scripts/tunbridge.sh dev                编译 Go 引擎并以开发模式启动 (flutter run -d macos)
  ./scripts/tunbridge.sh test               运行 Go (-race) + Flutter analyze + Flutter widget test
  ./scripts/tunbridge.sh build [tag]        全量测试 + 编译 Release .app + 打包 dist/*.dmg 与 *.zip
  ./scripts/tunbridge.sh install            构建 Release 并一键安装到 /Applications/TunBridge.app 且启动
  ./scripts/tunbridge.sh release <vX.Y.Z>   全量测试 + 自动提交推送 main + 打标签触发 GitHub Releases
EOF
}

build_go_helper() {
  echo "==> [Go] 测试并编译按需唤醒引擎 tunbridge-helper..."
  mkdir -p "$(dirname "${HELPER_OUT}")"
  (
    cd "${ENGINE_DIR}"
    go test -v -race ./...
    CGO_ENABLED=1 go build -ldflags="-s -w" -o "${HELPER_OUT}" ./cmd/tunbridge-helper
  )
  ls -lh "${HELPER_OUT}"
}

run_all_tests() {
  build_go_helper
  echo "==> [Flutter] 运行静态检查与单元测试..."
  (
    cd "${ROOT_DIR}"
    flutter pub get
    flutter analyze
    flutter test
  )
}

build_release_app() {
  run_all_tests
  echo "==> [Flutter] 构建 macOS Release..."
  (
    cd "${ROOT_DIR}"
    flutter build macos --release
  )
  ls -lh "${RELEASE_APP}/Contents/Resources/tunbridge-helper"
}

package_dist() {
  local tag="${1:-v1.0.0}"
  echo "==> [Package] 打包 ${tag} DMG & ZIP..."
  rm -rf "${DIST_DIR}"
  mkdir -p "${DIST_DIR}/dmg_root"
  cp -R "${RELEASE_APP}" "${DIST_DIR}/dmg_root/"
  ln -s /Applications "${DIST_DIR}/dmg_root/Applications"

  local dmg_name="TunBridge-${tag}-macos-arm64.dmg"
  local zip_name="TunBridge-${tag}-macos-arm64.zip"

  hdiutil create \
    -volname "TunBridge ${tag}" \
    -srcfolder "${DIST_DIR}/dmg_root" \
    -ov -format UDZO \
    "${DIST_DIR}/${dmg_name}"

  ditto -c -k --sequesterRsrc --keepParent \
    "${RELEASE_APP}" \
    "${DIST_DIR}/${zip_name}"

  (cd "${DIST_DIR}" && shasum -a 256 "${dmg_name}" "${zip_name}" > SHA256SUMS.txt)
  rm -rf "${DIST_DIR}/dmg_root"
  echo "==> 打包完成，产物位于 ${DIST_DIR}/:"
  ls -lh "${DIST_DIR}"
}

cmd_dev() {
  build_go_helper
  echo "==> [Flutter] 启动开发模式..."
  cd "${ROOT_DIR}"
  flutter pub get
  exec flutter run -d macos
}

cmd_install() {
  build_release_app
  echo "==> [Install] 安装到 /Applications/TunBridge.app..."
  rm -rf /Applications/TunBridge.app
  cp -R "${RELEASE_APP}" /Applications/
  echo "==> 安装完成，正在启动 TunBridge..."
  open /Applications/TunBridge.app
}

cmd_release() {
  local tag="${1:-}"
  if [[ -z "${tag}" || "${tag}" != v* ]]; then
    echo "错误: 请传入以 v 开头的版本号，例如: ./scripts/tunbridge.sh release v1.0.0" >&2
    exit 1
  fi

  run_all_tests

  cd "${ROOT_DIR}"
  if git rev-parse "${tag}" >/dev/null 2>&1; then
    echo "错误: 本地标签 ${tag} 已存在，请换一个版本号或先删除旧标签。" >&2
    exit 1
  fi

  if [[ -n "$(git status --porcelain)" ]]; then
    echo "==> [Git] 检测到未提交改动，自动提交..."
    git add .
    git commit -m "release: ${tag}"
  fi

  echo "==> [Git] 推送 main 分支与标签 ${tag}（将触发 GitHub Actions 自动发布 Release）..."
  git push origin main
  git tag "${tag}"
  git push origin "${tag}"
  echo "==> 完成！请前往 https://github.com/forget-password/TunBridge/actions 查看云端构建进度。"
}

case "${1:-}" in
  dev)
    cmd_dev
    ;;
  test)
    run_all_tests
    ;;
  build)
    build_release_app
    package_dist "${2:-v1.0.0}"
    ;;
  install)
    cmd_install
    ;;
  release)
    cmd_release "${2:-}"
    ;;
  -h|--help|"")
    usage
    ;;
  *)
    echo "未知命令: $1" >&2
    usage
    exit 1
    ;;
esac
