#!/bin/bash
# Web版をビルドし、GitHubの deploy-web ブランチへpushするだけで
# Cloudflare Pages(GitHub連携設定後)が自動的に本番反映する運用スクリプト。
#
# 前提: Cloudflare Pagesダッシュボード側で
#   accident-manager-idex プロジェクト → Settings → Builds & deployments
#   → Connect to Git → リポジトリ: ke-suzuki-commits/accident-manager
#   → Production branch: deploy-web / Build command: (空欄) / Build output directory: /
#   の設定が完了していること。
#
# 使い方: cd /home/user/flutter_app && bash scripts/deploy_web.sh

set -e
cd "$(dirname "$0")/.."

SOURCE_COMMIT=$(git rev-parse --short HEAD)

echo "== 1. flutter analyze =="
flutter analyze

echo "== 2. flutter build web (release) =="
flutter build web --release --pwa-strategy=none \
  --dart-define=flutter.inspector.structuredErrors=false \
  --dart-define=debugShowCheckedModeBanner=false

echo "== 3. キャッシュ無効化ヘッダーを追加 =="
cat > build/web/_headers << 'HEADERS'
/*
  Cache-Control: no-cache, no-store, must-revalidate
  Pragma: no-cache
  Expires: 0
HEADERS

echo "== 4. deploy-web ブランチへpush用の一時リポジトリを作成 =="
STAGE_DIR=$(mktemp -d)
cp -r build/web/. "$STAGE_DIR/"
rm -rf "$STAGE_DIR/.wrangler" "$STAGE_DIR/.last_build_id"

cd "$STAGE_DIR"
git init -q
git checkout -b deploy-web -q
git add -A
git commit -q -m "deploy-web: $(date '+%Y-%m-%d %H:%M') 自動デプロイ (source commit ${SOURCE_COMMIT})"
git remote add origin https://github.com/ke-suzuki-commits/accident-manager.git
git push -f origin deploy-web

cd - > /dev/null
rm -rf "$STAGE_DIR"

echo "== 完了: deploy-web ブランチへpushしました。Cloudflare Pagesが自動反映します(数十秒〜数分) =="
echo "確認URL: https://accident-manager-idex.pages.dev"
