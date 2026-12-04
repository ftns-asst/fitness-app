import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TrainingAppClient

PageScaffold {
    id: page

    // Свои программы приходят из Avm_Program_Catalog: группы уже разложены по
    // состояниям, поэтому фильтрация в QML не нужна.
    property var catalog: typeof ProgramCatalogVM !== "undefined" ? ProgramCatalogVM : null
    property var serverPrograms: typeof ServerProgramsVM !== "undefined" ? ServerProgramsVM : null
    property int segment: 0
    property bool choosingSource: false

    readonly property bool hasCatalog: page.catalog !== undefined && page.catalog !== null
    readonly property bool hasPrograms: page.hasCatalog && page.catalog.hasPrograms
    readonly property var remotePrograms: page.serverPrograms ? page.serverPrograms.unlinkedPrograms || [] : []
    readonly property bool failed: page.hasCatalog && page.catalog.errorKey !== ""
    readonly property int personalCount: page.hasPrograms ? page.catalog.active_list.count + page.catalog.draft_list.count + page.catalog.finished_list.count : 0
    readonly property int programCount: personalCount + remotePrograms.length
    // Три группы каталога одним списком: порядок «активная → черновики →
    // завершённые» задаётся здесь, а не тремя повторами разметки.
    readonly property var programGroups: [
        {
            label: qsTr("Активная"),
            model: page.hasPrograms ? page.catalog.active_list : null,
            remote: page.remotePrograms.filter(program => program.state === "in_progress")
        },
        {
            label: qsTr("Черновики и пауза"),
            model: page.hasPrograms ? page.catalog.draft_list : null,
            remote: page.remotePrograms.filter(program => program.state === "draft" || program.state === "needs_measurement")
        },
        {
            label: qsTr("Завершённые"),
            model: page.hasPrograms ? page.catalog.finished_list : null,
            remote: page.remotePrograms.filter(program => program.state === "finished")
        }
    ]

    title: qsTr("Программы")

    signal createRequested
    signal psmfRequested
    signal copyRequested(string programId)
    signal openRequested(string programId)
    signal defaultProgramRequested(string programId)
    signal remoteProgramRequested(string programId)

    Component.onCompleted: page.reload()
    onPageActiveChanged: {
        if (pageActive)
            reload();
    }
    Connections {
        target: page.serverPrograms
        function onAccountChanged() {
            if (page.pageActive)
                page.reload();
        }
    }

    function currentUserId() {
        return typeof AppContext !== "undefined" && AppContext !== null ? AppContext.currentUserId : "u1";
    }

    function reload() {
        if (page.hasCatalog)
            page.catalog.reload(page.currentUserId());
        if (page.serverPrograms && page.serverPrograms.authenticated)
            page.serverPrograms.loadDrafts();
    }

    SegmentedControl {
        objectName: "programsSegments"
        currentIndex: page.segment
        items: [qsTr("Мои программы"), qsTr("Готовые планы")]
        width: parent.width

        onSelected: function (index) {
            page.choosingSource = false;
            page.segment = index;
        }
    }

    Column {
        id: myPrograms

        spacing: Spacing.sectionGap
        visible: page.segment === 0
        width: parent.width

        AppButton {
            objectName: "programsCreateButton"
            text: qsTr("Создать программу")
            visible: page.programCount > 0 && !page.choosingSource
            width: parent.width

            onClicked: createSheet.open()
        }
        RowLayout {
            visible: page.choosingSource
            width: parent.width

            Label {
                Layout.fillWidth: true
                color: Theme.textPrimary
                font: Typography.bodyStrong
                text: qsTr("Выберите программу для копии")
                wrapMode: Text.WordWrap
            }
            AppButton {
                compact: true
                text: qsTr("Отмена")
                variant: AppButton.Secondary
                onClicked: page.choosingSource = false
            }
        }
        AppCard {
            spacing: Spacing.itemGap
            visible: page.programCount === 0
            width: parent.width

            Label {
                color: Theme.textPrimary
                font: Typography.sectionTitle
                text: page.failed ? qsTr("Не удалось загрузить") : qsTr("Программ пока нет")
                width: parent.width
                wrapMode: Text.WordWrap
            }
            Label {
                color: Theme.textSecondary
                font: Typography.body
                text: page.failed ? qsTr("Повторите попытку позже.") : qsTr("Соберите свой план или возьмите готовый и настройте его под себя.")
                width: parent.width
                wrapMode: Text.WordWrap
            }
            AppButton {
                text: qsTr("Создать программу")
                variant: AppButton.Primary
                width: parent.width

                onClicked: createSheet.open()
            }
        }

        Repeater {
            model: page.programGroups

            delegate: Column {
                required property var modelData

                spacing: Spacing.listGap
                visible: (modelData.model !== null && modelData.model.count > 0) || (!page.choosingSource && modelData.remote.length > 0)
                width: parent.width

                Label {
                    color: Theme.textSecondary
                    font: Typography.captionStrong
                    text: modelData.label
                    width: parent.width
                    wrapMode: Text.WordWrap
                }
                Repeater {
                    model: modelData.model

                    delegate: CatalogProgramRow {
                        objectName: "personalProgramRow"
                        detail: model.state === "paused" ? qsTr("На паузе") : model.state === "draft" ? qsTr("Черновик") : ""
                        goal: model.goal
                        programId: model.id
                        programState: model.state
                        title: model.title
                        weeksTotal: model.weeksTotal
                        width: parent.width

                        onOpenRequested: programId => {
                            if (page.choosingSource) {
                                page.choosingSource = false;
                                page.copyRequested(programId);
                            } else {
                                page.openRequested(programId);
                            }
                        }
                    }
                }
                Repeater {
                    model: page.choosingSource ? [] : modelData.remote

                    delegate: CatalogProgramRow {
                        required property var modelData

                        objectName: "receivedProgramRow"
                        detail: modelData.state === "needs_measurement" ? qsTr("Нужны личные рекорды") : ""
                        goal: modelData.goal === "fat_loss" ? "fatLoss" : modelData.goal || ""
                        programId: modelData.id
                        programState: modelData.state === "in_progress" ? "active" : modelData.state === "finished" ? "completed" : "draft"
                        title: modelData.name || ""
                        weeksTotal: modelData.weeks_count || 0
                        width: parent.width

                        onOpenRequested: id => page.remoteProgramRequested(id)
                    }
                }
            }
        }
    }

    CatalogProgramRow {
        objectName: "psmfProgramEntry"
        detail: qsTr("Тренировочный цикл и правила питания")
        goal: "fatLoss"
        title: qsTr("PSMF")
        weeksTotal: 4
        visible: page.segment === 1
        width: parent.width

        onOpenRequested: page.psmfRequested()
    }
    DefaultProgramsCatalog {
        active: page.segment === 1
        visible: active
        width: parent.width

        onProgramRequested: programId => page.defaultProgramRequested(programId)
    }

    SwipePopup {
        id: createSheet

        parent: Overlay.overlay
        modal: true
        focus: true
        width: parent ? Math.min(parent.width - Spacing.screenPadding * 2, 480) : 0
        padding: Spacing.cardPadding
        dragHandle: createHandle

        contentItem: Column {
            spacing: Spacing.itemGap

            SwipeDismissHandle {
                id: createHandle
                width: parent.width
                onDismissed: createSheet.close()
            }
            Label {
                text: qsTr("Основа новой программы")
                color: Theme.textPrimary
                font: Typography.sectionTitle
                width: parent.width
                wrapMode: Text.WordWrap
            }
            AppButton {
                objectName: "createProgramFromScratch"
                text: qsTr("С нуля")
                width: parent.width
                onClicked: {
                    createSheet.close();
                    page.createRequested();
                }
            }
            AppButton {
                objectName: "createProgramFromPersonalPlan"
                text: qsTr("Из моей программы")
                variant: AppButton.Secondary
                visible: page.personalCount > 0
                width: parent.width
                onClicked: {
                    createSheet.close();
                    page.choosingSource = true;
                }
            }
            AppButton {
                objectName: "createProgramFromTemplate"
                text: qsTr("Из готового плана")
                variant: AppButton.Secondary
                width: parent.width
                onClicked: {
                    createSheet.close();
                    page.segment = 1;
                }
            }
        }
    }
}
