import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TrainingAppClient

PageScaffold {
    id: page

    required property string templateId
    property var viewModel: typeof DefaultProgramsVM !== "undefined" ? DefaultProgramsVM : null
    property var server: typeof ServerProgramsVM !== "undefined" ? ServerProgramsVM : null
    readonly property var detail: viewModel && viewModel.detail.id === templateId ? viewModel.detail : ({})
    readonly property var workouts: (detail.workouts || []).filter(workout => workout.week_number === week).sort((a, b) => a.order_index - b.order_index)
    readonly property int trainingDays: detail.days_per_week || 0
    readonly property bool canUsePlan: !!server && trainingDays >= 1 && trainingDays <= 7
    readonly property bool creationNeedsReview: creationError === "program_create_unconfirmed" || creationError === "days_count_mismatch"
    readonly property var dayNames: [qsTr("Пн"), qsTr("Вт"), qsTr("Ср"), qsTr("Чт"), qsTr("Пт"), qsTr("Сб"), qsTr("Вс")]
    readonly property var scheduledDays: selectedDays.length === trainingDays ? selectedDays : suggestedDays(trainingDays)
    readonly property var weekMap: {
        const counts = Array(page.detail.weeks_count || 0).fill(0);
        for (const workout of page.detail.workouts || []) {
            if (workout.week_number > 0 && workout.week_number <= counts.length)
                ++counts[workout.week_number - 1];
        }
        return counts;
    }
    readonly property int mostWorkouts: Math.max(1, ...weekMap)
    readonly property var exerciseImages: viewModel && viewModel.exerciseImages ? viewModel.exerciseImages : ({})
    property int week: 1
    property var selectedDays: []
    property var editingDays: []
    property bool createRequested: false
    property string creationError: ""

    signal backRequested
    signal loginRequested
    signal draftCreated(string programId)
    signal exerciseRequested(string exerciseId, string name)

    showHeader: false
    spacing: Spacing.listGap

    Component.onCompleted: reload()
    onWorkoutsChanged: {
        if (viewModel && viewModel.loadWeekImages)
            viewModel.loadWeekImages(workouts.length > 0 ? week : 0);
    }

    Connections {
        target: page.server
        ignoreUnknownSignals: true

        function onAccountChanged() {
            page.createRequested = false;
            page.creationError = "";
        }

        function onChanged() {
            if (!page.createRequested || page.server.busy || !page.server.errorKey)
                return;
            page.createRequested = false;
            page.creationError = page.server.errorKey;
        }

        function onDraftCreated(programId) {
            if (!page.createRequested)
                return;
            page.createRequested = false;
            scheduleSheet.close();
            if (!page.StackView.view || page.StackView.status === StackView.Active)
                page.draftCreated(programId);
        }
    }

    function reload() {
        if (viewModel)
            viewModel.loadDetail(templateId);
    }

    function exercisePrescription(exercise) {
        const summary = [qsTr("%1 × %2").arg(exercise.sets).arg(exercise.target_reps)];
        if (typeof exercise.target_weight_kg === "number")
            summary.push(qsTr("%1 кг").arg(exercise.target_weight_kg));
        else if (exercise.target_percent_1rm > 0)
            summary.push(qsTr("%1% от 1ПМ").arg(exercise.target_percent_1rm));
        if (exercise.rest_seconds > 0)
            summary.push(qsTr("отдых %1 с").arg(exercise.rest_seconds));
        return summary.join(" · ");
    }

    function suggestedDays(count) {
        const schedules = [[], [1], [1, 4], [1, 3, 5], [1, 2, 4, 6], [1, 2, 3, 5, 6], [1, 2, 3, 4, 5, 6], [1, 2, 3, 4, 5, 6, 7]];
        return schedules[count] || [];
    }

    function createFromPlan() {
        if (!page.canUsePlan || page.createRequested || page.server.busy || page.creationNeedsReview)
            return;
        if (!page.server.authenticated) {
            page.loginRequested();
            return;
        }
        page.creationError = "";
        page.createRequested = true;
        page.server.createDraft(page.templateId, page.scheduledDays);
    }

    BackBar {
        text: qsTr("Готовые планы")
        width: parent.width

        onClicked: page.backRequested()
    }
    Column {
        spacing: Spacing.itemGap
        visible: !!page.detail.id
        width: parent.width

        Label {
            objectName: "defaultProgramTitle"
            color: Theme.textPrimary
            font: Typography.largeTitle
            text: page.detail.name || ""
            textFormat: Text.PlainText
            width: parent.width
            wrapMode: Text.WordWrap
        }
        Label {
            color: Theme.textSecondary
            font: Typography.body
            text: page.trainingDays > 0 ? qsTr("%1 нед. · %2 тр. в неделю").arg(page.detail.weeks_count).arg(page.trainingDays) : qsTr("%1 нед.").arg(page.detail.weeks_count)
            width: parent.width
            wrapMode: Text.WordWrap
        }
    }
    AppCard {
        id: planAction

        visible: !!page.detail.id
        width: parent.width

        RowLayout {
            spacing: Spacing.itemGap
            visible: page.canUsePlan
            width: parent.width

            Label {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                color: Theme.textSecondary
                font: Typography.body
                text: qsTr("Дни тренировок: %1").arg(page.scheduledDays.map(day => page.dayNames[day - 1]).join(" · "))
                wrapMode: Text.WordWrap
            }
            AppButton {
                objectName: "editDefaultProgramDays"
                Accessible.name: qsTr("Изменить дни тренировок")
                compact: true
                enabled: !page.createRequested
                text: qsTr("Изменить")
                variant: AppButton.Secondary

                onClicked: {
                    page.editingDays = page.scheduledDays.slice();
                    scheduleSheet.open();
                }
            }
        }
        AppButton {
            objectName: "useDefaultProgram"
            enabled: page.canUsePlan && !page.server.busy && !page.createRequested && !page.creationNeedsReview
            text: page.createRequested ? qsTr("Создаём программу…") : page.server && !page.server.authenticated ? qsTr("Войти, чтобы создать") : qsTr("Создать по этому плану")
            width: parent.width

            onClicked: page.createFromPlan()
        }
        Label {
            color: Theme.textSecondary
            font: Typography.caption
            text: {
                if (!page.canUsePlan)
                    return qsTr("Этот план пока недоступен для создания программы.");
                if (page.creationError === "program_create_unconfirmed")
                    return qsTr("Сервер не подтвердил создание. Проверьте «Мои программы».");
                if (page.creationError === "days_count_mismatch")
                    return qsTr("Количество дней изменилось. Обновите план и проверьте расписание.");
                return page.creationError ? qsTr("Не удалось создать программу. Повторите попытку.") : "";
            }
            visible: text.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
        }
        AppButton {
            objectName: "refreshDefaultProgram"
            text: qsTr("Обновить план")
            variant: AppButton.Secondary
            visible: page.creationError === "days_count_mismatch"
            width: parent.width

            onClicked: {
                page.creationError = "";
                page.reload();
            }
        }
    }
    Label {
        color: Theme.textSecondary
        font: Typography.body
        text: page.viewModel && page.viewModel.detailLoading ? qsTr("Загружаем программу…") : qsTr("Не удалось загрузить программу.")
        visible: !page.detail.id
        width: parent.width
        wrapMode: Text.WordWrap
    }
    AppButton {
        text: qsTr("Повторить")
        variant: AppButton.Secondary
        visible: page.viewModel !== null && page.viewModel.detailErrorKey !== ""
        width: parent.width

        onClicked: page.reload()
    }
    Column {
        spacing: Spacing.itemGap
        visible: page.weekMap.length > 0
        width: parent.width

        Label {
            color: Theme.textPrimary
            font: Typography.sectionTitle
            text: qsTr("План по неделям")
            width: parent.width
        }
        ListView {
            id: weeks

            readonly property real visibleWeeks: count > 4 ? 4.35 : Math.max(1, count)
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            currentIndex: page.week - 1
            height: Theme.touchMin + 12
            highlightRangeMode: ListView.NoHighlightRange
            model: page.weekMap
            orientation: ListView.Horizontal
            snapMode: ListView.SnapToItem
            spacing: Spacing.itemGap / 2
            width: parent.width

            onCurrentIndexChanged: {
                if (currentIndex >= 0)
                    positionViewAtIndex(currentIndex, ListView.Contain);
            }

            delegate: ItemDelegate {
                id: tile

                required property int index
                required property int modelData
                readonly property bool selected: page.week === index + 1

                objectName: "defaultProgramWeek" + (index + 1)
                Accessible.name: qsTr("Неделя %1. Тренировок: %2").arg(index + 1).arg(modelData)
                Accessible.selected: selected
                padding: 4
                height: weeks.height
                width: Math.max(68, Math.floor((weeks.width - weeks.spacing * (weeks.visibleWeeks - 1)) / weeks.visibleWeeks))

                background: Rectangle {
                    radius: Theme.radiusMd
                    color: tile.down || tile.selected ? Theme.accentSurface : Theme.surfaceMuted
                    border.color: tile.selected || tile.visualFocus ? Theme.accent : Theme.border
                    border.width: Theme.borderWidth
                }
                contentItem: Item {
                    Column {
                        anchors.centerIn: parent
                        spacing: 2

                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            color: tile.selected ? Theme.accent : Theme.textPrimary
                            font: Typography.sectionTitle
                            text: tile.index + 1
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: Spacing.itemGap / 2

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                objectName: "weekLoadIndicator"
                                width: 9
                                height: width
                                radius: 2
                                color: tile.modelData > 0 ? Theme.mixIntoSurface(Theme.accent, 0.24 + 0.76 * tile.modelData / page.mostWorkouts) : Theme.surfaceMuted
                                border.color: Theme.border
                                border.width: tile.modelData > 0 ? 0 : Theme.borderWidth
                            }
                            Label {
                                color: Theme.textSecondary
                                font: Typography.caption
                                text: qsTr("%1 тр.").arg(tile.modelData)
                            }
                        }
                    }
                }

                onClicked: page.week = index + 1
            }
        }
    }
    Label {
        color: Theme.textSecondary
        font: Typography.body
        text: qsTr("На этой неделе нет тренировок.")
        visible: !!page.detail.id && page.workouts.length === 0
        width: parent.width
        wrapMode: Text.WordWrap
    }
    Repeater {
        model: page.workouts

        delegate: AppCard {
            id: workoutCard

            required property var modelData
            readonly property var workoutTemplate: modelData.template || ({})

            spacing: Spacing.listGap
            width: parent.width

            Label {
                color: Theme.textPrimary
                font: Typography.sectionTitle
                text: workoutCard.workoutTemplate.name || qsTr("Тренировка")
                textFormat: Text.PlainText
                width: parent.width
                wrapMode: Text.WordWrap
            }
            Repeater {
                model: (workoutCard.workoutTemplate.exercises || []).slice().sort((a, b) => a.order_index - b.order_index)

                delegate: ItemDelegate {
                    id: exerciseRow

                    required property var modelData
                    readonly property string exerciseId: modelData.exercise_id || ""
                    readonly property string imageUrl: page.exerciseImages[exerciseId] || ""

                    objectName: "defaultPlanExercise_" + exerciseId
                    Accessible.name: modelData.exercise_name || ""
                    Accessible.description: page.exercisePrescription(modelData)
                    enabled: exerciseId.length > 0
                    padding: 0
                    width: parent.width

                    background: Rectangle {
                        radius: Theme.radiusMd
                        color: exerciseRow.down || exerciseRow.visualFocus ? Theme.surfaceMuted : "transparent"
                    }
                    contentItem: RowLayout {
                        spacing: Spacing.itemGap

                        Rectangle {
                            Layout.preferredWidth: 48
                            Layout.preferredHeight: 48
                            radius: Theme.radiusSm
                            color: Theme.surfaceMuted
                            clip: true
                            visible: exerciseRow.imageUrl.length > 0 && thumbnail.status !== Image.Error
                            Image {
                                id: thumbnail

                                anchors.fill: parent
                                anchors.margins: 2
                                asynchronous: true
                                fillMode: Image.PreserveAspectFit
                                source: exerciseRow.imageUrl
                                sourceSize: Qt.size(96, 96)
                                visible: status === Image.Ready
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            Label {
                                Layout.fillWidth: true
                                color: Theme.textPrimary
                                font: Typography.body
                                text: exerciseRow.modelData.exercise_name || ""
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                            }
                            Label {
                                Layout.fillWidth: true
                                color: Theme.textSecondary
                                font: Typography.caption
                                text: page.exercisePrescription(exerciseRow.modelData)
                                wrapMode: Text.WordWrap
                            }
                        }
                        AppIcon {
                            name: "chevronDown"
                            rotation: -90
                            visible: exerciseRow.enabled
                        }
                    }

                    onClicked: page.exerciseRequested(exerciseId, modelData.exercise_name || "")
                }
            }
        }
    }

    SwipePopup {
        id: scheduleSheet

        parent: Overlay.overlay
        dragHandle: handle
        modal: true
        focus: true
        padding: Spacing.cardPadding
        width: parent ? Math.min(parent.width - Spacing.screenPadding * 2, 480) : 0

        contentItem: Column {
            spacing: Spacing.itemGap

            SwipeDismissHandle {
                id: handle
                width: parent.width
                onDismissed: scheduleSheet.close()
            }
            Label {
                color: Theme.textPrimary
                font: Typography.sectionTitle
                text: qsTr("Дни тренировок")
                width: parent.width
            }
            Label {
                color: Theme.textSecondary
                font: Typography.body
                text: qsTr("Выбрано %1 из %2").arg(page.editingDays.length).arg(page.trainingDays)
                width: parent.width
                wrapMode: Text.WordWrap
            }
            ProgramWeekdayPicker {
                objectName: "defaultProgramDays"
                days: page.editingDays
                maximum: page.dayNames.length
                width: parent.width

                onDaysSelected: days => page.editingDays = days
            }
            AppButton {
                objectName: "applyDefaultProgramDays"
                enabled: page.editingDays.length === page.trainingDays
                text: qsTr("Сохранить дни")
                width: parent.width

                onClicked: {
                    page.selectedDays = page.editingDays.slice().sort((a, b) => a - b);
                    scheduleSheet.close();
                }
            }
        }
    }
}
