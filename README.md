# Schweissnaht-Tool

Lisp-Dialog für Creo Elements/Direct Modeling, der Kehlnähte und V-Nähte als eigene 3D-Teile erzeugt.

Aktuelle Version: **V3_010** ([Schweissnaht.lsp](Schweissnaht.lsp)). Kehl- und V-Nähte sind in Creo im Einsatz. Die Neuerungen ab V3_008 und die Schraffur in Annotation sind bisher nur außerhalb von Creo mit nachgebildeten Creo-Funktionen getestet.

## Bedienung

Für eine Naht genügen Nahtdicke, Grundfläche und Flächen. Statt der Flächen kann man mit „Ganze Baugruppe“ alles auf einmal schweißen. Die übrigen Eingaben sind Einstellungen, die sich Creo merkt:

| Eingabe | Bedeutung |
|---|---|
| Nahtdicke a | a-Maß der Kehlnaht oder Tiefe der V-Naht, Voreinstellung 3,0 mm |
| Ganze Baugruppe | Alle Bauteile einer Baugruppe verschweißen, die sich berühren. Der Haken gilt nur für einen Aufruf |
| Baugruppe | Die Baugruppe dafür, nur bei „Ganze Baugruppe“. Grundfläche und Flächen entfallen dann |
| Grundflaeche | Die Fläche, auf die geschweißt wird |
| Flaechen | Eine oder mehrere Flächen, die mit der Grundfläche verschweißt werden |
| Max. Spalt | Größter Abstand zwischen den Bauteilen, bei dem noch eine Naht entsteht, Voreinstellung 1,0 mm |
| Max. Versatz | Größter Höhenunterschied zwischen zwei parallelen Flächen nebeneinander, Voreinstellung 1,0 mm |
| Farbe | Farbe der Naht. „None“ lässt die Farbe, die Creo vorgibt |
| Unterbrochene Naht | Naht in Stücken statt durchgehend, Voreinstellung aus |
| Nahtlaenge | Länge der einzelnen Nahtstücke, nur bei unterbrochener Naht, Voreinstellung 50 mm |
| Abstand | Freie Länge zwischen zwei Nahtstücken, nur bei unterbrochener Naht, Voreinstellung 50 mm |
| Nahtzug schliessen | Bei mehreren Flächen fehlende Flächen ergänzen und überstehende Naht entfernen, Voreinstellung ein |
| Realistische Darstellung | Raupen auf der Naht darstellen, Voreinstellung aus |
| Fase erstellen | Bei V-Nähten das Material der Bleche entfernen, das in der Naht liegt, Voreinstellung aus |
| Meldungen anzeigen | Protokoll und Hinweise nach dem Ausführen anzeigen, Voreinstellung ein |

Grundfläche und Flächen dürfen eben oder gebogen sein und beliebig im Raum liegen.

## Ganze Baugruppe schweißen

1. Nahtdicke eingeben und „Ganze Baugruppe“ anhaken.
2. Die Baugruppe wählen und bestätigen.

Das Tool sucht alle Stellen, an denen sich zwei Bauteile berühren oder höchstens „Max. Spalt“ auseinander liegen, auch in Unterbaugruppen, und schweißt sie mit derselben Nahtdicke. Die übrigen Einstellungen gelten wie sonst. Alle Nähte liegen danach in `SN` der gewählten Baugruppe. Bei vielen Teilen kann das eine Weile dauern.

Nicht geschweißt wird:

- wo man mit dem Brenner nicht hinkommt, zum Beispiel innen in Rohren oder in engen Hohlräumen,
- in Bohrungen bis 30 mm Durchmesser,
- an Teilen, deren Name nach Schraube, Mutter oder Scheibe klingt (`schraube`, `mutter`, `unterleg`, `federring`, `sicherungsring`, `screw`, `washer`),
- wo schon eine Naht des Tools liegt. Man kann den Befehl also später noch einmal ausführen, zum Beispiel nach dem Löschen einzelner Nähte.

Das Tool weiß nicht, welche Teile wirklich verschweißt werden. Auch verschraubte oder nur aufliegende Bleche bekommen Nähte. Überzählige Nähte einfach löschen oder nur eine Unterbaugruppe wählen.

