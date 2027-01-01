#!/bin/zsh
#
# NotchPoint yayın derlemesi: Release derler, Developer ID ile imzalar, Apple'a notarize ettirir,
# onayı uygulamaya iliştirir (staple) ve GitHub'a yüklenecek zip'i çıkarır.
#
# Kullanım:   scripts/release.sh
# Çıktı:      build/release/NotchPoint-<sürüm>.zip
#
# Gerekenler (bir kez):
#   - Keychain'de "Developer ID Application: … (TEAMID)" sertifikası ve anahtarı.
#   - notarytool giriş profili:
#       xcrun notarytool store-credentials "NotchPoint-Notary" --apple-id "<apple-id>" --team-id "<TEAMID>"
#
# Ortam değişkenleri (isteğe bağlı):
#   TEAM_ID         Birden fazla Developer ID sertifikası varsa hangisi kullanılacak. Yoksa Keychain'den okunur.
#   NOTARY_PROFILE  notarytool profil adı. Varsayılan: NotchPoint-Notary

set -euo pipefail

ROOT=${0:A:h:h}
cd "$ROOT"

PROFILE=${NOTARY_PROFILE:-NotchPoint-Notary}
OUT=build/release
ARCHIVE=$OUT/NotchPoint.xcarchive
EXPORT=$OUT/export
APP=$EXPORT/NotchPoint.app

fail() { print -u2 -- "✗ $1"; exit 1 }
step() { print -- "\n▸ $1" }

# — İmza kimliği —
identities=$(security find-identity -v -p codesigning | grep '"Developer ID Application:' || true)
[[ -n $identities ]] || fail "Keychain'de Developer ID Application sertifikası yok."
if [[ -z ${TEAM_ID:-} ]]; then
    [[ $(print -r -- $identities | wc -l) -eq 1 ]] || fail "Birden fazla Developer ID sertifikası var; TEAM_ID=<takım> ile hangisi olduğunu söyle."
    TEAM_ID=$(print -r -- $identities | sed -E 's/.*\(([A-Z0-9]{10})\)".*/\1/')
fi
print -r -- $identities | grep -q "($TEAM_ID)\"" || fail "$TEAM_ID takımı için Developer ID sertifikası yok."
print -- "Takım: $TEAM_ID · Notary profili: $PROFILE"

rm -rf "$OUT"
mkdir -p "$OUT"

# — Derle ve imzala —
step "Release derleniyor (archive)"
xcodebuild -project NotchPoint.xcodeproj -scheme NotchPoint -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" archive -quiet \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$TEAM_ID" \
    OTHER_CODE_SIGN_FLAGS="--timestamp"

step "Developer ID ile dışa aktarılıyor"
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>               <string>developer-id</string>
    <key>signingStyle</key>         <string>manual</string>
    <key>signingCertificate</key>   <string>Developer ID Application</string>
    <key>teamID</key>               <string>$TEAM_ID</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -quiet

[[ -d $APP ]] || fail "Dışa aktarılan uygulama bulunamadı: $APP"
codesign --verify --strict --deep "$APP" || fail "İmza doğrulanamadı."
# Yalnızca Apple çipi (projedeki ARCHS); Apple'a göndermeden önce bakılır.
ARCHS=$(lipo -archs "$APP/Contents/MacOS/NotchPoint")
[[ $ARCHS == arm64 ]] || fail "Uygulama yalnızca arm64 olmalı, içinde şunlar var: $ARCHS"
# Apple Music yardımcısı uygulamanın içinde, aynı takımın imzasıyla gitmeli.
HELPER=$APP/Contents/Helpers/MusicHelper.app
[[ -d $HELPER ]] || fail "Apple Music yardımcısı uygulamanın içinde yok: $HELPER"
codesign --verify --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM_ID\"" "$HELPER" \
    || fail "Yardımcının imzası doğrulanamadı."
ARCHS=$(lipo -archs "$HELPER/Contents/MacOS/MusicHelper")
[[ $ARCHS == arm64 ]] || fail "Yardımcı yalnızca arm64 olmalı, içinde şunlar var: $ARCHS"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")

# — Notarize —
step "Apple'a gönderiliyor (notarization, birkaç dakika sürebilir)"
UPLOAD=$OUT/upload.zip
ditto -c -k --keepParent "$APP" "$UPLOAD"
xcrun notarytool submit "$UPLOAD" --keychain-profile "$PROFILE" --wait --output-format json > "$OUT/notary.json" \
    || true
STATUS=$(plutil -extract status raw -o - "$OUT/notary.json" 2>/dev/null || print unknown)
SUBMISSION=$(plutil -extract id raw -o - "$OUT/notary.json" 2>/dev/null || print "")
rm -f "$UPLOAD"
if [[ $STATUS != Accepted ]]; then
    cat "$OUT/notary.json" >&2
    [[ -n $SUBMISSION ]] && xcrun notarytool log "$SUBMISSION" --keychain-profile "$PROFILE" >&2
    fail "Notarization sonucu: $STATUS"
fi
print -- "Onaylandı (gönderim $SUBMISSION)"

# — Staple ve son kontrol —
step "Onay uygulamaya iliştiriliyor (staple)"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"

ZIP=$OUT/NotchPoint-$VERSION.zip
ditto -c -k --keepParent "$APP" "$ZIP"

print -- "\n✓ Hazır: $ROOT/$ZIP (sürüm $VERSION, derleme $BUILD)"
