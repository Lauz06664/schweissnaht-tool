# Schweissnaht-Tool

Lisp-Dialog für Creo Elements/Direct Modeling, der Kehlnähte als eigene 3D-Teile erzeugt.

Aktuelle Version: **V3** ([Schweissnaht_V3_001.lsp](Schweissnaht_V3_001.lsp)), von Grund auf neu geschrieben. Sie ist außerhalb von Creo mit nachgebildeten Creo-Funktionen getestet, aber noch nicht in Creo selbst.

## Bedienung

Der Dialog hat drei Eingaben:

| Eingabe | Bedeutung |
|---|---|
| Nahtdicke a | a-Maß der Kehlnaht, Voreinstellung 3,0 mm |
| Grundflaeche | Die Fläche, auf die geschweißt wird |
| Flaechen | Eine oder mehrere Flächen, die mit der Grundfläche verschweißt werden |

Grundfläche und Flächen dürfen eben oder gebogen sein und beliebig im Raum liegen.

## Was das Tool macht

- **Verbundene Naht:** Treffen sich die Nähte mehrerer Flächen, entsteht ein durchgehendes Teil. Außenecken laufen als Kreisbogen um die Ecke (bei 90° ein Viertelkreis), Innenecken werden auf Gehrung verbunden.
- **Schräge Teile:** Der Winkel zwischen den Flächen darf 25° bis 155° betragen. Das Profil passt sich an.
- **Kleiner Spalt:** Ein Spalt bis 0,8 · a (mindestens 0,2 mm, höchstens 3 mm) wird überbrückt.
- **Zu wenig Platz:** Ist ein Blech dünner als der Schenkel, wird die Naht kleiner ausgeführt und das Tool meldet das.
- **Ablage:** Die Naht heißt `Schweissnaht_1`, `Schweissnaht_2` usw. und liegt in der gemeinsamen Baugruppe der verschweißten Teile.
- **Meldungen:** Ohne Meldung ist alles wie gewünscht. Bei Einschränkungen erscheint ein Hinweis. Entsteht keine Naht, nennt das Tool den Grund und lässt das Modell unverändert.

## Nicht abgedeckt

- Stumpfnähte und andere Nahtarten außer der Kehlnaht
- Flächen, die sich nur tangential berühren, zum Beispiel ein längs auf einer Platte liegendes Rohr
- Winkel unter 25° oder über 155°

## Installation

1. Repository mit `git clone` holen.
2. `Schweissnaht_V3_001.lsp` in Creo Elements/Direct Modeling laden.
3. Den Dialog „Schweissnaht“ über die Toolbox öffnen.

## Hinweise

- Die erzeugten Nähte bitte kontrollieren. Das Tool ersetzt keinen Festigkeitsnachweis.
- [V2_007](Schweissnaht_V2_007.lsp) und [V2_008](Schweissnaht_V2_008.lsp) bleiben zum Vergleich erhalten. Alle Versionen verwenden denselben Dialognamen, es gilt die zuletzt geladene.
- Die Dateien sind im Original in UTF-16 gespeichert. `git clone` stellt dieses Format wieder her, ein Einzeldownload über die GitHub-Webseite liefert dagegen UTF-8.
