import QtQuick
// A picture that joins itself on every side, for shaders that walk over it without end.
ShaderEffectSource {
    id: root
    property url file
    readonly property bool ready: String(file) === "" || picture.status === Image.Ready
    visible: false; live: false; mipmap: true; smooth: true; wrapMode: ShaderEffectSource.Repeat; textureSize: Qt.size(1024, 1024); sourceItem: picture
    readonly property Image picture: Image { parent: root; visible: false; width: 1024; height: 1024; source: root.file; asynchronous: true; onStatusChanged: if (status === Image.Ready) root.scheduleUpdate() }
}
