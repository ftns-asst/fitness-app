pragma Singleton
import QtQuick

// Единое отображение ключей API в локализованный текст. В фазе V реализация
// переедет в AApi_Error, а QML-контракт textFor(key) останется прежним.
QtObject {
    readonly property var errorTexts: ({
            email_taken: qsTr("Этот email уже используется"),
            email_not_found: qsTr("Проверьте email"),
            not_found: qsTr("Проверьте email"),
            incorrect_password: qsTr("Неверный пароль"),
            invalid_email: qsTr("Введите корректный email"),
            invalid_name: qsTr("Введите имя от 2 до 80 символов"),
            invalid_password: qsTr("Пароль содержит недопустимые символы"),
            password_too_short: qsTr("Пароль должен содержать не менее 8 символов"),
            password_too_long: qsTr("Пароль должен содержать не более 64 символов"),
            password_missing_letter: qsTr("Добавьте латинскую букву"),
            password_missing_digit: qsTr("Добавьте цифру"),
            password_missing_special: qsTr("Добавьте специальный символ"),
            validation_error: qsTr("Проверьте введённые данные"),
            invalid_token: qsTr("Сессия истекла. Войдите снова"),
            token_expired: qsTr("Сессия истекла. Войдите снова"),
            network_error: qsTr("Нет соединения с сервером"),
            network_unavailable: qsTr("Нет подключения к интернету"),
            invalid_profile: qsTr("Проверьте параметры профиля"),
            profile_load_failed: qsTr("Не удалось загрузить профиль"),
            profile_save_failed: qsTr("Не удалось сохранить профиль"),
            profile_not_found: qsTr("Профиль на сервере не найден"),
            local_save_failed: qsTr("Не удалось сохранить профиль на устройстве"),
            auth_required: qsTr("Войдите в аккаунт"),
            exercise_public_unconfirmed: qsTr("Публикация не подтверждена. Проверьте «Мои упражнения» перед повторной попыткой."),
            exercise_visibility_not_confirmed: qsTr("Сервер не подтвердил выбранную видимость. Проверьте настройки упражнения и сохраните изменения ещё раз."),
            timeout: qsTr("Сервер не ответил вовремя"),
            rate_limited: qsTr("Слишком много попыток. Повторите позже"),
            server_error: qsTr("Сервис временно недоступен"),
            recovery_code_invalid: qsTr("Неверный код восстановления"),
            recovery_code_expired: qsTr("Срок действия кода истёк"),
            reset_token_invalid: qsTr("Ссылка сброса недействительна. Запросите новый код"),
            reset_token_expired: qsTr("Время для смены пароля истекло. Запросите новый код"),
            // Программа: локальные ключи ViewModel программы, не ответы сервера.
            no_active_program: qsTr("Активной программы пока нет"),
            program_not_found: qsTr("Программа не найдена"),
            program_read_only: qsTr("Программа завершена — изменить её нельзя"),
            macro_calc_required: qsTr("Сначала рассчитайте КБЖУ"),
            // Упражнения: 403 на приватное чтение/правку чужого (спринт U6).
            forbidden_exercise: qsTr("Это упражнение доступно только его автору"),
            // Фото техники: файл не читается или недоступен (спринт U5/U6).
            photo_failed: qsTr("Не удалось загрузить фото"),
            undefined_error: fallbackText
        })
    readonly property string fallbackText: qsTr("Не удалось выполнить операцию")

    function textFor(key) {
        // Пустой ключ — «ошибки нет»: тихий ранний возврат, а не warning на
        // каждом вычислении биндинга.
        if (key === undefined || key === null || key === "") {
            return "";
        }

        const text = errorTexts[key];

        if (key === "undefined_error") {
            console.warn("ApiErrorText: undefined_error");
        }
        if (typeof text === "string") {
            return text;
        }

        console.warn("ApiErrorText: неизвестный ключ ошибки:", key);
        return fallbackText;
    }
}
