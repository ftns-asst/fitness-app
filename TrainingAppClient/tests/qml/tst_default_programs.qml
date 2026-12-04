import QtQuick
import QtTest
import TrainingAppClient

TestCase {
    id: testCase

    name: "DefaultPrograms"
    width: 360
    height: 640
    visible: true
    when: windowShown

    function test_catalogOpensSelectedProgram() {
        const backend = createTemporaryObject(backendComponent, testCase);
        const catalog = createTemporaryObject(catalogComponent, testCase, {
            viewModel: backend
        });
        compare(backend.listRequests, 0);
        catalog.active = true;
        compare(backend.listRequests, 1);
        let selectedId = "";
        catalog.programRequested.connect(programId => selectedId = programId);
        const button = findChild(catalog, "defaultProgramOpen");
        verify(button !== null);
        button.openRequested(button.programId);
        compare(selectedId, "example");
        catalog.active = false;
        catalog.active = true;
        compare(backend.listRequests, 1);
    }

    function test_detailLoadsAndShowsProgram() {
        const backend = createTemporaryObject(backendComponent, testCase);
        const detail = createTemporaryObject(detailComponent, testCase, {
            templateId: "example",
            viewModel: backend
        });
        compare(backend.requestedId, "example");
        compare(findChild(detail, "defaultProgramTitle").text, "Upper");
    }

    function test_detailSeparatesPreviewAndScheduleSetup() {
        const backend = createTemporaryObject(backendComponent, testCase);
        const server = createTemporaryObject(createServerComponent, testCase);
        const detail = createTemporaryObject(detailComponent, testCase, {
            templateId: "example",
            viewModel: backend,
            server: server
        });
        tryVerify(() => !!findChild(detail, "defaultProgramWeek2"));
        const picker = findChild(detail, "defaultProgramWeek2");
        const lighter = findChild(findChild(detail, "defaultProgramWeek1"), "weekLoadIndicator");
        const stronger = findChild(picker, "weekLoadIndicator");
        compare(detail.weekMap, [1, 2, 0, 0]);
        compare(lighter.color.toString(), Theme.mixIntoSurface(Theme.accent, 0.62).toString());
        compare(stronger.color.toString(), Theme.accent.toString());
        const usePlan = findChild(detail, "useDefaultProgram");
        const editDays = findChild(detail, "editDefaultProgramDays");
        const applyDays = findChild(detail, "applyDefaultProgramDays");
        verify(picker.visible && usePlan.visible);
        verify(!applyDays.visible);
        compare(detail.workouts[0].template.name, "Upper A");
        picker.clicked();
        compare(detail.workouts[0].template.name, "Upper B");
        compare(stronger.color.toString(), Theme.accent.toString());
        const exercise = findChild(detail, "defaultPlanExercise_press");
        verify(exercise.visible);
        let exerciseId = "";
        let exerciseName = "";
        detail.exerciseRequested.connect((id, name) => {
            exerciseId = id;
            exerciseName = name;
        });
        exercise.clicked();
        compare(exerciseId, "press");
        compare(exerciseName, "Press");

        editDays.clicked();
        tryVerify(() => applyDays.visible);
        findChild(detail, "defaultProgramDays").daysSelected([5]);
        verify(!applyDays.enabled);
        findChild(detail, "defaultProgramDays").daysSelected([5, 2]);
        applyDays.clicked();
        tryVerify(() => !applyDays.visible);
        compare(server.requestedId, "");
        let created = "";
        detail.draftCreated.connect(id => created = id);
        usePlan.clicked();
        compare(server.requestedId, "example");
        compare(server.requestedDays, [2, 5]);
        verify(!usePlan.enabled);
        server.errorKey = "days_count_mismatch";
        server.busy = false;
        server.changed();
        verify(!usePlan.enabled);
        const refresh = findChild(detail, "refreshDefaultProgram");
        verify(refresh.visible);
        refresh.clicked();
        verify(usePlan.enabled);
        server.errorKey = "";
        usePlan.clicked();
        server.busy = false;
        server.draftCreated("my-draft");
        compare(created, "my-draft");
        compare(detail.week, 2);
    }

    function test_detailOffersCreationOnTheFirstScreen() {
        const backend = createTemporaryObject(backendComponent, testCase);
        const server = createTemporaryObject(createServerComponent, testCase, {
            authenticated: false
        });
        const detail = createTemporaryObject(detailComponent, testCase, {
            templateId: "example",
            viewModel: backend,
            server: server,
            topInset: 24,
            bottomInset: 80
        });
        const action = findChild(detail, "useDefaultProgram");
        tryVerify(() => action.visible && action.enabled && action.height >= Theme.touchMin);
        verify(waitForRendering(detail));
        const box = action.mapToItem(detail, 0, 0, action.width, action.height);
        verify(box.y >= detail.topInset && box.y + box.height < detail.height - detail.bottomInset);
        let login = false;
        detail.loginRequested.connect(() => login = true);
        mouseClick(action, action.width / 2, action.height / 2);
        tryVerify(() => login);
        compare(server.requestedId, "");
        compare(detail.scheduledDays, [1, 4]);

        server.authenticated = true;
        mouseClick(action, action.width / 2, action.height / 2);
        compare(server.requestedId, "example");
        compare(server.requestedDays, [1, 4]);
        verify(!action.enabled);
    }

    Component {
        id: createServerComponent

        QtObject {
            property bool authenticated: true
            property bool busy: false
            property string errorKey: ""
            property string requestedId: ""
            property var requestedDays: []
            signal changed
            signal draftCreated(string programId)

            function createDraft(id, days) {
                requestedId = id;
                requestedDays = days;
                busy = true;
                changed();
            }
        }
    }

    function test_receivedUserProgramsShareMyProgramsList() {
        const page = createTemporaryObject(programsComponent, testCase, {
            serverPrograms: createTemporaryObject(serverProgramsComponent, testCase)
        });
        const row = findChild(page, "receivedProgramRow");
        verify(row !== null && row.visible);
        compare(page.programCount, 1);
        verify(findChild(page, "catalogProgramsLink") === null);
        let opened = "";
        page.remoteProgramRequested.connect(id => opened = id);
        row.openRequested(row.programId);
        compare(opened, "saved-example");
        page.segment = 1;
        verify(!row.visible);
    }

    function test_newProgramOffersPersonalAndReadyPlans() {
        const page = createTemporaryObject(programsComponent, testCase, {
            catalog: createTemporaryObject(personalCatalogComponent, testCase)
        });
        const create = findChild(page, "programsCreateButton");
        verify(create !== null && create.visible);
        create.clicked();
        const personal = findChild(page, "createProgramFromPersonalPlan");
        verify(personal !== null);
        personal.clicked();
        verify(page.choosingSource);
        let copied = "";
        page.copyRequested.connect(id => copied = id);
        const row = findChild(page, "personalProgramRow");
        verify(row !== null);
        row.openRequested(row.programId);
        compare(copied, "my-training");
        verify(!page.choosingSource);

        create.clicked();
        const ready = findChild(page, "createProgramFromTemplate");
        verify(ready !== null);
        ready.clicked();
        compare(page.segment, 1);
    }

    Component {
        id: personalCatalogComponent

        QtObject {
            property bool hasPrograms: true
            property string errorKey: ""
            property ListModel active_list: ListModel {
                Component.onCompleted: append({
                    id: "my-training",
                    title: "Личный план",
                    goal: "fitness",
                    state: "active",
                    weeksTotal: 4
                })
            }
            property ListModel draft_list: ListModel {}
            property ListModel finished_list: ListModel {}

            function reload(userId) {
            }
        }
    }

    Component {
        id: serverProgramsComponent

        QtObject {
            property bool authenticated: true
            property var unlinkedPrograms: [
                {
                    id: "saved-example",
                    name: "Мой план",
                    state: "draft"
                }
            ]

            signal accountChanged

            function loadDrafts() {
            }
        }
    }

    Component {
        id: programsComponent

        ProgramsPage {
            width: 360
            height: 640
        }
    }

    Component {
        id: catalogComponent

        DefaultProgramsCatalog {
            width: 360
        }
    }
    Component {
        id: detailComponent

        DefaultProgramDetailPage {
            width: 360
            height: 640
        }
    }
    Component {
        id: backendComponent

        QtObject {
            property int listRequests: 0
            property string requestedId: ""
            property bool loading: false
            property bool loaded: listRequests > 0
            property string errorKey: ""
            property bool detailLoading: false
            property string detailErrorKey: ""
            property var programs: listRequests > 0 ? [
                {
                    id: "example",
                    name: "Upper",
                    days_per_week: 2,
                    weeks_count: 4
                }
            ] : []
            property var detail: requestedId === "example" ? {
                id: "example",
                name: "Upper",
                days_per_week: 2,
                weeks_count: 4,
                workouts: [
                    {
                        week_number: 1,
                        order_index: 0,
                        template: {
                            name: "Upper A",
                            exercises: []
                        }
                    },
                    {
                        week_number: 2,
                        order_index: 0,
                        template: {
                            name: "Upper B",
                            exercises: [
                                {
                                    exercise_id: "press",
                                    exercise_name: "Press",
                                    sets: 3,
                                    target_reps: 10
                                }
                            ]
                        }
                    },
                    {
                        week_number: 2,
                        order_index: 1,
                        template: {
                            name: "Lower B",
                            exercises: []
                        }
                    }
                ]
            } : ({})

            function load(goal, level, days) {
                listRequests++;
            }

            function loadDetail(id) {
                requestedId = id;
            }
        }
    }
}
