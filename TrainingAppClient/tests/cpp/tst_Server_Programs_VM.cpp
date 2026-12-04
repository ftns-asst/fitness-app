#include "Data/Auth/Auth_Session.h"
#include "Data/Database/Sql_Database.h"
#include "Data/Exercises/Exercises_Repository.h"
#include "Data/Network/Network_Monitor.h"
#include "Data/Program/Program_Repository.h"
#include "Presentation/Program_Catalog_VM.h"
#include "Presentation/Server_Programs_VM.h"
#include "Support/Test_Http_Server.h"

#include <QSqlQuery>
#include <QTemporaryDir>
#include <QUuid>
#include <QtTest>

namespace
{
const QString User_Id = "7ba915c8-c619-4e8b-93d0-486ff4a5eef6";
const QString Program_Id = "0509f3a5-5e1e-42eb-8311-8e00ccf4ba54";
const QString Template_Id = "c42c228a-e139-482a-8394-f0f465dc6a57";
const QString Exercise_Id = "3584410e-8021-488b-ba46-c5fbf673681a";

struct SProgram_Test_Repositories
{
	AsSql_Database Database;
	AExercises_Repository Exercises;
	AProgram_Repository Programs;

	SProgram_Test_Repositories(AsHttp_Client &in_http, AsAuth_Session &in_session)
	    : Exercises(&in_http, &in_session, &Database), Programs(&Database)
	{
	}
};
} // namespace

class AServer_Programs_VM_Test : public QObject
{
	Q_OBJECT

private slots:
	void createsDraftAndRefreshesAfterSavingRecords();
	void createIsNotRetriedAfterServerError();
	void startsReadyDraftAndShowsItInProgramList();
	void opensCachedProgramWhileListRefreshIsInFlight();
	void preparesWorkoutWithLatestPersonalRecords();
	void exportsLocalProgramAndRetriesStructureWithoutCreatingDuplicates();
	void importsProgramOnceAndKeepsDifferentWeeksWhenEdited();
};

