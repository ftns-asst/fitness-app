#include "Presentation/Server_Programs_VM.h"

#include "Data/Auth/Auth_Session.h"
#include "Data/Exercises/Exercises_Repository.h"
#include "Data/Network/Network_Monitor.h"
#include "Data/Program/Program_Repository.h"

#include <QJsonArray>
#include <QNetworkReply>
#include <QSet>
#include <QUuid>
#include <utility>

namespace
{
QString Wire_ID(const QString &in_id)
{
	const QUuid id(in_id);
	return id.isNull() ? QString() : id.toString(QUuid::WithoutBraces);
}

bool Has_Valid_Requirements(const QJsonObject &in_program)
{
	const QJsonValue requirements = in_program.value("required_measurements");
	return requirements.isArray() || ((requirements.isUndefined() || requirements.isNull()) &&
	                                  in_program.value("state").toString() != "needs_measurement");
}

QVariantList Day_Exercises(const QVariantMap &in_program, int in_week, int in_day)
{
	for (const QVariant &week_value : in_program.value("weeks").toList())
	{
		const QVariantMap week = week_value.toMap();
		if (week.value("week_number").toInt() != in_week)
			continue;
		for (const QVariant &day_value : week.value("days").toList())
		{
			const QVariantMap day = day_value.toMap();
			if (day.value("day_of_week").toInt() == in_day)
				return day.value("exercises").toList();
		}
	}
	return {};
}

QString Build_Structure(const Program_Model::SProgram &in_program,
                        const QVector<Program_Model::SDay_Exercise> &in_exercises,
                        const QVector<Program_Model::SWeek_Slot> &in_slots, QJsonObject &out_structure)
{
	using namespace Program_Model;
	const int weeks_count = in_program.Term.Weeks_Total + in_program.Term.Extended_Weeks;
	if (in_program.Schedule_Kind != ESchedule_Kind::Weekday || in_program.Term.Mode != ETerm_Mode::FixedWeeks ||
	    weeks_count < 1 || weeks_count > 52 || in_program.Title.size() > 255)
		return "program_unsupported_schedule";

	QHash<QString, QJsonArray> exercises_by_day;
	for (const SWeek_Slot &slot : in_slots)
	{
		if (slot.Kind != ESlot_Kind::Rest && !slot.Program_Day_Id.isEmpty())
			exercises_by_day.insert(slot.Program_Day_Id, {});
	}
	for (const SDay_Exercise &local : in_exercises)
	{
		auto day = exercises_by_day.find(local.Program_Day_Id);
		if (day == exercises_by_day.end())
			continue;

		const QString id = Wire_ID(local.Exercise_Id);
		if (id.isEmpty())
			return "exercise_not_available";

		QJsonObject exercise{{"exercise_id", id},
		                     {"sets", local.Sets},
		                     {"target_reps", qMax(1, local.Reps_Min)},
		                     {"rest_seconds", local.Rest_Seconds}};
		if (local.Weight_Mode == EWeight_Mode::Fixed && local.Has_Target_Weight_Kg)
			exercise.insert("target_weight_kg", local.Target_Weight_Kg);
		if (local.Weight_Mode == EWeight_Mode::PercentOf1RM && local.Has_Percent_Of_1rm)
			exercise.insert("target_percent_1rm", local.Percent_Of_1rm);
		day->append(exercise);
	}

	QJsonArray weekdays;
	QJsonArray days;
	for (const SWeek_Slot &slot : in_slots)
	{
		if (slot.Kind == ESlot_Kind::Rest || slot.Program_Day_Id.isEmpty())
			continue;
		weekdays.append(slot.Day_Of_Week);
		days.append(
		    QJsonObject{{"day_of_week", slot.Day_Of_Week}, {"exercises", exercises_by_day.value(slot.Program_Day_Id)}});
	}

	QJsonArray weeks;
	const QJsonObject week{{"days", days}};
	for (int i = 0; i < weeks_count; ++i)
		weeks.append(week);
	out_structure = {{"days_of_week", weekdays}, {"weeks", weeks}};
	return {};
}

QJsonArray Program_Week_Schedule(const QJsonValue &in_week)
{
	QJsonArray days;
	for (const QJsonValue &value : in_week.toObject().value("days").toArray())
	{
		QJsonObject day = value.toObject();
		QJsonArray exercises;
		for (const QJsonValue &exercise_value : day.value("exercises").toArray())
		{
			QJsonObject exercise = exercise_value.toObject();
			exercise.remove("id");
			exercise.remove("exercise_name");
			exercise.remove("order_index");
			if (exercise.value("target_weight_kg").isNull())
				exercise.remove("target_weight_kg");
			if (exercise.value("target_percent_1rm").isNull())
				exercise.remove("target_percent_1rm");
			if (exercise.value("rest_seconds").isNull())
				exercise.remove("rest_seconds");
			exercises.append(exercise);
		}
		day.insert("exercises", exercises);
		days.append(day);
	}
	return days;
}

bool Has_Week_Overrides(const QJsonArray &in_weeks)
{
	if (in_weeks.size() < 2)
		return false;
	const QJsonArray first = Program_Week_Schedule(in_weeks.first());
	for (qsizetype index = 1; index < in_weeks.size(); ++index)
		if (Program_Week_Schedule(in_weeks.at(index)) != first)
			return true;
	return false;
}

bool Has_Percentage_Load(const QJsonArray &in_weeks)
{
	for (const QJsonValue &week : in_weeks)
		for (const QJsonValue &day : week.toObject().value("days").toArray())
			for (const QJsonValue &exercise : day.toObject().value("exercises").toArray())
				if (exercise.toObject().value("target_percent_1rm").toDouble() > 0)
					return true;
	return false;
}

QJsonObject Personal_Records_By_Exercise(const QJsonArray &in_records)
{
	QJsonObject records;
	for (const QJsonValue &value : in_records)
	{
		const QJsonObject record = value.toObject();
		const QString exercise_id = Wire_ID(record.value("exercise_id").toString());
		const double weight = record.value("weight_kg").toDouble();
		if (!exercise_id.isEmpty() && weight > 0 && weight < 10000)
			records.insert(exercise_id, weight);
	}
	return records;
}

void Preserve_Server_Weeks(const QJsonObject &in_snapshot, QJsonObject &in_out_structure)
{
	const QJsonArray saved_weeks = in_snapshot.value("weeks").toArray();
	QJsonArray weeks = in_out_structure.value("weeks").toArray();
	if (saved_weeks.isEmpty() || weeks.size() < 2)
		return;
	for (qsizetype index = 1; index < weeks.size() && index < saved_weeks.size(); ++index)
	{
		QHash<int, QJsonObject> saved_days;
		for (const QJsonValue &value : Program_Week_Schedule(saved_weeks.at(index)))
		{
			const QJsonObject day = value.toObject();
			saved_days.insert(day.value("day_of_week").toInt(), day);
		}
		QJsonArray days;
		for (const QJsonValue &value : weeks.at(index).toObject().value("days").toArray())
		{
			const QJsonObject day = value.toObject();
			days.append(saved_days.value(day.value("day_of_week").toInt(), day));
		}
		weeks.replace(index, QJsonObject{{"days", days}});
	}
	in_out_structure.insert("weeks", weeks);
}
} // namespace

