#include "Platform_Chrome.h"

#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <qcoreapplication_platform.h>
#endif

#ifdef Q_OS_ANDROID
static void Set_System_Bars_Appearance(bool in_dark_mode)
{
	if (!QNativeInterface::QAndroidApplication::isActivityContext())
		return;

	const QJniObject activity = QNativeInterface::QAndroidApplication::context();
	if (!activity.isValid())
		return;

	const QJniObject window = activity.callObjectMethod("getWindow", "()Landroid/view/Window;");
	if (!window.isValid())
		return;

	const QJniObject decor = window.callObjectMethod("getDecorView", "()Landroid/view/View;");
	if (!decor.isValid() || !decor.callMethod<jboolean>("isAttachedToWindow"))
		return;

	const QJniObject controller = QJniObject::callStaticObjectMethod(
	    "androidx/core/view/WindowCompat", "getInsetsController",
	    "(Landroid/view/Window;Landroid/view/View;)Landroidx/core/view/WindowInsetsControllerCompat;", window.object(),
	    decor.object());
	if (!controller.isValid())
		return;

	const jboolean light_background = in_dark_mode ? JNI_FALSE : JNI_TRUE;
	controller.callMethod<void>("setAppearanceLightStatusBars", "(Z)V", light_background);
	controller.callMethod<void>("setAppearanceLightNavigationBars", "(Z)V", light_background);
}
#endif

//-------------------------------------------------------------------------------------------------------------
// APlatform_Chrome
//-------------------------------------------------------------------------------------------------------------
APlatform_Chrome::APlatform_Chrome(QObject *in_parent) : QObject(in_parent)
{
}
//-------------------------------------------------------------------------------------------------------------
void APlatform_Chrome::applyChrome(bool in_dark_mode)
{
#ifdef Q_OS_ANDROID
	QNativeInterface::QAndroidApplication::runOnAndroidMainThread([in_dark_mode]
	                                                              { Set_System_Bars_Appearance(in_dark_mode); });
#else
	Q_UNUSED(in_dark_mode)
#endif
}
//-------------------------------------------------------------------------------------------------------------
