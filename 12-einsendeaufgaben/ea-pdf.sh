#!/bin/sh
# Erzeugt aus der .adoc-Datei einer Einsendeaufgabe das Abgabe-PDF.
#
# Aufruf:  ./ea-pdf.sh <semester>/aufgabe1.adoc
# Ausgabe: <Modulnummer>-EA<Nr>-<Name>-<Matrikelnummer>.pdf im Ordner der .adoc-Datei
#
# - Kurs, Einheit, Name und Matrikelnummer stehen in der Kopfzeile jeder Seite.
# - Keine rote Schrift (Korrekturen erfolgen in Rot), kein Deckblatt.
# - Name und Matrikelnummer kommen aus ~/.config/studium/person.adoc
#   (anderer Ort: Variable EA_PERSON).
# - Weg: HTML (MathJax setzt die Formeln) -> Chrome im Hintergrund -> PDF.
#   Benötigt asciidoctor, Google Chrome und Internetzugang (MathJax).
set -eu

CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
PERSON="${EA_PERSON:-$HOME/.config/studium/person.adoc}"

die() { echo "ea-pdf: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "Aufruf: $0 <datei.adoc>"
src=$1
[ -f "$src" ] || die "Datei nicht gefunden: $src"
[ -x "$CHROME" ] || die "Chrome nicht gefunden: $CHROME (Pfad über die Variable CHROME angeben)"
command -v asciidoctor >/dev/null || die "asciidoctor ist nicht installiert"

# Wert eines AsciiDoc-Attributs (:name: Wert) aus einer Datei lesen
attr() { sed -n "s/^:$1:[[:space:]]*//p" "$2" | head -1 | sed 's/[[:space:]]*$//'; }

[ -f "$PERSON" ] || die "Personendatei fehlt: $PERSON
  Anlegen mit zwei Zeilen:
    :name: Vorname Nachname
    :matrikelnummer: 1234567"
name=$(attr name "$PERSON")
matr=$(attr matrikelnummer "$PERSON")
[ -n "$name" ] && [ -n "$matr" ] || die ":name: oder :matrikelnummer: fehlt in $PERSON"
[ "$name" != "Vorname Nachname" ] && [ "$matr" != "0000000" ] ||
  die "In $PERSON stehen noch die Platzhalter. Bitte Name und Matrikelnummer eintragen."

kurs=$(attr kurs "$src")
einheit=$(attr einheit "$src")
[ -n "$kurs" ] && [ -n "$einheit" ] || die ":kurs: oder :einheit: fehlt am Anfang von $src"
case "$kurs$einheit" in *"<"*) die ":kurs: oder :einheit: in $src ist noch ein Platzhalter" ;; esac

# Nummer der Einsendeaufgabe: letzte Zahl im Dateinamen (aufgabe1, aufgaben1, uebung-infcod-3, ...)
base=$(basename "${src%.adoc}")
nr=$(printf '%s\n' "$base" | grep -o '[0-9][0-9]*' | tail -1 || true)
[ -n "$nr" ] || die "Im Dateinamen '$base' steht keine Nummer der Einsendeaufgabe"

# Modulkennung: führende Nummer aus :kurs:, sonst der Kursname ohne Sonderzeichen
modul=$(printf '%s\n' "$kurs" | grep -o '^[0-9][0-9]*' || true)
[ -n "$modul" ] || modul=$(printf '%s' "$kurs" | tr -cs '[:alnum:]' '-' | sed 's/^-//; s/-$//')

namefile=$(printf '%s' "$name" | tr -d '[:space:]' | tr '/\\:' '---')
dir=$(cd "$(dirname "$src")" && pwd)
out="$dir/${modul}-EA${nr}-${namefile}-${matr}.pdf"

# Text für CSS-Zeichenketten maskieren
css() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
links="$(css "$kurs") – Einsendeaufgaben zu $(css "$einheit")"
rechts="$(css "$name") · $(css "$matr")"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/docinfo.html" <<EOF
<style>
@page {
  size: A4;
  margin: 22mm 24mm 16mm 16mm;   /* rechts mehr Platz für Korrekturanmerkungen */
  @top-left   { content: "$links";  font: 8.5pt "Open Sans", "DejaVu Sans", sans-serif; color: #000;
                vertical-align: bottom; padding-bottom: 1.5mm; border-bottom: .5pt solid #000; margin-bottom: 3.5mm; white-space: nowrap; }
  @top-center { content: ""; border-bottom: .5pt solid #000; margin-bottom: 3.5mm; }
  @top-right  { content: "$rechts"; font: 8.5pt "Open Sans", "DejaVu Sans", sans-serif; color: #000;
                vertical-align: bottom; padding-bottom: 1.5mm; border-bottom: .5pt solid #000; margin-bottom: 3.5mm; white-space: nowrap; }
  @bottom-center { content: "Seite " counter(page) " von " counter(pages);
                   font: 8.5pt "Open Sans", "DejaVu Sans", sans-serif; color: #000; }
}
/* Einsendungen: nichts in Rot, alles Schwarz */
h1, h2, h3, h4, h5, h6, .title, .subheader, caption, a, a:visited, #toctitle,
.admonitionblock td.icon [class^="fa icon-"], [class*="icon-"]::before { color: #000 !important; }
#header { display: none; }
#toc { display: none; }
body { font-size: 10.5pt; }
#content { max-width: none; padding: 0; }
#content > :first-child, #content > .sect1:first-child > h2 { margin-top: 0; }
.sect1 { padding-bottom: .4em; }
.sect1 + .sect1 { border-top: 0; }
h2 { font-size: 1.35em; margin-top: .9em; }
h3 { font-size: 1.15em; }
.imageblock, .stemblock, .exampleblock, .admonitionblock, table { break-inside: avoid; }
h2, h3, h4, h5, .title { break-after: avoid; }
/* jede ==-Überschrift (Aufgabe) beginnt auf einer neuen Seite */
.sect1 + .sect1, #preamble + .sect1 { break-before: page; }
</style>
EOF

asciidoctor -a data-uri -a docinfo=shared -a docinfodir="$tmp" \
  -a name="$name" -a matrikelnummer="$matr" -o "$tmp/doc.html" "$src"

"$CHROME" --headless=new --disable-gpu --no-pdf-header-footer \
  --virtual-time-budget=20000 --print-to-pdf="$out" "file://$tmp/doc.html" 2>/dev/null

[ -s "$out" ] || die "Chrome hat kein PDF erzeugt"
echo "$out"