//-------------------------------------------------------------------------------------------------------------
void AServer_Programs_VM_Test::createsDraftAndRefreshesAfterSavingRecords()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	AsToken_Store tokens(0);
	AsAuth_Session session(&http, &tokens);
	SProgram_Test_Repositories repositories(http, session);
	Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
	QVERIFY(session.Adopt_Session({User_Id, "access", "refresh", {}, {}}));

	STest_Http_Response reply;
	reply.Status_Code = 201;
	reply.Body =
	    QJsonDocument(QJsonObject{{"id", Program_Id},
	                              {"state", "needs_measurement"},
	                              {"required_measurements",
	                               QJsonArray{QJsonObject{{"exercise_id", Exercise_Id}, {"exercise_name", "Press"}}}}})
	        .toJson();
	server.Enqueue_Response(reply);
	QSignalSpy created(&programs, &Avm_Server_Programs::draftCreated);

	programs.createDraft(Template_Id, {1, 4});
	programs.createDraft(Template_Id, {2, 4});
	QTRY_COMPARE(created.size(), 1);
	QCOMPARE(server.Request_Count(), 1);
	const STest_Http_Request create = server.Request_At(0);
	QCOMPARE(create.Target, QByteArray("/api/v1/programs/from-default"));
	QCOMPARE(create.Headers.value("authorization"), QByteArray("Bearer access"));
	const QJsonObject expected_create{{"default_program_id", Template_Id}, {"days_of_week", QJsonArray{1, 4}}};
	QCOMPARE(QJsonDocument::fromJson(create.Body).object(), expected_create);
	QCOMPARE(programs.draft().value("state").toString(), QString("needs_measurement"));

	reply.Body = "[]";
	server.Enqueue_Response(reply);
	reply.Status_Code = 200;
	reply.Body =
	    QJsonDocument(QJsonObject{{"id", Program_Id}, {"state", "draft"}, {"required_measurements", QJsonArray{}}})
	        .toJson();
	server.Enqueue_Response(reply);
	programs.saveRecords(Program_Id, {QVariantMap{{"exercise_id", Exercise_Id}, {"weight_kg", 85.5}, {"reps", 5}}});
	QTRY_COMPARE(programs.draft().value("state").toString(), QString("draft"));
	const STest_Http_Request records = server.Request_At(1);
	QCOMPARE(records.Target, QByteArray("/api/v1/users/") + User_Id.toUtf8() + "/prs/bulk");
	const QJsonArray values = QJsonDocument::fromJson(records.Body).object().value("records").toArray();
	QCOMPARE(values.size(), 1);
	QCOMPARE(values.first().toObject().value("weight_kg").toDouble(), 85.5);
	QCOMPARE(values.first().toObject().value("reps").toInt(), 5);
	QCOMPARE(server.Request_At(2).Target, QByteArray("/api/v1/programs/") + Program_Id.toUtf8());

	session.Drop_Session();
	QVERIFY(programs.draft().isEmpty());
	QVERIFY(!programs.authenticated());
}
//-------------------------------------------------------------------------------------------------------------
void AServer_Programs_VM_Test::createIsNotRetriedAfterServerError()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	AsToken_Store tokens(0);
	AsAuth_Session session(&http, &tokens);
	SProgram_Test_Repositories repositories(http, session);
	Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
	QVERIFY(session.Adopt_Session({User_Id, "access", "refresh", {}, {}}));

	STest_Http_Response reply;
	reply.Status_Code = 500;
	reply.Body = R"({"key":"undefined_error","message":"internal server error"})";
	server.Enqueue_Response(reply);
	programs.createDraft(Template_Id, {1, 2});
	QTRY_VERIFY(!programs.busy());
	QCOMPARE(programs.errorKey(), QString("program_create_unconfirmed"));
	QCOMPARE(server.Request_Count(), 1);
}
//-------------------------------------------------------------------------------------------------------------
void AServer_Programs_VM_Test::startsReadyDraftAndShowsItInProgramList()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	AsToken_Store tokens(0);
	AsAuth_Session session(&http, &tokens);
	SProgram_Test_Repositories repositories(http, session);
	Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
	QVERIFY(session.Adopt_Session({User_Id, "access", "refresh", {}, {}}));

	QJsonObject program{
	    {"id", Program_Id}, {"state", "draft"}, {"source_kind", "default"}, {"required_measurements", QJsonArray{}}};
	STest_Http_Response reply;
	reply.Body = QJsonDocument(program).toJson();
	server.Enqueue_Response(reply);
	programs.loadDraft(Program_Id);
	QTRY_COMPARE(programs.draft().value("state").toString(), QString("draft"));

	program.insert("state", "in_progress");
	reply.Body = QJsonDocument(program).toJson();
	server.Enqueue_Response(reply);
	programs.startDraft(Program_Id);
	QTRY_COMPARE(programs.draft().value("state").toString(), QString("in_progress"));
	QCOMPARE(server.Request_At(1).Method, QByteArray("POST"));
	QCOMPARE(server.Request_At(1).Target, QByteArray("/api/v1/programs/") + Program_Id.toUtf8() + "/start");

	reply.Body = QJsonDocument(QJsonArray{program}).toJson();
	server.Enqueue_Response(reply);
	programs.loadDrafts();
	QTRY_COMPARE(programs.drafts().size(), 1);
	QCOMPARE(programs.drafts().first().toMap().value("state").toString(), QString("in_progress"));

	program.insert("state", "finished");
	program.remove("required_measurements");
	reply.Body = QJsonDocument(program).toJson();
	server.Enqueue_Response(reply);
	programs.finishProgram(Program_Id);
	QTRY_COMPARE(programs.draft().value("state").toString(), QString("finished"));
	QCOMPARE(server.Request_At(3).Target, QByteArray("/api/v1/programs/") + Program_Id.toUtf8() + "/finish");
	programs.deleteDraft(Program_Id);
	QCOMPARE(server.Request_Count(), 4);
}
//-------------------------------------------------------------------------------------------------------------
void AServer_Programs_VM_Test::opensCachedProgramWhileListRefreshIsInFlight()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	AsToken_Store tokens(0);
	AsAuth_Session session(&http, &tokens);
	SProgram_Test_Repositories repositories(http, session);
	Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
	QVERIFY(session.Adopt_Session({User_Id, "access", "refresh", {}, {}}));

	STest_Http_Response delayed_catalog;
	delayed_catalog.Body = "[]";
	delayed_catalog.Delay_Ms = 200;
	server.Enqueue_Response(delayed_catalog);
	programs.loadDrafts();
	QTRY_COMPARE(server.Request_Count(), 1);

	STest_Http_Response detail;
	detail.Body = QJsonDocument(QJsonObject{{"id", Program_Id}, {"state", "draft"}}).toJson();
	server.Enqueue_Response(detail);
	programs.loadDraft(Program_Id);
	QTRY_COMPARE(programs.draft().value("id").toString(), Program_Id);
	QCOMPARE(server.Request_At(1).Target, QByteArray("/api/v1/programs/") + Program_Id.toUtf8());
	QVERIFY(programs.errorKey().isEmpty());
}
//-------------------------------------------------------------------------------------------------------------
void AServer_Programs_VM_Test::preparesWorkoutWithLatestPersonalRecords()
{
	const QString other_exercise = "1a65804f-17c4-4dec-886f-711c79cdae2f";
	const QString missing_exercise = "b09b173d-bd35-46e8-8a46-2d6df0b94f1a";
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	AsToken_Store tokens(0);
	AsAuth_Session session(&http, &tokens);
	QTemporaryDir directory;
	SProgram_Test_Repositories repositories(http, session);
	QVERIFY(directory.isValid());
	QVERIFY(repositories.Database.Open(directory.filePath("workout-plan.sqlite")));
	QSqlQuery insert(repositories.Database.Sql_Connection());
	QVERIFY(insert.prepare("INSERT INTO exercises(id, title, muscle_group, equipment, created_at) "
	                       "VALUES(?, 'Press', 'chest', 'barbell', '2026-11-01')"));
	for (const QString &exercise_id : {Exercise_Id, other_exercise, missing_exercise})
	{
		insert.bindValue(0, exercise_id);
		QVERIFY(insert.exec());
	}
	Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
	QVERIFY(session.Adopt_Session({User_Id, "access", "refresh", {}, {}}));

	const QJsonObject fixed{{"exercise_id", other_exercise}, {"sets", 3}, {"target_reps", 8}, {"target_weight_kg", 30}};
	const QJsonObject percent{{"exercise_id", Exercise_Id},
	                          {"sets", 3},
	                          {"target_reps", 6},
	                          {"target_percent_1rm", 80},
	                          {"rest_seconds", 120}};
	QJsonObject missing = percent;
	missing.insert("exercise_id", missing_exercise);
	const QJsonArray days{QJsonObject{{"day_of_week", 1}, {"exercises", QJsonArray{fixed}}},
	                      QJsonObject{{"day_of_week", 4}, {"exercises", QJsonArray{percent, fixed, missing}}}};
	STest_Http_Response reply;
	reply.Body = QJsonDocument(QJsonObject{{"id", Program_Id},
	                                       {"name", "Upper"},
	                                       {"state", "in_progress"},
	                                       {"required_measurements", QJsonArray{}},
	                                       {"weeks", QJsonArray{QJsonObject{{"week_number", 2}, {"days", days}}}}})
	                 .toJson();
	server.Enqueue_Response(reply);
	programs.loadDraft(Program_Id);
	QTRY_COMPARE(programs.draft().value("id").toString(), Program_Id);
	QSignalSpy ready(&programs, &Avm_Server_Programs::workoutReady);
	programs.prepareWorkout(2, 1);
	QCOMPARE(ready.size(), 1);
	QCOMPARE(server.Request_Count(), 1);
	QCOMPARE(ready.takeFirst().at(4).toList().first().toMap().value("weightKg").toDouble(), 30.0);

	reply.Body = QJsonDocument(QJsonArray{QJsonObject{{"exercise_id", other_exercise}, {"weight_kg", 200}},
	                                      QJsonObject{{"exercise_id", Exercise_Id}, {"weight_kg", 116.67}}})
	                 .toJson();
	server.Enqueue_Response(reply);
	programs.prepareWorkout(2, 4);
	QTRY_COMPARE(ready.size(), 1);
	const STest_Http_Request request = server.Request_At(1);
	QCOMPARE(request.Target, QByteArray("/api/v1/users/") + User_Id.toUtf8() + "/prs");
	QCOMPARE(request.Headers.value("authorization"), QByteArray("Bearer access"));
	const QList<QVariant> args = ready.takeFirst();
	QCOMPARE(args.at(0).toString(), Program_Id);
	QCOMPARE(args.at(1).toInt(), 2);
	QCOMPARE(args.at(2).toInt(), 4);
	const QVariantList rows = args.at(4).toList();
	QCOMPARE(rows.size(), 3);
	QCOMPARE(rows.at(0).toMap().value("weightKg").toDouble(), 93.34);
	QVERIFY(rows.at(0).toMap().value("hasWeight").toBool());
	QCOMPARE(rows.at(1).toMap().value("weightKg").toDouble(), 30.0);
	QVERIFY(!rows.at(2).toMap().value("hasWeight").toBool());
	QCOMPARE(rows.at(2).toMap().value("targetPercent").toDouble(), 80.0);

	reply.Status_Code = 403;
	reply.Body = R"({"key":"forbidden"})";
	server.Enqueue_Response(reply);
	programs.prepareWorkout(2, 4);
	QTRY_COMPARE(ready.size(), 1);
	const QVariantList offline_plan = ready.takeFirst().at(4).toList();
	QVERIFY(!offline_plan.at(0).toMap().value("hasWeight").toBool());
	QCOMPARE(offline_plan.at(1).toMap().value("weightKg").toDouble(), 30.0);
}
//-------------------------------------------------------------------------------------------------------------
void AServer_Programs_VM_Test::exportsLocalProgramAndRetriesStructureWithoutCreatingDuplicates()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	AsToken_Store tokens(0);
	AsAuth_Session session(&http, &tokens);
	SProgram_Test_Repositories repositories(http, session);
	QTemporaryDir directory;
	QVERIFY(repositories.Database.Open(directory.filePath("program-export.sqlite")));
	QVERIFY(session.Adopt_Session({User_Id, "access", "refresh", {}, {}}));

	Program_Model::SProgram local;
	local.ID = Template_Id;
	local.User_Id = "u1";
	local.Title = "Local press";
	local.Term.Weeks_Total = 2;
	QSqlQuery insert(repositories.Database.Sql_Connection());
	QVERIFY(insert.prepare("INSERT INTO exercises(id, title, muscle_group, equipment, created_at) "
	                       "VALUES(?, 'Press', 'chest', 'barbell', '2026-11-01')"));
	insert.addBindValue(Exercise_Id);
	QVERIFY(insert.exec());
	Program_Model::SProgram_Day day;
	day.ID = QUuid::createUuid().toString(QUuid::WithoutBraces);
	day.Program_Id = local.ID;
	day.Title = "Press";
	Program_Model::SDay_Exercise exercise;
	exercise.ID = QUuid::createUuid().toString(QUuid::WithoutBraces);
	exercise.Program_Day_Id = day.ID;
	exercise.Exercise_Id = Exercise_Id;
	exercise.Sets = 3;
	exercise.Reps_Min = 6;
	exercise.Reps_Max = 8;
	Program_Model::SWeek_Slot slot;
	slot.ID = QUuid::createUuid().toString(QUuid::WithoutBraces);
	slot.Program_Id = local.ID;
	slot.Program_Day_Id = day.ID;
	slot.Day_Of_Week = 4;
	slot.Kind = Program_Model::ESlot_Kind::Workout;
	QVERIFY2(repositories.Programs.Insert_Program_Full(local, {}, {day}, {exercise}, {slot}),
	         qPrintable(repositories.Programs.Get_Last_Error()));

	const QByteArray remote = QJsonDocument(QJsonObject{{"id", Program_Id},
	                                                    {"name", local.Title},
	                                                    {"state", "draft"},
	                                                    {"required_measurements", QJsonArray{}}})
	                              .toJson();
	STest_Http_Response reply;
	reply.Status_Code = 201;
	reply.Body = remote;
	server.Enqueue_Response(reply);
	reply.Status_Code = 400;
	reply.Body = R"({"key":"exercise_not_available"})";
	server.Enqueue_Response(reply);
	AsNetwork_Monitor network(0, false);
	network.Update_State(QNetworkInformation::Reachability::Disconnected, false, true);
	{
		Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
		programs.Enable_Background_Sync(&network, local.User_Id);
		QTRY_COMPARE(programs.syncDiagnostics().value("pending").toInt(), 1);
		QCOMPARE(server.Request_Count(), 0);
		network.Update_State(QNetworkInformation::Reachability::Online, false, true);
		QTRY_COMPARE(programs.syncErrorKey(), QString("exercise_not_available"));
		QCOMPARE(server.Request_Count(), 2);
		QCOMPARE(server.Request_At(0).Method, QByteArray("POST"));
		QCOMPARE(server.Request_At(0).Target, QByteArray("/api/v1/programs"));
		QCOMPARE(server.Request_At(1).Method, QByteArray("PUT"));
	}

	reply.Status_Code = 200;
	reply.Body = remote;
	server.Enqueue_Response(reply);
	server.Enqueue_Response(reply);
	Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
	network.Update_State(QNetworkInformation::Reachability::Disconnected, false, true);
	programs.Enable_Background_Sync(&network, local.User_Id);
	QTRY_COMPARE(programs.syncDiagnostics().value("pending").toInt(), 1);
	QCOMPARE(server.Request_Count(), 2);
	QSignalSpy saved(&programs, &Avm_Server_Programs::localProgramSaved);
	network.Update_State(QNetworkInformation::Reachability::Online, false, true);
	QTRY_COMPARE(saved.size(), 1);
	QCOMPARE(saved.first().first().toString(), Program_Id);
	QCOMPARE(server.Request_Count(), 4);
	const QByteArray path = QByteArray("/api/v1/programs/") + Program_Id.toUtf8();
	QCOMPARE(server.Request_At(2).Method, QByteArray("PATCH"));
	QCOMPARE(server.Request_At(2).Target, path);
	const STest_Http_Request structure = server.Request_At(3);
	QCOMPARE(structure.Method, QByteArray("PUT"));
	QCOMPARE(structure.Target, path + "/structure");
	const QJsonObject body = QJsonDocument::fromJson(structure.Body).object();
	QCOMPARE(body.value("days_of_week").toArray(), QJsonArray{4});
	const QJsonArray weeks = body.value("weeks").toArray();
	QCOMPARE(weeks.size(), 2);
	QCOMPARE(weeks.at(0), weeks.at(1));
	const QJsonObject row = weeks.at(0)
	                            .toObject()
	                            .value("days")
	                            .toArray()
	                            .first()
	                            .toObject()
	                            .value("exercises")
	                            .toArray()
	                            .first()
	                            .toObject();
	QCOMPARE(row.value("exercise_id").toString(), Exercise_Id);
	QCOMPARE(row.value("target_reps").toInt(), 6);

	reply.Body = "[" + remote + "]";
	server.Enqueue_Response(reply);
	programs.loadDrafts();
	QTRY_COMPARE(programs.drafts().size(), 1);
	QVERIFY(programs.unlinkedPrograms().isEmpty());
	reply.Body = remote;

	QTRY_COMPARE(programs.syncDiagnostics().value("pending").toInt(), 0);
	server.Enqueue_Response(reply);
	server.Enqueue_Response(reply);
	QVERIFY(repositories.Programs.Change_Profile(local.ID, "Edited press", local.Goal, local.Level));
	QTRY_COMPARE(saved.size(), 2);
	QCOMPARE(server.Request_At(5).Method, QByteArray("PATCH"));
	QCOMPARE(server.Request_At(5).Target, path);
	QCOMPARE(QJsonDocument::fromJson(server.Request_At(5).Body).object().value("name").toString(),
	         QString("Edited press"));
	QCOMPARE(server.Request_At(6).Method, QByteArray("PUT"));
	QTRY_COMPARE(programs.syncDiagnostics().value("pending").toInt(), 0);
	reply.Body.clear();
	server.Enqueue_Response(reply);
	QVERIFY(repositories.Programs.Delete_Draft(local.ID));
	QTRY_COMPARE(server.Request_Count(), 8);
	QTRY_COMPARE(programs.syncDiagnostics().value("pending").toInt(), 0);
	QCOMPARE(server.Request_At(7).Method, QByteArray("DELETE"));
	QCOMPARE(server.Request_At(7).Target, path);
	QString linked_id;
	bool has_link = true;
	QVERIFY(repositories.Programs.Load_Server_Link(local.ID, User_Id, linked_id, has_link));
	QVERIFY(!has_link);

	QVERIFY(session.Adopt_Session({QUuid::createUuid().toString(QUuid::WithoutBraces), "other", "refresh", {}, {}}));
	QTRY_COMPARE(programs.syncErrorKey(), QString("local_programs_owned_by_another_account"));
	QCOMPARE(server.Request_Count(), 8);
}
//-------------------------------------------------------------------------------------------------------------
void AServer_Programs_VM_Test::importsProgramOnceAndKeepsDifferentWeeksWhenEdited()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	AsToken_Store tokens(0);
	AsAuth_Session session(&http, &tokens);
	SProgram_Test_Repositories repositories(http, session);
	QTemporaryDir directory;
	QVERIFY(directory.isValid());
	QVERIFY(repositories.Database.Open(directory.filePath("client.sqlite")));
	AsNetwork_Monitor network(0, false);
	Avm_Server_Programs programs(&session, &repositories.Exercises, &repositories.Programs);
	programs.Enable_Background_Sync(&network, "u1");
	QVERIFY(session.Adopt_Session({User_Id, "access", "refresh", {}, {}}));
	Avm_Program_Catalog catalog(&repositories.Programs);
	QVERIFY(catalog.reload("u1"));

	QJsonObject summary{{"id", Program_Id},
	                    {"name", "Two weeks"},
	                    {"goal", "fitness"},
	                    {"level", "beginner"},
	                    {"state", "draft"},
	                    {"weeks_count", 2},
	                    {"days_of_week", QJsonArray{1}}};
	QJsonObject detail = summary;
	summary.insert("updated_at", "2026-11-16T10:00:00Z");
	detail.insert("updated_at", summary.value("updated_at"));
	QJsonArray weeks;
	for (int week : {1, 2})
	{
		const QJsonObject exercise{{"exercise_id", Exercise_Id},
		                           {"exercise_name", "Press"},
		                           {"sets", 3},
		                           {"target_reps", week == 1 ? 8 : 5},
		                           {"rest_seconds", 90}};
		const QJsonObject day{{"day_of_week", 1}, {"exercises", QJsonArray{exercise}}};
		weeks.append(QJsonObject{{"week_number", week}, {"days", QJsonArray{day}}});
	}
	detail.insert("weeks", weeks);
	STest_Http_Response reply;
	reply.Status_Code = 200;
	reply.Body = QJsonDocument(QJsonArray{summary}).toJson();
	server.Enqueue_Response(reply);
	reply.Body = QJsonDocument(detail).toJson();
	server.Enqueue_Response(reply);
	programs.loadDrafts();

	auto &repository = repositories.Programs;
	QTRY_VERIFY(!repository.Local_Program_For_Server(User_Id, Program_Id).isEmpty());
	const QString local_id = repository.Local_Program_For_Server(User_Id, Program_Id);
	QTRY_COMPARE(catalog.draft_list()->Row_Count(), 1);
	QVERIFY(programs.unlinkedPrograms().isEmpty());
	QVERIFY(repository.Pending_Server_Programs("u1", User_Id).isEmpty());
	Program_Model::SProgram program;
	QVERIFY(repository.Load_Program(local_id, program));
	QCOMPARE(program.Title, QString("Two weeks"));
	QSignalSpy opened(&programs, &Avm_Server_Programs::userProgramReady);
	QVERIFY(programs.openUserProgram(Program_Id));
	QCOMPARE(opened.size(), 1);
	QCOMPARE(opened.first().at(0).toString(), local_id);
	QCOMPARE(server.Request_Count(), 2);

	QVector<Program_Model::SWeek_Slot> week_slots;
	QVERIFY(repository.Load_Schedule(local_id, week_slots));
	const QString day_id = week_slots.first().Program_Day_Id;
	QVector<Program_Model::SDay_Exercise> exercises;
	const QDate start(2026, 11, 16);
	QVERIFY(repository.Load_Day_Exercises(day_id, exercises));
	QCOMPARE(exercises.first().Reps_Min, 8);
	QVERIFY(repository.Load_Server_Week_Exercises(local_id, start, start.addDays(7), day_id, exercises));
	QCOMPARE(exercises.first().Reps_Min, 5);

	QSignalSpy saved(&programs, &Avm_Server_Programs::localProgramSaved);
	server.Enqueue_Response(reply);
	server.Enqueue_Response(reply);
	QVERIFY(repository.Change_Profile(local_id, "Edited plan", program.Goal, program.Level));
	QTRY_COMPARE(saved.size(), 1);
	QCOMPARE(server.Request_Count(), 4);
	const QJsonArray uploaded = QJsonDocument::fromJson(server.Request_At(3).Body).object().value("weeks").toArray();
	const QJsonObject second_day = uploaded.at(1).toObject().value("days").toArray().first().toObject();
	QCOMPARE(second_day.value("exercises").toArray().first().toObject().value("target_reps").toInt(), 5);

	QVERIFY(repository.Set_Measurement_Interval(local_id, 6));
	summary.insert("name", "Edited on another device");
	summary.insert("updated_at", "2026-11-17T10:00:00Z");
	QJsonObject new_exercise = second_day.value("exercises").toArray().first().toObject();
	new_exercise.insert("target_reps", 6);
	new_exercise.insert("target_percent_1rm", 80);
	new_exercise.insert("exercise_name", "Press");
	weeks.replace(
	    0, QJsonObject{{"week_number", 1},
	                   {"days", QJsonArray{QJsonObject{{"day_of_week", 1}, {"exercises", QJsonArray{new_exercise}}}}}});
	detail = summary;
	detail.insert("weeks", weeks);
	reply.Body = QJsonDocument(QJsonArray{summary}).toJson();
	server.Enqueue_Response(reply);
	reply.Body = QJsonDocument(detail).toJson();
	server.Enqueue_Response(reply);
	reply.Body = QJsonDocument(QJsonArray{QJsonObject{{"exercise_id", Exercise_Id}, {"weight_kg", 100}}}).toJson();
	server.Enqueue_Response(reply);
	programs.loadDrafts();
	QTRY_VERIFY(repository.Load_Program(local_id, program) && program.Title == "Edited on another device");
	QVERIFY(repository.Load_Day_Exercises(day_id, exercises));
	QCOMPARE(exercises.first().Reps_Min, 6);
	QCOMPARE(exercises.first().Percent_Of_1rm, 80.0);
	QTRY_COMPARE(repository.Load_Server_Records(local_id).value(Exercise_Id).toDouble(), 100.0);
	int interval = 0;
	QVERIFY(repository.Get_Measurement_Interval(local_id, interval));
	QCOMPARE(interval, 6);
	QVERIFY(repository.Pending_Server_Programs("u1", User_Id).isEmpty());
	QCOMPARE(repository.Local_Program_For_Server(User_Id, Program_Id), local_id);
	QCOMPARE(server.Request_Count(), 7);

	QString copy_id;
	QVERIFY(!repository.Copy_Program("another-user", local_id, copy_id));
	QVERIFY(copy_id.isEmpty());
	QVERIFY(repository.Copy_Program("u1", local_id, copy_id));
	QVERIFY(!copy_id.isEmpty() && copy_id != local_id);
	QVERIFY(repository.Load_Program(copy_id, program));
	QVERIFY(program.Source_Kind == Program_Model::EProgram_Source_Kind::Copy);
	QVERIFY(program.State == Program_Model::EProgram_State::Draft);
	QVERIFY(program.Actual_Start_Date.isEmpty());
	QCOMPARE(program.Revision, 1);
	QVERIFY(repository.Get_Measurement_Interval(copy_id, interval));
	QCOMPARE(interval, 6);
	QVERIFY(repository.Load_Schedule(copy_id, week_slots));
	const QString copy_day = week_slots.first().Program_Day_Id;
	QVERIFY(copy_day != day_id);
	QVERIFY(repository.Load_Day_Exercises(copy_day, exercises));
	QCOMPARE(exercises.first().Reps_Min, 6);
	QVERIFY(repository.Load_Server_Week_Exercises(copy_id, start, start.addDays(7), copy_day, exercises));
	QCOMPARE(exercises.first().Reps_Min, 5);
	QCOMPARE(repository.Local_Program_For_Server(User_Id, Program_Id), local_id);
}
//-------------------------------------------------------------------------------------------------------------
QTEST_GUILESS_MAIN(AServer_Programs_VM_Test)
#include "tst_Server_Programs_VM.moc"
