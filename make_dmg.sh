#!/bin/zsh
# Maakt G29-Stuur.dmg (release-build, zonder pad van deze machine).
set -e
cd "$(dirname "$0")"
./build_app.sh release
STAGE="$(mktemp -d)/G29 Stuur"
mkdir -p "$STAGE"
cp -R "G29 Stuur.app" "$STAGE/"
ln -s /Applications "$STAGE/Programma's"
cat > "$STAGE/Lees mij.txt" <<'TXT'
G29 Stuur
1. Sleep "G29 Stuur" naar Programma's.
2. De app is niet door Apple ondertekend: klik de eerste keer met rechts op de app en kies Open.
3. De eerste keer installeert de app een onderdeel (hidapi). Dat vraagt internet en de Xcode command line tools
   (Terminal: xcode-select --install) en duurt een halve minuut.
4. Sluit G HUB af, anders kan het je instellingen overschrijven.
De app stelt het stuur alleen in zolang hij open is.
TXT
rm -f G29-Stuur.dmg
hdiutil create -volname "G29 Stuur" -srcfolder "$STAGE" -ov -format UDZO G29-Stuur.dmg >/dev/null
echo "klaar: $PWD/G29-Stuur.dmg"
