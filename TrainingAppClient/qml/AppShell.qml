import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TrainingAppClient

// Корневые вкладки, стек деталей и маршруты запуска для дизайн-ревью.
Item {
    id: shell

    property var auth: AuthViewModel
    property real bottomInset: 0
    readonly property int currentTab: tabBar.currentIndex
    // Каталог упражнений — контекстное свойство ExercisesVM (Avm_Exercises,
    // спринт U4). typeof: в qmltestrunner контекст-свойств нет.
    property var exercisesViewModel: typeof ExercisesVM !== "undefined" ? ExercisesVM : null
    property string initialProgramScreen: ""
    // Инструмент ревью: --popup-shot открывает окно выбора упражнения сразу
    // после открытия экрана дня — для скриншота мини-окна с настоящим
    // каталогом (qmltestrunner каталог из сети не поднимает).
    readonly property bool popupShot: Qt.application.arguments.indexOf("--popup-shot") >= 0
    property int initialTab: 0

    // Цепочка экранов каждой вкладки в порядке открытия.
    property var tabHistory: ({})
    // Отложенная навигация: push во время перехода отбрасывается guard'ом
    // pushPage, поэтому восстановление экрана после pop живёт в очереди и
    // разбирается в onBusyChanged стека.
    property var pendingComponentEntry: null
    property int pendingTabIndex: -1
    // Глубина стека деталей: тесты навигации смотрят сюда, потому что идентификатор
    // StackView из оболочки наружу недоступен.
    readonly property int pushedDepth: pages.depth
    // Верхний экран стека: тестам нужно отличать «обзор» от «редактора» при
    // одинаковой глубине. undefined у корня (вкладки).
    readonly property var topItem: pages.depth > 1 ? pages.currentItem : null
    // Идёт переход (пуш/поп с анимацией): в это время команды навигации
    // отбрасываются, и тестам нужно дождаться тишины перед следующим шагом.
    readonly property bool stackBusy: pages.busy
    property var profileViewModel: ProfileViewModel
    property var todayViewModel: TodayVM
    property var diaryViewModel: typeof DiaryVM !== "undefined" ? DiaryVM : null

    // Инициалы для кнопки профиля в шапке корневых экранов: гостю достаётся
    // нейтральная иконка, вошедшему — первые буквы имени. Данные приходят из
    // AuthViewModel, поэтому в тестах дерева QML свойство безопасно пустое.
    readonly property string profileInitials: {
        const auth = shell.auth;

        if (auth === undefined || auth === null || auth.authenticated !== true)
            return "";

        const user = auth.user;

        if (user === undefined || user === null || typeof user.name !== "string")
            return "";

        const words = user.name.trim().split(/\s+/);

        if (words.length === 0 || words[0].length === 0)
            return "";
        if (words.length === 1)
            return words[0].substring(0, Math.min(2, words[0].length)).toUpperCase();
        return (words[0].charAt(0) + words[1].charAt(0)).toUpperCase();
    }

    // Отступы под safe area / status bar mock передаёт Main.qml.
    property real topInset: 0

    // Отступ низа для pushed-экранов (открываются поверх вкладок): панель
    // навигации теперь видна всегда, и её высота резервируется так же, как
    // safe area, иначе контент и подвал экрана заезжали бы под панель.
    readonly property bool workoutVisible: pages.depth > 1 && pages.currentItem && pages.currentItem.objectName === "workoutPage"
    readonly property real pageBottomInset: bottomInset + (workoutVisible ? 0 : Theme.tabBarHeight)

    // Запрос на открытие экрана входа из «Профиля» (гость): Main.qml решает,
    // показывать ли экран и куда вернуться после входа.
    signal authPageRequested(int originTab)

    // Прокручиваемая область активного экрана. Нужна каркасу окна: на широком
    // экране вокруг контента остаётся «пустая» область, и жест по ней должен
    // листать страницу, а не пропадать (см. `qml/Main.qml`, `DragToScroll`).
    //
    // Экран в стеке деталей и текущая вкладка лежат в разных контейнерах:
    // у `pages` (StackView) текущий элемент — сам экран, а внутри вкладок это
    // SwipeView, который отдаёт активную страницу свойством currentItem.
    readonly property var activeFlickable: {
        const top = pages.currentItem;

        if (top === null || top === undefined)
            return null;

        if (pages.depth > 1)
            return top.pageFlickable !== undefined ? top.pageFlickable : null;

        const tab = top.currentItem !== undefined ? top.currentItem : null;

        return tab !== null && tab !== undefined && tab.pageFlickable !== undefined ? tab.pageFlickable : null;
    }

    function showTab(index, fromSwipe = false) {
        if (index < 0 || index >= tabBar.titles.length)
            return;

        if (pages.busy) {
            shell.pendingTabIndex = index;
            return;
        }

        shell.pendingComponentEntry = null;
        if (tabBar.currentIndex === index) {
            if (pages.depth > 1)
                pages.pop(null);
            // Повторный тап по своей вкладке — к её корню, как в системных
            // таб-барах: открытый поток пользователь закрыл сам, и помнить
            // его больше не нужно.
            shell.forgetTabScreen(index);

            return;
        }

        const chain = shell.tabHistory[index] || [];
        if (pages.depth > 1)
            pages.pop(null, StackView.Immediate);

        const rootTabs = pages.get(0);
        tabBar.currentIndex = index;
        if (!fromSwipe || chain.length > 0) {
            rootTabs.alignToTab(index);
            shell.restoreChain(chain);
            tabFade.restart();
        }
    }

    // Запись экрана в историю вкладки — точка, через которую проходят все
    // open*-функции. История растёт с каждым push; повторная запись того же
    // экрана (тот же name/id/weekday/kind) не дублируется, чтобы повторный
    // вызов open* поверх живого экрана не удваивал цепочку.
    function noteTabScreen(entry) {
        const history = shell.tabHistory[tabBar.currentIndex] || [];

        if (history.length > 0 && shell.sameEntry(history[history.length - 1], entry))
            return;

        history.push(entry);
        shell.tabHistory[tabBar.currentIndex] = history;
    }

    // Замена верха истории: сохранение программы заменяет редактор обзором
    // в стеке (pages.replace), и история обязана отражать то же самое —
    // иначе возврат на вкладку восстановил бы закрытую форму создания.
    function replaceTopScreen(entry) {
        const history = shell.tabHistory[tabBar.currentIndex] || [];

        if (history.length > 0)
            history[history.length - 1] = entry;
        else
            history.push(entry);

        shell.tabHistory[tabBar.currentIndex] = history;
    }

    function forgetTabScreen(index) {
        shell.tabHistory[index] = [];
    }

    // Сравнение записей: одинаковый экран (имя и параметры) не попадает
    // в историю дважды.
    function sameEntry(a, b) {
        return (a.name === b.name) && ((a.id || "") === (b.id || "")) && ((a.weekday || 0) === (b.weekday || 0)) && ((a.kind || 0) === (b.kind || 0)) && ((a.exerciseId || "") === (b.exerciseId || "")) && ((a.templateId || "") === (b.templateId || ""));
    }

    // Компонент экрана по имени записи. Только для восстановления цепочки:
    // живые переходы идут через open*-функции с их сайд-эффектами.
    function componentFor(name) {
        const map = {
            "default-plan": defaultProgramDetailComponent,
            "psmf-plan": psmfProgramComponent,
            "exercise-detail": exerciseDetailComponent,
            "exercise-edit": exerciseEditorComponent,
            "macro-calculator": macroCalculatorComponent,
            "profile": profileComponent,
            "program-day": programDayComponent,
            "program-edit": programEditorComponent,
            "program-overview": programOverviewComponent,
            "program-rules": programRulesComponent,
            "program-rules-picker": programRulesPickerComponent,
            "program-stats": programStatsComponent,
            "strength": strengthComponent
        };

        return map[name] !== undefined ? map[name] : null;
    }

    // Восстановление всей цепочки экранов вкладки одним push'ем: страницы
    // сами загружают свои данные при создании (Component.onCompleted), поэтому
    // перед созданием достаточно выставить общие параметры — идентификатор
    // программы и открытый день. Разные программы в одной цепочке не
    // поддерживаются: реальный поток всегда смотрит одну программу.
    function restoreChain(entries) {
        const components = [];
        let dayEntry = null;

        for (var i = 0; i < entries.length; ++i) {
            const entry = entries[i];

            if (entry.id !== undefined && entry.id !== null && entry.id !== "")
                shell.programId = entry.id;

            // Пустой id дневника означает активную программу: после посещения
            // другой вкладки нельзя наследовать её конкретную программу.
            if (entry.name === "diary" || entry.name === "program-rules" || entry.name === "program-stats")
                shell.programId = entry.id || "";

            if (entry.name === "exercise-detail")
                shell.exerciseDetailId = entry.exerciseId || "";

            if (entry.name === "program-day")
                dayEntry = entry;

            const component = shell.componentFor(entry.name);

            if (entry.name === "default-plan")
                components.push(component, {
                    templateId: entry.templateId,
                    week: entry.week || 1
                });
            else if (entry.name === "exercise-detail")
                components.push(component, {
                    exerciseId: entry.exerciseId,
                    catalogName: entry.catalogName || ""
                });
            else if (component !== null)
                components.push(component);
        }

        if (dayEntry !== null) {
            shell.programDayWeekday = dayEntry.weekday;
            shell.programDayKind = dayEntry.kind;
        }

        if (components.length > 0)
            pages.push(components, StackView.Immediate);
    }

    // Разбор отложенной навигации, когда стек снова свободен: push во время
    // перехода (busy) отбрасывается без ошибки, и без этой очереди экран,
    // восстанавливаемый сразу после pop, просто не открылся бы.
    function flushPendingNavigation() {
        if (pages.busy)
            return;

        if (shell.pendingTabIndex !== -1) {
            const index = shell.pendingTabIndex;
            shell.pendingTabIndex = -1;
            shell.showTab(index);
            return;
        }

        if (shell.pendingComponentEntry !== null) {
            const task = shell.pendingComponentEntry;

            shell.pendingComponentEntry = null;
            shell.noteTabScreen(task.entry);
            shell.pushPage(task.component);
        }
    }

    // Открытие экрана в стеке деталей. Страница создаётся при пуше, и это
    // заметная работа: пока идёт переход (`busy`), повторный тап по CTA
    // игнорируется. Без guard'а двойной тап толкал один экран дважды —
    // человек видел это как «фантомное перелистывание»: нажатие назад
    // показывало тот же экран ещё раз.
    function pushPage(component, properties) {
        if (pages.busy)
            return;

        // properties — для экранов, которым нужно поведение от контекста
        // открытия (расчёт КБЖУ из настройки программы умеет применять нормы).
        if (properties === undefined)
            pages.push(component);
        else
            pages.push(component, properties);
    }
    // Редактор своего упражнения (спринт U5): закрытие после сохранения
    // перезагружает каталог — новая строка обязана появиться без ручного
    // обновления.
    function closeExerciseEditor() {
        pages.pop();
        shell.exercisesViewModel.reload();
    }

    // Детальная карточка упражнения (спринт U6): id задаётся до пуша — экран
    // читает его при создании и сам грузит данные (Component.onCompleted).
    property string exerciseDetailId: ""

    function openExerciseDetail(exerciseId, catalogName) {
        if (pages.busy)
            return;
        shell.exerciseDetailId = exerciseId;
        // Идентификатор живёт в exerciseId, а не в id: restoreChain трактует
        // id как идентификатор программы, чужой UUID сломал бы восстановление.
        shell.noteTabScreen({
            name: "exercise-detail",
            exerciseId: exerciseId,
            catalogName: catalogName || ""
        });
        shell.pushPage(exerciseDetailComponent, {
            exerciseId: exerciseId,
            catalogName: catalogName || ""
        });
    }

    function openDefaultPlan(templateId) {
        if (pages.busy)
            return;
        shell.noteTabScreen({
            name: "default-plan",
            templateId: templateId,
            week: 1
        });
        shell.pushPage(defaultProgramDetailComponent, {
            templateId: templateId
        });
    }

    function rememberDefaultPlanWeek(templateId, week) {
        const history = shell.tabHistory[tabBar.currentIndex] || [];
        for (let index = history.length - 1; index >= 0; --index) {
            if (history[index].name === "default-plan" && history[index].templateId === templateId) {
                history[index].week = week;
                return;
            }
        }
    }

    // Правка из карточки: форма должна открыться уже в режиме правки, поэтому
    // loadExisting вызывается до пуша (title и footer формы читают selected).
    // В историю вкладки редактор не пишется — как и «+ Своё»: восстановление
    // возвращает к карточке, а не внутрь формы.
    function openExerciseEditor(exerciseId) {
        if (pages.busy)
            return;
        if (typeof ExercisesEditorVM !== "undefined" && ExercisesEditorVM !== null) {
            ExercisesEditorVM.reset();

            if (exerciseId !== undefined && exerciseId !== null && exerciseId !== "")
                ExercisesEditorVM.loadExisting(exerciseId);
        }

        shell.pushPage(exerciseEditorComponent);
    }

    Component.onCompleted: {
        if (shell.initialProgramScreen.length > 0) {
            shell.openProgramScreen(shell.initialProgramScreen);
        } else if (shell.initialTab > 0 && shell.initialTab < 4) {
            shell.showTab(shell.initialTab);
        }
    }

    StackView {
        id: pages

        anchors.fill: parent
        initialItem: tabsView
        clip: true

        pushEnter: Transition {
            ParallelAnimation {
                NumberAnimation {
                    property: "x"
                    from: 24
                    to: 0
                    duration: Theme.pageTransitionDuration
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Theme.pageTransitionDuration
                    easing.type: Easing.OutCubic
                }
            }
        }
        pushExit: Transition {
            PauseAnimation {
                duration: Theme.pageTransitionDuration
            }
        }
        popEnter: Transition {
            PauseAnimation {
                duration: Theme.pageTransitionDuration
            }
        }
        popExit: Transition {
            ParallelAnimation {
                NumberAnimation {
                    property: "x"
                    from: 0
                    to: 24
                    duration: Theme.pageTransitionDuration
                    easing.type: Easing.InOutCubic
                }
                NumberAnimation {
                    property: "opacity"
                    from: 1
                    to: 0
                    duration: Theme.pageTransitionDuration
                    easing.type: Easing.InOutCubic
                }
            }
        }
        replaceEnter: Transition {
            NumberAnimation {
                property: "opacity"
                from: 0
                to: 1
                duration: Theme.pageTransitionDuration
                easing.type: Easing.OutCubic
            }
        }
        replaceExit: Transition {
            PauseAnimation {
                duration: Theme.pageTransitionDuration
            }
        }

        // Переход закончился — стек снова принимает push: очередь отложенной
        // навигации разбирается здесь, потому что pushPage во время busy
        // отбрасывает команду молча.
        onBusyChanged: shell.flushPendingNavigation()
    }
    NumberAnimation {
        id: tabFade

        target: pages
        property: "opacity"
        from: 0.86
        to: 1
        duration: Theme.selectionDuration
        easing.type: Easing.OutCubic
    }
    EdgeBackGesture {
        objectName: "navigationBackEdge"
        anchors.left: parent.left
        anchors.top: parent.top
        height: Math.max(0, shell.height - (shell.workoutVisible ? 0 : Theme.tabBarHeight) - shell.bottomInset)
        width: 24
        z: 1
        enabled: pages.depth > 1 && !pages.busy
        onBackRequested: shell.goBack()
    }
    // Отложенное открытие окна выбора упражнения для снимка (--popup-shot):
    // стек должен закончить переход, чтобы currentItem был экраном дня.
    Timer {
        id: autoOpenPickerTimer

        interval: 900

        onTriggered: {
            const item = pages.currentItem;

            if (item !== null && item !== undefined && item.exercisePickerItem !== undefined && item.exercisePickerItem !== null) {
                item.exercisePickerItem.open();
                // Отчёт инструмента: состояние окна к моменту снимка —
                // строки каталога, позиция и размер в логе приложения.
                popupShotProbeTimer.picker = item.exercisePickerItem;
                popupShotProbeTimer.start();
            }
        }
    }
    Timer {
        id: popupShotProbeTimer

        property var picker: null

        interval: 1500

        onTriggered: {
            if (picker !== null && picker.catalog !== null && picker.catalog.exercise_list !== null && picker.catalog.exercise_list !== undefined) {
                const model = picker.catalog.exercise_list;
                const titles = [];

                for (let i = 0; i < Math.min(model.count, 30); ++i)
                    titles.push(model.get(i).title);

                console.info("[popup-shot] rows=", model.count, "loading=", picker.catalog.loading, "fromCache=", picker.catalog.fromCache, "error=", picker.catalog.errorKey, "titles=", titles.join("; "), "popup-visible=", picker.visible, "x=", picker.x, "y=", picker.y, "w=", picker.width, "h=", picker.height, "parent=", picker.parent !== null ? picker.parent.width + "x" + picker.parent.height : "null");
            }
        }
    }
    BackHandler {
        enabled: pages.depth > 1
        priority: 10

        onBackPerformed: shell.goBack()
    }
    Component {
        id: tabsView

        SwipeView {
            id: tabPages
            objectName: "mainSwipeView"
            interactive: pages.depth === 1 && !pages.busy
            currentIndex: tabBar.currentIndex

            Component.onCompleted: contentItem.highlightMoveDuration = 0

            function alignToTab(index) {
                contentItem.cancelFlick();
                contentItem.positionViewAtIndex(index, ListView.Beginning);
            }

            onCurrentIndexChanged: {
                if (currentIndex >= 0 && currentIndex < count && currentIndex !== tabBar.currentIndex)
                    shell.showTab(currentIndex, true);
            }

            TodayPage {
                pageActive: SwipeView.isCurrentItem && pages.depth === 1
                bottomInset: shell.bottomInset + Theme.tabBarHeight
                profileActionVisible: true
                profileInitials: shell.profileInitials
                topInset: shell.topInset
                viewModel: shell.todayViewModel

                // День отдыха ведёт в обзор активной программы, а пустой
                // главный экран — на вкладку «Программы», где программу создают.
                onPlansRequested: shell.showTab(2)
                onProgramRequested: shell.openProgramOverview()
                onDiaryRequested: shell.openDiary()
                onStatisticsRequested: programId => shell.openProgramStats(programId)
                onWorkoutRequested: programId => shell.openWorkout(programId)
                onSoloWorkoutsRequested: shell.pushPage(soloWorkoutsComponent)
                onProfileActionRequested: shell.openProfile()

                // Тап по строке упражнения — его обзор: тот же вход, что и из
                // каталога вкладки «Упражнения».
                onExerciseOpenRequested: exerciseId => shell.openExerciseDetail(exerciseId)
            }
            // Дневник — вкладка: у него собственный дом (даты, вес, заметки),
            // а не кнопка внутри «Сегодня».
            DiaryPage {
                objectName: "diaryPage"
                bottomInset: shell.bottomInset + Theme.tabBarHeight
                profileActionVisible: true
                profileInitials: shell.profileInitials
                programId: shell.programId
                showBackBar: false
                topInset: shell.topInset
                viewModel: shell.diaryViewModel

                onExerciseRequested: (id, name) => shell.openExerciseDetail(id, name)
                onProfileActionRequested: shell.openProfile()
            }
            ProgramsPage {
                bottomInset: shell.bottomInset + Theme.tabBarHeight
                profileActionVisible: true
                profileInitials: shell.profileInitials
                topInset: shell.topInset

                onCreateRequested: shell.openProgramEditor()
                onDefaultProgramRequested: programId => shell.openDefaultPlan(programId)
                onCopyRequested: programId => shell.copyProgram(programId)
                onPsmfRequested: shell.openPsmfPlan()
                onOpenRequested: programId => shell.openProgramOverview(programId)
                onProfileActionRequested: shell.openProfile()
                onRemoteProgramRequested: id => shell.openReceivedProgram(id, false)
            }
            ExercisesPage {
                pageActive: SwipeView.isCurrentItem && pages.depth === 1
                bottomInset: shell.bottomInset + Theme.tabBarHeight
                profileActionVisible: true
                profileInitials: shell.profileInitials
                topInset: shell.topInset

                onCreateOwnRequested: shell.pushPage(exerciseEditorComponent)
                onOpenRequested: exerciseId => shell.openExerciseDetail(exerciseId)
                onProfileActionRequested: shell.openProfile()
            }
        }
    }
    // — Экраны глобальной программы (срез W11, issues 41–44) —
    // Отдельный стек поверх вкладок: детали программы живут вне неё, поэтому
    // вкладок не видно, а «назад» возвращает на вкладку, из которой пришли.
    //
    // Каталог программ больше не отдельный экран: свои программы показывает
    // вкладка «Программы» сегментом «Мои», поэтому переход ведёт на неё.
    function openProgramCatalog() {
        shell.showTab(2);
    }
    function openPsmfPlan() {
        if (pages.busy)
            return;
        shell.noteTabScreen({
            name: "psmf-plan"
        });
        shell.pushPage(psmfProgramComponent);
    }

    function editTemplateDraft(programId) {
        if (pages.busy || !programId)
            return;
        shell.programId = programId;
        shell.replaceTopScreen({
            name: "program-edit",
            id: programId
        });
        pages.replace(pages.currentItem, programEditorComponent, {
            programId: programId
        });
    }
    function openProgramOverview(id) {
        if (pages.busy)
            return;
        shell.programId = id === undefined ? "" : id;
        shell.noteTabScreen({
            name: "program-overview",
            id: shell.programId
        });
        shell.pushPage(programOverviewComponent, {
            programId: shell.programId
        });
    }

    function openProgramEditor(id) {
        if (pages.busy)
            return;
        shell.programId = id === undefined ? "" : id;
        shell.noteTabScreen({
            name: "program-edit",
            id: shell.programId
        });
        shell.pushPage(programEditorComponent, {
            programId: shell.programId
        });
    }

    function copyProgram(sourceId) {
        if (pages.busy || typeof ProgramCatalogVM === "undefined" || !ProgramCatalogVM)
            return;
        const userId = typeof AppContext !== "undefined" && AppContext ? AppContext.currentUserId : "u1";
        const id = ProgramCatalogVM.copyProgram(userId, sourceId);
        if (id.length > 0)
            shell.openProgramEditor(id);
        else
            Demo.notify(qsTr("Не удалось создать копию программы"));
    }

    property bool receivedProgramPending: false
    property bool receivedProgramEditing: false
    property Item receivedProgramSource: null

    function openReceivedProgram(id, edit) {
        if (pages.busy || receivedProgramPending || typeof ServerProgramsVM === "undefined" || !ServerProgramsVM)
            return;
        receivedProgramPending = true;
        receivedProgramEditing = edit;
        receivedProgramSource = pages.currentItem;
        if (!ServerProgramsVM.openUserProgram(id)) {
            receivedProgramPending = false;
            Demo.notify(qsTr("Не удалось открыть программу"));
        }
    }

    Connections {
        target: typeof ServerProgramsVM !== "undefined" ? ServerProgramsVM : null

        function onUserProgramReady(id) {
            if (!shell.receivedProgramPending)
                return;
            shell.receivedProgramPending = false;
            if (pages.currentItem !== shell.receivedProgramSource)
                return;
            if (shell.receivedProgramEditing)
                shell.openProgramEditor(id);
            else
                shell.openProgramOverview(id);
        }
        function onUserProgramNeedsRecords(id) {
            if (!shell.receivedProgramPending)
                return;
            shell.receivedProgramPending = false;
            if (pages.currentItem !== shell.receivedProgramSource)
                return;
            shell.pushPage(serverProgramsComponent, {
                initialProgramId: id,
                recordsOnly: true,
                editAfterRecords: shell.receivedProgramEditing
            });
        }
        function onAccountChanged() {
            shell.receivedProgramPending = false;
        }
        function onChanged() {
            if (shell.receivedProgramPending && !ServerProgramsVM.busy && ServerProgramsVM.errorKey !== "") {
                shell.receivedProgramPending = false;
                if (pages.currentItem === shell.receivedProgramSource)
                    Demo.notify(qsTr("Не удалось открыть программу"));
            }
        }
    }

    function openProgramRules(id) {
        if (pages.busy)
            return;
        shell.programId = id === undefined ? "" : id;
        shell.noteTabScreen({
            name: "program-rules",
            id: shell.programId
        });
        shell.pushPage(programRulesComponent);
    }

    // Экран выбора правил открывается из редактора: он меняет тот же черновик
    // правил, поэтому идёт поверх, а не вместо него.
    function openProgramRulesPicker() {
        if (pages.busy)
            return;
        shell.noteTabScreen({
            name: "program-rules-picker"
        });
        shell.pushPage(programRulesPickerComponent);
    }

    function openWorkout(id) {
        if (pages.busy || typeof WorkoutVM === "undefined" || !WorkoutVM)
            return;
        const userId = typeof AppContext !== "undefined" ? AppContext.currentUserId : "";
        const date = shell.todayViewModel ? shell.todayViewModel.today : Qt.formatDate(new Date(), "yyyy-MM-dd");
        if (!WorkoutVM.startOrResume(userId, id || "", date)) {
            Demo.notify(WorkoutVM.errorDetail);
            return;
        }
        shell.pushPage(workoutComponent);
    }
    function openStrength(id) {
        if (pages.busy)
            return;
        shell.programId = id || "";
        shell.noteTabScreen({
            name: "strength",
            id: shell.programId
        });
        shell.pushPage(strengthComponent);
    }
    function openProgramStats(id) {
        if (pages.busy)
            return;
        shell.programId = id === undefined ? "" : id;
        shell.noteTabScreen({
            name: "program-stats",
            id: shell.programId
        });
        shell.pushPage(programStatsComponent);
    }

    // Дневник — вкладка, а не экран поверх: переход из программы задаёт
    // контекст (`programId`) и переключает вкладку. Пустой id — активная
    // программа или личные записи, если программы нет.
    function openDiary(id) {
        shell.programId = id === undefined ? "" : id;
        shell.showTab(1);
    }

    // Профиль — настройки, поэтому он открывается поверх вкладок кнопкой в
    // шапке, а не занимает одно из четырёх постоянных назначений.
    function openProfile() {
        if (pages.busy)
            return;
        shell.noteTabScreen({
            name: "profile"
        });
        shell.pushPage(profileComponent);
    }

    // Расчёт КБЖУ из настройки программы: открывается поверх редактора, а не
    // вместо него — «назад» возвращает в настройку. Флаг applyToProgram
    // включает на экране расчёта кнопку «Создать правила в программе».
    function openMacroCalculatorForProgram() {
        if (pages.busy)
            return;
        shell.noteTabScreen({
            name: "macro-calculator"
        });
        shell.pushPage(macroCalculatorComponent, {
            applyToProgram: true
        });
    }

    // Из профиля калькулятор открывается от корня вкладки.
    function openMacroCalculator() {
        const entry = {
            name: "macro-calculator"
        };
        if (pages.busy)
            return;
        if (pages.depth > 1) {
            pages.pop(null);
            // Поток вкладки закрыт (инструмент открыли с корня): прежняя
            // цепочка экранов больше не лежит в стеке, и хранить её нельзя —
            // возврат на вкладку восстановил бы несуществующий стек.
            shell.forgetTabScreen(tabBar.currentIndex);
            shell.pendingComponentEntry = {
                component: macroCalculatorComponent,
                entry: entry
            };

            return;
        }

        shell.noteTabScreen(entry);
        shell.pushPage(macroCalculatorComponent);
    }

    // — «Профиль → Параметры» (экран 32) —
    // Оформление клиента (акцент и тема) живёт в параметрах профиля, а не в
    // инструменте ревью: это настройка пользователя. Именованный экран нужен,
    // чтобы блок проверялся аудитом вёрстки на всех компоновках.
    function openProfileSettings() {
        shell.openProfile();
    }

    // — Завершение сохранения программы —
    // Экран редактора закрывается, а результат показывается явно: созданная
    // программа открывается обзором, правка возвращает туда, откуда пришли.
    // Без этого нажатие «Создать программу» выглядело как «ничего не произошло»
    // — экран исчезал, а сохранённой программы пользователь не видел.
    function finishProgramSave(programId, wasEditing, previousPaused) {
        // §2.3: активная программа у пользователя одна, поэтому включение новой
        // ставит прежнюю на паузу. Об этом говорится в том же сообщении: иначе
        // прежняя программа молча ушла бы из «Активных» в «Паузу».
        if (previousPaused) {
            Demo.notify(wasEditing ? qsTr("Изменения сохранены, прежняя программа — на паузе") : qsTr("Программа создана, прежняя — на паузе"));
        } else {
            Demo.notify(wasEditing ? qsTr("Изменения сохранены") : qsTr("Программа создана"));
        }

        if (wasEditing || programId.length === 0) {
            shell.goBack();

            return;
        }

        // replace, а не push: обзор встаёт на место редактора, поэтому «назад»
        // из обзора возвращает туда, откуда редактор открыли, а не в уже
        // закрытую форму создания. Память вкладки тоже обновляется: последним
        // открытым экраном теперь обзор, а не редактор.
        shell.programId = programId;
        shell.replaceTopScreen({
            name: "program-overview",
            id: programId
        });
        pages.replace(pages.currentItem, programOverviewComponent);
    }

    // Открытие экрана по имени: используется дизайн-ревью (--screen) и
    // восстановление состояния при возврате в приложение.
    function openProgramScreen(name) {
        const map = {
            "diary": openDiary,
            "macro-calculator": openMacroCalculator,
            "profile": openProfile,
            "profile-settings": openProfileSettings,
            "exercise-edit": function () {
                if (typeof ExercisesEditorVM !== "undefined" && ExercisesEditorVM !== null)
                    ExercisesEditorVM.reset();

                shell.pushPage(exerciseEditorComponent);
            },
            // Карточка для аудита вёрстки без идентификатора показывает первое
            // кэшированное упражнение: макет проверяется на реальных данных.
            "exercise-detail": function () {
                if (shell.exerciseDetailId.length === 0 && typeof ExercisesOneVM !== "undefined" && ExercisesOneVM !== null)
                    ExercisesOneVM.loadFirstCached();

                shell.openExerciseDetail(shell.exerciseDetailId);
            },
            "program-catalog": openProgramCatalog,
            "program-overview": openProgramOverview,
            "program-edit": openProgramEditor,
            "program-rules": openProgramRules,
            "program-rules-picker": openProgramRulesPicker,
            "program-stats": openProgramStats,
            "strength": openStrength,
            // Экран дня для аудита вёрстки открывается на первом дне недели
            // активной программы. Данные грузятся здесь же: редактор перед ним не
            // открывался, поэтому ViewModel оставалась с пустым черновиком, и
            // снимок показывал «Отдых» и ноль упражнений вместо реального дня.
            "program-day": function () {
                const weekday = 1;
                const userId = typeof AppContext !== "undefined" && AppContext !== null ? AppContext.currentUserId : "u1";

                if (ProgramVM !== undefined && ProgramVM !== null)
                    ProgramVM.reload(userId, "");

                const programId = ProgramVM !== undefined && ProgramVM !== null && ProgramVM.hasProgram ? ProgramVM.programId : "";

                if (ProgramEditVM === undefined || ProgramEditVM === null || programId.length === 0 || ProgramEditVM.load(userId, programId) === false) {
                    openProgramDay(weekday, 1);

                    return;
                }

                ProgramEditVM.selectDay(weekday);

                // Вид дня берётся у дня плана, а не задаётся константой: иначе
                // подпись разошлась бы с содержимым дня. `selectDay` возвращает
                // номер дня, поэтому вид читается из модели дней по orderIndex.
                const dayRow = ProgramEditVM.program_days.get(weekday - 1);
                const kindByName = {
                    workout: 0,
                    rest: 1,
                    cardio: 2,
                    mobility: 3
                };

                openProgramDay(weekday, dayRow !== null && dayRow !== undefined && kindByName[dayRow.kind] !== undefined ? kindByName[dayRow.kind] : 1);
            }
        };
        const opener = map[name];

        if (typeof opener === "function")
            opener();
    }

    // День и вид дня, открываемые на экране дня. Экрану нужны оба значения до его
    // создания, а задать их напрямую нельзя: страница живёт внутри Component, и
    // её идентификатор из оболочки недоступен.
    // Программа, открытая из каталога (срез S2). Пусто — активная: вход из
    // вкладок открывает текущую, а каталог передаёт идентификатор.
    property string programId: ""

    property int programDayWeekday: 1
    property int programDayKind: 1

    // Открытый экран дня недели.
    function openProgramDay(weekday, kind) {
        if (pages.busy)
            return;
        programDayWeekday = weekday;
        programDayKind = kind;
        shell.noteTabScreen({
            name: "program-day",
            kind: kind,
            weekday: weekday
        });
        shell.pushPage(programDayComponent);

        // Инструмент ревью (см. popupShot): окно открывается, когда переход
        // завершится и экран дня создастся.
        if (shell.popupShot)
            autoOpenPickerTimer.start();
    }

    // Открытый экран программы всегда над вкладками, поэтому «назад» просто
    // снимает верхний элемент стека (см. BackHandler ниже). Поп во время
    // идущего перехода не повторяется: двойная команда назад (системный жест
    // + кнопка) иначе снимала бы два экрана сразу.
    function goBack() {
        if (pages.busy === false && pages.depth > 1) {
            pages.pop();

            // Снятый экран уходит из истории вкладки: «назад» по цепочке
            // обязан идти синхронно со стеком, иначе восстановление вернуло
            // бы уже закрытый экран.
            const history = shell.tabHistory[tabBar.currentIndex] || [];

            if (history.length > 0)
                history.pop();

            shell.tabHistory[tabBar.currentIndex] = history;

            // Возврат к корню закрывает поток целиком.
            if (pages.depth === 1)
                shell.forgetTabScreen(tabBar.currentIndex);
        }
    }

    Component {
        id: exerciseEditorComponent

        ExercisesEditorPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset

            onBackRequested: shell.closeExerciseEditor()
            onFinished: shell.closeExerciseEditor()
        }
    }
    Component {
        id: exerciseDetailComponent

        ExerciseDetailPage {
            bottomInset: shell.pageBottomInset
            exerciseId: shell.exerciseDetailId
            topInset: shell.topInset

            onBackRequested: shell.goBack()
            onEditRequested: exerciseId => shell.openExerciseEditor(exerciseId)
        }
    }
    Component {
        id: psmfProgramComponent

        PsmfProgramPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset

            onBackRequested: shell.goBack()
            onTemplateCreated: programId => shell.editTemplateDraft(programId)
        }
    }
    Component {
        id: defaultProgramDetailComponent

        DefaultProgramDetailPage {
            id: plan

            bottomInset: shell.pageBottomInset
            topInset: shell.topInset

            onBackRequested: shell.goBack()
            onExerciseRequested: (id, name) => shell.openExerciseDetail(id, name)
            onWeekChanged: shell.rememberDefaultPlanWeek(plan.templateId, plan.week)
            onDraftCreated: programId => {
                if (ServerProgramsVM.draft.state === "needs_measurement")
                    shell.pushPage(serverProgramsComponent, {
                        initialProgramId: programId,
                        recordsOnly: true,
                        editAfterRecords: true
                    });
                else
                    shell.openReceivedProgram(programId, true);
            }
            onLoginRequested: shell.authPageRequested(-1)
        }
    }
    Component {
        id: serverProgramsComponent

        ServerProgramsPage {
            id: serverProgramsPage

            bottomInset: shell.pageBottomInset
            topInset: shell.topInset

            onBackRequested: shell.goBack()
            onLoginRequested: shell.authPageRequested(-1)
            onRecordsReady: (id, edit) => shell.openReceivedProgram(id, edit)
            onWorkoutRequested: (programId, week, day, title, plan) => {
                if (pages.busy || pages.currentItem !== serverProgramsPage || typeof WorkoutVM === "undefined" || !WorkoutVM)
                    return;
                const userId = typeof WorkoutSyncVM !== "undefined" && WorkoutSyncVM ? WorkoutSyncVM.userId : "";
                const date = Qt.formatDate(new Date(), "yyyy-MM-dd");
                if (!WorkoutVM.startServerDay(userId, date, programId, week, day, title, plan)) {
                    Demo.notify(WorkoutVM.errorDetail);
                    return;
                }
                shell.pushPage(workoutComponent, {
                    savedInDiary: false
                });
            }
        }
    }
    Component {
        id: programOverviewComponent

        ProgramOverviewPage {
            id: overview
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset
            programId: shell.programId

            onBackRequested: shell.goBack()
            onCreateRequested: shell.openProgramEditor()
            onCopyRequested: programId => shell.copyProgram(programId)
            onEditRequested: function (programId) {
                shell.openProgramEditor(programId);
            }
            onRulesRequested: shell.openProgramRules(programId)
            onStatsRequested: shell.openProgramStats(programId)
            onStrengthRequested: shell.openStrength(programId)
            onDiaryRequested: shell.openDiary(overview.programId)
            onActivated: shell.todayViewModel.reload(AppContext.currentUserId)
        }
    }
    Component {
        id: programEditorComponent

        ProgramEditPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset
            programId: shell.programId

            onBackRequested: shell.goBack()
            onCreated: function (programId, wasEditing, previousPaused) {
                shell.finishProgramSave(programId, wasEditing, previousPaused);
            }
            onDayRequested: function (weekday, dayKind) {
                shell.openProgramDay(weekday, dayKind);
            }
            onRulesPickerRequested: shell.openProgramRulesPicker()
            onMacroRequested: shell.openMacroCalculatorForProgram()
        }
    }
    Component {
        id: programDayComponent

        ProgramDayPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset

            // Экран создаётся в момент открытия, поэтому привязки успевают
            // получить актуальные день и вид дня.
            kind: shell.programDayKind
            weekday: shell.programDayWeekday

            onBackRequested: shell.goBack()
            onCloseRequested: shell.goBack()

            // Тап по строке упражнения дня — его обзор, как из каталога.
            onExerciseOpenRequested: exerciseId => shell.openExerciseDetail(exerciseId)
        }
    }
    Component {
        id: programRulesComponent

        ProgramRulesPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset
            programId: shell.programId

            onBackRequested: shell.goBack()
        }
    }
    Component {
        id: programRulesPickerComponent

        ProgramRulesPickerPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset

            onBackRequested: shell.goBack()
        }
    }
    Component {
        id: programStatsComponent

        ProgramStatsPage {
            onStrengthRequested: shell.openStrength(programId)
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset
            programId: shell.programId

            onBackRequested: shell.goBack()
        }
    }
    Component {
        id: profileComponent

        ProfilePage {
            auth: shell.auth
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset
            viewModel: shell.profileViewModel

            // Вход открывается поверх профиля; originTab = -1 означает
            // «вернуть на тот же экран», а не переключить вкладку.
            onLoginRequested: shell.authPageRequested(-1)
            onLogoutRequested: shell.auth.logout()
            onBackRequested: shell.goBack()
        }
    }
    Component {
        id: macroCalculatorComponent

        MacroCalculatorPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset
            viewModel: MacroVM

            onBackRequested: shell.goBack()
        }
    }
    Component {
        id: soloWorkoutsComponent
        SoloWorkoutHistoryPage {
            bottomInset: shell.pageBottomInset
            topInset: shell.topInset
            onBackRequested: shell.goBack()
            onWorkoutOpened: shell.pushPage(workoutComponent, {
                viewModel: SoloWorkoutVM,
                savedInDiary: false
            })
        }
    }
    Component {
        id: workoutComponent
        WorkoutPage {
            objectName: "workoutPage"
            topInset: shell.topInset
            bottomInset: shell.bottomInset
            onBackRequested: shell.goBack()
        }
    }
    Component {
        id: strengthComponent
        StrengthPage {
            topInset: shell.topInset
            bottomInset: shell.pageBottomInset
            programId: shell.programId
            onBackRequested: shell.goBack()
        }
    }
    Connections {
        target: typeof WorkoutVM !== "undefined" ? WorkoutVM : null
        function onSessionFinished(programId) {
            const userId = AppContext.currentUserId;
            if (shell.todayViewModel)
                shell.todayViewModel.reload(userId);
            if (shell.diaryViewModel)
                shell.diaryViewModel.reload(userId, programId);
            if (typeof StrengthVM !== "undefined")
                StrengthVM.reload(userId, programId);
        }
    }
    Connections {
        target: shell.todayViewModel
        function onChanged() {
            if (typeof WorkoutVM !== "undefined" && typeof AppContext !== "undefined")
                WorkoutVM.checkPending(AppContext.currentUserId);
        }
    }
    BottomTabBar {
        id: tabBar

        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        bottomInset: shell.bottomInset
        visible: !shell.workoutVisible

        onTabSelected: shell.showTab(index)
    }

    // Короткие сообщения о выполненных действиях и ошибках.
    Rectangle {
        id: toast

        anchors.bottom: tabBar.top
        anchors.bottomMargin: Spacing.sectionGap
        anchors.horizontalCenter: parent.horizontalCenter
        color: Theme.textPrimary
        height: toastLabel.implicitHeight + Spacing.itemGap * 2
        opacity: 0
        radius: Theme.radiusLg
        visible: opacity > 0
        width: Math.min(parent.width - Spacing.screenPadding * 2, toastLabel.implicitWidth + Spacing.screenPadding * 2)

        Behavior on opacity {
            NumberAnimation {
                duration: 180
            }
        }

        Label {
            id: toastLabel

            anchors.centerIn: parent
            color: Theme.background
            font: Typography.captionStrong
            horizontalAlignment: Text.AlignHCenter
            text: ""
            width: Math.min(implicitWidth, parent.width - Spacing.screenPadding * 2)
            wrapMode: Text.WordWrap
        }
        Timer {
            id: toastTimer

            interval: 2200

            onTriggered: toast.opacity = 0
        }
    }
    Connections {
        function onToastRequested(message) {
            toastLabel.text = message;
            toast.opacity = 0.94;
            toastTimer.restart();
        }

        target: Demo
    }
}
