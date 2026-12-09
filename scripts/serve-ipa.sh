#!/usr/bin/env bash
# Builds a development IPA and serves it over Tailscale as an install page, so an iPhone on
# the tailnet installs it from Safari (docs/ota.md).
#
#   scripts/serve-ipa.sh                       build, export and serve at https://<this Mac>.ts.net:8446
#   scripts/serve-ipa.sh --note "What is new"  the line under the title (default: version, branch, core)
#   scripts/serve-ipa.sh --no-build            serve the IPA built last time again
#   scripts/serve-ipa.sh --stop                stop serving it
#
# The page is scripts/ota/index.html ({{NOTE}} and {{BASE_URL}} filled in). Everything it
# serves is written to build/ota (gitignored). Only devices on the tailnet reach it, and the
# IPA installs only on the iPhones registered on the team (development signing).
#
# Builds with project.local.yml when scripts/local-core.sh is on, else project.yml.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/ota"
SITE="$OUT/site"
TEAM="62TSR9B3L6"
HTTPS_PORT=8446
LOCAL_PORT=8796
NOTE=""
BUILD=1
STOP=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --note) NOTE="$2"; shift 2 ;;
    --port) HTTPS_PORT="$2"; shift 2 ;;
    --local-port) LOCAL_PORT="$2"; shift 2 ;;
    --no-build) BUILD=0; shift ;;
    --stop) STOP=1; shift ;;
    *) echo "usage: $0 [--note text] [--port 8446] [--local-port 8796] [--no-build] [--stop]" >&2; exit 2 ;;
  esac
done

step() { printf '\n\033[1m%s\033[0m\n' "$1"; }

# The server this script started on LOCAL_PORT, if any; anything else there is left alone.
stop_server() {
  local pids
  pids="$(lsof -t -nP -iTCP:"$LOCAL_PORT" -sTCP:LISTEN 2>/dev/null || true)"
  [[ -z "$pids" ]] && return 0
  for pid in $pids; do
    if ps -o command= -p "$pid" | grep -q "http.server $LOCAL_PORT"; then  # allow-legacy-search
      kill "$pid"
    else
      echo "Port $LOCAL_PORT is taken by something else ($(ps -o command= -p "$pid")); pick another with --local-port." >&2
      exit 1
    fi
  done
}

if [[ $STOP == 1 ]]; then
  stop_server
  tailscale serve --https="$HTTPS_PORT" off >/dev/null 2>&1 || true
  echo "Stopped serving on $HTTPS_PORT."
  exit 0
fi

HOST="$(tailscale status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')"
BASE="https://$HOST:$HTTPS_PORT"

# Never take over another service's HTTPS port.
SERVED="$(tailscale serve status 2>/dev/null || true)"
if printf '%s\n' "$SERVED" | awk -v want="$HOST:$HTTPS_PORT" '
    index($0, want) { inside = 1; next }
    /^https?:\/\// { inside = 0 }
    inside && /proxy/ { print }' | grep -qv "127.0.0.1:$LOCAL_PORT"; then  # allow-legacy-search
  echo "$BASE already serves something else; pick another with --port." >&2
  exit 1
fi

SPEC="project.yml"
if [[ -f "$ROOT/project.local.yml" ]]; then SPEC="project.local.yml"; fi

# Anonymous usage counts' PostHog key, as the Mac's releases get it (docs/ota.md); without
# it the build counts nothing.
POSTHOG_KEY="${NIMBRA_POSTHOG_KEY:-}"
if [[ -z "$POSTHOG_KEY" && -f "$HOME/.config/nimbra/build.env" ]]; then
  POSTHOG_KEY="$(sed -n 's/^NIMBRA_POSTHOG_KEY=//p' "$HOME/.config/nimbra/build.env" | tail -n 1 | tr -d "\"' ")"
fi

# The OAuth client ids (Config/OAuth.xcconfig) are gitignored, so a worktree has none: take
# the main checkout's. A build without them cannot renew any sign-in, so the iPhone it is
# installed on has to sign in to every Google and Microsoft account again.
OAUTH="$ROOT/Config/OAuth.xcconfig"
if [[ $BUILD == 1 && ! -f "$OAUTH" ]]; then
  MAIN="$(dirname "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)")"
  if [[ "$MAIN" != "$ROOT" && -f "$MAIN/Config/OAuth.xcconfig" ]]; then
    cp "$MAIN/Config/OAuth.xcconfig" "$OAUTH"
    echo "Took Config/OAuth.xcconfig from $MAIN." >&2
  else
    echo "No Config/OAuth.xcconfig: this build could not renew any sign-in (docs/development.md, \"Sign-in\")." >&2
    exit 1
  fi
fi

