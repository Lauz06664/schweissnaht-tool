# Schweissnaht-Tool

Lisp-Dialog für Creo Elements/Direct Modeling, der Schweißnähte als eigene 3D-Teile erzeugt.

Aktuelle Version: **V2_008** ([Schweissnaht_V2_008.lsp](Schweissnaht_V2_008.lsp)). Sie ist außerhalb von Creo mit nachgebildeten Creo-Funktionen getestet, aber noch nicht in Creo selbst. Die Vorgängerversion [V2_007](Schweissnaht_V2_007.lsp) bleibt zum Vergleich erhalten.

## Auswahlmethoden

| Methode | Auswahl |
|---|---|
| Anfang / Ende | Zwei Punkte |
| Kanten | Eine oder mehrere 3D-Kanten: Geraden, Kreisbögen, Vollkreise |
| Flaeche - Flaeche (Voreinstellung) | Eine Grundfläche und eine oder mehrere Gegenflächen, eben oder zylindrisch |

## Einstellungen

| Einstellung | Voreinstellung |
|---|---|
| a-Mass | 3,0 mm |
| a-Mass reduzieren, falls noetig | aus |
| Mindest-a [% vom Soll] | 50 |
| Suchtoleranz | 0,1 mm |
| Max. Montagespalt | 2,0 mm |
| Max. Berechnungszeit | 60 s |
| Kollisionsanalyse | aus |
| Debug Ausgabe | aus |

Zusätzlich gibt es zwei Schalter für die Flächenmethode: „Nur Kontur anzeigen (keine Naht)“ prüft nur und modelliert nichts, „Alter Flaechenmodus V72 (Vergleich)“ nutzt den früheren Berechnungsweg.

- **a-Mass:** Das Tool verkleinert es nur, wenn „a-Mass reduzieren, falls noetig“ eingeschaltet ist, und nie unter das Mindest-a. Ist die Option aus, bricht es ab und nennt das mögliche a.
- **Montagespalt:** Er wirkt bei „Flaeche - Flaeche“ und bei Rohren in einer Bohrung. An geraden Kanten und im Punktmodus müssen sich die Bauteile berühren.

## Meldungen

Reduzierte, gekürzte oder ausgelassene Nähte meldet das Tool nach dem Erzeugen immer, auch ohne Debug-Ausgabe. Wird keine Naht erzeugt, nennt es den Grund und setzt das Modell zurück.

## Verwendung

1. Repository mit `git clone` holen.
2. `Schweissnaht_V2_008.lsp` in Creo Elements/Direct Modeling laden.
3. Den Dialog „Schweissnaht V2_008“ über die Toolbox öffnen.

## Hinweise

- Die Profilprüfung arbeitet mit Stichproben. Sie ist kein Festigkeitsnachweis und keine Fertigungsfreigabe; erzeugte Nähte bitte kontrollieren.
- Die Nähte liegen in der Unterbaugruppe `SN` der gemeinsamen Baugruppe beider Bauteile. Ohne gemeinsame Baugruppe entsteht keine Naht.
- Vorhandene Nähte in `SN` zählen nicht als Hindernis und werden an derselben Stelle nicht doppelt erzeugt.
- V2_007 und V2_008 verwenden denselben Dialognamen. Es gilt die zuletzt geladene Version.
- Die Dateien sind im Original in UTF-16 gespeichert. `git clone` stellt dieses Format wieder her, ein Einzeldownload über die GitHub-Webseite liefert dagegen UTF-8.
