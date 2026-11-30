#!/bin/zsh
# Costruisce «IDE C.app» in ~/Applications (fuori dal vault). Serve solo: xcode-select --install
# Uso: Script/compila.sh               → solo per questo Mac (Apple Silicon), più veloce
#      Script/compila.sh --universale  → Apple Silicon + Intel (lo usa crea-dmg.sh per le release)
set -e
RADICE=${0:A:h:h}
APP="$HOME/Applications/IDE C.app"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# copia dei sorgenti: Syncthing a volte li tocca mentre swiftc li legge
mkdir -p "$TMP/src"
cp "$RADICE"/Sorgenti/*.swift "$RADICE/Risorse/icona.swift" "$TMP/src/"

ARCHITETTURE=(arm64)
[[ "$1" == "--universale" ]] && ARCHITETTURE=(arm64 x86_64)

# SwiftTerm (il motore del terminale, licenza MIT): scaricato e compilato una volta sola per versione e
# architettura, in ~/Library/Caches/IDE C/ (fuori dal vault). Per aggiornarlo basta cambiare la versione qui.
SWIFTTERM_VERSIONE=v1.20.0
ST="$HOME/Library/Caches/IDE C/SwiftTerm-$SWIFTTERM_VERSIONE"
if [[ ! -d "$ST/sorgenti" ]]; then
  echo "Scarico SwiftTerm $SWIFTTERM_VERSIONE (solo la prima volta)…"
  git -c advice.detachedHead=false clone -q --depth 1 --branch $SWIFTTERM_VERSIONE \
    https://github.com/migueldeicaza/SwiftTerm.git "$ST/sorgenti"
fi
for arch in $ARCHITETTURE; do
  [[ -f "$ST/$arch/libSwiftTerm.a" ]] && continue
  echo "Compilo SwiftTerm ($arch, solo la prima volta: un paio di minuti)…"
  mkdir -p "$ST/$arch"
  # il file che SwiftPM genererebbe con il suo plugin
  cat > "$ST/$arch/BuildInfo.swift" <<EOF
public enum SwiftTermBuildInfo {
    public static let branch: String? = nil
    public static let tag: String? = "$SWIFTTERM_VERSIONE"
    public static let commit: String? = nil
    public static let hasUncommittedChanges: Bool? = false
    public static let version: String = "$SWIFTTERM_VERSIONE"
}
EOF
  find "$ST/sorgenti/Sources/SwiftTerm" "$ST/$arch/BuildInfo.swift" -name '*.swift' -not -path '*/iOS/*' -print0 \
    | xargs -0 swiftc -swift-version 5 -O -module-name SwiftTerm -parse-as-library -target $arch-apple-macos13.0 \
        -D SWIFT_PACKAGE -emit-library -static -emit-module -emit-module-path "$ST/$arch/SwiftTerm.swiftmodule" \
        -o "$ST/$arch/libSwiftTerm.a" 2>"$TMP/swiftterm.log" \
    || { grep error "$TMP/swiftterm.log" >&2; rm -f "$ST/$arch/libSwiftTerm.a"; exit 1; }
done

for arch in $ARCHITETTURE; do
  echo "Compilo l'app ($arch)…"
  swiftc -swift-version 5 -O -module-name IDEC -target $arch-apple-macos13.0 \
    -I "$ST/$arch" -L "$ST/$arch" -lSwiftTerm \
    "$TMP"/src/[A-Z]*.swift "$TMP/src/main.swift" -o "$TMP/IDEC-$arch" 2>"$TMP/swiftc.log" \
    || { cat "$TMP/swiftc.log" >&2; exit 1; }
done
lipo -create "$TMP"/IDEC-* -output "$TMP/IDEC"

echo "Disegno l'icona…"
swiftc -swift-version 5 "$TMP/src/icona.swift" -o "$TMP/icona"
"$TMP/icona" "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$TMP/AppIcon.icns"

echo "Preparo il pacchetto…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/it.lproj"
cp "$TMP/IDEC" "$APP/Contents/MacOS/IDEC"
cp "$RADICE/Risorse/Info.plist" "$APP/Contents/Info.plist"
cp "$TMP/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/Licenze"
cp "$ST/sorgenti/LICENSE" "$APP/Contents/Resources/Licenze/SwiftTerm.txt"   # la licenza MIT chiede di includerla
codesign --force --sign - "$APP" 2>/dev/null
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"

echo "Fatto: $APP  (se era aperta, chiudila e riaprila)"
