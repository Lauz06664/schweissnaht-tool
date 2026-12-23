# Schweissnaht-Tool

Lisp-Dialog für Creo Elements/Direct Modeling, der Schweißnähte als eigene 3D-Teile erzeugt.

Aktuelle Version: **V2_007** ([Schweissnaht_V2_007.lsp](Schweissnaht_V2_007.lsp))

## Auswahlmethoden

| Methode | Auswahl |
|---|---|
| Anfang / Ende | Zwei Punkte |
| Kanten | Eine oder mehrere 3D-Kanten |
| Flaeche - Flaeche (Voreinstellung) | Eine Grundfläche und eine oder mehrere Gegenflächen, eben oder zylindrisch |

## Einstellungen

| Einstellung | Voreinstellung |
|---|---|
| a-Mass | 3,0 mm |
| a-Mass reduzieren (V2 Flaechen) | aus |
| Mindest-a [% vom Soll] | 50 |
| Suchtoleranz | 0,1 mm |
| Max. Montagespalt | 2,0 mm |
| Max. Berechnungszeit | 60 s |
| Kollisionsanalyse | aus |
| Debug Ausgabe | aus |

Zusätzlich gibt es die Schalter „V2 Konturdiagnose (nur Flaechen)“, der nur prüft und nichts modelliert, und „V72 Flaechenmodus (Vergleich)“ für den bisherigen Berechnungsweg.

## Verwendung

1. Repository mit `git clone` holen.
2. `Schweissnaht_V2_007.lsp` in Creo Elements/Direct Modeling laden.
3. Den Dialog „Schweissnaht V2_007“ über die Toolbox öffnen.

## Hinweise

- Die Profilprüfung arbeitet mit Stichproben. Sie ist kein Festigkeitsnachweis und keine Fertigungsfreigabe; erzeugte Nähte bitte kontrollieren.
- Die Datei ist im Original in UTF-16 gespeichert. `git clone` stellt dieses Format wieder her, ein Einzeldownload über die GitHub-Webseite liefert dagegen UTF-8.
