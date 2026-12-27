#!/bin/bash
# Baut CubeSpaces (Universal: Intel + Apple Silicon), installiert es nach /Programme und startet es.
# Aufruf im Terminal, im Ordner des Projekts:  bash build.sh

cd "$(dirname "$0")" || exit 1
APP="CubeSpaces.app"
BUNDLE_ID="de.qbert.CubeSpaces"
CERT_NAME="CubeSpaces Signierung"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist 2>/dev/null)
# Entwickler-Bau mit Testmodus: nur wenn es die Datei .build/diagnose gibt. Nie weitergeben!
DEFINES=""; ZUSATZ=""
if [ -f .build/diagnose ]; then DEFINES="-D DIAGNOSE"; ZUSATZ="-ENTWICKLER"; fi
PAKET="CubeSpaces-${VERSION:-neu}$ZUSATZ"      # Name von Ordner und ZIP für andere Macs, z. B. CubeSpaces-5.98

# ---------------------------------------------------------------------------
# Einmalig: eigenes Signier-Zertifikat anlegen.
# Damit erkennt macOS CubeSpaces auch nach einem Neubau wieder, und die Rechte
# (Bedienungshilfen, Bildschirmaufnahme) bleiben erhalten.
# ---------------------------------------------------------------------------
if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "$CERT_NAME"; then
  echo ">>> Lege einmalig das Signier-Zertifikat „$CERT_NAME“ an."
  echo ">>> macOS fragt dabei nach deinem Passwort (Zertifikat als vertrauenswürdig markieren)."
  TMP=$(mktemp -d)
  EXPORT_PW=$(/usr/bin/openssl rand -hex 24)   # nur für die Zwischendatei, jedes Mal neu
  cat > "$TMP/cert.cnf" <<EOF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $CERT_NAME
[ ext ]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
      -keyout "$TMP/key.pem" -out "$TMP/cert.pem" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
      -name "$CERT_NAME" -passout "pass:$EXPORT_PW" -out "$TMP/cert.p12" >/dev/null 2>&1
  security import "$TMP/cert.p12" -k "$KEYCHAIN" -P "$EXPORT_PW" -T /usr/bin/codesign >/dev/null 2>&1
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"
  rm -rf "$TMP"
  if security find-identity -v -p codesigning 2>/dev/null | grep -q "$CERT_NAME"; then
    echo ">>> Zertifikat angelegt."
  else
    echo ">>> Zertifikat konnte nicht angelegt werden – es wird wie bisher ohne Zertifikat signiert."
  fi
fi

SIGN_WITH_CERT=0
security find-identity -v -p codesigning 2>/dev/null | grep -q "$CERT_NAME" && SIGN_WITH_CERT=1

