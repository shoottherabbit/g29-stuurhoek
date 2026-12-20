#!/bin/zsh
# Maakt appcast.xml voor de nieuwste G29-Stuur.dmg. Tekent met de privesleutel uit de sleutelhanger (account g29-stuurhoek).
set -e
cd "$(dirname "$0")"
VERSION=$(grep -m1 '^VERSION=' build_app.sh | cut -d'"' -f2)
BUILD=$(grep -m1 '^BUILD=' build_app.sh | cut -d'"' -f2)
REPO=$(grep -m1 '^REPO=' build_app.sh | cut -d'"' -f2)
SIG=$(./vendor/bin/sign_update --account g29-stuurhoek G29-Stuur.dmg)   # geeft sparkle:edSignature="..." length="..."
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>G29 Stuur</title>
    <item>
      <title>Versie $VERSION</title>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>12.0</sparkle:minimumSystemVersion>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/G29-Stuur.dmg" type="application/octet-stream" $SIG/>
    </item>
  </channel>
</rss>
XML
echo "klaar: appcast.xml (versie $VERSION, build $BUILD)"
