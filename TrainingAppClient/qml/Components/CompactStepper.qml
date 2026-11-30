import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TrainingAppClient

// Компактный степпер «− значение +» для мини-окон: крупные круглые кнопки
// (touchMin), редактируемое значение по центру и шаг с автоповтором.
ColumnLayout {
    id: stepper

    property int decimals: 0
    property real from: 0
    property string label: ""
    property real step: 1
    property real to: 100
    property real value: 0
    readonly property bool inputValid: !valueInput.activeFocus || acceptsValue(readValue(valueInput.text))
    readonly property var numberPattern: decimals > 0 ? new RegExp("^\\d+(?:[.,]\\d{1," + decimals + "})?$") : /^\d+$/

    signal edited(real value)

    function change(delta) {
        valueInput.focus = false;
        const next = Math.min(stepper.to, Math.max(stepper.from, Math.round((stepper.value + delta) * 1000) / 1000));

        if (next !== stepper.value)
            stepper.edited(next);
    }

    function showValue() {
        valueInput.text = String(Number(stepper.value.toFixed(stepper.decimals))).replace(".", Qt.locale().decimalPoint);
    }

    function readValue(text) {
        return numberPattern.test(text) ? Number(text.replace(",", ".")) : NaN;
    }

    function acceptsValue(number) {
        return number >= from && number <= to;
    }

    spacing: 4
    Component.onCompleted: showValue()
    onValueChanged: {
        if (!valueInput.activeFocus) {
            showValue();
            bump.restart();
        }
    }

    Label {
        Layout.fillWidth: true
        color: Theme.textSecondary
        font: Typography.captionStrong
        horizontalAlignment: Text.AlignHCenter
        text: stepper.label
        visible: text.length > 0
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Spacing.itemGap

        StepperButton {
            glyph: "\u2212"
            step: -stepper.step

            onActivated: stepper.change(-stepper.step)
        }
        AppInput {
            id: valueInput

            Accessible.name: stepper.label
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.touchMin
            Layout.minimumWidth: 0
            font: Typography.bodyStrong
            horizontalAlignment: Text.AlignHCenter
            inputMethodHints: stepper.decimals > 0 ? Qt.ImhFormattedNumbersOnly : Qt.ImhDigitsOnly
            invalid: !stepper.inputValid
            leftPadding: 2
            objectName: "stepperInput"
            rightPadding: 2
            selectByMouse: true

            validator: RegularExpressionValidator {
                regularExpression: stepper.numberPattern
            }
            onActiveFocusChanged: {
                if (activeFocus) {
                    bump.stop();
                    scale = 1;
                    selectAll();
                } else {
                    stepper.showValue();
                }
            }
            onAccepted: {
                focus = false;
                Qt.inputMethod.hide();
            }
            onTextEdited: {
                const number = stepper.readValue(text);
                if (stepper.acceptsValue(number) && number !== stepper.value)
                    stepper.edited(number);
            }

            // «Подпрыгивание» при смене значения.
            SequentialAnimation {
                id: bump

                NumberAnimation {
                    duration: 70
                    easing.type: Easing.OutCubic
                    property: "scale"
                    target: valueInput
                    to: 1.14
                }
                NumberAnimation {
                    duration: 110
                    easing.type: Easing.OutBack
                    property: "scale"
                    target: valueInput
                    to: 1.0
                }
            }
        }
        StepperButton {
            glyph: "+"
            step: stepper.step

            onActivated: stepper.change(stepper.step)
        }
    }

    // Круглая кнопка шага с автоповтором при удержании.
    component StepperButton: Rectangle {
        id: btn

        property string glyph: ""
        property real step: 1

        signal activated

        Layout.preferredHeight: Theme.touchMin
        Layout.preferredWidth: Theme.touchMin
        border.color: Theme.border
        border.width: Theme.borderWidth
        color: area.pressed ? Theme.accentTint : Theme.surfaceMuted
        radius: width / 2
        scale: area.pressed ? 0.92 : 1.0

        Behavior on color {
            ColorAnimation {
                duration: Theme.pressFeedbackDuration
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: 90
                easing.type: Easing.OutCubic
            }
        }

        Label {
            anchors.centerIn: parent
            color: area.pressed ? Theme.accent : Theme.textPrimary
            font: Typography.sectionTitle
            text: btn.glyph
        }
        MouseArea {
            id: area

            anchors.fill: parent

            onPressAndHold: repeat.start()
            onPressed: btn.activated()
            onReleased: repeat.stop()
            onCanceled: repeat.stop()
        }
        Timer {
            id: repeat

            interval: 110
            repeat: true

            onTriggered: btn.activated()
        }
    }
}
