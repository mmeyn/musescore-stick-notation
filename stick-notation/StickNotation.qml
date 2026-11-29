import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import MuseScore 3.0

import "solmization.js" as Solmization
import "presets.js" as Presets

MuseScore {
    id: root
    title: "Stick-Notation"
    description: "Vereinfacht die Notenschrift (Notenlinien, Hilfslinien, Schlüssel, Vorzeichen, Versetzungszeichen ausblenden) und/oder ergänzt Solmisationssilben als Liedtext. Das Playback bleibt unverändert."
    version: "1.0.0"
    pluginType: "dialog"
    requiresScore: true

    // MuseScore sizes the dialog window after the plugin's implicit size and
    // follows later changes, so the height simply tracks the content. It is
    // capped for small screens, where the content then scrolls. The screen
    // height can be 0 as long as the item is not shown in a window yet.
    implicitWidth: 880
    implicitHeight: Screen.desktopAvailableHeight > 0
        ? Math.min(mainLayout.implicitHeight + 2 * mainLayout.anchors.margins,
                   Screen.desktopAvailableHeight - 80)
        : mainLayout.implicitHeight + 2 * mainLayout.anchors.margins

    // Official MuseScore 4.4 porting notes (musescore.org/en/node/337468):
    // "In MU4.4, Qt.labs.settings has been integrated in the Musescore
    // module. The explicit import Qt.labs.settings 1.0 must be removed
    // [...] and is not required for the Settings module to work." So the
    // native Settings element still works exactly as in MuseScore 3 - no
    // FileIO/manual JSON needed, and no plugin-file-sandbox concerns since
    // it goes through Qt's own settings backend (e.g. ~/.config on Linux),
    // not a sandboxed file write.
    Settings {
        id: settings
        category: "StickNotation"
        property bool simplifyNotation: true
        property bool addSyllables: true
        property string doMode: "major"       // "major" | "minor" | "fixed"
        property string doFixedLetter: "C"    // used when doMode === "fixed"
        property int doFixedAcc: 0            // -1 | 0 | 1, used when doMode === "fixed"
        property string presetId: "besAbdunkeln"
        property bool useShortForm: false
        property bool skipTiedNotes: true
        property bool reduceLineDistance: false
        property real lineDistance: 0.75     // in spatium units, 1 = normal
    }

    // The dialog shows the line distance as a percentage of the normal one,
    // settings and MuseScore use spatium units (1 = 100 %).
    readonly property int minLineDistancePercent: 10
    readonly property int maxLineDistancePercent: 100
    property bool hasRangeSelection: false

    // Takes a percentage, with a German decimal comma or a dot, and returns
    // it in spatium units; NaN for anything that is not a number within the
    // allowed range.
    function parseLineDistance(text) {
        var trimmed = text.trim();
        if (!/^(\d+([.,]\d*)?|[.,]\d+)$/.test(trimmed)) return NaN;
        var percent = parseFloat(trimmed.replace(",", "."));
        return (percent >= minLineDistancePercent && percent <= maxLineDistancePercent)
            ? percent / 100 : NaN;
    }

    function formatLineDistance(value) {
        // Rounding hides floating point noise (0.57 * 100 = 56.999...).
        return String(Math.round(value * 10000) / 100).replace(".", ",");
    }

    // German pitch names for the "feste Tonhöhe" picker: naturals, both the
    // sharp and flat spelling of every black key, and the four enharmonic
    // "natural note altered to land on a neighboring natural" names (Ces,
    // Eis, Fes, His) at the two half-step pairs E-F and H-C, in chromatic
    // order with enharmonic equivalents grouped together.
    readonly property var doPitchChoices: [
        { letter: "C", acc: -1, label: "Ces" },
        { letter: "C", acc: 0, label: "C" },
        { letter: "C", acc: 1, label: "Cis" },
        { letter: "D", acc: -1, label: "Des" },
        { letter: "D", acc: 0, label: "D" },
        { letter: "D", acc: 1, label: "Dis" },
        { letter: "E", acc: -1, label: "Es" },
        { letter: "E", acc: 0, label: "E" },
        { letter: "E", acc: 1, label: "Eis" },
        { letter: "F", acc: -1, label: "Fes" },
        { letter: "F", acc: 0, label: "F" },
        { letter: "F", acc: 1, label: "Fis" },
        { letter: "G", acc: -1, label: "Ges" },
        { letter: "G", acc: 0, label: "G" },
        { letter: "G", acc: 1, label: "Gis" },
        { letter: "A", acc: -1, label: "As" },
        { letter: "A", acc: 0, label: "A" },
        { letter: "A", acc: 1, label: "Ais" },
        { letter: "B", acc: -1, label: "B" },
        { letter: "B", acc: 0, label: "H" },
        { letter: "B", acc: 1, label: "His" }
    ]

    function pitchChoiceLabels() {
        var items = [];
        for (var i = 0; i < doPitchChoices.length; i++) items.push(doPitchChoices[i].label);
        return items;
    }

    function pitchChoiceIndex(letter, acc) {
        for (var i = 0; i < doPitchChoices.length; i++) {
            if (doPitchChoices[i].letter === letter && doPitchChoices[i].acc === acc) return i;
        }
        return 0;
    }

    function presetLabels() {
        var items = [];
        for (var i = 0; i < Presets.PRESET_ORDER.length; i++) {
            items.push(Presets.PRESETS[Presets.PRESET_ORDER[i]].label);
        }
        return items;
    }

    function presetIndexForId(id) {
        var idx = Presets.PRESET_ORDER.indexOf(id);
        return idx < 0 ? 0 : idx;
    }

    // Qt.quit() terminates the whole MuseScore application, not just this
    // plugin - the correct way to close a dialog-type plugin's window is to
    // close its own Window instance.
    function closeDialog() {
        root.parent.Window.window.close();
    }

    ColumnLayout {
        id: mainLayout
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // Normally everything fits without scrolling. If the screen is too
        // small for that, the content scrolls instead of pushing the
        // Abbrechen/Anwenden buttons below the window's bottom edge.
        ScrollView {
            id: scrollArea
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            // Permanently visible whenever something is cut off - otherwise
            // there is no hint that the content scrolls at all.
            ScrollBar.vertical.policy: contentHeight > availableHeight
                ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff

            ColumnLayout {
                // Bind to availableWidth (the actual viewport), not
                // parent.width - the latter resolves to the ScrollView's
                // internal content item, which grows to fit this column's
                // own implicit width instead of constraining it, letting
                // the dialog balloon sideways.
                width: scrollArea.availableWidth - 12 // room for the scroll bar
                spacing: 12

        Label {
            text: "Stick-Notation"
            font.pixelSize: 20
            font.bold: true
        }
        Label {
            text: "Wandelt normale Notation in eine vereinfachte Darstellung mit Solmisationssilben um."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
        Label {
            id: selectionInfoLabel
            font.pixelSize: 11
            font.italic: true
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            opacity: 0.8
        }
        // Staff lines can only be changed in whole measures, unlike the
        // rest of what the plugin does to a selected range.
        Label {
            visible: root.hasRangeSelection
            text: "Hinweis: Notenlinien, Hilfslinien und Linienabstand werden immer für ganze Takte geändert. MuseScore markiert Anfang und Ende des Bereichs am Bildschirm (wird nicht gedruckt)."
            color: "#9a5b00"
            font.pixelSize: 11
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            GroupBox {
                title: "Aktionen"
                // Same preferred width on both boxes: they share the row
                // evenly, whatever their contents would ask for.
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 4
                    CheckBox {
                        id: simplifyCheck
                        text: "Notation vereinfachen"
                        checked: settings.simplifyNotation
                        onToggled: settings.simplifyNotation = checked
                    }
                    Label {
                        text: "Blendet Notenlinien, Hilfslinien, Schlüssel, Vorzeichen und Versetzungszeichen aus."
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        Layout.leftMargin: 24
                        opacity: 0.7
                    }
                    RowLayout {
                        Layout.leftMargin: 24
                        spacing: 8
                        enabled: simplifyCheck.checked
                        CheckBox {
                            id: lineDistanceCheck
                            text: "Linienabstand verringern"
                            checked: settings.reduceLineDistance
                            onToggled: settings.reduceLineDistance = checked
                        }
                        TextField {
                            id: lineDistanceField
                            Layout.preferredWidth: 64
                            enabled: lineDistanceCheck.checked
                            text: root.formatLineDistance(settings.lineDistance)
                            readonly property bool valid: !isNaN(root.parseLineDistance(text))
                            // Store every valid keystroke right away, so clicking
                            // "Anwenden" while the field still has focus can't
                            // lose the new value.
                            onTextEdited: {
                                var value = root.parseLineDistance(text);
                                if (!isNaN(value)) settings.lineDistance = value;
                            }
                        }
                        Label { text: "%" }
                    }
                    Label {
                        text: lineDistanceField.valid
                            ? "Rückt die Notenköpfe zusammen, sodass der Tonhöhenverlauf nur ungefähr erkennbar ist (normal: 100 %)."
                            : "Bitte eine Zahl von " + root.minLineDistancePercent
                              + " bis " + root.maxLineDistancePercent + " eingeben."
                        color: lineDistanceField.valid ? palette.windowText : "#a71a1a"
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        Layout.leftMargin: 48
                        opacity: 0.7
                    }
                    CheckBox {
                        id: syllablesCheck
                        text: "Solmisationssilben hinzufügen"
                        checked: settings.addSyllables
                        onToggled: settings.addSyllables = checked
                    }
                    Label {
                        text: "Schreibt die Tonhöhe jeder Note als Solmisationssilbe in den Liedtext (neue Strophe)."
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        Layout.leftMargin: 24
                        opacity: 0.7
                    }
                }
            }

            GroupBox {
                title: "Solmisation"
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                // Greyed out rather than hidden, so the other column doesn't
                // jump around.
                enabled: syllablesCheck.checked
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 8

                    Label { text: "Wo liegt „do“?" }
                    ComboBox {
                        id: doModeCombo
                        Layout.fillWidth: true
                        model: ["Dur-Grundton der Tonart", "Moll-Grundton der Tonart", "Feste Tonhöhe"]
                        currentIndex: settings.doMode === "major" ? 0 : (settings.doMode === "minor" ? 1 : 2)
                        onActivated: function(index) { settings.doMode = (index === 0 ? "major" : (index === 1 ? "minor" : "fixed")); }
                    }

                    RowLayout {
                        visible: doModeCombo.currentIndex === 2
                        spacing: 8
                        Label { text: "Tonhöhe für „do“:" }
                        ComboBox {
                            id: pitchCombo
                            model: root.pitchChoiceLabels()
                            currentIndex: root.pitchChoiceIndex(settings.doFixedLetter, settings.doFixedAcc)
                            onActivated: function(index) {
                                settings.doFixedLetter = root.doPitchChoices[index].letter;
                                settings.doFixedAcc = root.doPitchChoices[index].acc;
                            }
                        }
                    }

                    Label { text: "Silben-System" }
                    ComboBox {
                        id: presetCombo
                        Layout.fillWidth: true
                        model: root.presetLabels()
                        currentIndex: root.presetIndexForId(settings.presetId)
                        onActivated: function(index) { settings.presetId = Presets.PRESET_ORDER[index]; }
                    }

                    CheckBox {
                        id: shortFormCheck
                        text: "Unalterierte Töne als Kurzform (d r m f s l t)"
                        checked: settings.useShortForm
                        onToggled: settings.useShortForm = checked
                    }
                    Label {
                        text: "Alterierte Töne werden immer als volle Silbe geschrieben (z. B. „ri“), damit sie auffallen."
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        Layout.leftMargin: 24
                        opacity: 0.7
                    }

                    CheckBox {
                        id: skipTiedCheck
                        text: "Silben bei gebundenen Noten weglassen"
                        checked: settings.skipTiedNotes
                        onToggled: settings.skipTiedNotes = checked
                    }
                }
            }
        } // end two-column RowLayout

            } // end inner ColumnLayout
        } // end ScrollView

        Label {
            id: statusLabel
            visible: text !== ""
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: "#1a7a1a"
        }

        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Button {
                text: "Abbrechen"
                onClicked: root.closeDialog()
            }
            Button {
                text: "Anwenden"
                highlighted: true
                // An invalid number only blocks applying while it would
                // actually be used.
                enabled: (simplifyCheck.checked || syllablesCheck.checked)
                    && !(simplifyCheck.checked && lineDistanceCheck.checked
                         && !lineDistanceField.valid)
                onClicked: root.applyAndClose()
            }
        }
    }

    function currentPreset() {
        // Falls back to the first preset if settings.presetId refers to one
        // that no longer exists (e.g. saved by an older plugin version).
        return Presets.PRESETS[settings.presetId] || Presets.PRESETS[Presets.PRESET_ORDER[0]];
    }

    function applyAndClose() {
        if (!curScore) {
            closeDialog();
            return;
        }
        // No explicit save step needed: each control's onToggled/onActivated
        // handler already writes straight into the Settings element above,
        // which persists it immediately.
        // Read the selection only once, before any step changes the score.
        var range = getProcessingRange();
        curScore.startCmd();
        try {
            // Each step runs independently: an error in one (as happened
            // during the leger-line rest experiment, which silently aborted
            // lyric creation too) must not prevent the other from running.
            if (settings.simplifyNotation) {
                try {
                    simplifyNotation(range);
                } catch (e) {
                    console.log("Stick-Notation: Fehler beim Vereinfachen der Notation: " + e);
                }
            }
            if (settings.addSyllables) {
                try {
                    addSyllableLyrics(range);
                } catch (e) {
                    console.log("Stick-Notation: Fehler beim Hinzufügen der Silben: " + e);
                }
            }
            // Last, because it adds and removes score elements, while the
            // steps above rely on the selection to find the range.
            if (settings.simplifyNotation) {
                try {
                    changeStaffLines(range);
                } catch (e) {
                    console.log("Stick-Notation: Fehler beim Ändern der Notenlinien: " + e);
                }
            }
        } finally {
            curScore.endCmd();
        }
        closeDialog();
    }

    // If the user has a range selection, only that range (staves + ticks)
    // is processed; otherwise the whole score is. endTick === -1 means
    // "no upper bound" (selection reaches the end of the score).
    function getProcessingRange() {
        var range = {
            fullScore: !curScore.selection.isRange,
            startStaff: 0,
            endStaff: curScore.nstaves,
            startTick: 0,
            endTick: -1
        };
        if (!range.fullScore) {
            range.startStaff = curScore.selection.startStaff;
            range.endStaff = curScore.selection.endStaff;
            // Ask the selection itself: a cursor only reports positions that
            // have an element in its own track, which may be later than where
            // the selection starts.
            range.startTick = curScore.selection.startSegment.tick;
            var end = curScore.selection.endSegment;
            range.endTick = end && end.tick > range.startTick ? end.tick : -1;
        }
        return range;
    }

    // Puts the cursor at the beginning of the range in the given staff and
    // voice. Cursor.rewind(1) (= selection start) can't be used for that: it
    // always moves the cursor to the first voice of the first selected staff.
    function rewindToRangeStart(cursor, range, staffIdx, voice) {
        cursor.staffIdx = staffIdx;
        cursor.voice = voice;
        if (range.fullScore) {
            cursor.rewind(0); // 0 = score start
        } else {
            cursor.rewindToTick(range.startTick);
        }
    }

    // Hides clefs, key signatures and staff/ledger lines score-wide via
    // style settings (this does not touch pitch/tpc, so playback is
    // unaffected), and hides the accidental glyph on every altered note.
    function simplifyNotation(range) {
        // staffLineWidth/ledgerLineWidth/genClef/genKeysig are score-wide
        // style settings - the plugin API has no per-staff equivalent, so
        // applying them would hide staff lines/clefs on every instrument
        // even when only a range on one staff is selected. Only apply them
        // when processing the whole score; with a range selection, rely
        // solely on the per-element hiding below, which is scoped.
        if (range.fullScore) {
            var style = curScore.style;
            style.setValue("genClef", false);
            style.setValue("genCourtesyClef", false);
            style.setValue("genKeysig", false);
            style.setValue("genCourtesyKeysig", false);
            // A width of exactly 0 falls back to Qt's 1px "cosmetic pen", so
            // use a hair's-width line instead for a visually invisible result.
            style.setValue("staffLineWidth", 0.001);
            style.setValue("ledgerLineWidth", 0.001);
        }
        // With a range selection, changeStaffLines() hides the staff lines.

        // The style flags above are not reliable for clefs/key signatures
        // that are already laid out on the page, so hide every Clef and
        // KeySig element directly as well. Start from curScore.firstSegment()
        // rather than a cursor: Cursor.rewind(0) jumps straight to the first
        // ChordRest segment, skipping the header Clef/KeySig segments that
        // precede it, so the very first (most visible) clef never got hidden.
        var segment = curScore.firstSegment();
        while (segment) {
            if (segment.tick >= range.startTick && (range.endTick === -1 || segment.tick < range.endTick)) {
                for (var s = range.startStaff; s < range.endStaff; s++) {
                    for (var v = 0; v < 4; v++) {
                        var segEl = segment.elementAt(s * 4 + v);
                        if (segEl && (segEl.type === Element.CLEF || segEl.type === Element.KEYSIG)) {
                            segEl.visible = false;
                        }
                    }
                }
            }
            segment = segment.next;
        }

        var cursor = curScore.newCursor();
        for (var staffIdx = range.startStaff; staffIdx < range.endStaff; staffIdx++) {
            for (var voice = 0; voice < 4; voice++) {
                rewindToRangeStart(cursor, range, staffIdx, voice);
                while (cursor.segment && (range.endTick === -1 || cursor.tick < range.endTick)) {
                    var el = cursor.element;
                    if (el && el.type === Element.CHORD) {
                        var notes = el.notes;
                        for (var n = 0; n < notes.length; n++) {
                            if (notes[n].accidental) {
                                notes[n].accidental.visible = false;
                            }
                        }
                    }
                    cursor.next();
                }
            }
        }
    }

    // Changes the staff lines in a way the style settings can't: the line
    // distance, and (for a range selection only, as the whole score is
    // handled by simplifyNotation()) hiding the lines. Ledger lines follow
    // the staff's visibility. Hiding needs MuseScore 4.6 or later.
    function changeStaffLines(range) {
        var properties = {};
        if (settings.reduceLineDistance) properties.lineDistance = settings.lineDistance;
        if (!range.fullScore) properties.staffInvisible = true;
        if (Object.keys(properties).length > 0) changeStaffType(range, properties);
    }

    // Applies staff type properties to the staves of the range, for all
    // measures the range touches. The plugin API can't write them to a staff,
    // so this goes through staff type changes: one in the first measure, and
    // one behind the last measure that brings back what applied there before.
    // Staff type changes already present are reused or updated.
    function changeStaffType(range, properties) {
        var measures = [];
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            measures.push({ measure: m, tick: m.firstSegment.tick });
        }

        var first = 0;
        while (first + 1 < measures.length && measures[first + 1].tick <= range.startTick) first++;
        var end = first + 1; // index of the first measure behind the range
        while (end < measures.length
               && (range.endTick === -1 || measures[end].tick < range.endTick)) end++;

        for (var staffIdx = range.startStaff; staffIdx < range.endStaff; staffIdx++) {
            // Must come first: a new staff type change copies whatever
            // applies at its position right now, i.e. the unchanged values.
            if (end < measures.length
                    && staffTypeChangesIn(measures[end].measure, staffIdx).length === 0
                    && !addStaffTypeChange(staffIdx, measures[end].tick)) {
                continue;
            }

            for (var i = first; i < end; i++) {
                var changes = staffTypeChangesIn(measures[i].measure, staffIdx);
                var temporary = null;
                if (i === first && changes.length === 0) {
                    var added = addStaffTypeChange(staffIdx, measures[i].tick);
                    if (!added) break;
                    changes = [added];
                    // In the first measure of the score the values end up in
                    // the staff's base staff type, which keeps them after the
                    // element (and its on-screen marker) is removed again.
                    if (measures[i].tick === 0) temporary = added;
                }
                for (var c = 0; c < changes.length; c++) {
                    for (var name in properties) changes[c][name] = properties[name];
                }
                if (temporary) removeElement(temporary);
            }
        }
    }

    function staffTypeChangesIn(measure, staffIdx) {
        var found = [];
        var elements = measure.elements;
        for (var i = 0; i < elements.length; i++) {
            if (elements[i].type === Element.STAFFTYPE_CHANGE
                    && Math.floor(elements[i].track / 4) === staffIdx) {
                found.push(elements[i]);
            }
        }
        return found;
    }

    // Adds a staff type change to the measure starting at tick; returns null
    // if that isn't possible.
    function addStaffTypeChange(staffIdx, tick) {
        var cursor = curScore.newCursor();
        cursor.staffIdx = staffIdx;
        cursor.voice = 0;
        cursor.rewindToTick(tick);
        if (!cursor.segment || cursor.tick !== tick) return null;

        var change = newElement(Element.STAFFTYPE_CHANGE);
        // A staff type change only gets its internal StaffType object when it
        // is added to a measure. Writing any property before that crashes
        // MuseScore.
        cursor.add(change);
        return change;
    }

    // Adds the solmization syllable of each chord's highest note as a new
    // lyrics verse. Only voice 0 is used, matching the usual convention of
    // writing lyrics under the main melodic line.
    function addSyllableLyrics(range) {
        var preset = currentPreset();
        var cursor = curScore.newCursor();
        for (var staffIdx = range.startStaff; staffIdx < range.endStaff; staffIdx++) {
            rewindToRangeStart(cursor, range, staffIdx, 0);
            while (cursor.segment && (range.endTick === -1 || cursor.tick < range.endTick)) {
                var el = cursor.element;
                if (el && el.type === Element.CHORD) {
                    var notes = el.notes;
                    var topNote = notes[0];
                    for (var n = 1; n < notes.length; n++) {
                        if (notes[n].pitch > topNote.pitch) topNote = notes[n];
                    }

                    // A note tied over from the previous one is still the
                    // same pitch being held, not a new one to sing - skip it
                    // by default (tieBack is set on the continuation note).
                    if (settings.skipTiedNotes && topNote.tieBack) {
                        cursor.next();
                        continue;
                    }

                    // cursor.keySignature follows whatever is currently
                    // displayed on this staff: the WRITTEN key signature
                    // when "Concert Pitch" is off, the concert one when it's
                    // on. Since the note itself is always read in concert
                    // pitch (tpc1), the "do" reference must be converted to
                    // concert too, but only when the display is written -
                    // detected per note via tpc === tpc1 (true iff Concert
                    // Pitch is on). tpc2 - tpc1 is the transposition amount
                    // in the same circle-of-fifths unit as the key signature.
                    var concertPitchOn = topNote.tpc === topNote.tpc1;
                    var keySig = concertPitchOn ? cursor.keySignature : cursor.keySignature - (topNote.tpc2 - topNote.tpc1);
                    var fixedRef = { letter: settings.doFixedLetter, acc: settings.doFixedAcc };
                    var doRef = Solmization.getDoReference(settings.doMode, fixedRef, keySig);
                    var syllable = Solmization.syllableFor(topNote.tpc1, topNote.pitch, doRef, preset, settings.useShortForm);

                    var lyrics = newElement(Element.LYRICS);
                    lyrics.text = syllable;
                    el.add(lyrics);
                }
                cursor.next();
            }
        }
    }

    onRun: {
        // Settings{} loads itself automatically; controls bind to it
        // declaratively (e.g. "checked: settings.simplifyNotation"), so no
        // manual load/sync step is needed here.
        if (!curScore) {
            statusLabel.text = "Keine Partitur geöffnet.";
            statusLabel.color = "#a71a1a";
        } else {
            hasRangeSelection = curScore.selection.isRange;
            selectionInfoLabel.text = hasRangeSelection
                ? "Es ist nur ein Bereich markiert – nur dieser wird bearbeitet."
                : "Keine Auswahl markiert – die gesamte Partitur wird bearbeitet.";
        }
    }
}
