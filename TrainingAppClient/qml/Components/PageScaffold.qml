import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TrainingAppClient

// Каркас экрана: фон, заголовок с подписью и прокручиваемая область контента.
// Дети страницы попадают в колонку контента; anchors внутри детей не использовать.
//
// Колонка контента — обычная Column, поэтому `Layout.fillWidth` у её детей
// не действует: ширину ребёнка задаёт сам ребёнок. Поэтому ряды карточек ниже
// объявляют `width: parent.width` явно, иначе схлопывались бы до
// `MetricCard.implicitWidth` и стояли узким блоком у левого края.
Rectangle {
    id: scaffold

    property real bottomInset: 0
    property string caption: ""
    property bool showHeader: true
    // Крупная шапка и переход акцента в поверхность: главный экран по макету 13.
    property bool largeTitle: false
    property bool heroBackground: false
    // Профиль больше не вкладка: его точка входа — круглая кнопка в шапке
    // корневых экранов. Инициалы показываются, когда пользователь вошёл;
    // у гостя остаётся нейтральная иконка, и «Войти» ждёт внутри профиля.
    property string profileInitials: ""
    property bool profileActionVisible: false

    signal profileActionRequested
    property bool pageActive: visible
    default property alias content: bodyColumn.data
    // Содержимое закреплённой нижней панели: страница задаёт его как
    // `footer: RowLayout { … }`, а каркас держит панель на экране при любой
    // длине контента. Свойство не по умолчанию: по умолчанию остаётся контент,
    // иначе ни одна существующая страница не собралась бы.
    property alias footer: footerRow.data
    // Прокручиваемая область экрана. Открыта наружу, чтобы жест по «пустой»
    // области вокруг контента на широком экране тоже листал страницу
    // (`qml/Components/DragToScroll.qml`).
    property Component scrollViewComponent: null
    property bool overlayScrollHeader: false
    property Component scrollHero: null
    property bool heroExtendsToTop: false
    property real heroOverlap: 0
    readonly property bool heroCollapsed: heroOverlap > 0 && heroLoader.height > 0 && heroScrollOffset >= heroLoader.height - 1
    readonly property real heroScrollOffset: Math.max(0, flick.contentY - flick.originY + flick.topMargin)
    property Component collapsedHeroContent: null
    property Component scrollHeader: null
    readonly property var pageFlickable: scrollViewLoader.item !== null ? scrollViewLoader.item : flick
    property alias spacing: bodyColumn.spacing
    property string title: ""
    property real topInset: 0

    // Закреплённая нижняя панель. Её содержимое живёт вне прокручиваемой
    // колонки и всегда на экране: кнопка завершения не должна требовать
    // прокрутки до самого низа — на длинном экране настройки дня это лишний
    // жест перед самым важным действием.
    readonly property real footerHeight: footer.visible ? footer.implicitHeight : 0

    // Инструмент ревью прокручивает фактический список, включая GridView.
    Component.onCompleted: {
        const index = Qt.application.arguments.indexOf("--scroll");
        if (index < 0 || index + 1 >= Qt.application.arguments.length)
            return;
        const offset = Number(Qt.application.arguments[index + 1]);
        if (!Number.isFinite(offset))
            return;
        Qt.callLater(function () {
            const target = scaffold.pageFlickable;
            if (!target)
                return;
            const start = target.originY - target.topMargin;
            const end = Math.max(start, target.originY + target.contentHeight + target.bottomMargin - target.height);
            target.contentY = Math.max(start, Math.min(end, offset));
        });
    }

    // — Физика флика —
    //
    // Токены Theme, без масштабирований: скорости Flickable уже логические
    // пиксели, и умножение на плотность экрана увеличивало путь выбега во
    // столько же раз (см. Theme §Физика прокрутки и tst_scroll_physics.qml).
    // — Эластичный overscroll (Android-стиль) —
    //
    // На touch-платформах границы позволяют дотянуть контент за край с плавным
    // пружинным возвратом (DragAndOvershootBounds): прокрутка у конца списка не
    // обрывается на границе, а докатывается и мягко возвращается. Поверх этого
    // контент «растягивается» (Material 3 «stretch», Android 12): по вертикали
    // он вытягивается пропорционально перерасходу (`verticalOvershoot`), по
    // горизонтали чуть сжимается; точка закрепления — край, противоположный
    // overscroll, поэтому ближний к пальцу край видно тянущимся. На десктопе
    // колесо за границу не тянет — там остаётся StopAtBounds.
    readonly property bool elasticScroll: Theme.touchPlatform
    // Перерасход за границу в долях высоты области, 0…1.
    readonly property real overscrollRatio: elasticScroll ? Math.min(1, Math.abs(flick.verticalOvershoot) / Math.max(1, flick.height)) : 0
    // Сила растяжения: при перерасходе на высоту всей области контент вытянут
    // до 10% по вертикали и сжат до 3% по горизонтали — заметно, но не карикатурно.
    readonly property real stretchRatio: overscrollRatio * 0.1

    color: Theme.background

    // — Переход акцента в поверхность (макет 13) —
    // Рисуется первым ребёнком, поэтому лежит под шапкой и контентом: карточки
    // и текст остаются на своём месте, а верх экрана получает цвет программы.
    Rectangle {
        objectName: "heroBackgroundGradient"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: Math.min(parent.height * 0.66, 470)
        visible: scaffold.heroBackground

        gradient: Gradient {
            GradientStop {
                color: Theme.heroGradientTop
                position: 0.0
            }
            GradientStop {
                color: Theme.heroGradientMid
                position: 0.3
            }
            GradientStop {
                color: Theme.heroGradientSoft
                position: 0.64
            }
            GradientStop {
                color: Theme.background
                position: 1.0
            }
        }
    }

    RowLayout {
        id: header

        anchors.left: parent.left
        anchors.leftMargin: Spacing.screenPadding
        anchors.right: parent.right
        anchors.rightMargin: Spacing.screenPadding
        anchors.top: parent.top
        anchors.topMargin: scaffold.topInset + (header.visible ? Spacing.screenPadding : 0)
        spacing: Spacing.itemGap
        // Пустая шапка (страница сама рисует заголовок) не занимает места —
        // кроме случая, когда в ней есть кнопка профиля.
        visible: scaffold.showHeader && (scaffold.title.length > 0 || scaffold.caption.length > 0 || scaffold.profileActionVisible)

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 4

            Label {
                Layout.fillWidth: true
                color: Theme.textPrimary
                font: scaffold.largeTitle ? Typography.largeTitle : Typography.screenTitle
                text: scaffold.title
                visible: text.length > 0
                wrapMode: Text.WordWrap
            }
            Label {
                Layout.fillWidth: true
                color: Theme.textSecondary
                font: Typography.caption
                text: scaffold.caption
                visible: text.length > 0
                wrapMode: Text.WordWrap
            }
        }

        // Кнопка профиля: 44 dp область касания вокруг круга 34 dp, как требует
        // минимальный размер цели на тач-платформах.
        Item {
            Layout.alignment: Qt.AlignTop
            Layout.preferredHeight: Theme.touchMin
            Layout.preferredWidth: Theme.touchMin
            visible: scaffold.profileActionVisible

            Accessible.name: qsTr("Профиль")
            Accessible.role: Accessible.Button

            Rectangle {
                anchors.centerIn: parent
                color: Theme.accentTint
                height: 34
                radius: height / 2
                width: 34
            }
            Label {
                anchors.centerIn: parent
                color: Theme.accent
                font: Typography.captionStrong
                text: scaffold.profileInitials
                visible: text.length > 0
            }
            AppIcon {
                anchors.centerIn: parent
                iconColor: Theme.accent
                name: "profile"
                visible: scaffold.profileInitials.length === 0
            }
            MouseArea {
                anchors.fill: parent
                onClicked: scaffold.profileActionRequested()
            }
        }
    }
    // Панель действий: закреплена снизу и отделена от контента тонкой линией.
    // Содержимое задаёт страница через `page.footer`, поэтому порядок и вид
    // кнопок остаются её делом, а закрепление — делом каркаса.
    Item {
        id: footer

        anchors.bottom: parent.bottom
        anchors.bottomMargin: scaffold.bottomInset
        anchors.left: parent.left
        anchors.right: parent.right
        // Отступы колонки повторяют Flickable, иначе панель была бы шире
        // области контента и кнопки не совпадали бы с карточками.
        anchors.leftMargin: Spacing.screenPadding
        anchors.rightMargin: Spacing.screenPadding
        visible: footerRow.children.length > 0
        // Пустая панель не должна занимать место, иначе подвал сместил бы контент
        // на невидимый отступ.
        implicitHeight: visible ? footerRow.implicitHeight + Spacing.itemGap * 2 : 0

        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            color: Theme.background

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                color: Theme.borderSubtle
                height: 1
            }
        }

        RowLayout {
            id: footerRow

            anchors.bottom: parent.bottom
            anchors.bottomMargin: Spacing.itemGap
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Spacing.itemGap
        }
    }
    Loader {
        id: scrollHeaderLoader
        anchors.left: flick.left
        anchors.right: flick.right
        anchors.top: header.visible ? header.bottom : scaffold.top
        anchors.topMargin: header.visible ? Spacing.sectionGap : scaffold.heroExtendsToTop ? 0 : scaffold.topInset
        active: scaffold.scrollHeader !== null
        sourceComponent: scaffold.scrollHeader
        height: item ? item.implicitHeight : 0
        z: scaffold.overlayScrollHeader ? 1 : 0
    }
    Loader {
        id: scrollViewLoader
        anchors.fill: flick
        active: scaffold.scrollViewComponent !== null
        sourceComponent: scaffold.scrollViewComponent
    }
    Flickable {
        id: flick
        visible: scaffold.scrollViewComponent === null

        ScrollIndicator.vertical: Theme.touchPlatform ? touchIndicator : null
        anchors.bottom: parent.bottom
        // Панель действий перекрывает низ области прокрутки, поэтому под неё
        // резервируется высота: без резерва последняя карточка дня оказывалась
        // под кнопками и не доезжала до конца.
        anchors.bottomMargin: scaffold.bottomInset + scaffold.footerHeight
        anchors.left: parent.left
        // Контент отстоит от краёв экрана, как карточки в референсе (§3.3).
        anchors.leftMargin: scaffold.scrollHero ? 0 : Spacing.screenPadding
        anchors.right: parent.right
        anchors.rightMargin: scaffold.scrollHero ? 0 : Spacing.screenPadding
        anchors.top: scaffold.overlayScrollHeader ? scrollHeaderLoader.top : scrollHeaderLoader.bottom
        bottomMargin: Spacing.sectionGap
        boundsBehavior: scaffold.elasticScroll ? Flickable.DragAndOvershootBounds : Flickable.StopAtBounds
        clip: true
        contentHeight: Math.max(bodyColumn.y + bodyColumn.implicitHeight, scaffold.heroOverlap > 0 ? heroLoader.height + height : 0)
        contentWidth: width
        // Страница скроллится только по вертикали: диагональный жест не
        // стартует горизонтальный флик: у горизонтальных рядов свой Flickable.
        flickableDirection: Flickable.VerticalFlick
        flickDeceleration: Theme.flickDeceleration
        maximumFlickVelocity: Theme.flickMaxVelocity
        // Целочисленные позиции контента: при дробных координатах GPU на
        // каждом кадре скролла сэмплирует текст и карточки по нецелым
        // позициям — на мобильном GPU это просаживает кадр (120 → ~86 fps).
        // Ступенчатость на 120 Гц не видна, а кадр дешевле.
        pixelAligned: true
        topMargin: scaffold.heroExtendsToTop ? 0 : Spacing.safeGap

        // Десктоп: привычный скроллбар. Touch: только транзиентный индикатор
        // (у ScrollIndicator нет policy, поэтому на десктопе он не подключается).
        ScrollBar.vertical: ScrollBar {
            policy: Theme.touchPlatform ? ScrollBar.AlwaysOff : ScrollBar.AsNeeded
        }

        ScrollIndicator {
            id: touchIndicator
        }
        Loader {
            id: heroLoader

            active: scaffold.scrollHero !== null
            sourceComponent: scaffold.scrollHero
            width: flick.width
        }
        Rectangle {
            y: bodyColumn.y - Spacing.itemGap
            width: flick.width
            height: flick.contentHeight - y
            color: Theme.background
            topLeftRadius: Theme.radiusLg
            topRightRadius: Theme.radiusLg
            visible: scaffold.heroOverlap > 0 && bodyColumn.height > 0
        }
        Column {
            id: bodyColumn

            // Растяжение при overscroll (см. scaffold.elasticScroll). Scale, а не
            // `scale`: якорь зависит от стороны overscroll — закрепляется дальний
            // от пальца край, как в Android StretchEffect. Трансформация чисто
            // визуальная: layout и contentHeight она не трогает, привязки
            // не зацикливаются, а clip Flickable не даёт растянутому контенту
            // вылезти за пределы области.
            transform: Scale {
                origin.x: bodyColumn.width / 2
                origin.y: flick.verticalOvershoot > 0 ? 0 : bodyColumn.height
                xScale: 1 - scaffold.stretchRatio * 0.3
                yScale: 1 + scaffold.stretchRatio
            }

            // Layout.* у детей этой колонки не работает: Column — не layout, и
            // привязки `Layout.fillWidth` игнорируются. Поэтому ширину ребёнка
            // задаёт сам ребёнок (`width: parent.width`), а вложенные
            // ColumnLayout/RowLayout внутри — своими Layout-свойствами.
            spacing: Spacing.sectionGap
            x: heroLoader.active ? Spacing.screenPadding : 0
            y: heroLoader.height > 0 ? heroLoader.height + (scaffold.heroOverlap > 0 ? -scaffold.heroOverlap : Spacing.sectionGap) : 0
            width: flick.width - 2 * x
        }
    }
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: scaffold.topInset
        color: Theme.background
        opacity: Math.min(1, scaffold.heroScrollOffset / Math.max(1, heroLoader.height))
        visible: scaffold.heroExtendsToTop && height > 0 && opacity > 0
    }
    // Компактная шапка лежит над Flickable, чтобы её появление не меняло
    // позицию формы и границы прокрутки посреди жеста.
    Rectangle {
        id: compactHero

        readonly property real fadeDistance: Math.max(1, Math.min(2 * Spacing.itemGap, heroLoader.height))
        readonly property real revealOffset: heroLoader.height - height - scaffold.heroOverlap - fadeDistance

        anchors.left: flick.left
        anchors.right: flick.right
        anchors.top: flick.top
        color: scaffold.color
        enabled: opacity >= 1
        height: (toolbar.item ? toolbar.item.implicitHeight : 0) + toolbar.anchors.topMargin + Spacing.safeGap
        opacity: Math.max(0, Math.min(1, (scaffold.heroScrollOffset - Math.max(0, revealOffset)) / fadeDistance))
        visible: flick.visible && toolbar.active && heroLoader.height > 0 && opacity > 0

        Loader {
            id: toolbar

            active: scaffold.heroOverlap > 0 && scaffold.collapsedHeroContent !== null
            anchors.left: parent.left
            anchors.leftMargin: Spacing.screenPadding
            anchors.right: parent.right
            anchors.rightMargin: Spacing.screenPadding
            anchors.top: parent.top
            anchors.topMargin: (scaffold.heroExtendsToTop ? scaffold.topInset : 0) + Spacing.safeGap
            sourceComponent: scaffold.collapsedHeroContent
        }
    }
}
