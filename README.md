# Gebärden

iPhone-App: Gesprochenes Deutsch wird live in Gebärdenvideos der Deutschen Gebärdensprache (DGS) übertragen, Wort für Wort. Dazu antippbare Bausteine in Themen, eigene Bausteine und Texteingabe. Spracherkennung auf dem Gerät, alle Videos offline in der App.

Projekt wird mit [XcodeGen](https://github.com/yonaskolb/XcodeGen) aus `project.yml` erzeugt und per GitHub Actions gebaut und zu TestFlight hochgeladen.

## Videos und Lizenz

Die Gebärdenvideos in `Resources/Signs` stammen von [SignDict.org](https://signdict.org) und stehen unter Creative-Commons-Lizenzen (überwiegend CC BY-NC-SA). Sie wurden gekürzt (Ruhephasen entfernt), verkleinert und ohne Ton gespeichert; die Bearbeitungen stehen unter derselben Lizenz wie das jeweilige Original. Urheber und Lizenz je Video stehen in `Resources/signs.json` und in der App unter „Quellen“. Keine kommerzielle Nutzung.
