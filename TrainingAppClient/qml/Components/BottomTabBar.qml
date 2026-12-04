import QtQuick
import QtQuick.Controls
import TrainingAppClient

// Нижняя навигация (§4.4): 4 вкладки, pill вокруг иконки+подписи
// у активной вкладки, safe area снизу.
Item {
    id: bar

    property real bottomInset: 0
    property int currentIndex: 0
    readonly property var iconNames: ["today", "diary", "plans", "exercises"]
    readonly property var titles: [qsTr("Сегодня"), qsTr("Дневник"), qsTr("Программы"), qsTr("Упражнения")]

    signal tabSelected(int index)

    implicitHeight: Theme.tabBarHeight + bottomInset
    implicitWidth: 320

    Rectangle {
        anchors.fill: parent
        color: Theme.surface
    }
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        color: Theme.border
        height: Theme.borderWidth
    }
    Row {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: Theme.tabBarHeight

        Repeater {
            model: 4

            delegate: Button {
                id: tabButton

                readonly property bool active: bar.currentIndex === index

                hoverEnabled: !Theme.touchPlatform
                height: Theme.tabBarHeight
                width: bar.width / 4

                background: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        color: Theme.accentTint
                        height: tabButton.height - 8
                        opacity: tabButton.active || tabButton.pressed || tabButton.hovered ? 1.0 : 0.0
                        radius: Theme.radiusLg
                        scale: tabButton.active ? 1.0 : 0.85
                        visible: opacity > 0
                        width: parent.width - 24

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Theme.selectionDuration
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: Theme.selectionDuration
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }
                contentItem: Item {
                    scale: tabButton.pressed && !tabButton.active ? 0.94 : 1.0

                    // Отзыв на касание вкладки (iOS-стиль): контент чуть
                    // «продавливается» под пальцем до переключения вкладки.
                    Behavior on scale {
                        NumberAnimation {
                            duration: Theme.pressFeedbackDuration
                            easing.type: Easing.OutCubic
                        }
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: 5

                        // Ширина подписи ограничена шириной вкладки: на узких
                        // экранах «Упражнения» иначе вылезает за соседние вкладки.
                        width: parent.width

                        AppIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            iconColor: tabButton.active ? Theme.accentInk : Theme.textMuted
                            name: bar.iconNames[index]
                        }
                        Label {
                            color: tabButton.active ? Theme.accentInk : Theme.textMuted
                            elide: Text.ElideRight
                            font: Typography.tabLabel
                            horizontalAlignment: Text.AlignHCenter
                            text: bar.titles[index]
                            width: parent.width
                        }
                    }
                }

                onClicked: {
                    // Сигнал до присвоения currentIndex: обработчик в оболочке
                    // различает «переход с другой вкладки» и «повторный тап
                    // по своей» по СТАРОМУ значению индекса, и уже изменённый
                    // currentIndex превращал каждый переход в повторный тап —
                    // стек деталей не снимался, и панель не вела никуда.
                    bar.tabSelected(index);
                    bar.currentIndex = index;
                }
            }
        }
    }
}
