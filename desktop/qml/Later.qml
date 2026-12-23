import QtQuick
// A place in a sideways shelf whose card is made between two frames, not inside the one that shows the shelf: a page that
// comes into sight with three shelves would else make fifteen cards at once, and the movement would stop for it.
Loader {
    id: root
    required property var modelData
    asynchronous: true
    width: ListView.view?.side ?? 236; height: ListView.view?.height ?? 0
    opacity: status === Loader.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 120 } }
}
