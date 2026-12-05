import QtQuick
import Quickshell.Io

// Coalesce repeated reads while a command is in flight. Only the newest request
// can update the UI, including when a user changes the model during a search.
QtObject {
    id: root
    required property string controller
    required property string failureText
    property var pending: null
    property bool busy: false
    signal finished(var data, string error)

    function request(args) {
        if (busy) {
            pending = args
            return
        }
        busy = true
        // env also returns a normal exit status when the controller is missing.
        job.command = ["/usr/bin/env", "--", controller].concat(args)
        job.running = true
    }

    property Process job: Process {
        stdout: StdioCollector { id: output; waitForEnd: true }
        stderr: StdioCollector { id: diagnostics; waitForEnd: true }
        onExited: code => {
            if (root.pending !== null) {
                const next = root.pending
                root.pending = null
                Qt.callLater(() => {
                    // A newer request can arrive in the same event loop turn.
                    const args = root.pending || next
                    root.pending = null
                    root.busy = false
                    root.request(args)
                })
                return
            }
            let data = {}
            let error = ""
            try {
                data = JSON.parse(output.text)
                error = data.error || (code === 0 ? "" : root.failureText)
            } catch (e) {
                error = diagnostics.text.trim() || root.failureText
            }
            root.busy = false
            root.finished(data, String(error).slice(0, 1800))
        }
    }
}