## Was das Tool macht

- **Verbundene Naht:** Treffen sich die Nähte mehrerer Flächen, entsteht ein durchgehendes Teil. Außenecken laufen als Kreisbogen um die Ecke (bei 90° ein Viertelkreis), Innenecken werden auf Gehrung verbunden.
- **Bündige Enden:** Läuft die Kante der Platte oder des Blechs schräg zur Naht, schließt die Naht bündig mit dieser Kante ab.
- **Gebogene Bleche:** Ist die Naht in der Innenecke größer als der Biegeradius, wird die Rundung voll ausgefüllt.
- **V-Naht:** Liegt eine Fläche parallel neben der Grundfläche (bündiger Stoß), entsteht entlang der Fuge eine V-Naht, auch um Ecken. Sie ist a tief und oben 2 · a breit und liegt im Material. Ausgeschnitten werden die Bleche nur mit „Fase erstellen“.
- **Naht am Biegeradius:** Liegt ein Blech auf der Rundung eines gebogenen Blechs oder eines Rohrs, füllt die Naht den keilförmigen Spalt zwischen Fläche und Rundung. Sie hat den gleichen Querschnitt wie eine Kehlnaht mit dem eingestellten a. Ist dafür zu wenig Platz, wird sie kleiner und das Tool meldet das.
  - Anklicken kann man die aufliegende Fläche und die Rundung. Die Stirnseite des Blechs und die ebene Fläche neben der Rundung gehen auch, wenn das Tool dort direkt keine Naht findet.
- **Ecknaht an Gehrungen:** Enden beide Flächen an derselben Kante, zum Beispiel bei Rohren auf Gehrung, entsteht dort eine Ecknaht mit der Tiefe a, die außen bündig abschließt.
- **Nahtzug schliessen:** Sind mehrere Flächen gewählt, sucht das Tool an den freien Nahtenden nach vergessenen Flächen derselben Bauteile, zum Beispiel Biegeradien oder Stirnseiten, und schweißt sie mit.
  - Ergänzt wird nur, was eine Lücke ganz schließt. Eine einzelne Fläche darf höchstens so lang sein wie die gewählten Nähte zusammen, mehrere hintereinander höchstens halb so lang.
  - Läuft eine Naht auf einer Fläche über die Ecke hinaus weiter, an der der Nahtzug abbiegt, wird dieses Stück entfernt.
  - Bei nur einer gewählten Fläche passiert nichts davon. Wer genau die gewählten Flächen schweißen will, schaltet den Haken aus.
- **Realistische Darstellung:** Die Sichtfläche der Naht bekommt flache Schuppen mit bogenförmiger Kante, höchstens 10 % der Nahtdicke tief. V-Nähte stehen dafür um ein Achtel von a über das Blech. Eckbögen, sehr kurze Stücke und enge Rundungen bleiben glatt. Es entstehen höchstens etwa 150 Bögen je Aufruf, bei einer ganzen Baugruppe 450. Bei sehr langen Nähten wird der Abstand größer. Das Erzeugen dauert damit länger.
- **Fase erstellen:** Die Nut der V-Naht oder Ecknaht wird von den Blechen abgezogen. Das ändert die Bauteile selbst. Ist ein Blech mehrfach verbaut, gilt die Fase für alle Exemplare, und das Tool meldet das. Schreibgeschützte Teile bleiben unverändert.
- **Unterbrochene Naht:** An jedem Ende und an beiden Seiten jeder Ecke liegt ein Nahtstück. Die Nahtlänge gilt genau. Der Abstand wird so angepasst, dass es aufgeht, und das Tool meldet den verwendeten Wert. Ist eine Seite für zwei Stücke zu kurz, wird sie durchgehend geschweißt. Jedes Stück ist ein eigenes Teil; Stücke, die sich an einer Ecke treffen, bilden zusammen eines.
- **Schräge Teile:** Der Winkel zwischen den Flächen darf 25° bis 155° betragen. Das Profil passt sich an.
- **Spalt:** Ein Spalt bis „Max. Spalt“ wird überbrückt, auch wenn sich zwei Bleche nur an den Ecken fast berühren. Ist die Naht dafür zu klein, meldet das Tool das.
- **Zu wenig Platz:** Ist ein Blech dünner als der Schenkel, wird die Naht kleiner ausgeführt und das Tool meldet das.
- **Ablage:** Alle Nähte einer Baugruppe liegen gesammelt in deren Unterbaugruppe `SN` und lassen sich so gemeinsam ausblenden. `SN` entsteht mit der ersten Naht in der gemeinsamen Baugruppe der verschweißten Teile. Die Nähte heißen `Schweissnaht_1`, `Schweissnaht_2` usw. Ein neu angelegtes `SN` wird als untrennbar (inseparable) gekennzeichnet. Ein bereits vorhandenes `SN` bleibt, wie es ist.
- **Meldungen:** Bei Einschränkungen, zum Beispiel einer verkleinerten Naht, erscheint ein Hinweis. Ist „Meldungen anzeigen“ aus, entfallen Protokoll und Hinweise. Entsteht keine Naht, nennt das Tool immer den Grund und lässt das Modell unverändert.