//-------------------------------------------------------------------------------------------------------------
Avm_Server_Programs::Avm_Server_Programs(AsAuth_Session *in_session, AExercises_Repository *in_exercises,
                                         AProgram_Repository *in_programs, QObject *in_parent)
    : QObject(in_parent), Session(in_session), Exercises_Repository(in_exercises), Program_Repository(in_programs)
{
	connect(Session, &AsAuth_Session::requestFinished, this, &Avm_Server_Programs::Handle_Response);
	connect(Session, &AsAuth_Session::sessionChanged, this, &Avm_Server_Programs::Reset_Session);
	connect(Exercises_Repository, &AExercises_Repository::oneFinished, this,
	        &Avm_Server_Programs::Handle_Workout_Exercise);
}
//-------------------------------------------------------------------------------------------------------------
bool Avm_Server_Programs::authenticated() const
{
	return Session->Has_Session();
}
//-------------------------------------------------------------------------------------------------------------
bool Avm_Server_Programs::busy() const
{
	return Request_Id > 0 || Workout_Exercise_Request > 0;
}
//-------------------------------------------------------------------------------------------------------------
QString Avm_Server_Programs::errorKey() const
{
	return Error_Key;
}
//-------------------------------------------------------------------------------------------------------------
QVariantList Avm_Server_Programs::drafts() const
{
	return Drafts;
}
//-------------------------------------------------------------------------------------------------------------
QVariantMap Avm_Server_Programs::draft() const
{
	return Draft;
}
//-------------------------------------------------------------------------------------------------------------
QVariantList Avm_Server_Programs::unlinkedPrograms() const
{
	if (!authenticated())
		return {};
	const QStringList linked = Program_Repository->Linked_Server_Ids(Session->User_ID());
	QVariantList programs;
	for (const QVariant &value : Drafts)
	{
		if (!linked.contains(Wire_ID(value.toMap().value("id").toString())))
			programs.append(value);
	}
	return programs;
}
//-------------------------------------------------------------------------------------------------------------
QVariantMap Avm_Server_Programs::syncDiagnostics() const
{
	return {{"loaded", Server_List_Loaded},
	        {"received", Drafts.size()},
	        {"pending", Pending_Count},
	        {"unconfirmed", authenticated() ? Program_Repository->Unconfirmed_Server_Creates(Session->User_ID()) : 0},
	        {"uploading", Local_Request > 0},
	        {"errorKey", Sync_Error}};
}
//-------------------------------------------------------------------------------------------------------------
QString Avm_Server_Programs::syncErrorKey() const
{
	return Sync_Error;
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Enable_Background_Sync(AsNetwork_Monitor *in_network, const QString &in_local_user)
{
	Network = in_network;
	Sync_Local_User = in_local_user;
	Sync_Timer.setSingleShot(true);
	connect(&Sync_Timer, &QTimer::timeout, this, &Avm_Server_Programs::Flush_Local_Programs);
	connect(Program_Repository, &AProgram_Repository::programsChanged, this,
	        [this]()
	        {
		        Skipped_Programs.clear();
		        Sync_Timer.start(1200);
	        });
	connect(Network, &AsNetwork_Monitor::connectionRestored, this,
	        [this]()
	        {
		        Sync_Timer.start(0);
		        if (authenticated() && Server_List_Requested)
			        loadDrafts();
	        });
	Sync_Timer.start(0);
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Flush_Local_Programs()
{
	if (Local_Request > 0 || !authenticated())
		return;
	const QString account = Wire_ID(Session->User_ID());
	if (account.isEmpty() || !Program_Repository->Claim_Program_Sync_Owner(Sync_Local_User, account))
	{
		Pending_Count = 0;
		Sync_Error = "local_programs_owned_by_another_account";
		emit syncChanged();
		return;
	}
	const QStringList pending = Program_Repository->Pending_Server_Programs(Sync_Local_User, account);
	const QStringList deletions = Program_Repository->Pending_Server_Deletions(account);
	Pending_Count = int(pending.size() + deletions.size());
	emit syncChanged();
	if (Network->offline())
		return;
	for (const QString &id : deletions)
	{
		if (Skipped_Programs.contains(id))
			continue;
		Local_Program_Id = id;
		Local_Server_Id = id;
		Local_Account = account;
		Send_Local(EOperation::Delete_Local, "DELETE", "/programs/" + id, {});
		return;
	}
	for (const QString &id : pending)
	{
		if (!Skipped_Programs.contains(id))
		{
			Save_Local_Program(id, Sync_Local_User);
			return;
		}
	}
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::loadDrafts()
{
	Server_List_Requested = true;
	if (busy() || (Network && Network->offline()))
		return;
	Send_Read(EOperation::List, "/programs");
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::loadDraft(const QString &in_id)
{
	if (Workout_Exercise_Request > 0 || (Request_Id > 0 && Operation != EOperation::List))
		return;
	Draft_Id = Wire_ID(in_id);
	Draft.clear();
	if (Draft_Id.isEmpty())
	{
		Error_Key = "validation_error";
		emit changed();
		return;
	}
	Send_Read(EOperation::Detail, "/programs/" + Draft_Id);
}
//-------------------------------------------------------------------------------------------------------------
bool Avm_Server_Programs::openUserProgram(const QString &in_id)
{
	const QString id = Wire_ID(in_id);
	if (id.isEmpty() || !authenticated())
		return false;
	const QString local_id = Program_Repository->Local_Program_For_Server(Session->User_ID(), id);
	if (!local_id.isEmpty())
	{
		emit userProgramReady(local_id);
		return true;
	}
	if (busy() && (Workout_Exercise_Request > 0 || Operation != EOperation::List))
		return false;
	if (Draft_Id == id && Draft.value("state").toString() != "needs_measurement")
	{
		const QString imported = Import_Program(QJsonObject::fromVariantMap(Draft));
		if (!imported.isEmpty())
		{
			emit changed();
			emit userProgramReady(imported);
			return true;
		}
	}
	Open_In_Library = true;
	loadDraft(id);
	return true;
}
//-------------------------------------------------------------------------------------------------------------
QString Avm_Server_Programs::Import_Program(const QJsonObject &in_row)
{
	using namespace Program_Model;
	const QString account = Session->User_ID();
	const QString id = Wire_ID(in_row.value("id").toString());
	const QString local_id = Program_Repository->Local_Program_For_Server(account, id);
	if (id.isEmpty() || Sync_Local_User.isEmpty() ||
	    !Program_Repository->Claim_Program_Sync_Owner(Sync_Local_User, account))
		return {};

	const QJsonArray weeks = in_row.value("weeks").toArray();
	const int length = in_row.value("weeks_count").toInt();
	const QString title = in_row.value("name").toString().trimmed();
	if (weeks.isEmpty() || length < 1 || length > 52 || title.isEmpty())
		return {};

	SProgram program;
	QVector<SGoal_Target> targets;
	QVector<SProgram_Day> old_days;
	QVector<SDay_Exercise> old_exercises;
	QVector<SWeek_Slot> old_slots;
	const bool linked = !local_id.isEmpty();
	if (linked)
	{
		if (!Program_Repository->Should_Pull_Server_Program(account, id, in_row.value("updated_at").toString()))
			return local_id;
		if (!Program_Repository->Load_Program_Full(local_id, program, targets, old_days, old_exercises, old_slots))
			return {};
	}
	else
	{
		program.ID = QUuid::createUuid().toString(QUuid::WithoutBraces);
		program.User_Id = Sync_Local_User;
		program.Created_At = in_row.value("created_at").toString();
		const QDate start = QDate::fromString(in_row.value("start_date").toString().left(10), Qt::ISODate);
		if (start.isValid())
		{
			program.Actual_Start_Date = start.toString(Qt::ISODate);
			program.Term.Start_Date = program.Actual_Start_Date;
		}
		const QString state = in_row.value("state").toString();
		QString active;
		if (state == "finished")
			program.State = EProgram_State::Completed;
		else if (state == "in_progress" && start.isValid())
			program.State = Program_Repository->Get_Active_Program_Id(program.User_Id, active) && !active.isEmpty()
			                    ? EProgram_State::Paused
			                    : EProgram_State::Active;
	}

	program.Title = title;
	program.Updated_At = in_row.value("updated_at").toString();
	const QString goal = in_row.value("goal").toString();
	From_String(goal == "fat_loss" ? QString("fatLoss") : goal, program.Goal);
	From_String(in_row.value("level").toString(), program.Level);
	program.Term.Extended_Weeks = qMin(program.Term.Extended_Weeks, length - 1);
	program.Term.Weeks_Total = length - program.Term.Extended_Weeks;
	program.Sync_State = ESync_State::Synced;

	const QJsonArray weekdays = in_row.value("days_of_week").toArray();
	const QJsonArray first_week = Program_Week_Schedule(weeks.first());
	QJsonObject snapshot = in_row;
	snapshot.insert("distinct_weeks", Has_Week_Overrides(weeks));
	const QJsonObject previous = linked ? Program_Repository->Server_Program_Snapshot(local_id) : QJsonObject();
	const QJsonArray previous_weeks = previous.value("weeks").toArray();
	const bool structure_changed = previous_weeks.isEmpty() ||
	                               first_week != Program_Week_Schedule(previous_weeks.first()) ||
	                               previous.value("days_of_week") != weekdays;

	QVector<SProgram_Day> days;
	QVector<SWeek_Slot> week_slots;
	QVector<SDay_Exercise> exercises;
	for (int weekday = 1; weekday <= 7; ++weekday)
	{
		SWeek_Slot slot;
		for (const SWeek_Slot &old_slot : old_slots)
			if (old_slot.Day_Of_Week == weekday)
				slot = old_slot;

		SProgram_Day day;
		for (const SProgram_Day &old_day : old_days)
			if (old_day.ID == slot.Program_Day_Id)
				day = old_day;
		if (day.ID.isEmpty() && old_days.size() == 7 && old_days.at(weekday - 1).Kind == EDay_Kind::Rest)
			day = old_days.at(weekday - 1);
		const bool training = weekdays.contains(weekday);
		if (day.ID.isEmpty())
		{
			day.ID = QUuid::createUuid().toString(QUuid::WithoutBraces);
			day.Title = training ? tr("Тренировка") : tr("Отдых");
		}
		day.Program_Id = program.ID;
		day.Order_Index = weekday - 1;
		if (training)
		{
			if (day.Kind == EDay_Kind::Rest)
				day.Kind = EDay_Kind::Workout;
			if (slot.Kind == ESlot_Kind::Rest)
				slot.Kind = ESlot_Kind::Workout;
			slot.Program_Day_Id = day.ID;
		}
		else
		{
			day.Kind = EDay_Kind::Rest;
			slot.Kind = ESlot_Kind::Rest;
			slot.Program_Day_Id.clear();
		}
		days.append(day);

		if (slot.ID.isEmpty())
			slot.ID = QUuid::createUuid().toString(QUuid::WithoutBraces);
		slot.Program_Id = program.ID;
		slot.Day_Of_Week = weekday;
		week_slots.append(slot);

		QJsonArray rows;
		for (const QJsonValue &value : first_week)
			if (value.toObject().value("day_of_week").toInt() == weekday)
				rows = value.toObject().value("exercises").toArray();
		QSet<QString> used_exercises;
		for (qsizetype index = 0; index < rows.size(); ++index)
		{
			SDay_Exercise exercise =
			    AProgram_Repository::Decode_Server_Exercise(rows.at(index).toObject(), day.ID, int(index));
			exercise.ID = QUuid::createUuid().toString(QUuid::WithoutBraces);
			for (const SDay_Exercise &old : old_exercises)
			{
				if (old.Program_Day_Id != day.ID || old.Exercise_Id != exercise.Exercise_Id ||
				    used_exercises.contains(old.ID))
					continue;
				SDay_Exercise merged = old;
				merged.Order_Index = exercise.Order_Index;
				merged.Sets = exercise.Sets;
				merged.Reps_Min = exercise.Reps_Min;
				merged.Reps_Max =
				    old.Reps_Max == old.Reps_Min ? exercise.Reps_Max : qMax(exercise.Reps_Min, old.Reps_Max);
				if (exercise.Has_Target_Weight_Kg || exercise.Has_Percent_Of_1rm || old.Has_Target_Weight_Kg ||
				    old.Has_Percent_Of_1rm)
					merged.Weight_Mode = exercise.Weight_Mode;
				merged.Has_Target_Weight_Kg = exercise.Has_Target_Weight_Kg;
				merged.Has_Percent_Of_1rm = exercise.Has_Percent_Of_1rm;
				merged.Target_Weight_Kg = exercise.Target_Weight_Kg;
				merged.Percent_Of_1rm = exercise.Percent_Of_1rm;
				merged.Rest_Seconds = exercise.Rest_Seconds;
				exercise = merged;
				used_exercises.insert(old.ID);
				break;
			}
			exercises.append(exercise);
		}
	}

	const bool saved =
	    linked ? Program_Repository->Merge_Server_Program(program, days, exercises, week_slots, account, snapshot,
	                                                      structure_changed)
	           : Program_Repository->Import_Server_Program(program, days, exercises, week_slots, account, snapshot);
	if (saved && Has_Percentage_Load(weeks))
		Refresh_Personal_Records();
	return saved ? program.ID : QString();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Refresh_Personal_Records()
{
	const QString account = Wire_ID(Session->User_ID());
	if (account.isEmpty() || Records_Request > 0 || (Network && Network->offline()))
		return;
	SHttp_Request request;
	request.Method = "GET";
	request.Path = "/users/" + account + "/prs";
	Records_Request = Session->Send_Authed(request);
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Pull_Next_Program()
{
	if (!Network || Network->offline() || Pull_Request > 0 || Local_Request > 0 || !authenticated())
		return;
	while (!Programs_To_Pull.isEmpty())
	{
		const auto [id, updated_at] = Programs_To_Pull.takeFirst();
		if (!Program_Repository->Should_Pull_Server_Program(Session->User_ID(), id, updated_at))
			continue;
		Pull_Program_Id = id;
		SHttp_Request request;
		request.Method = "GET";
		request.Path = "/programs/" + Pull_Program_Id;
		Pull_Request = Session->Send_Authed(request);
		return;
	}
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::createDraft(const QString &in_template_id, const QVariantList &in_days)
{
	if (busy())
		return;
	const QString template_id = Wire_ID(in_template_id);
	QSet<int> selected;
	QJsonArray days;
	for (const QVariant &value : in_days)
	{
		const int day = value.toInt();
		if (value.toDouble() == day && day >= 1 && day <= 7 && !selected.contains(day))
		{
			selected.insert(day);
			days.append(day);
		}
	}
	if (template_id.isEmpty() || days.isEmpty() || days.size() != in_days.size())
	{
		Error_Key = "validation_error";
		emit changed();
		return;
	}
	Send_Post(EOperation::Create, "/programs/from-default",
	          {{"default_program_id", template_id}, {"days_of_week", days}});
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::startDraft(const QString &in_id)
{
	if (busy())
		return;
	const QString id = Wire_ID(in_id);
	if (id.isEmpty() || id != Draft_Id || Draft.value("state").toString() != "draft" ||
	    !Draft.value("required_measurements").toList().isEmpty())
	{
		Error_Key = "validation_error";
		emit changed();
		return;
	}
	Send_Post(EOperation::Start, "/programs/" + id + "/start", {});
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::finishProgram(const QString &in_id)
{
	if (busy() || Draft_Id.isEmpty() || Wire_ID(in_id) != Draft_Id || Draft.value("state").toString() != "in_progress")
		return;
	Send_Post(EOperation::Finish, "/programs/" + Draft_Id + "/finish", {});
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::deleteDraft(const QString &in_id)
{
	const QString state = Draft.value("state").toString();
	if (busy() || Draft_Id.isEmpty() || Wire_ID(in_id) != Draft_Id ||
	    (state != "draft" && state != "needs_measurement"))
		return;
	Send_Mutation(EOperation::Delete, "DELETE", "/programs/" + Draft_Id, {});
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::saveRecords(const QString &in_id, const QVariantList &in_records)
{
	if (busy())
		return;
	const QString user_id = Wire_ID(Session->User_ID());
	QSet<QString> required;
	for (const QVariant &value : Draft.value("required_measurements").toList())
		required.insert(Wire_ID(value.toMap().value("exercise_id").toString()));

	QJsonArray records;
	for (const QVariant &value : in_records)
	{
		const QVariantMap row = value.toMap();
		const QString exercise_id = Wire_ID(row.value("exercise_id").toString());
		const double weight = row.value("weight_kg").toDouble();
		bool reps_ok;
		const QVariant reps_value = row.value("reps", 1);
		const int reps = reps_value.toInt(&reps_ok);
		if (exercise_id.isEmpty() || !required.remove(exercise_id) || !(weight > 0 && weight < 10000) || !reps_ok ||
		    reps < 1 || reps_value.toDouble() != reps)
			break;
		records.append(QJsonObject{{"exercise_id", exercise_id}, {"weight_kg", weight}, {"reps", reps}});
	}
	if (user_id.isEmpty() || Draft_Id.isEmpty() || Wire_ID(in_id) != Draft_Id || Draft.isEmpty() || records.isEmpty() ||
	    records.size() > 100 || records.size() != in_records.size())
	{
		Error_Key = authenticated() ? QString("validation_error") : QString("auth_required");
		emit changed();
		return;
	}
	Send_Post(EOperation::Records, "/users/" + user_id + "/prs/bulk", {{"records", records}});
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::prepareWorkout(int in_week, int in_day)
{
	if (busy())
		return;
	const QString user_id = Wire_ID(Session->User_ID());
	const QVariantList exercises = Day_Exercises(Draft, in_week, in_day);
	if (user_id.isEmpty() || Draft_Id.isEmpty() || Draft.value("state").toString() != "in_progress" || in_week < 1 ||
	    in_week > 52 || in_day < 1 || in_day > 7 || exercises.isEmpty())
	{
		Error_Key = user_id.isEmpty() ? QString("auth_required") : QString("validation_error");
		emit changed();
		return;
	}

	Workout_Week = in_week;
	Workout_Day = in_day;
	QVariantList plan;
	bool needs_records = false;
	for (const QVariant &value : exercises)
	{
		const QVariantMap exercise = value.toMap();
		const QString exercise_id = Wire_ID(exercise.value("exercise_id").toString());
		if (exercise_id.isEmpty())
		{
			Fail_Workout_Preparation();
			return;
		}
		const QVariant weight = exercise.value("target_weight_kg");
		const bool fixed_weight = weight.isValid() && !weight.isNull();
		const double percent = exercise.value("target_percent_1rm").toDouble();
		const bool percent_load = !fixed_weight && percent > 0 && percent <= 100;
		const QVariant rest = exercise.value("rest_seconds");
		QVariantMap row{{"exerciseId", exercise_id},
		                {"sets", exercise.value("sets")},
		                {"repsMin", exercise.value("target_reps")},
		                {"repsMax", exercise.value("target_reps")},
		                {"weightKg", weight.toDouble()},
		                {"hasWeight", fixed_weight},
		                {"restSeconds", rest.isValid() && !rest.isNull() ? rest.toInt() : 90}};
		if (percent_load)
		{
			row.insert("targetPercent", percent);
			needs_records = true;
		}
		plan.append(row);
	}
	Workout_Plan = std::move(plan);
	Error_Key.clear();
	if (needs_records)
	{
		Send_Read(EOperation::Workout_Records, "/users/" + user_id + "/prs");
		if (!busy())
			Workout_Plan.clear();
		return;
	}
	Finish_Workout_Plan({});
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Save_Local_Program(const QString &in_id, const QString &in_local_user)
{
	if (Local_Request > 0)
		return;

	const QString account = Wire_ID(Session->User_ID());
	Program_Model::SProgram program;
	QVector<Program_Model::SGoal_Target> targets;
	QVector<Program_Model::SProgram_Day> days;
	QVector<Program_Model::SDay_Exercise> exercises;
	QVector<Program_Model::SWeek_Slot> week_slots;
	QString server_id;
	bool has_link = false;
	QJsonObject structure;

	Local_Program_Id = in_id;
	if (account.isEmpty())
		Sync_Error = "auth_required";
	else if (!Program_Repository->Load_Program_Full(in_id, program, targets, days, exercises, week_slots) ||
	         program.User_Id != in_local_user ||
	         !Program_Repository->Load_Server_Link(in_id, account, server_id, has_link))
		Sync_Error = "program_save_local_failed";
	else if (has_link && server_id.isEmpty())
		Sync_Error = "program_create_unconfirmed";
	else
		Sync_Error = Build_Structure(program, exercises, week_slots, structure);

	if (!Sync_Error.isEmpty())
	{
		Finish_Local_Save(Sync_Error);
		return;
	}

	const QString goal = program.Goal == Program_Model::EProgram_Goal::FatLoss ? QString("fat_loss")
	                                                                           : Program_Model::To_String(program.Goal);
	QJsonObject metadata{{"name", program.Title}, {"goal", goal}, {"level", Program_Model::To_String(program.Level)}};
	Local_Program_Id = in_id;
	Local_Account = account;
	Local_Server_Id = server_id;
	Local_Revision = program.Revision;
	const QJsonObject snapshot = Program_Repository->Server_Program_Snapshot(in_id);
	if (Has_Week_Overrides(snapshot.value("weeks").toArray()))
		Preserve_Server_Weeks(snapshot, structure);
	Local_Structure = structure;
	if (has_link)
	{
		Send_Local(EOperation::Patch_Local, "PATCH", "/programs/" + Local_Server_Id, metadata);
		return;
	}

	// POST выдаёт новый ID без ключа идемпотентности. Резерв сохраняется до отправки.
	if (!Program_Repository->Reserve_Server_Link(in_id, account))
	{
		Finish_Local_Save("program_save_local_failed");
		return;
	}
	metadata.insert("weeks_count", structure.value("weeks").toArray().size());
	Send_Local(EOperation::Create_Local, "POST", "/programs", metadata);
	if (Local_Request <= 0)
		Program_Repository->Resolve_Server_Link(in_id, account, {});
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Send_Local(EOperation in_operation, const QByteArray &in_method, const QString &in_path,
                                     const QJsonObject &in_body)
{
	SHttp_Request request;
	request.Method = in_method;
	request.Path = in_path;
	if (in_method != "DELETE")
	{
		request.Body = QJsonDocument(in_body).toJson(QJsonDocument::Compact);
		request.Headers.insert("Content-Type", "application/json");
	}
	Local_Operation = in_operation;
	Local_Request = Session->Send_Authed(request);
	if (Local_Request <= 0)
		Finish_Local_Save("auth_required", true);
	else
		emit syncChanged();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Finish_Workout_Plan(const QJsonArray &in_records)
{
	const QJsonObject latest_weights = Personal_Records_By_Exercise(in_records);
	QSet<QString> seen;
	QStringList exercise_ids;
	for (QVariant &value : Workout_Plan)
	{
		QVariantMap row = value.toMap();
		const QString exercise_id = row.value("exerciseId").toString();
		if (!seen.contains(exercise_id))
		{
			seen.insert(exercise_id);
			exercise_ids.append(exercise_id);
		}
		const double percent = row.value("targetPercent").toDouble();
		const double record = latest_weights.value(exercise_id).toDouble();
		const double target = qRound64(record * percent) / 100.0;
		if (target > 0 && target <= 1000)
		{
			row.insert("weightKg", target);
			row.insert("hasWeight", true);
			value = row;
		}
	}

	QHash<QString, QString> titles;
	if (!Program_Repository->Load_Exercise_Titles(exercise_ids, titles))
	{
		Fail_Workout_Preparation();
		return;
	}
	for (const QString &exercise_id : exercise_ids)
	{
		if (!titles.contains(exercise_id))
			Missing_Workout_Exercises.append(exercise_id);
	}
	Load_Next_Workout_Exercise();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Load_Next_Workout_Exercise()
{
	if (!Missing_Workout_Exercises.isEmpty())
	{
		Workout_Exercise_Request = Exercises_Repository->Load_One(Missing_Workout_Exercises.takeFirst());
		if (Workout_Exercise_Request > 0)
			emit changed();
		else
			Fail_Workout_Preparation();
		return;
	}

	const QVariantList plan = std::exchange(Workout_Plan, {});
	emit workoutReady(Draft_Id, Workout_Week, Workout_Day, Draft.value("name").toString(), plan);
	emit changed();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Handle_Workout_Exercise(int in_request_id, const QString &in_exercise_id)
{
	if (in_request_id != Workout_Exercise_Request)
		return;

	Workout_Exercise_Request = 0;
	// Для записи подхода нужна строка в exercises, которую использует внешний ключ SQLite.
	QHash<QString, QString> titles;
	if (!Program_Repository->Load_Exercise_Titles({in_exercise_id}, titles) || !titles.contains(in_exercise_id))
	{
		Fail_Workout_Preparation();
		return;
	}
	Load_Next_Workout_Exercise();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Fail_Workout_Preparation()
{
	Missing_Workout_Exercises.clear();
	Workout_Plan.clear();
	Error_Key = "workout_exercises_unavailable";
	emit changed();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Send_Read(EOperation in_operation, const QString &in_path)
{
	SHttp_Request request;
	request.Path = in_path;
	request.Retry_Enabled = true;
	Operation = in_operation;
	Request_Id = Session->Send_Authed(request);
	Error_Key = Request_Id > 0 ? QString() : QString("auth_required");
	emit changed();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Send_Post(EOperation in_operation, const QString &in_path, const QJsonObject &in_body)
{
	Send_Mutation(in_operation, "POST", in_path, in_body);
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Send_Mutation(EOperation in_operation, const QByteArray &in_method, const QString &in_path,
                                        const QJsonObject &in_body)
{
	SHttp_Request request;
	request.Method = in_method;
	request.Path = in_path;
	if (in_method != "DELETE")
	{
		request.Body = QJsonDocument(in_body).toJson(QJsonDocument::Compact);
		request.Headers.insert("Content-Type", "application/json");
	}
	Operation = in_operation;
	Request_Id = Session->Send_Authed(request);
	Error_Key = Request_Id > 0 ? QString() : QString("auth_required");
	emit changed();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Handle_Response(int in_id, const SHttp_Response &in_response)
{
	if (in_id > 0 && in_id == Local_Request)
	{
		Local_Request = 0;
		Handle_Local_Save(in_response);
		return;
	}
	if (in_id > 0 && in_id == Records_Request)
	{
		Records_Request = 0;
		if (in_response.Success && in_response.JSON.isArray())
			Program_Repository->Save_Server_Records(Session->User_ID(),
			                                        Personal_Records_By_Exercise(in_response.JSON.array()));
		return;
	}
	if (in_id > 0 && in_id == Pull_Request)
	{
		Pull_Request = 0;
		const QJsonObject row = in_response.JSON.object();
		if (in_response.Success && Wire_ID(row.value("id").toString()) == Pull_Program_Id &&
		    row.value("state").toString() != "needs_measurement" && !Import_Program(row).isEmpty())
			emit changed();
		Pull_Next_Program();
		return;
	}
	if (in_id != Request_Id)
		return;
	Request_Id = 0;
	const bool open_local = std::exchange(Open_In_Library, false);
	if (Operation == EOperation::Workout_Records)
	{
		Finish_Workout_Plan(in_response.Success ? in_response.JSON.array() : QJsonArray());
		return;
	}
	if (!in_response.Success)
	{
		const bool uncertain = in_response.HTTP_Status_Code == 0 || in_response.HTTP_Status_Code >= 500;
		Error_Key = Operation == EOperation::Create && uncertain ? QString("program_create_unconfirmed")
		                                                         : in_response.Error.Key();
	}
	else if (Operation == EOperation::Records)
	{
		// Даже если тело успешного ответа потерялось, состояние берётся у программы.
		loadDraft(Draft_Id);
		return;
	}
	else if (Operation == EOperation::Delete)
	{
		if (!Program_Repository->Remove_Server_Link(Session->User_ID(), Draft_Id))
		{
			Error_Key = "program_save_local_failed";
			emit changed();
			return;
		}
		Draft.clear();
		Draft_Id.clear();
		emit draftDeleted();
		loadDrafts();
		return;
	}
	else if (Operation == EOperation::List)
	{
		if (!in_response.JSON.isArray())
			Error_Key = "undefined_error";
		else
		{
			Drafts.clear();
			Programs_To_Pull.clear();
			for (const QJsonValue &value : in_response.JSON.array())
			{
				const QJsonObject row = value.toObject();
				const QString state = row.value("state").toString();
				if ((state == "in_progress" || state == "draft" || state == "needs_measurement" ||
				     state == "finished") &&
				    !Wire_ID(row.value("id").toString()).isEmpty())
				{
					Drafts.append(row.toVariantMap());
					if (state != "needs_measurement")
						Programs_To_Pull.append(
						    {Wire_ID(row.value("id").toString()), row.value("updated_at").toString()});
				}
			}
			Server_List_Loaded = true;
			Program_Repository->Save_Server_Catalog(Session->User_ID(), Drafts);
			Pull_Next_Program();
			emit syncChanged();
		}
	}
	else
	{
		const QJsonObject row = in_response.JSON.object();
		const QString id = Wire_ID(row.value("id").toString());
		if (id.isEmpty() ||
		    ((Operation == EOperation::Detail || Operation == EOperation::Start || Operation == EOperation::Finish) &&
		     id != Draft_Id) ||
		    !Has_Valid_Requirements(row))
			Error_Key =
			    Operation == EOperation::Create ? QString("program_create_unconfirmed") : QString("undefined_error");
		else
		{
			const bool created = Operation == EOperation::Create;
			Draft_Id = id;
			Draft = row.toVariantMap();
			emit changed();
			if (created)
				emit draftCreated(id);
			else if (open_local)
			{
				if (row.value("state").toString() == "needs_measurement")
				{
					emit userProgramNeedsRecords(id);
					return;
				}
				const QString local_id = Import_Program(row);
				if (local_id.isEmpty())
				{
					Error_Key = "program_save_local_failed";
					emit changed();
				}
				else
				{
					emit changed();
					emit userProgramReady(local_id);
				}
			}
			return;
		}
	}
	emit changed();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Handle_Local_Save(const SHttp_Response &in_response)
{
	const QJsonObject row = in_response.JSON.object();
	const QString id = Wire_ID(row.value("id").toString());
	const int status = in_response.HTTP_Status_Code;
	const bool retry = status == 0 || status == 408 || status == 429 || status >= 500;
	if (Local_Operation == EOperation::Delete_Local)
	{
		if (in_response.Success || status == 404)
		{
			if (!Program_Repository->Clear_Server_Deletion(Local_Account, Local_Server_Id))
			{
				Finish_Local_Save("program_save_local_failed");
				return;
			}
			Drafts.removeIf([this](const QVariant &in_row)
			                { return Wire_ID(in_row.toMap().value("id").toString()) == Local_Server_Id; });
			Program_Repository->Save_Server_Catalog(Local_Account, Drafts);
			Finish_Local_Save({});
			emit changed();
		}
		else
		{
			if (in_response.Error.Key() == "program_not_draft")
			{
				Program_Repository->Clear_Server_Deletion(Local_Account, Local_Server_Id);
				emit changed();
			}
			Finish_Local_Save(in_response.Error.Key(), retry);
		}
		return;
	}
	if (Local_Operation == EOperation::Create_Local)
	{
		QString linked_id;
		bool has_link = true;
		if (in_response.Success && !id.isEmpty() &&
		    Program_Repository->Load_Server_Link(Local_Program_Id, Local_Account, linked_id, has_link) && !has_link)
		{
			// Локальный черновик удалили до того, как завершилось создание серверной копии.
			const bool queued = Program_Repository->Queue_Server_Deletion(Local_Account, id);
			Finish_Local_Save(queued ? QString() : QString("program_save_local_failed"));
			return;
		}
		if (in_response.Success && !id.isEmpty() &&
		    Program_Repository->Resolve_Server_Link(Local_Program_Id, Local_Account, id))
		{
			Local_Server_Id = id;
		}
		else
		{
			const int network_error = in_response.Network_Error_Code;
			const bool never_sent = network_error == QNetworkReply::ConnectionRefusedError ||
			                        network_error == QNetworkReply::HostNotFoundError;
			const bool rejected = never_sent || (status >= 400 && status < 500 && status != 408);
			if (rejected && Program_Repository->Resolve_Server_Link(Local_Program_Id, Local_Account, {}))
				Finish_Local_Save(in_response.Error.Key(), never_sent || status == 429);
			else
				Finish_Local_Save("program_create_unconfirmed");
			return;
		}
	}
	else if (!in_response.Success)
	{
		Finish_Local_Save(in_response.Error.Key(), retry);
		return;
	}

	if (Local_Operation != EOperation::Put_Local)
	{
		Send_Local(EOperation::Put_Local, "PUT", "/programs/" + Local_Server_Id + "/structure", Local_Structure);
		return;
	}

	if (id != Local_Server_Id || !Has_Valid_Requirements(row))
	{
		Finish_Local_Save("undefined_error");
		return;
	}
	QJsonObject snapshot = Local_Structure;
	snapshot.insert("id", id);
	snapshot.insert("updated_at", row.value("updated_at"));
	snapshot.insert("distinct_weeks", Has_Week_Overrides(snapshot.value("weeks").toArray()));
	if (!Program_Repository->Mark_Server_Revision(Local_Program_Id, Local_Account, Local_Revision, snapshot))
	{
		Finish_Local_Save("program_save_local_failed");
		return;
	}
	Finish_Local_Save({});
	emit changed();
	emit localProgramSaved(id);
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Finish_Local_Save(const QString &in_error, bool in_retry)
{
	Sync_Error = in_error;
	if (!in_error.isEmpty() && !in_retry)
		Skipped_Programs.insert(Local_Program_Id);
	if (Network)
		Sync_Timer.start(in_retry ? 15000 : 0);
	Pull_Next_Program();
	emit syncChanged();
}
//-------------------------------------------------------------------------------------------------------------
void Avm_Server_Programs::Reset_Session()
{
	Request_Id = 0;
	Workout_Exercise_Request = 0;
	Drafts.clear();
	if (authenticated())
		Drafts = Program_Repository->Read_Server_Catalog(Session->User_ID());
	Draft.clear();
	Draft_Id.clear();
	Workout_Plan.clear();
	Missing_Workout_Exercises.clear();
	Open_In_Library = false;
	Pull_Request = 0;
	Records_Request = 0;
	Pull_Program_Id.clear();
	Programs_To_Pull.clear();
	Local_Request = 0;
	Pending_Count = 0;
	Server_List_Loaded = false;
	Sync_Error.clear();
	Skipped_Programs.clear();
	Local_Program_Id.clear();
	Local_Account.clear();
	Local_Server_Id.clear();
	Local_Structure = {};
	Error_Key.clear();
	Sync_Timer.stop();
	if (Network && authenticated())
		Sync_Timer.start(0);
	emit syncChanged();
	emit changed();
	emit accountChanged();
}
//-------------------------------------------------------------------------------------------------------------
