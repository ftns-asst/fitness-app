pragma Singleton
import QtQuick
import TrainingAppClient

QtObject {
    id: texts
    readonly property var unitLabels: ({
            g: qsTr("г"),
            gPerKg: qsTr("г/кг"),
            kg: qsTr("кг"),
            kcal: qsTr("ккал"),
            ml: qsTr("мл"),
            hours: qsTr("ч"),
            rpe: "RPE"
        })
    // Неизвестные единицы сохраняют политику конкретного экрана.
    function unitLabel(unit, fallback) {
        return texts.unitLabels[unit] !== undefined ? texts.unitLabels[unit] : fallback;
    }
    function categoryTitle(category) {
        const titles = {
            nutrition: qsTr("Питание"),
            lifestyle: qsTr("Активность"),
            recovery: qsTr("Восстановление"),
            training: qsTr("Тренировки"),
            technique: qsTr("Техника"),
            other: qsTr("Другое")
        };
        return titles[category] || qsTr("Другое");
    }
    function categoryColor(category) {
        const colors = {
            nutrition: Theme.accent,
            lifestyle: Theme.positive,
            recovery: Theme.warning,
            training: Theme.negative
        };
        return colors[category] || Theme.textMuted;
    }
    function goalText(rule) {
        if (rule.isAdvice)
            return rule.displayText || "";

        const low = rule.goalMin;
        const high = rule.goalMax;
        const exact = rule.targetValue;
        const unit = unitLabel(rule.targetUnit, "");
        const locale = Qt.locale("ru_RU");
        const format = value => value.toLocaleString(locale, "f", 2).replace(/,?0+$/, "");
        let label = "";
        if (typeof low === "number" && typeof high === "number")
            label = low === high ? format(low) : qsTr("%1–%2").arg(format(low)).arg(format(high));
        else if (typeof low === "number")
            label = qsTr("≥ %1").arg(format(low));
        else if (typeof high === "number")
            label = qsTr("≤ %1").arg(format(high));
        else if (typeof exact === "number")
            label = format(exact);

        return label && unit ? label + "\u00a0" + unit : label;
    }
}
