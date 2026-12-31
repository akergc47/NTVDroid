#!/usr/bin/env bash
# Actualiza apps.json en main con la compilación nueva (tv o ios) y lo sube.
# Uso: publish_source.sh <tv|ios> <tag> <versión> <compilación> <ruta del ipa> <notas>
# Lee siempre el apps.json más nuevo de main, para no borrar lo que subió el otro flujo.
set -euo pipefail
KIND="$1"; TAG="$2"; VERSION="$3"; BUILD="$4"; IPA="$5"; NOTES="$6"
git config user.name "github-actions[bot]"
git config user.email "github-actions[bot]@users.noreply.github.com"
for intento in 1 2 3 4 5; do
  git fetch origin main
  git checkout -B fuente origin/main
  python3 scripts/make_source.py "$KIND" "$GITHUB_REPOSITORY" "$TAG" "$VERSION" "$BUILD" "$IPA" "$NOTES"
  git add apps.json
  if git diff --cached --quiet; then echo "apps.json sin cambios"; exit 0; fi
  git commit -m "Fuente de SideStore: NTVDroid ${KIND} ${VERSION} (${BUILD}) [skip ci]"
  if git push origin HEAD:main; then exit 0; fi
  echo "main cambió mientras tanto; intento otra vez"
  sleep $((intento * 5))
done
exit 1
