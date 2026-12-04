#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QVariant>

class AsHttp_Client;
class AExercises_Repository;
class AApi_Error;
struct SExercises_Item;
struct SHttp_Response;

//-------------------------------------------------------------------------------------------------------------
// Публичный каталог. Список и карточка загружаются независимо.
//-------------------------------------------------------------------------------------------------------------
class Avm_Default_Programs : public QObject
{
	Q_OBJECT
	Q_PROPERTY(QVariantList programs READ programs NOTIFY catalogChanged)
	Q_PROPERTY(bool loading READ loading NOTIFY catalogChanged)
	Q_PROPERTY(bool loaded READ loaded NOTIFY catalogChanged)
	Q_PROPERTY(QString errorKey READ errorKey NOTIFY catalogChanged)
	Q_PROPERTY(QVariantMap detail READ detail NOTIFY detailChanged)
	Q_PROPERTY(bool detailLoading READ detailLoading NOTIFY detailChanged)
	Q_PROPERTY(QString detailErrorKey READ detailErrorKey NOTIFY detailChanged)
	Q_PROPERTY(QVariantMap exerciseImages READ exerciseImages NOTIFY exerciseImagesChanged)

public:
	explicit Avm_Default_Programs(AsHttp_Client *in_http, AExercises_Repository *in_exercises = 0,
	                              QObject *in_parent = 0);

	QVariantList programs() const;
	bool loading() const;
	bool loaded() const;
	QString errorKey() const;
	QVariantMap detail() const;
	bool detailLoading() const;
	QString detailErrorKey() const;
	QVariantMap exerciseImages() const;

	Q_INVOKABLE void load(const QString &in_goal, const QString &in_level, const QVariantList &in_days);
	Q_INVOKABLE void loadDetail(const QString &in_id);
	Q_INVOKABLE void loadWeekImages(int in_week);

signals:
	void catalogChanged();
	void detailChanged();
	void exerciseImagesChanged();

private:
	void Handle_Response(int in_id, const SHttp_Response &in_response);
	void Handle_Exercise(int in_request_id, const QString &in_id, const SExercises_Item &in_exercise,
	                     bool in_from_cache, const AApi_Error &in_error);
	void Load_Next_Images();

	AsHttp_Client *HTTP_Client;
	AExercises_Repository *Exercises;
	QHash<int, QString> Image_Requests;
	QHash<QString, QString> Week_Exercises;
	QStringList Images_To_Load;
	QSet<QString> Exercises_Without_Images;
	QVariantMap Exercise_Images;
	QVariantList Programs;
	QVariantMap Detail;
	QString Catalog_Error;
	QString Detail_Error;
	int Catalog_Request = 0;
	int Detail_Request = 0;
	bool Catalog_Loaded = false;
};
//-------------------------------------------------------------------------------------------------------------