## Schraffur in Annotation

Creo kennt keine feste Schraffur für ein einzelnes Teil. Dafür gibt es in Annotation den zweiten Dialog „Schraffur der Naehte“. Er stellt Winkel, Linienabstand und auf Wunsch die Farbe der Schraffur aller Teile ein, deren Name mit `Schweissnaht_` beginnt, in der ganzen Zeichnung.

Mit „Immer nach dem Aktualisieren“ wird die Schraffur nach jeder Aktualisierung einer Ansicht neu gesetzt. Ohne diesen Haken gilt sie nur einmal beim Bestätigen.

Dieser Teil ist noch nicht in Creo getestet. Umbenannte Nähte findet er nicht.

## Nicht abgedeckt

- Andere Nahtarten als Kehlnaht und V-Naht
- Winkel unter 25° oder über 155°, außer an Gehrungen und an Rundungen

## Installation

1. Repository mit `git clone` holen.
2. `Schweissnaht.lsp` in Creo Elements/Direct Modeling laden.
3. Den Dialog „Schweissnaht“ über die Toolbox öffnen.

## Änderungen

- **V3_010:** „Ganze Baugruppe“ schweißt automatisch alle Bauteile einer Baugruppe, die sich berühren.
- **V3_009:** Naht zwischen Blech und Biegeradius, zwischen Rohr und Platte oder zwei Rohren längs, Ecknaht an Gehrungen.
- **V3_008:** Nahtzug wird bei mehreren Flächen geschlossen (fehlende Flächen ergänzt, Überstand entfernt), realistische Darstellung mit Raupen, Fase an den Blechen bei V-Nähten.
- **V3_007:** Fehler beim Öffnen des Dialogs behoben („KN-SHOW-LENGTHS is undefined“).
- **V3_006:** Unterbrochene Naht mit Nahtlänge und Abstand, Farbe der Naht einstellbar, neues `SN` ist untrennbar (inseparable), Dialog für die Schraffur in Annotation.
- **V3_005:** Naht auch bei Spalt an beiden Flächen, V-Naht für parallele Flächen nebeneinander, „Max. Spalt“ und „Max. Versatz“ im Dialog einstellbar.
- **V3_004:** Protokoll und Hinweise nach dem Ausführen sind im Dialog abschaltbar.
- **V3_003:** Nähte liegen gesammelt in der Unterbaugruppe `SN`.
- **V3_002:** Nahtenden an schrägen Kanten stehen nicht mehr über und lassen kein Loch. Kleine Biegeradien führen nicht mehr zu einem fehlenden Nahtstück in der Ecke.
- **V3_001:** Von Grund auf neu geschrieben, Dialog mit drei Eingaben.

## Hinweise

- Die erzeugten Nähte bitte kontrollieren. Das Tool ersetzt keinen Festigkeitsnachweis.
- Im Repository liegt immer nur die aktuelle Version. Frühere Versionen stehen in der [Commit-Historie](https://github.com/Lauz06664/schweissnaht-tool/commits/main).
- Die Dateien sind im Original in UTF-16 gespeichert. `git clone` stellt dieses Format wieder her, ein Einzeldownload über die GitHub-Webseite liefert dagegen UTF-8.
