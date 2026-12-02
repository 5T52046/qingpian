#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

ALLOW_UNMERGED=0
ALLOW_DIRTY_WORKTREES=0
CHECK_ONLY=0
INSTALL_UDID=""
SIMULATOR_NAME="${SIMULATOR_NAME:-iPhone 18 Pro}"
TEAM_ID="${TEAM_ID:-MNBTYXH8KH}"

usage() {
    cat <<'USAGE'
Usage: Scripts/release.sh [options]

Options:
  --check-only              Run release checks only; do not build or archive.
  --allow-unmerged          Allow branches not merged into HEAD.
  --allow-dirty-worktrees   Allow other worktrees with uncommitted changes.
  --install <UDID>          Install the exported IPA to the device and launch it.
  -h, --help                Show this help.

Environment:
  BUILD_NUMBER       Override the release build number (default: timestamp).
  MARKETING_VERSION  Override the marketing version (default: project setting).
  SIMULATOR_NAME     Simulator used for unit tests (default: iPhone 18 Pro).
  TEAM_ID            Development team used for IPA export (default: MNBTYXH8KH).
USAGE
}

fail() {
    echo "RELEASE BLOCKED: $*" >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        --check-only) CHECK_ONLY=1 ;;
        --allow-unmerged) ALLOW_UNMERGED=1 ;;
        --allow-dirty-worktrees) ALLOW_DIRTY_WORKTREES=1 ;;
        --install)
            shift
            [ $# -gt 0 ] || fail "--install requires a device UDID"
            INSTALL_UDID="$1"
            ;;
        -h|--help) usage; exit 0 ;;
        *) fail "unknown option: $1" ;;
    esac
    shift
done

