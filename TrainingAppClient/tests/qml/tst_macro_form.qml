import QtQuick
import QtTest
import TrainingAppClient 1.0

TestCase {
    id: testCase
    name: "MacroForm"
    function cleanup() {
        model.hasWeight = true;
        model.profileAge = 0;
        model.goal = "";
        model.goalPercent = 0;
    }
    QtObject {
        id: model
        property bool hasWeight: true
        property real weightKg: 75
        property bool hasHeight: true
        property real heightCm: 170
        property bool hasBirthDate: true
        property string birthDate: "1995-06-10"
        property bool isFemale: true
        property int profileAge: 0
        property string goal: ""
        property real goalPercent: 0
        property string activityLevel: "light"
        function activityLevels() {
            return [];
        }
        property bool hasResult: false
        property string errorKey: ""
        property var submitted: []
        function load(user) {
            return true;
        }
        function calculate(user, weight, height, female, birth, activity, mode, percent, age) {
            submitted = [weight, height, female, birth, activity, mode, percent, age];
            return true;
        }
    }
    Component {
        id: form
        MacroCalculatorPage {
            viewModel: model
            width: 390
            height: 812
        }
    }
    function test_savedParametersPopulateForm() {
        const page = createTemporaryObject(form, testCase);
        verify(page !== null);
        compare(page.weightValue, 75);
        compare(page.heightValue, 170);
        compare(page.birthDate, "1995-06-10");
        compare(page.isFemaleSelected, true);
        compare(page.activityLevel, "light");
    }
    function test_calculationPreservesUserChangesWithoutSavedWeight() {
        model.hasWeight = false;
        const page = createTemporaryObject(form, testCase);
        page.weightValue = 82;
        page.heightValue = 182;
        page.isFemaleSelected = false;
        page.birthDate = "1990-01-01";
        page.activityLevel = "moderate";
        page.calculate();
        compare(model.submitted[0], 82);
        compare(model.submitted[1], 182);
        compare(model.submitted[2], false);
        compare(model.submitted[3], "1990-01-01");
        compare(model.submitted[4], "moderate");
        model.hasWeight = true;
    }
    function test_prefillsProfileAgeAndSavesEditableAdjustment() {
        model.profileAge = 30;
        model.goal = "fatLoss";
        model.goalPercent = 12.5;
        const page = createTemporaryObject(form, testCase);
        compare(page.ageValue, 30);
        compare(page.currentMode, "fatLoss");
        compare(page.currentPercent, 12.5);

        const stepper = findChild(page, "macroGoalPercent");
        stepper.edited(8.5);
        page.calculate();
        compare(model.submitted.slice(5), ["fatLoss", 8.5, 30]);

        page.modeIndex = 2;
        stepper.edited(6);
        page.calculate();
        compare(model.submitted.slice(5), ["muscle", 6, 30]);

        page.modeIndex = 0;
        page.calculate();
        compare(model.submitted.slice(5), ["maintain", 0, 30]);
    }
}