{
  echo "=== Build $(date) ==="
  sw_vers
  echo "Architektur: $(uname -m)"
  echo "SDK: $(xcrun --show-sdk-version 2>&1)"
  swiftc --version 2>&1

  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS"
  cp Info.plist "$APP/Contents/Info.plist"
  mkdir -p "$APP/Contents/Resources"
  if [ -d AppIcon.iconset ]; then
    iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" && echo "Icon ok"
  fi

  # Universal-App: für Intel (x86_64) und Apple Silicon (arm64) bauen und zusammenfügen
  FRAMEWORKS="-framework AppKit -framework Carbon -framework ScreenCaptureKit -framework QuartzCore -framework ServiceManagement -framework ApplicationServices -framework ImageIO -framework UniformTypeIdentifiers -framework IOSurface"
  mkdir -p .build
  for ARCH in x86_64 arm64; do
    echo "--- baue für $ARCH"
    swiftc -O $DEFINES -swift-version 5 -target "$ARCH-apple-macos14.0" $FRAMEWORKS \
      Sources/*.swift -o ".build/CubeSpaces-$ARCH" || { echo "BUILD FEHLGESCHLAGEN ($ARCH)"; exit 1; }
  done
  lipo -create .build/CubeSpaces-x86_64 .build/CubeSpaces-arm64 -output "$APP/Contents/MacOS/CubeSpaces" \
    || { echo "ZUSAMMENFÜGEN FEHLGESCHLAGEN"; exit 1; }
  echo "Architekturen: $(lipo -archs "$APP/Contents/MacOS/CubeSpaces")"

  # „runtime“ = Hardened Runtime: verhindert, dass fremder Code in die App geladen wird und ihre Rechte mitbenutzt
  SIGN_OPTIONS=(--force --deep --options runtime --entitlements CubeSpaces.entitlements --identifier "$BUNDLE_ID")
  if [ "$SIGN_WITH_CERT" = "1" ]; then
    echo "Signiere mit Zertifikat „$CERT_NAME“"
    codesign "${SIGN_OPTIONS[@]}" -s "$CERT_NAME" "$APP" \
      || { echo "SIGNIEREN MIT ZERTIFIKAT FEHLGESCHLAGEN – signiere ohne"; codesign "${SIGN_OPTIONS[@]}" -s - "$APP"; }
  else
    codesign "${SIGN_OPTIONS[@]}" -s - "$APP" || { echo "SIGNIEREN FEHLGESCHLAGEN"; exit 1; }
  fi
  codesign -dvv "$APP" 2>&1 | grep -E "Authority|Signature|flags" || true

  # Weitergabe-Paket für andere Macs: App + Installationsprogramm zum Doppelklicken
  rm -rf .paket "$PAKET.zip"
  mkdir -p ".paket/$PAKET"
  cp -R "$APP" ".paket/$PAKET/"
  cat > ".paket/$PAKET/Installieren.command" <<'INSTALL'
#!/bin/bash
# Installiert CubeSpaces nach /Programme – Doppelklick genügt.
cd "$(dirname "$0")" || exit 1
BUNDLE_ID="de.qbert.CubeSpaces"
CERT_NAME="CubeSpaces Signierung"
echo "Installiere CubeSpaces …"
pkill -x CubeSpaces 2>/dev/null
sleep 0.5

# War die bisherige Version mit demselben Zertifikat signiert? Dann bleiben die Rechte gültig.
KEEP_RIGHTS=0
if [ -d /Applications/CubeSpaces.app ] && codesign -dvv /Applications/CubeSpaces.app 2>&1 | grep -q "Authority=$CERT_NAME"; then
  KEEP_RIGHTS=1
fi

rm -rf /Applications/CubeSpaces.app
cp -R CubeSpaces.app /Applications/ || { echo "Kopieren fehlgeschlagen."; read -r -p "Enter zum Schließen"; exit 1; }
xattr -dr com.apple.quarantine /Applications/CubeSpaces.app 2>/dev/null

if [ "$KEEP_RIGHTS" = "0" ]; then
  # alte Freigaben (von einer anders signierten Version) entfernen, sonst fragt macOS ständig
  tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1
  tccutil reset ScreenCapture "$BUNDLE_ID" >/dev/null 2>&1
fi

open /Applications/CubeSpaces.app
echo
if [ "$KEEP_RIGHTS" = "1" ]; then
  echo "Fertig – die Rechte bleiben erhalten."
else
  echo "Fertig. Bitte jetzt Bedienungshilfen und Bildschirmaufnahme erlauben,"
  echo "danach CubeSpaces über ⧉ → Beenden schließen und neu öffnen."
fi
echo
read -r -p "Enter zum Schließen"
INSTALL
  chmod +x ".paket/$PAKET/Installieren.command"
  ditto -c -k --keepParent ".paket/$PAKET" "$PAKET.zip" && echo "Paket für andere Macs: $PAKET.zip"
  rm -rf .paket
  echo "BUILD OK"
} 2>&1 | tee build.log

if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  echo
  echo ">>> Es gab einen Fehler. Das Protokoll liegt in build.log."
  exit 1
fi

# Laufende Version beenden, installieren
pkill -x CubeSpaces 2>/dev/null
sleep 0.5
rm -rf "/Applications/$APP"
cp -R "$APP" "/Applications/$APP"

# Rechte zurücksetzen – nur nötig, wenn NICHT mit dem Zertifikat signiert wurde
# (Achtung: die Authority-Zeile zeigt codesign erst ab -dvv)
SIGNED_WITH_CERT_NOW=0
codesign -dvv "/Applications/$APP" 2>&1 | grep -q "Authority=$CERT_NAME" && SIGNED_WITH_CERT_NOW=1
if [ "$SIGNED_WITH_CERT_NOW" = "0" ]; then
  tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1
  tccutil reset ScreenCapture "$BUNDLE_ID" >/dev/null 2>&1
  NEED_PERMISSIONS=1
else
  NEED_PERMISSIONS=0
fi

touch "/Applications/$APP"   # Icon-Cache auffrischen
open "/Applications/$APP"
echo
echo ">>> CubeSpaces wurde gestartet (Symbol ⧉ in der Menüleiste)."
if [ "$NEED_PERMISSIONS" = "1" ]; then
  echo ">>> Bitte die Rechte für Bedienungshilfen und Bildschirmaufnahme erlauben,"
  echo ">>> danach CubeSpaces über ⧉ → Beenden schließen und neu öffnen:"
  echo ">>>   open /Applications/CubeSpaces.app"
  [ "$SIGNED_WITH_CERT_NOW" = "1" ] && echo ">>> (Dank Zertifikat ist das ab jetzt nur noch dieses eine Mal nötig.)"
else
  echo ">>> Rechte bleiben erhalten – nichts weiter zu tun."
fi
echo
echo ">>> Für andere Macs (Intel und Apple Silicon): $PWD/$PAKET.zip"
