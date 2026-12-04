#include "Presentation/Default_Programs_VM.h"

#include "Data/Exercises/Exercises_Repository.h"
#include "Data/Network/Http_Client.h"

#include <QJsonArray>
#include <QUrlQuery>
#include <QUuid>

namespace
{
bool Has_Program_Identity(const QJsonObject &in_object)
{
	return !QUuid(in_object.value("id").toString()).isNull() && !in_object.value("name").toString().trimmed().isEmpty();
}
bool Normalize_Program_Detail(QJsonObject &in_out_object)
{
	const QJsonValue days = in_out_object.value("days");
	const QJsonValue workouts_value = days.isUndefined() ? in_out_object.value("workouts") : days;
	const int week_count = in_out_object.value("weeks_count").toInt();
	if (!Has_Program_Identity(in_out_object) || !workouts_value.isArray() || week_count < 1 || week_count > 52)
		return false;

	QJsonArray normalized_workouts;
	const QJsonArray workouts = workouts_value.toArray();
	for (const QJsonValue &value : workouts)
	{
		QJsonObject workout = value.toObject();
		const int week = workout.value("week_number").toInt();
		const QJsonValue deployed_template = workout.take("workout_template");
		const QJsonObject workout_template =
		    (deployed_template.isUndefined() ? workout.value("template") : deployed_template).toObject();
		if (week < 1 || week > week_count || !workout_template.value("exercises").isArray())
			return false;
		workout.insert("template", workout_template);
		normalized_workouts.append(workout);
	}
	in_out_object.remove("days");
	in_out_object.insert("workouts", normalized_workouts);
	return true;
}
} // namespace