if [[ $BUILD == 1 ]]; then
  step "Archiving ($SPEC)"
  [[ -n "$POSTHOG_KEY" ]] || echo "No NIMBRA_POSTHOG_KEY: this build counts no opens." >&2
  (cd "$ROOT" && xcodegen --spec "$SPEC" --quiet)
  rm -rf "$OUT/Nimbra.xcarchive" "$OUT/export"
  mkdir -p "$OUT"
  xcodebuild -project "$ROOT/Nimbra.xcodeproj" -scheme Nimbra -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$OUT/Nimbra.xcarchive" \
    -allowProvisioningUpdates -quiet archive NIMBRA_POSTHOG_KEY="$POSTHOG_KEY"

  # Never serve a build without the client ids: installing it signs every account out.
  for key in NimbraGoogleClientID NimbraMicrosoftClientID; do
    value="$(/usr/libexec/PlistBuddy -c "Print :$key" "$OUT/Nimbra.xcarchive/Products/Applications/Nimbra.app/Info.plist" 2>/dev/null || true)"
    if [[ -z "$value" || "$value" == '$('* ]]; then
      echo "The build has no $key (Config/OAuth.xcconfig): not serving it." >&2
      exit 1
    fi
  done

  step "Exporting the IPA"
  cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>debugging</string>
	<key>teamID</key>
	<string>$TEAM</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>thinning</key>
	<string>&lt;none&gt;</string>
	<key>manifest</key>
	<dict>
		<key>appURL</key>
		<string>$BASE/Nimbra.ipa</string>
		<key>displayImageURL</key>
		<string>$BASE/icon57.png</string>
		<key>fullSizeImageURL</key>
		<string>$BASE/icon512.png</string>
	</dict>
</dict>
</plist>
EOF
  xcodebuild -exportArchive -archivePath "$OUT/Nimbra.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -exportPath "$OUT/export" -allowProvisioningUpdates -quiet
fi

APP="$OUT/Nimbra.xcarchive/Products/Applications/Nimbra.app"
if [[ ! -f "$OUT/export/Nimbra.ipa" ]]; then
  echo "No IPA in $OUT/export: run without --no-build." >&2
  exit 1
fi
if ! grep -q "$BASE/Nimbra.ipa" "$OUT/export/manifest.plist"; then  # allow-legacy-search
  echo "The IPA built last time points at another address: run without --no-build." >&2
  exit 1
fi

step "Staging the page"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")"
if [[ "$SPEC" == "project.local.yml" ]]; then
  CORE="a local build"
else
  CORE="$(sed -n 's/^ *exactVersion: *//p' "$ROOT/project.yml" | head -n 1)"
fi
BRANCH="$(git -C "$ROOT" branch --show-current)"
SHA="$(git -C "$ROOT" rev-parse --short HEAD)"
if [[ -z "$NOTE" ]]; then
  NOTE="Development build $VERSION ($BUILD_NUMBER) from $BRANCH at $SHA, on nimbra-core $CORE."
fi
rm -rf "$SITE"
mkdir -p "$SITE"
cp "$OUT/export/Nimbra.ipa" "$OUT/export/manifest.plist" "$SITE/"
ICON="$(ls "$APP"/AppIcon60x60@2x.png 2>/dev/null | head -n 1)"
sips -s format png -z 512 512 "$ICON" --out "$SITE/icon512.png" >/dev/null
sips -s format png -z 57 57 "$ICON" --out "$SITE/icon57.png" >/dev/null
cp "$SITE/icon512.png" "$SITE/icon.png"
python3 - "$ROOT/scripts/ota/index.html" "$SITE/index.html" "$NOTE" "$BASE" <<'PY'
import html, sys
template, out, note, base = sys.argv[1:]
page = open(template).read().replace("{{NOTE}}", html.escape(note)).replace("{{BASE_URL}}", base)
open(out, "w").write(page)
PY

step "Serving"
stop_server
nohup python3 -m http.server "$LOCAL_PORT" --bind 127.0.0.1 --directory "$SITE" >"$OUT/server.log" 2>&1 &
sleep 1
tailscale serve --bg --https="$HTTPS_PORT" "http://127.0.0.1:$LOCAL_PORT" >/dev/null

# Checked through the tailnet address, as the iPhone reaches it.
for path in "" manifest.plist Nimbra.ipa icon.png; do
  code="$(curl -s -o /dev/null -w '%{http_code}' "$BASE/$path")"
  if [[ "$code" != "200" ]]; then
    echo "$BASE/$path answered $code." >&2
    exit 1
  fi
done

step "Ready"
echo "$BASE"
echo "Open it on the iPhone in Safari and tap Install. Stop with: scripts/serve-ipa.sh --stop"
