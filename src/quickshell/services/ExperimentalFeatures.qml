pragma Singleton

import QtQuick
import Quickshell.Io

QtObject {
    id: root

    property var directionalCursor: ({
        supported: false, requested: false, prepared: false, active: false, message: ""
    })
    property string pendingAction: ""
    property string error: ""
    property bool started: false
    readonly property bool busy: pendingAction.length > 0

    function refresh() { run("status"); }
    function prepareDirectionalCursor() { run("enable"); }
    function undoDirectionalCursor() { run("disable"); }

    function run(action) {
        if (busy)
            return;
        error = "";
        started = false;
        pendingAction = action;
        worker.command = ["python3", Environment.script("directional-cursor-experiment.py"), action];
        worker.running = true;
    }

    function finish(output) {
        if (!busy)
            return;
        try {
            const result = JSON.parse(output);
            if (result.error)
                error = result.error;
            else
                directionalCursor = result;
        } catch (exception) {
            error = "Could not read the experiment’s status. Refresh to check the current state.";
        }
        pendingAction = "";
    }

    property Process worker: Process {
        onStarted: root.started = true
        onRunningChanged: if (!running && !root.started) Qt.callLater(function() {
            if (root.busy && !root.worker.running && !root.started)
                root.finish("");
        })
        stdout: StdioCollector { onStreamFinished: root.finish(text) }
        onExited: function(exitCode) {
            if (exitCode !== 0) Qt.callLater(function() {
                if (!root.worker.running && root.busy)
                    root.finish("");
            });
        }
    }
}
