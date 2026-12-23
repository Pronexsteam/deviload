import QtQuick
import QtQuick.Dialogs
// One's own theme: its picture and its colours. The ready ones are chosen in the panel, over any page.
Flickable {
    id: root
    required property var stage
    contentHeight: body.height + 250; boundsBehavior: Flickable.StopAtBounds
    FileDialog { id: pick; title: qsTr("Картинка или видео для фона"); nameFilters: [qsTr("Картинки и видео (*.jpg *.jpeg *.png *.webp *.bmp *.mp4 *.webm *.mkv *.mov)")]; onAccepted: { Ui.behind(String(selectedFile)); Ui.wear("own") } }
    Component.onCompleted: if (!Ui.theme.own) Ui.wear("own")
    Column {
        id: body
        y: Ui.head; width: Math.min(root.width - 24, 900); spacing: 20
        OwnTheme { width: parent.width; onPicking: pick.open() }
    }
}
