# Schweissnaht-Tool

Lisp-Dialog für Creo Elements/Direct Modeling, der Kehlnähte und V-Nähte als eigene 3D-Teile erzeugt.

Aktuelle Version: **V3_005** ([Schweissnaht.lsp](Schweissnaht.lsp)). V3_001 läuft in Creo. Die Änderungen seitdem sind bisher nur außerhalb von Creo mit nachgebildeten Creo-Funktionen getestet.

## Bedienung

Für eine Naht genügen die ersten drei Eingaben. Die übrigen sind Einstellungen, die sich Creo merkt:

| Eingabe | Bedeutung |
|---|---|
| Nahtdicke a | a-Maß der Kehlnaht oder Tiefe der V-Naht, Voreinstellung 3,0 mm |
| Grundflaeche | Die Fläche, auf die geschweißt wird |
| Flaechen | Eine oder mehrere Flächen, die mit der Grundfläche verschweißt werden |
| Max. Spalt | Größter Abstand zwischen den Bauteilen, bei dem noch eine Naht entsteht, Voreinstellung 1,0 mm |
| Max. Versatz | Größter Höhenunterschied zwischen zwei parallelen Flächen nebeneinander, Voreinstellung 1,0 mm |
| Meldungen anzeigen | Protokoll und Hinweise nach dem Ausführen anzeigen, Voreinstellung ein |

Grundfläche und Flächen dürfen eben oder gebogen sein und beliebig im Raum liegen.

## Was das Tool macht

- **Verbundene Naht:** Treffen sich die Nähte mehrerer Flächen, entsteht ein durchgehendes Teil. Außenecken laufen als Kreisbogen um die Ecke (bei 90° ein Viertelkreis), Innenecken werden auf Gehrung verbunden.
- **Bündige Enden:** Läuft die Kante der Platte oder des Blechs schräg zur Naht, schließt die Naht bündig mit dieser Kante ab.
- **Gebogene Bleche:** Ist die Naht in der Innenecke größer als der Biegeradius, wird die Rundung voll ausgefüllt.
- **V-Naht:** Liegt eine Fläche parallel neben der Grundfläche (bündiger Stoß), entsteht entlang der Fuge eine V-Naht, auch um Ecken. Sie ist a tief und oben 2 · a breit und liegt im Material. Die Bauteile werden nicht ausgeschnitten.
- **Schräge Teile:** Der Winkel zwischen den Flächen darf 25° bis 155° betragen. Das Profil passt sich an.
- **Spalt:** Ein Spalt bis „Max. Spalt“ wird überbrückt, auch wenn sich zwei Bleche nur an den Ecken fast berühren. Ist die Naht dafür zu klein, meldet das Tool das.
- **Zu wenig Platz:** Ist ein Blech dünner als der Schenkel, wird die Naht kleiner ausgeführt und das Tool meldet das.
- **Ablage:** Alle Nähte einer Baugruppe liegen gesammelt in deren Unterbaugruppe `SN` und lassen sich so gemeinsam ausblenden. `SN` entsteht mit der ersten Naht in der gemeinsamen Baugruppe der verschweißten Teile. Die Nähte heißen `Schweissnaht_1`, `Schweissnaht_2` usw.
- **Meldungen:** Bei Einschränkungen, zum Beispiel einer verkleinerten Naht, erscheint ein Hinweis. Ist „Meldungen anzeigen“ aus, entfallen Protokoll und Hinweise. Entsteht keine Naht, nennt das Tool immer den Grund und lässt das Modell unverändert.

## Nicht abgedeckt

- Andere Nahtarten als Kehlnaht und V-Naht
- Flächen, die sich nur tangential berühren, zum Beispiel ein längs auf einer Platte liegendes Rohr
- Winkel unter 25° oder über 155°

## Installation

1. Repository mit `git clone` holen.
2. `Schweissnaht.lsp` in Creo Elements/Direct Modeling laden.
3. Den Dialog „Schweissnaht“ über die Toolbox öffnen.

## Änderungen

- **V3_005:** Naht auch bei Spalt an beiden Flächen, V-Naht für parallele Flächen nebeneinander, „Max. Spalt“ und „Max. Versatz“ im Dialog einstellbar.
- **V3_004:** Protokoll und Hinweise nach dem Ausführen sind im Dialog abschaltbar.
- **V3_003:** Nähte liegen gesammelt in der Unterbaugruppe `SN`.
- **V3_002:** Nahtenden an schrägen Kanten stehen nicht mehr über und lassen kein Loch. Kleine Biegeradien führen nicht mehr zu einem fehlenden Nahtstück in der Ecke.
- **V3_001:** Von Grund auf neu geschrieben, Dialog mit drei Eingaben.

## Hinweise

- Die erzeugten Nähte bitte kontrollieren. Das Tool ersetzt keinen Festigkeitsnachweis.
- Im Repository liegt immer nur die aktuelle Version. Frühere Versionen stehen in der [Commit-Historie](https://github.com/Lauz06664/schweissnaht-tool/commits/main).
- Die Dateien sind im Original in UTF-16 gespeichert. `git clone` stellt dieses Format wieder her, ein Einzeldownload über die GitHub-Webseite liefert dagegen UTF-8.
