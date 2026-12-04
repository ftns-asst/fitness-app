import QtQuick
import QtQuick.Controls
import QtTest
import TrainingAppClient 1.0

// T3: значения и вердикты приходят из модели; экран только вводит факты.
TestCase {
    id: testCase

    name: "DiaryPage"
    when: windowShown
    property var page: null

    function init() {
        stub.days.clear();
        stub.days.append({
            date: "2026-10-01",
            dayTitle: "Верх",
            weight: 82,
            average7: 82.5,
            workoutDone: true,
            note: "Старая заметка",
            editable: true,
            values: [
                {
                    ruleId: "protein",
                    title: "Белок",
                    value: 200,
                    verdict: "failed",
                    quickValue: 180,
                    target: "≥ 180",
                    unit: "г"
                }
            ]
        });
        stub.days.append({
            date: "2099-10-02",
            dayTitle: "Отдых",
            weight: 0,
            average7: 0,
            workoutDone: false,
            note: "",
            editable: false,
            values: [
                {
                    ruleId: "protein",
                    title: "Белок",
                    value: 0,
                    verdict: "unknown",
                    quickValue: 180,
                    target: "≥ 180",
                    unit: "г"
                }
            ]
        });
        stub.calls = [];
        stub.selectedDate = "";
        stub.selectedNote = "";
        stub.errorKey = "";
        stub.saveSucceeds = true;
        const component = Qt.createComponent("../../qml/Pages/Diary/DiaryPage.qml");
        compare(component.status, Component.Ready, component.errorString());
        page = createTemporaryObject(component, testCase.Window.window.contentItem, {
            width: 390,
            height: 812,
            viewModel: stub,
            programId: "p1"
        });
        verify(page !== null);
        wait(0);
    }

    function cleanup() {
        page = null;
    }

    function test_loadsRequestedProgramAndShowsNormsAndSummary() {
        compare(stub.calls[0].join("|"), "reload|u1|p1");
        compare(stub.selectedDate, "2026-10-01");
        // Подпись шапки — выбранная дата (макет 13), программа стоит строкой над
        // карточками: дата меняется от тапа к тапу, программа — нет.
        verify(page.caption.indexOf("октября") >= 0, page.caption);
        verify(findChild(page, "diaryScope").text.indexOf("Сила 4 недели") >= 0);
        verify(findChild(page, "diaryValue_2026-10-01_protein").text.indexOf("≥ 180") >= 0);
        compare(findChild(page, "diarySummary_protein"), null);
        findChild(page, "diarySections").selected(1);
        findChild(page, "diarySummaryToggle").clicked();
        wait(0);
        const summary = findChild(page, "diarySummary_protein");

        verify(summary.text.indexOf("175") >= 0);
        verify(summary.text.indexOf("2") >= 0);
        verify(summary.text.indexOf("1") >= 0);
    }

    function test_dateJumpStartsCollapsedAndWeekFitsNarrowScreen() {
        page.width = 360;
        const jump = findChild(page, "diaryDateJump");
        verify(!jump.visible);
        compare(findChild(page, "diaryDateJumpToggle").text, "Октябрь 2026");
        findChild(page, "diaryDateJumpToggle").clicked();
        verify(jump.visible);
        verify(jump.expanded);
        verify(jump.pickerOnly);
        compare(jump.height, 0);
        jump.edited("2099-10-02");
        verify(!jump.visible);
        tryCompare(jump, "expanded", false);
        compare(page.activeDate, "2099-10-02");
        const past = findChild(page, "diaryDate_2026-10-01");
        const future = findChild(page, "diaryDate_2099-10-02");
        verify(past.width >= 38);
        compare(past.height, future.height);
        compare(page.unitLabel("g"), "г");
        compare(page.unitLabel("hours"), "ч");
    }

    function test_selectingVisibleDatePreservesStripPosition() {
        for (let i = 0; i < 20; ++i)
            stub.days.append({
                date: "2026-11-" + String(i + 1).padStart(2, "0"),
                dayTitle: "Отдых",
                weight: 80,
                average7: 81,
                workoutDone: false,
                note: "",
                editable: false,
                values: []
            });
        const strip = findChild(page, "diaryDaysStrip");
        wait(50);
        strip.contentX = 220;
        wait(50);
        const date = findChild(page, "diaryDate_2026-11-07");
        verify(date !== null);
        const before = strip.contentX;
        date.clicked();
        wait(50);
        compare(page.activeDate, "2026-11-07");
        compare(strip.contentX, before);
        page.refresh();
        wait(50);
        compare(strip.contentX, before);
    }

    function test_horizontalGestureScrollsDatesWithoutSelectingDay() {
        const previousWidth = testCase.Window.window.width;
        const previousHeight = testCase.Window.window.height;
        testCase.Window.window.width = 390;
        testCase.Window.window.height = 812;
        for (let i = 0; i < 30; ++i)
            stub.days.append({
                date: "2026-11-" + String(i + 1).padStart(2, "0"),
                dayTitle: "Отдых",
                weight: 80,
                average7: 81,
                workoutDone: false,
                note: "",
                editable: true,
                values: []
            });
        page.selectDate("2026-10-01");
        wait(50);
        const strip = findChild(page, "diaryDaysStrip");
        compare(strip.contentX, 0);
        mouseDrag(strip, strip.width - 15, strip.height / 2, -180, 0);
        verify(strip.contentX > 50);
        compare(page.activeDate, "2026-10-01");
        strip.cancelFlick();
        verify(strip.contentX <= strip.contentWidth - strip.width);
        testCase.Window.window.width = previousWidth;
        testCase.Window.window.height = previousHeight;
        wait(50);
    }

    function test_pastValueOpensWithOneTapAndSavesZero() {
        findChild(page, "diaryValue_2026-10-01_protein").clicked();
        compare(stub.selectedDate, "2026-10-01");
        verify(page.valuePopup.visible);
        findChild(page.valuePopup.contentItem, "diaryNumberInput").text = "0";
        findChild(page.valuePopup.contentItem, "diaryNumberSave").clicked();
        compare(stub.calls[stub.calls.length - 1].join("|"), "rule|protein|0");
    }

    function test_quickMarkSavesGoalAndClearsCompletedRuleWithoutEditor() {
        const markName = "diaryQuickMark_2026-10-01_protein";
        const mark = findChild(page, markName);
        verify(mark.visible);
        mark.clicked();
        compare(stub.calls[stub.calls.length - 1], ["rule", "protein", 180]);
        verify(!page.valuePopup.visible);

        stub.days.get(0).values.setProperty(0, "verdict", "done");
        stub.changed();
        tryVerify(() => findChild(page, markName).markedDone);
        findChild(page, markName).clicked();
        compare(stub.calls[stub.calls.length - 1], ["rule", "protein", null]);
        verify(!page.valuePopup.visible);
    }

    function test_futureDayCanPreviewButCannotEdit() {
        const count = stub.calls.length;
        verify(findChild(page, "diaryDate_2099-10-02").enabled);
        findChild(page, "diaryDate_2099-10-02").clicked();
        compare(page.activeDate, "2099-10-02");
        verify(findChild(page, "diaryDay_2099-10-02") !== null);
        compare(findChild(page, "diaryDay_2026-10-01"), null);
        verify(!findChild(page, "diaryValue_2099-10-02_protein").enabled);
        verify(!findChild(page, "diaryQuickMark_2099-10-02_protein").visible);
        verify(!findChild(page, "diaryMeasurements_2099-10-02").enabled);
        verify(!findChild(page, "diaryNote_2099-10-02").enabled);
        verify(!findChild(page, "diaryNoteSave_2099-10-02").enabled);
        verify(!page.openDay("2099-10-02", true));
        page.editNumber("2099-10-02", true, null, true);
        findChild(page, "diaryNoteSave_2099-10-02").clicked();
        compare(stub.calls.length, count);
        verify(!page.valuePopup.visible);
        stub.changed();
        wait(0);
        compare(page.activeDate, "2099-10-02");
        page.reload();
        wait(0);
        compare(page.activeDate, "2099-10-02");
        verify(page.selectDate("2026-10-01"));
        compare(stub.selectedDate, "2026-10-01");
    }

    function test_latestEditableIsInitialSelection() {
        stub.days.insert(1, {
            date: "2026-10-02",
            dayTitle: "Отдых",
            weight: 81,
            average7: 82,
            workoutDone: false,
            note: "",
            editable: true,
            values: []
        });
        page.activeDate = "";
        page.refresh();
        compare(page.activeDate, "2026-10-02");
        compare(stub.selectedDate, "2026-10-02");
        compare(findChild(page, "diaryDay_2026-10-01"), null);
        verify(page.selectDate("2026-10-01"));
        verify(findChild(page, "diaryValue_2026-10-01_protein") !== null);
        stub.days.remove(1);
    }

    function test_editorCannotSaveAfterDayBecomesReadOnly() {
        findChild(page, "diaryMeasurements_2026-10-01").clicked();
        const save = findChild(page.measurementsPopup.contentItem, "diaryMeasurementSave");
        const count = stub.calls.length;
        stub.days.setProperty(0, "editable", false);
        stub.changed();
        wait(0);
        save.clicked();
        compare(stub.calls.length, count);
        stub.days.setProperty(0, "editable", true);
    }

    function test_showingPageAgainReloadsCurrentDays() {
        const count = stub.calls.length;
        page.visible = false;
        page.visible = true;
        verify(stub.calls.length > count);
        verify(stub.calls.some(function (call) {
            return call.join("|") === "reload|u1|p1";
        }));
    }

    function test_verdictUsesModelEvenWhenValueContradictsTarget() {
        // 200 >= 180, но модель намеренно говорит failed: QML не считает норму.
        const value = findChild(page, "diaryValue_2026-10-01_protein");
        verify(value.text.indexOf("Мимо нормы") >= 0);
        compare(value.contentItem.color, Theme.negative);
    }

    function editNote(date) {
        verify(page.selectDate(date));
        findChild(page, "diaryNoteEdit_" + date).clicked();
        return findChild(page, "diaryNote_" + date);
    }

    function test_noteStartsAsPreviewAndSaveClosesEditor() {
        const note = findChild(page, "diaryNote_2026-10-01");
        verify(!note.visible);
        verify(!findChild(page, "diaryNoteSave_2026-10-01").visible);
        editNote("2026-10-01").text = "Новая заметка";
        verify(note.visible);
        findChild(page, "diaryNoteSave_2026-10-01").clicked();
        verify(!note.visible);
        compare(stub.days.get(0).note, "Новая заметка");
    }

    function test_dayNoteIsMultilineAndWeightCanBeSaved() {
        const note = editNote("2026-10-01");
        verify(note !== null);
        note.text = "Первая строка\nВторая строка";
        findChild(page, "diaryNoteSave_2026-10-01").clicked();
        compare(stub.calls[stub.calls.length - 1][1], note.text);
        verify(findChild(page, "diaryWeight_2026-10-01") === null);
        findChild(page, "diaryMeasurements_2026-10-01").clicked();
        findChild(page.measurementsPopup.contentItem, "diaryMeasurementInput_weight").text = "81,4";
        findChild(page.measurementsPopup.contentItem, "diaryMeasurementSave").clicked();
        const call = stub.calls[stub.calls.length - 1];
        compare(call[0], "measurements");
        verify(call[1].indexOf("\"weight\":81.4") >= 0, call[1]);
    }

    function test_invalidNumberDoesNotSaveAndFailureKeepsEditor() {
        findChild(page, "diaryValue_2026-10-01_protein").clicked();
        const input = findChild(page.valuePopup.contentItem, "diaryNumberInput");
        const save = findChild(page.valuePopup.contentItem, "diaryNumberSave");
        input.text = "";
        verify(!save.enabled);
        input.text = "abc";
        verify(!save.enabled);
        input.text = "-1";
        verify(!save.enabled);
        input.text = "123";
        stub.saveSucceeds = false;
        save.clicked();
        verify(page.valuePopup.visible);
        compare(input.text, "123");
        verify(findChild(page.valuePopup.contentItem, "diarySaveError").visible);
    }

    function test_noteCanCollapseWithoutLosingInput() {
        const note = editNote("2026-10-01");
        note.text = "Незаконченная заметка";
        findChild(page, "diaryNoteCollapse_2026-10-01").clicked();
        verify(!note.visible);
        findChild(page, "diaryNoteEdit_2026-10-01").clicked();
        verify(note.visible);
        compare(note.text, "Незаконченная заметка");
    }
    function test_noteFailureKeepsDraftAndShowsLocalError() {
        const note = editNote("2026-10-01");
        note.text = "Несохранённая\nзаметка";
        stub.saveSucceeds = false;
        findChild(page, "diaryNoteSave_2026-10-01").clicked();
        compare(note.text, "Несохранённая\nзаметка");
        const error = findChild(page, "diaryNoteError_2026-10-01");
        verify(error !== null);
        verify(error.visible);
    }

    function countNamedItems(item, prefix) {
        let count = item.objectName && item.objectName.indexOf(prefix) === 0 ? 1 : 0;
        for (let i = 0; i < item.children.length; ++i)
            count += countNamedItems(item.children[i], prefix);
        return count;
    }

    function test_longTermBoundsWeekAndDirectJump() {
        for (let i = 30; i >= 1; --i) {
            stub.days.insert(0, {
                date: "2026-09-" + String(i).padStart(2, "0"),
                dayTitle: "Отдых",
                weight: 80,
                average7: 81,
                workoutDone: false,
                note: "",
                editable: true,
                values: [
                    {
                        ruleId: "protein",
                        title: "Белок",
                        value: 170,
                        verdict: "failed",
                        target: "≥ 180",
                        unit: "г"
                    }
                ]
            });
        }
        stub.changed();
        wait(0);
        verify(page.selectDate("2026-10-01"));
        const strip = findChild(page, "diaryDaysStrip");
        tryVerify(() => {
            const tile = findChild(page, "diaryDate_2026-10-01");
            if (!tile)
                return false;
            const x = tile.mapToItem(strip, 0, 0).x;
            return x >= -1 && x + tile.width <= strip.width + 1;
        });
        compare(page.visibleDayCount, 4);
        verify(countNamedItems(page, "diaryDate_") <= 9);
        compare(countNamedItems(page, "diaryDay_"), 1);
        const start = page.weekStart;
        findChild(page, "diaryPreviousWeek").clicked();
        compare(page.weekStart, start - 7);
        compare(stub.selectedDate, "2026-10-01");
        findChild(page, "diaryNextWeek").clicked();
        compare(page.weekStart, start);
        findChild(page, "diaryDateJump").edited("2026-09-01");
        wait(0);
        compare(stub.selectedDate, "2026-09-01");
        compare(findChild(page, "diaryDay_2026-10-01"), null);
        verify(findChild(page, "diaryDay_2026-09-01") !== null);
        verify(!findChild(page, "diaryPreviousWeek").enabled);
        verify(!page.selectDate("2025-01-01"));
        verify(countNamedItems(page, "diaryDate_") <= 9);
        compare(countNamedItems(page, "diaryDay_"), 1);
        verify(page.selectDate("2099-10-02"));
        verify(!findChild(page, "diaryNextWeek").enabled);
        verify(page.visibleDayCount <= 7);
        compare(countNamedItems(page, "diaryDay_"), 1);
        stub.days.remove(0, 30);
    }

    function test_vmChangeRefreshesWeightAndPreservesDraft() {
        const note = editNote("2026-10-01");
        note.text = "Черновик";
        stub.days.setProperty(0, "weight", 83);
        stub.changed();
        wait(0);
        compare(note.text, "Черновик");
        // Вес в карточке «Вес» — одна строка «83 кг» вместо прежней плитки KPI.
        compare(findChild(page, "diaryWeightMetric").text, "83 кг");
        compare(stub.selectedDate, "2026-10-01");
        stub.days.setProperty(0, "weight", 82);
    }

    function test_savedNoteSurvivesReload() {
        editNote("2026-10-01").text = "Сохранено\nв дневнике";
        findChild(page, "diaryNoteSave_2026-10-01").clicked();
        page.reload();
        wait(0);
        compare(stub.selectedDate, "2026-10-01");
        compare(findChild(page, "diaryNote_2026-10-01").text, "Сохранено\nв дневнике");
        stub.days.setProperty(0, "note", "Старая заметка");
    }

    function test_ruleSavePreservesDirtyNoteUntilDateChanges() {
        const note = editNote("2026-10-01");
        note.text = "Черновик после ввода белка";
        findChild(page, "diaryValue_2026-10-01_protein").clicked();
        findChild(page.valuePopup.contentItem, "diaryNumberInput").text = "180";
        findChild(page.valuePopup.contentItem, "diaryNumberSave").clicked();
        page.reload();
        wait(0);
        compare(note.text, "Черновик после ввода белка");
        verify(page.selectDate("2099-10-02"));
        compare(findChild(page, "diaryNote_2099-10-02").text, "");
        verify(page.selectDate("2026-10-01"));
        compare(findChild(page, "diaryNote_2026-10-01").text, "Черновик после ввода белка");
    }

    // Без программы дневник остаётся рабочим: подпись честно говорит, что это
    // личные записи, а блок правил объясняет, чего не хватает.
    function test_withoutProgramShowsPersonalRecordsHint() {
        stub.hasProgram = false;

        verify(findChild(page, "diaryScope").text.indexOf("Личные записи") >= 0);
        const hint = findChild(page, "diaryRulesEmpty");

        verify(hint !== null);
        verify(hint.text.indexOf("личные записи") >= 0);
        stub.hasProgram = true;
    }

    // Вес в карточке макета 13: значение, дельта за неделю и среднее — три строки,
    // а не две плитки KPI: плитки занимали пол-экрана ради одного числа.
    function test_weightCardShowsDeltaAverageAndObhvaty() {
        compare(findChild(page, "diaryWeightMetric").text, "82 кг");
        compare(findChild(page, "diaryWeightAverage").text, "Среднее за 7 дней · 82,5 кг");
        // Дельта приходит ролью delta7; в стабе её нет — подпись скрыта.
        verify(!findChild(page, "diaryWeightDelta").visible);
        const caption = findChild(page, "diaryMeasurementsSummary").text;

        verify(caption.indexOf("96") >= 0, caption);
        verify(caption.indexOf("74") >= 0, caption);
        compare(findChild(page, "diaryMeasurements_2026-10-01").text, "Изменить замеры");
    }

    // Форма замеров: вес и обхваты в одном окне — единственный ответ на вопрос
    // «где сохранять замеры».
    function test_measurementSheetSavesWeightAndGirths() {
        findChild(page, "diaryMeasurements_2026-10-01").clicked();
        wait(0);
        const popup = page.measurementsPopup;

        verify(popup.visible);
        // Поля предзаполнены текущим замером дня.
        compare(findChild(popup.contentItem, "diaryMeasurementInput_weight").text, "82");
        compare(findChild(popup.contentItem, "diaryMeasurementInput_chest").text, "96");
        compare(findChild(popup.contentItem, "diaryMeasurementInput_waist").text, "");
        findChild(popup.contentItem, "diaryMeasurementInput_waist").text = "73,5";
        findChild(popup.contentItem, "diaryMeasurementSave").clicked();
        const call = stub.calls[stub.calls.length - 1];

        compare(call[0], "measurements");
        verify(call[1].indexOf("\"waist\":73.5") >= 0, call[1]);
        // Окно закрывается анимацией ухода: ждём конца перехода, а не проверяем
        // visible сразу — иначе тест зависел бы от длительности анимации.
        tryCompare(popup, "visible", false);
    }

    function test_measurementEditorCannotWriteIntoAnotherDate() {
        page.openMeasurements();
        wait(0);
        const popup = page.measurementsPopup;
        compare(popup.editDate, "2026-10-01");
        page.activeDate = "2099-10-02";
        const before = stub.calls.length;
        page.saveMeasurements();
        compare(stub.calls.length, before);
    }
    function test_invalidMeasurementIdentifiesItsField() {
        page.openMeasurements();
        wait(0);
        const popup = page.measurementsPopup;
        findChild(popup.contentItem, "diaryMeasurementInput_waist").text = "abc";
        page.saveMeasurements();
        verify(popup.visible);
        verify(popup.fieldErrors.waist.length > 0);
    }
    function test_measurementSheetExpandsEvenWithFewFields() {
        const window = testCase.Window.window;
        const previousHeight = window.height;
        window.height = 812;
        wait(50);
        page.openMeasurements();
        const popup = page.measurementsPopup;
        tryCompare(popup, "opened", true);
        const handle = findChild(popup.contentItem, "diaryMeasurementGrip");
        const scroll = findChild(popup.contentItem, "diaryMeasurementScroll");
        const viewport = scroll.height;
        const initialBottom = popup.y + popup.height;
        const surface = testCase.Window.window.contentItem;
        const start = handle.mapToItem(surface, handle.width / 2, handle.height / 2);

        verify(handle.upwardLimit > 48);
        mousePress(surface, start.x, start.y);
        mouseMove(surface, start.x, start.y - 50, 30);
        mouseMove(surface, start.x, start.y - 100, 30);
        mouseRelease(surface, start.x, start.y - 100);

        tryCompare(handle, "expanded", true);
        tryVerify(() => scroll.height > viewport);
        verify(Math.abs(popup.y + popup.height - initialBottom) < 1);
        verify(popup.y >= Spacing.safeGap - 1);
        popup.close();
        tryCompare(popup, "visible", false);
        window.height = previousHeight;
    }

    function test_measurementFieldsShareRowsAndKeepSaveVisible() {
        const previousWidth = testCase.Window.window.width;
        const previousHeight = testCase.Window.window.height;
        testCase.Window.window.width = 390;
        testCase.Window.window.height = 812;
        wait(50);
        page.openMeasurements();
        const popup = page.measurementsPopup;
        tryCompare(popup, "opened", true);
        const chest = findChild(popup.contentItem, "diaryMeasurementInput_chest");
        const waist = findChild(popup.contentItem, "diaryMeasurementInput_waist");
        const save = findChild(popup.contentItem, "diaryMeasurementSave");
        const chestPoint = chest.mapToItem(popup.contentItem, 0, 0);
        const waistPoint = waist.mapToItem(popup.contentItem, 0, 0);
        compare(chestPoint.y, waistPoint.y);
        verify(waistPoint.x > chestPoint.x);
        verify(save.mapToItem(popup.contentItem, 0, save.height).y <= popup.contentItem.height + 1);
        verify(popup.height <= popup.usableHeight);
        popup.close();
        tryCompare(popup, "visible", false);
        testCase.Window.window.width = previousWidth;
        testCase.Window.window.height = previousHeight;
    }
    function test_rulesSectionCountsVerdicts() {
        compare(findChild(page, "diaryRulesHeader") !== null, true);
        compare(findChild(page, "diaryRulesCounter").text, "0 из 1");
    }

    function test_historyListsPastSessions() {
        const selected = page.activeDate;
        const tabs = findChild(page, "diarySections");
        verify(!findChild(page, "diaryHistoryContent").visible);
        tabs.selected(1);
        verify(!findChild(page, "diaryDailyContent").visible);
        tryVerify(() => findChild(page, "diaryHistoryTitle_0") !== null);
        compare(findChild(page, "diaryHistoryTitle_0").text, "Верх");
        verify(findChild(page, "diaryHistoryDate_0").text.indexOf("сентября") >= 0);
        const meta = findChild(page, "diaryHistoryMeta_0").text;

        verify(meta.indexOf("55 мин") >= 0, meta);
        verify(meta.indexOf("12 подх.") >= 0, meta);
        verify(meta.indexOf("12,4 т") >= 0, meta);
        tabs.selected(0);
        compare(page.activeDate, selected);
        verify(findChild(page, "diaryDailyContent").visible);
    }

    function test_historyOpensExerciseFromCompletedSession() {
        const requested = [];
        page.exerciseRequested.connect((id, name) => requested.push([id, name]));
        findChild(page, "diarySections").selected(1);
        const session = findChild(page, "diaryHistorySession_0");
        verify(session.enabled);
        compare(findChild(page, "diaryHistoryExercise_ex_bench"), null);
        session.clicked();
        tryVerify(() => findChild(page, "diaryHistoryExercise_ex_bench") !== null);
        const exercise = findChild(page, "diaryHistoryExercise_ex_bench");
        compare(exercise.text, "Жим лёжа");
        exercise.clicked();
        compare(requested, [["ex_bench", "Жим лёжа"]]);
        session.clicked();
        tryCompare(page, "expandedSessionId", "");
        compare(findChild(page, "diaryHistoryExercise_ex_bench"), null);
    }

    function test_dateStripMarksDaysWithEntries() {
        const recorded = findChild(page, "diaryDate_2026-10-01");
        const future = findChild(page, "diaryDate_2099-10-02");
        verify(recorded.hasEntries);
        verify(!future.hasEntries);
        verify(findChild(recorded, "diaryDateEntryMarker").visible);
        verify(!findChild(future, "diaryDateEntryMarker").visible);
    }

    function test_historyShowsMoreSessionsOnDemand() {
        const sessions = stub.sessions;
        const initialCount = sessions.count;
        try {
            for (let index = 0; index < 8; ++index) {
                sessions.append({
                    date: "2026-09-29",
                    sessionId: "workout-" + index,
                    title: "Низ",
                    workoutState: "completed",
                    minutes: 45,
                    tonnage: 8000,
                    setCount: 8
                });
            }
            findChild(page, "diarySections").selected(1);
            tryVerify(() => findChild(page, "diaryHistoryTitle_7") !== null);
            const first = findChild(page, "diaryHistoryCard_0");
            const second = findChild(page, "diaryHistoryCard_1");
            tryVerify(() => second.y > first.y + first.height);
            compare(findChild(page, "diaryHistoryTitle_8"), null);
            const showMore = findChild(page, "diaryShowMoreSessions");
            verify(showMore.visible);
            showMore.clicked();
            tryVerify(() => findChild(page, "diaryHistoryTitle_8") !== null);
            verify(!showMore.visible);
        } finally {
            sessions.remove(initialCount, sessions.count - initialCount);
        }
    }

    QtObject {
        id: stub

        property string programTitle: "Сила 4 недели"
        property bool hasProgram: true
        // Поля формы замеров и текущий замер выбранной даты: дневник — место
        // записи веса и обхватов (док 13, §2).
        property var measurementKeys: ["weight", "chest", "waist"]
        property var selectedMeasurement: ({
                weight: 82,
                chest: 96
            })
        // Последний замер с обхватами: подпись «измерены <дата>».
        property var lastMeasurement: ({
                date: "2026-09-28",
                chest: 96,
                waist: 74
            })
        // Тренировка выбранной даты и история занятий.
        property var selectedSession: ({})
        property var sessions: ListModel {
            ListElement {
                sessionId: "workout"
                date: "2026-09-30"
                title: "Верх"
                workoutState: "completed"
                minutes: 55
                tonnage: 12400
                setCount: 12
            }
        }

        signal changed
        property var calls: []
        property bool saveSucceeds: true
        property string selectedDate: ""
        property string selectedNote: ""
        property var selectedWeight: 82
        property var selectedValues: [
            {
                ruleId: "protein",
                title: "Белок",
                value: 200,
                verdict: "failed",
                target: "≥ 180",
                unit: "г"
            }
        ]
        property string errorKey: ""
        property var norms: ListModel {
            ListElement {
                ruleId: "protein"
                title: "Белок"
                target: "≥ 180"
                unit: "г"
            }
        }
        property var summaries: ListModel {
            ListElement {
                ruleId: "protein"
                title: "Белок"
                average: 175
                daysInNorm: 2
                daysOff: 1
            }
        }
        property var days: ListModel {
            ListElement {
                date: "2026-10-01"
                dayTitle: "Верх"
                weight: 82
                average7: 82.5
                workoutDone: true
                note: "Старая заметка"
                editable: true
                values: [
                    ListElement {
                        ruleId: "protein"
                        title: "Белок"
                        value: 200
                        verdict: "failed"
                        target: "≥ 180"
                        unit: "г"
                    }
                ]
            }
            ListElement {
                date: "2099-10-02"
                dayTitle: "Отдых"
                weight: ""
                average7: ""
                workoutDone: false
                note: ""
                editable: false
                values: [
                    ListElement {
                        ruleId: "protein"
                        title: "Белок"
                        value: ""
                        verdict: "unknown"
                        target: "≥ 180"
                        unit: "г"
                    }
                ]
            }
        }

        function reload(userId, programId) {
            calls.push(["reload", userId, programId]);
            selectedDate = "";
            changed();
            return true;
        }
        function openDay(date) {
            calls.push(["open", date]);
            selectedDate = date;
            for (let i = 0; i < days.count; ++i) {
                if (days.get(i).date === date) {
                    selectedNote = days.get(i).note;
                    selectedWeight = days.get(i).weight;
                }
            }
            changed();
            return true;
        }
        function saveRuleValue(id, value) {
            calls.push(["rule", id, value]);
            return result();
        }
        function historyExercises(sessionId) {
            return sessionId === "workout" ? [
                {
                    exerciseId: "ex_bench",
                    title: "Жим лёжа"
                }
            ] : [];
        }
        function saveWeight(value) {
            calls.push(["weight", value]);
            return result();
        }
        function saveMeasurements(values) {
            calls.push(["measurements", JSON.stringify(values)]);
            return result();
        }
        function saveNote(text) {
            calls.push(["note", text]);
            if (!result())
                return false;
            for (let i = 0; i < days.count; ++i)
                if (days.get(i).date === selectedDate)
                    days.setProperty(i, "note", text);
            selectedNote = text;
            changed();
            return true;
        }
        function result() {
            errorKey = saveSucceeds ? "" : "validation_error";
            return saveSucceeds;
        }
    }
}