//-------------------------------------------------------------------------------------------------------------
Avm_Default_Programs::Avm_Default_Programs(AsHttp_Client *in_http, AExercises_Repository *in_exercises,
                                           QObject *in_parent)
    : QObject(in_parent), HTTP_Client(in_http), Exercises(in_exercises)
{
	connect(HTTP_Client, &AsHttp_Client::requestFinished, this, &Avm_Default_Programs::Handle_Response);
	if (Exercises != 0)
		connect(Exercises, &AExercises_Repository::oneFinished, this, &Avm_Default_Programs::Handle_Exercise);
}
//-------------------------------------------------------------------------------------------------------------
QVariantList Avm_Default_Programs::programs() const
{
	return Programs;
}
//-------------------------------------------------------------------------------------------------------------
bool Avm_Default_Programs::loading() const
{
	return Catalog_Request > 0;
}
//-------------------------------------------------------------------------------------------------------------
bool Avm_Default_Programs::loaded() const
{
	return Catalog_Loaded;
}
//-------------------------------------------------------------------------------------------------------------
QString Avm_Default_Programs::errorKey() const
{
	return Catalog_Error;
}
//-------------------------------------------------------------------------------------------------------------
QVariantMap Avm_Default_Programs::detail() const
{
	return Detail;
}
//-------------------------------------------------------------------------------------------------------------
bool Avm_Default_Programs::detailLoading() const
{
	return Detail_Request > 0;
}
//-------------------------------------------------------------------------------------------------------------
QString Avm_Default_Programs::detailErrorKey() const
{
	return Detail_Error;
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Default_Programs::load(const QString &in_goal, const QString &in_level, const QVariantList &in_days)
{
	QUrlQuery query;
	if (!in_goal.isEmpty())
		query.addQueryItem("goal", in_goal);
	if (!in_level.isEmpty())
		query.addQueryItem("level", in_level);
	for (const QVariant &day : in_days)
		query.addQueryItem("day_of_week", QString::number(day.toInt()));

	QUrl url("/default-programs");
	if (!query.isEmpty())
		url.setQuery(query);
	Catalog_Request = HTTP_Client->Get(url.toString(QUrl::FullyEncoded));
	Programs.clear();
	Catalog_Loaded = false;
	Catalog_Error = Catalog_Request > 0 ? QString() : QString("undefined_error");
	emit catalogChanged();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Default_Programs::loadDetail(const QString &in_id)
{
	const QUuid id(in_id);
	Detail_Request = id.isNull() ? 0 : HTTP_Client->Get("/default-programs/" + id.toString(QUuid::WithoutBraces));
	Detail.clear();
	Exercises_Without_Images.clear();
	loadWeekImages(0);
	Detail_Error = Detail_Request > 0 ? QString() : QString("undefined_error");
	emit detailChanged();
}
//-------------------------------------------------------------------------------------------------------------
QVariantMap Avm_Default_Programs::exerciseImages() const
{
	return Exercise_Images;
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Default_Programs::loadWeekImages(int in_week)
{
	Week_Exercises.clear();
	Images_To_Load.clear();
	Exercise_Images.clear();
	if (Exercises != 0 && in_week > 0)
	{
		const QVariantList workouts = Detail.value("workouts").toList();
		for (const QVariant &value : workouts)
		{
			const QVariantMap workout = value.toMap();
			if (workout.value("week_number").toInt() != in_week)
				continue;
			const QVariantList prescriptions = workout.value("template").toMap().value("exercises").toList();
			for (const QVariant &row : prescriptions)
			{
				const QVariantMap exercise = row.toMap();
				const QString id = exercise.value("exercise_id").toString().trimmed();
				if (id.isEmpty() || Week_Exercises.contains(id))
					continue;
				Week_Exercises.insert(id, exercise.value("exercise_name").toString());
				QString photo;
				Exercises->Photo_File(id, photo);
				const SExercise_Media media = Exercises->Media_For(id);
				if (!photo.isEmpty())
					Exercise_Images.insert(id, QUrl::fromLocalFile(photo).toString());
				else if (media.Type == "image")
					Exercise_Images.insert(id, media.Presentation_Url());
				else if (media.Type != "video" && !Image_Requests.values().contains(id) &&
				         !Exercises_Without_Images.contains(id))
					Images_To_Load.append(id);
			}
		}
	}
	emit exerciseImagesChanged();
	Load_Next_Images();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Default_Programs::Load_Next_Images()
{
	constexpr int max_pending_images = 3;
	while (Image_Requests.size() < max_pending_images && !Images_To_Load.isEmpty())
	{
		const QString id = Images_To_Load.takeFirst();
		const int request_id = Exercises->Load_One(id, Week_Exercises.value(id));
		if (request_id > 0)
			Image_Requests.insert(request_id, id);
	}
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Default_Programs::Handle_Exercise(int in_request_id, const QString &in_id, const SExercises_Item &in_exercise,
                                           bool in_from_cache, const AApi_Error &in_error)
{
	if (Image_Requests.take(in_request_id).isEmpty())
		return;
	if (Week_Exercises.contains(in_id) && !in_error.Is_Error() && in_exercise.ID == in_id)
	{
		const SExercise_Media media = Exercises->Media_For(in_id);
		if (media.Type == "image")
		{
			Exercise_Images.insert(in_id, media.Presentation_Url());
			emit exerciseImagesChanged();
		}
		else if (!in_from_cache)
			Exercises_Without_Images.insert(in_id);
	}
	Load_Next_Images();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Default_Programs::Handle_Response(int in_id, const SHttp_Response &in_response)
{
	if (in_id == Catalog_Request)
	{
		Catalog_Request = 0;
		if (!in_response.Success)
			Catalog_Error = in_response.Error.Key();
		else if (!in_response.JSON.isArray())
			Catalog_Error = "undefined_error";
		else
		{
			const QJsonArray rows = in_response.JSON.array();
			for (const QJsonValue &row : rows)
			{
				if (!Has_Program_Identity(row.toObject()))
				{
					Catalog_Error = "undefined_error";
					break;
				}
			}
			if (Catalog_Error.isEmpty())
			{
				Programs = rows.toVariantList();
				Catalog_Loaded = true;
			}
		}
		emit catalogChanged();
	}
	else if (in_id == Detail_Request)
	{
		Detail_Request = 0;
		QJsonObject object = in_response.JSON.object();
		if (!in_response.Success)
			Detail_Error = in_response.Error.Key();
		else if (!Normalize_Program_Detail(object))
			Detail_Error = "undefined_error";
		else
			Detail = object.toVariantMap();
		emit detailChanged();
	}
}
//-------------------------------------------------------------------------------------------------------------
