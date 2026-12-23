# Schweissnaht-Tool

Lisp-Dialog für Creo Elements/Direct Modeling, der Kehlnähte als eigene 3D-Teile erzeugt.

Aktuelle Version: **V3_004** ([Schweissnaht.lsp](Schweissnaht.lsp)). V3_001 läuft in Creo. Die Änderungen seitdem sind bisher nur außerhalb von Creo mit nachgebildeten Creo-Funktionen getestet.

## Bedienung

Der Dialog hat drei Eingaben und einen Schalter:

| Eingabe | Bedeutung |
|---|---|
| Nahtdicke a | a-Maß der Kehlnaht, Voreinstellung 3,0 mm |
| Grundflaeche | Die Fläche, auf die geschweißt wird |
| Flaechen | Eine oder mehrere Flächen, die mit der Grundfläche verschweißt werden |
| Meldungen anzeigen | Protokoll und Hinweise nach dem Ausführen anzeigen, Voreinstellung ein. Creo merkt sich die Einstellung. |

Grundfläche und Flächen dürfen eben oder gebogen sein und beliebig im Raum liegen.

## Was das Tool macht

- **Verbundene Naht:** Treffen sich die Nähte mehrerer Flächen, entsteht ein durchgehendes Teil. Außenecken laufen als Kreisbogen um die Ecke (bei 90° ein Viertelkreis), Innenecken werden auf Gehrung verbunden.
- **Bündige Enden:** Läuft die Kante der Platte oder des Blechs schräg zur Naht, schließt die Naht bündig mit dieser Kante ab.
- **Gebogene Bleche:** Ist die Naht in der Innenecke größer als der Biegeradius, wird die Rundung voll ausgefüllt.
- **Schräge Teile:** Der Winkel zwischen den Flächen darf 25° bis 155° betragen. Das Profil passt sich an.
- **Kleiner Spalt:** Ein Spalt bis 0,8 · a (mindestens 0,2 mm, höchstens 3 mm) wird überbrückt.
- **Zu wenig Platz:** Ist ein Blech dünner als der Schenkel, wird die Naht kleiner ausgeführt und das Tool meldet das.
- **Ablage:** Alle Nähte einer Baugruppe liegen gesammelt in deren Unterbaugruppe `SN` und lassen sich so gemeinsam ausblenden. `SN` entsteht mit der ersten Naht in der gemeinsamen Baugruppe der verschweißten Teile. Die Nähte heißen `Schweissnaht_1`, `Schweissnaht_2` usw.
- **Meldungen:** Bei Einschränkungen, zum Beispiel einer verkleinerten Naht, erscheint ein Hinweis. Ist „Meldungen anzeigen“ aus, entfallen Protokoll und Hinweise. Entsteht keine Naht, nennt das Tool immer den Grund und lässt das Modell unverändert.

## Nicht abgedeckt

- Stumpfnähte und andere Nahtarten außer der Kehlnaht
- Flächen, die sich nur tangential berühren, zum Beispiel ein längs auf einer Platte liegendes Rohr
- Winkel unter 25° oder über 155°

## Installation

1. Repository mit `git clone` holen.
2. `Schweissnaht.lsp` in Creo Elements/Direct Modeling laden.
3. Den Dialog „Schweissnaht“ über die Toolbox öffnen.

## Änderungen

- **V3_004:** Protokoll und Hinweise nach dem Ausführen sind im Dialog abschaltbar.
- **V3_003:** Nähte liegen gesammelt in der Unterbaugruppe `SN`.
- **V3_002:** Nahtenden an schrägen Kanten stehen nicht mehr über und lassen kein Loch. Kleine Biegeradien führen nicht mehr zu einem fehlenden Nahtstück in der Ecke.
- **V3_001:** Von Grund auf neu geschrieben, Dialog mit drei Eingaben.

## Hinweise

- Die erzeugten Nähte bitte kontrollieren. Das Tool ersetzt keinen Festigkeitsnachweis.
- Im Repository liegt immer nur die aktuelle Version. Frühere Versionen stehen in der [Commit-Historie](https://github.com/Lauz06664/schweissnaht-tool/commits/main).
- Die Dateien sind im Original in UTF-16 gespeichert. `git clone` stellt dieses Format wieder her, ein Einzeldownload über die GitHub-Webseite liefert dagegen UTF-8.
