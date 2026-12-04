import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TrainingAppClient

AppCard {
    id: row

    property string programId: ""
    property string title: ""
    property string goal: ""
    property string programState: ""
    property int weeksTotal: 0
    property string detail: ""
    property string iconName: "plans"

    signal openRequested(string programId)

    readonly property bool activeProgram: programState === "active"
    readonly property string subtitle: [row.goalText(), row.weeksTotal > 0 ? qsTr("%1 нед.").arg(row.weeksTotal) : "", row.detail].filter(value => value.length > 0).join(" · ")

    Accessible.name: row.title
    Accessible.description: row.subtitle
    Accessible.role: Accessible.Button
    Accessible.onPressAction: row.openRequested(row.programId)
    activeFocusOnTab: true
    borderColor: row.activeProgram || row.activeFocus ? Theme.accent : hover.hovered ? Theme.accentSurfaceLine : Theme.border
    surfaceColor: openTap.pressed ? Theme.surfaceMuted : row.activeProgram ? Theme.mixIntoSurface(Theme.accent, 0.07) : Theme.surface

    Keys.onReturnPressed: row.openRequested(row.programId)
    Keys.onSpacePressed: row.openRequested(row.programId)

    HoverHandler {
        id: hover
        enabled: !Theme.touchPlatform
        cursorShape: Qt.PointingHandCursor
    }
    RowLayout {
        width: parent.width
        spacing: Spacing.itemGap

        Rectangle {
            Layout.preferredHeight: 40
            Layout.preferredWidth: 40
            color: row.activeProgram ? Theme.mixIntoSurface(Theme.accent, 0.15) : Theme.surfaceMuted
            radius: Theme.radiusMd

            AppIcon {
                anchors.centerIn: parent
                name: row.iconName
                iconColor: row.activeProgram ? Theme.accent : Theme.textSecondary
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 3

            Label {
                Layout.fillWidth: true
                color: Theme.textPrimary
                font: Typography.bodyStrong
                text: row.title
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
            }
            Label {
                Layout.fillWidth: true
                color: Theme.textSecondary
                font: Typography.caption
                text: row.subtitle
                textFormat: Text.PlainText
                visible: text.length > 0
                wrapMode: Text.WordWrap
            }
        }
        AppIcon {
            Layout.preferredHeight: 18
            Layout.preferredWidth: 18
            name: "chevronDown"
            rotation: -90
        }
    }
    TapHandler {
        id: openTap
        onTapped: row.openRequested(row.programId)
    }

    function goalText() {
        const goals = {
            strength: qsTr("Сила"),
            fatLoss: qsTr("Снижение веса"),
            muscle: qsTr("Набор массы"),
            fitness: qsTr("Общая форма"),
            endurance: qsTr("Выносливость")
        };
        return goals[row.goal] || "";
    }
}
