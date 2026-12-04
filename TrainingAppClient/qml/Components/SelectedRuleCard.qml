import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TrainingAppClient

AppCard {
    id: card

    required property string title
    required property string category
    property string detail: ""
    property var targetRule: null
    readonly property bool canEditTarget: !!targetRule && !!targetRule.ruleId && !targetRule.isAdvice && typeof targetRule.targetValue === "number" && !(typeof targetRule.goalMin === "number" && typeof targetRule.goalMax === "number")

    signal removeRequested
    signal targetSaved(string ruleId, real value)

    borderColor: Theme.borderSubtle

    RowLayout {
        width: parent.width
        spacing: Spacing.itemGap

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 2

            Label {
                Layout.fillWidth: true
                objectName: "selectedRuleTitle"
                color: Theme.textPrimary
                font: Typography.bodyStrong
                text: card.title
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Spacing.itemGap / 2

                Rectangle {
                    color: RuleTexts.categoryColor(card.category)
                    implicitHeight: 8
                    implicitWidth: 8
                    radius: 4
                }
                Label {
                    Layout.fillWidth: true
                    color: Theme.textSecondary
                    font: Typography.caption
                    text: RuleTexts.categoryTitle(card.category)
                    wrapMode: Text.Wrap
                }
            }
            Label {
                Layout.fillWidth: true
                objectName: "selectedRuleDetail"
                color: Theme.textSecondary
                font: Typography.caption
                text: card.detail
                textFormat: Text.PlainText
                visible: text.length > 0 && !card.canEditTarget
                wrapMode: Text.Wrap
            }
            AppButton {
                id: targetButton

                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Accessible.name: qsTr("Изменить норму «%1», %2").arg(card.title).arg(card.detail)
                objectName: "selectedRuleEditTarget"
                text: card.detail
                variant: AppButton.Ghost
                visible: card.canEditTarget
                contentItem: Label {
                    text: targetButton.text + "  ›"
                    font: Typography.captionStrong
                    color: Theme.accentInk
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    verticalAlignment: Text.AlignVCenter
                }
                onClicked: {
                    targetPopup.active = true;
                    targetPopup.item.openFor(card.targetRule.ruleId, qsTr("Норма: %1").arg(card.title), RuleTexts.unitLabel(card.targetRule.targetUnit, ""), 0, card.targetRule.targetValue, 1);
                }
            }
        }
        AppButton {
            Accessible.name: qsTr("Убрать правило «%1»").arg(card.title)
            padding: Spacing.itemGap
            text: qsTr("Убрать")
            variant: AppButton.Secondary
            onClicked: card.removeRequested()
        }
    }
    Loader {
        id: targetPopup

        active: false
        objectName: "selectedRuleTargetEditor"
        sourceComponent: RuleValuePopup {
            parent: Overlay.overlay
            requireNumber: true
            onValueSaved: (ruleId, value) => card.targetSaved(ruleId, value)
        }
    }
}