echo "== Release gate =="
git fetch --all --prune

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
COMMIT="$(git rev-parse --short HEAD)"
FULL_COMMIT="$(git rev-parse HEAD)"
case "$BRANCH" in
    main|release/*) ;;
    *) fail "release must run from main or release/*, currently on $BRANCH" ;;
esac

if [ -n "$(git status --porcelain)" ]; then
    git status --short >&2
    fail "current worktree is not clean"
fi

AHEAD="$(git rev-list --count HEAD..origin/main)"
if [ "$AHEAD" -ne 0 ]; then
    echo "Missing commits from origin/main:" >&2
    git log --oneline HEAD..origin/main >&2
    fail "HEAD does not contain origin/main ($AHEAD commits missing)"
fi

PAUSED_REFS="$ROOT/Scripts/release-paused-refs.tsv"
PAUSED_WORKTREES="$ROOT/Scripts/release-paused-worktrees.tsv"

REF_LIST="$(git for-each-ref --no-merged=HEAD \
    --format='%(objectname)%09%(refname)%09%(symref)' refs/heads refs/remotes)"
UNMERGED=""
while IFS=$'\t' read -r sha ref symbolic_target; do
    [ -n "$ref" ] || continue
    # Remote HEAD aliases are not branches; their target is checked separately.
    [ -z "$symbolic_target" ] || continue
    if grep -Fqx -- "$sha"$'\t'"$ref" "$PAUSED_REFS"; then
        printf 'Paused ref: %s (%s)\n' "$ref" "$sha"
    else
        UNMERGED+="$ref ($sha)"$'\n'
    fi
done <<< "$REF_LIST"
if [ -n "$UNMERGED" ] && [ "$ALLOW_UNMERGED" -eq 0 ]; then
    echo "Unmerged refs not registered at their current SHA:" >&2
    printf '%s' "$UNMERGED" >&2
    fail "review, merge, archive or register each paused ref at its current SHA"
fi

if [ "$ALLOW_DIRTY_WORKTREES" -eq 0 ]; then
    DIRTY_WORKTREES=""
    while IFS= read -r -d '' entry; do
        case "$entry" in
            'worktree '*) path="${entry#worktree }" ;;
            '')
                [ "$path" != "$ROOT" ] || continue
                status="$(git -C "$path" status --porcelain)" || fail "cannot inspect worktree: $path"
                [ -n "$status" ] || continue
                sha="$(git -C "$path" rev-parse HEAD)" || fail "cannot resolve worktree HEAD: $path"
                ref="$(git -C "$path" symbolic-ref -q HEAD || true)"
                if [ -n "$ref" ] && grep -Fqx -- "$sha"$'\t'"$ref"$'\t'"$path" "$PAUSED_WORKTREES"; then
                    printf 'Paused dirty worktree: %s (%s)\n' "$path" "$ref"
                else
                    DIRTY_WORKTREES+="$path"$'\n'
                fi
                ;;
        esac
    done < <(git worktree list --porcelain -z)
    if [ -n "$DIRTY_WORKTREES" ]; then
        echo "Other worktrees have uncommitted changes:" >&2
        printf '%s' "$DIRTY_WORKTREES" >&2
        fail "commit/archive those worktrees or explicitly register a paused worktree"
    fi
fi

BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
MARKETING_VERSION="${MARKETING_VERSION:-$(xcodebuild -showBuildSettings \
    -project Qingpian.xcodeproj -scheme Qingpian -configuration Release \
    -destination 'generic/platform=iOS' 2>/dev/null \
    | awk '/^[[:space:]]*MARKETING_VERSION = / {sub(/^.*= /, ""); print; exit}')}"
[ -n "$MARKETING_VERSION" ] || fail "cannot read MARKETING_VERSION"

echo "branch:  $BRANCH"
echo "commit:  $COMMIT"
echo "version: $MARKETING_VERSION ($BUILD_NUMBER)"
echo "unmerged branches: ${UNMERGED:-none}"

if [ "$CHECK_ONLY" -eq 1 ]; then
    echo "Release checks passed (check-only)."
    exit 0
fi

ARCHIVE="build/Qingpian-Release-${BUILD_NUMBER}.xcarchive"
EXPORT_DIR="build/Qingpian-Release-${BUILD_NUMBER}-ipa"
[ ! -e "$ARCHIVE" ] || fail "archive already exists: $ARCHIVE"
[ ! -e "$EXPORT_DIR" ] || fail "export directory already exists: $EXPORT_DIR"

echo "== Build =="
xcodebuild build \
    -project Qingpian.xcodeproj \
    -scheme Qingpian \
    -destination "platform=iOS Simulator,name=${SIMULATOR_NAME}" \
    -derivedDataPath build/DerivedData \
    GIT_COMMIT_HASH="$COMMIT" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    MARKETING_VERSION="$MARKETING_VERSION"

echo "== Unit tests =="
xcodebuild test \
    -project Qingpian.xcodeproj \
    -scheme Qingpian \
    -destination "platform=iOS Simulator,name=${SIMULATOR_NAME}" \
    -derivedDataPath build/DerivedData \
    -only-testing:QingpianTests \
    GIT_COMMIT_HASH="$COMMIT" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    MARKETING_VERSION="$MARKETING_VERSION"

echo "== Archive =="
xcodebuild archive \
    -project Qingpian.xcodeproj \
    -scheme Qingpian \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates \
    GIT_COMMIT_HASH="$COMMIT" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    MARKETING_VERSION="$MARKETING_VERSION"

EXPORT_OPTIONS="$(mktemp -t qingpian-export-options.XXXXXX.plist)"
trap 'rm -f "$EXPORT_OPTIONS"' EXIT
cat > "$EXPORT_OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>development</string>
    <key>teamID</key><string>${TEAM_ID}</string>
    <key>signingStyle</key><string>automatic</string>
    <key>stripSwiftSymbols</key><true/>
    <key>compileBitcode</key><false/>
    <key>destination</key><string>export</string>
</dict>
</plist>
PLIST

echo "== Export IPA =="
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportPath "$EXPORT_DIR" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -allowProvisioningUpdates

IPA="$EXPORT_DIR/Qingpian.ipa"
[ -f "$IPA" ] || fail "IPA not found at $IPA"

PROVENANCE="build/release-provenance-${BUILD_NUMBER}.txt"
{
    echo "branch=$BRANCH"
    echo "commit=$FULL_COMMIT"
    echo "marketing_version=$MARKETING_VERSION"
    echo "build_number=$BUILD_NUMBER"
    echo "created_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "archive=$ARCHIVE"
    echo "ipa=$IPA"
    echo "tests=QingpianTests"
} > "$PROVENANCE"

echo "== Release ready =="
echo "archive:    $ARCHIVE"
echo "ipa:        $IPA"
echo "provenance: $PROVENANCE"

if [ -n "$INSTALL_UDID" ]; then
    echo "== Install =="
    INSTALL_DIR="$(mktemp -d -t qingpian-install.XXXXXX)"
    trap 'rm -rf "$INSTALL_DIR" "$EXPORT_OPTIONS"' EXIT
    unzip -q "$IPA" -d "$INSTALL_DIR"
    xcrun devicectl device install app --device "$INSTALL_UDID" "$INSTALL_DIR/Payload/Qingpian.app"
    xcrun devicectl device process launch --device "$INSTALL_UDID" --terminate-existing com.edy.qingpian
fi
