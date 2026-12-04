import QtQuick
import QtQuick.Controls
import TrainingAppClient

PageScaffold {
    id: page

    property var templateVM: typeof ProgramTemplatesVM !== "undefined" ? ProgramTemplatesVM : null
    property string templateUserId: typeof AppContext !== "undefined" && AppContext ? AppContext.currentUserId : ""
    property bool creationFailed: false

    signal backRequested
    signal templateCreated(string programId)

    title: qsTr("PSMF")
    caption: qsTr("4 недели · готовый план")

    BackBar {
        text: qsTr("Готовые планы")
        width: parent.width
        onClicked: page.backRequested()
    }
    AppCard {
        spacing: Spacing.itemGap
        width: parent.width

        Label {
            color: Theme.textPrimary
            font: Typography.sectionTitle
            text: qsTr("Что такое PSMF")
            width: parent.width
            wrapMode: Text.WordWrap
        }
        Label {
            color: Theme.textSecondary
            font: Typography.body
            text: qsTr("Protein-Sparing Modified Fast — строгий низкокалорийный режим с высоким содержанием белка. Его цель — сохранить мышечную массу при снижении веса. Такой режим подбирают со специалистом.")
            width: parent.width
            wrapMode: Text.WordWrap
        }
    }
    AppCard {
        spacing: Spacing.itemGap
        width: parent.width

        Label {
            color: Theme.textPrimary
            font: Typography.sectionTitle
            text: qsTr("Тренировочный цикл")
            width: parent.width
            wrapMode: Text.WordWrap
        }
        Label {
            color: Theme.textSecondary
            font: Typography.body
            text: qsTr("Верх тела → отдых → ноги и пресс → отдых")
            width: parent.width
            wrapMode: Text.WordWrap
        }
    }
    AppCard {
        spacing: Spacing.itemGap
        width: parent.width

        Label {
            color: Theme.textPrimary
            font: Typography.sectionTitle
            text: qsTr("Как подобрать нормы")
            width: parent.width
            wrapMode: Text.WordWrap
        }
        Label {
            color: Theme.textSecondary
            font: Typography.body
            text: qsTr("Числа в шаблоне — пример. Если нормы уже назначены, внесите их в разделе «Правила». Для обычного расчёта питания выберите «Рассчитать КБЖУ» и примените результат вместо норм шаблона.")
            width: parent.width
            wrapMode: Text.WordWrap
        }
        Label {
            color: Theme.textSecondary
            font: Typography.caption
            text: qsTr("Стартовый вес и обхваты заполняются в дневнике. Интервал замеров в плане — 3 дня.")
            width: parent.width
            wrapMode: Text.WordWrap
        }
    }
    Label {
        color: Theme.negative
        font: Typography.caption
        text: qsTr("Не удалось создать черновик. Повторите попытку.")
        visible: page.creationFailed
        width: parent.width
        wrapMode: Text.WordWrap
    }
    footer: AppButton {
        objectName: "psmfCreateDraftButton"
        enabled: page.templateVM !== null && page.templateUserId.length > 0
        text: qsTr("Создать по этому плану")
        width: parent.width

        onClicked: {
            page.creationFailed = !page.templateVM.createPsmfDraft(page.templateUserId, Qt.formatDate(new Date(), Qt.ISODate));
            if (!page.creationFailed)
                page.templateCreated(page.templateVM.programId);
        }
    }
}
