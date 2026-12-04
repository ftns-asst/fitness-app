#include "Data/Database/Sql_Database.h"
#include "Data/Exercises/Exercises_Repository.h"
#include "Data/Network/Http_Client.h"
#include "Presentation/Default_Programs_VM.h"
#include "Support/Test_Http_Server.h"

#include <QTemporaryDir>
#include <QtTest>

class ADefault_Programs_VM_Test : public QObject
{
	Q_OBJECT

private slots:
	void publicFiltersAndDetail();
	void acceptsDeployedDetailFormat();
	void opensLiveCatalogDetails();
	void distinguishesEmptyCatalogFromMalformedResponse();
	void newerFilterIgnoresLateResponse();
	void loadsSelectedWeekImagesFromThePublicCatalog();
};

//-------------------------------------------------------------------------------------------------------------
void ADefault_Programs_VM_Test::publicFiltersAndDetail()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	Avm_Default_Programs catalog(&http);
	const QString id = "068a58aa-9345-4a1c-b951-e19894566198";
	const QByteArray row =
	    R"({"id":"068a58aa-9345-4a1c-b951-e19894566198","name":"Upper","weeks_count":2,"days_per_week":2})";
	STest_Http_Response response;
	response.Body = "[" + row + "]";
	server.Enqueue_Response(response);

	catalog.load("strength", "beginner", {1, 4});
	QTRY_VERIFY(catalog.loaded());
	QCOMPARE(server.Request_At(0).Target,
	         QByteArray("/api/v1/default-programs?goal=strength&level=beginner&day_of_week=1&day_of_week=4"));
	QVERIFY(!server.Request_At(0).Headers.contains("authorization"));
	QCOMPARE(catalog.programs().first().toMap().value("id").toString(), id);

	response.Body = row.chopped(1) +
	                R"(,"workouts":[{"week_number":1,"order_index":0,"template":{"name":"Upper","exercises":[]}}]})";
	server.Enqueue_Response(response);
	catalog.loadDetail(id);
	QTRY_VERIFY(!catalog.detailLoading());
	QCOMPARE(server.Request_At(1).Target, QByteArray("/api/v1/default-programs/") + id.toUtf8());
	QCOMPARE(catalog.detail().value("workouts").toList().size(), 1);
}
//-------------------------------------------------------------------------------------------------------------
void ADefault_Programs_VM_Test::acceptsDeployedDetailFormat()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	Avm_Default_Programs catalog(&http);
	const QString id = "068a58aa-9345-4a1c-b951-e19894566198";
	STest_Http_Response response;
	response.Body = R"({"id":"068a58aa-9345-4a1c-b951-e19894566198","name":"Upper",
		"weeks_count":2,"days_per_week":1,"days":[{"week_number":2,"order_index":0,
		"workout_template":{"name":"Press","exercises":[{"sets":3,"target_reps":8,"target_percent_1rm":65}]}}]})";
	server.Enqueue_Response(response);
	catalog.loadDetail(id);
	QTRY_VERIFY(!catalog.detailLoading());
	QVERIFY(catalog.detailErrorKey().isEmpty());
	const QVariantList workouts = catalog.detail().value("workouts").toList();
	QCOMPARE(workouts.size(), 1);
	const QVariantMap workout = workouts.first().toMap();
	QCOMPARE(workout.value("week_number").toInt(), 2);
	const QVariantMap workout_template = workout.value("template").toMap();
	QCOMPARE(workout_template.value("name").toString(), QString("Press"));
	QCOMPARE(workout_template.value("exercises").toList().first().toMap().value("target_percent_1rm").toInt(), 65);
}
//-------------------------------------------------------------------------------------------------------------
void ADefault_Programs_VM_Test::opensLiveCatalogDetails()
{
	const QString api_url = qEnvironmentVariable("TRAINING_APP_TEST_LIVE_API");
	if (api_url.isEmpty())
		QSKIP("Set TRAINING_APP_TEST_LIVE_API to check the public catalog against a deployed API.");

	AsHttp_Client http{QUrl(api_url)};
	Avm_Default_Programs catalog(&http);
	catalog.load({}, {}, {});
	QTRY_VERIFY(!catalog.loading());
	QVERIFY2(catalog.loaded(), qPrintable(catalog.errorKey()));
	const QVariantList programs = catalog.programs();
	QVERIFY(!programs.isEmpty());
	for (const QVariant &program : programs)
	{
		const QString id = program.toMap().value("id").toString();
		catalog.loadDetail(id);
		QTRY_VERIFY(!catalog.detailLoading());
		QVERIFY2(catalog.detailErrorKey().isEmpty(), qPrintable(id + ": " + catalog.detailErrorKey()));
		QCOMPARE(catalog.detail().value("id").toString(), id);
		QVERIFY(catalog.detail().contains("workouts"));
	}
	qInfo() << "Opened program details:" << programs.size();
}
//-------------------------------------------------------------------------------------------------------------
void ADefault_Programs_VM_Test::distinguishesEmptyCatalogFromMalformedResponse()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	Avm_Default_Programs catalog(&http);
	STest_Http_Response response;
	response.Body = "[]";
	server.Enqueue_Response(response);

	catalog.load("", "", {});
	QTRY_VERIFY(catalog.loaded());
	QVERIFY(catalog.programs().isEmpty());

	response.Body = "[{}]";
	server.Enqueue_Response(response);
	catalog.load("", "", {});
	QTRY_VERIFY(!catalog.loading());
	QVERIFY(!catalog.loaded());
	QCOMPARE(catalog.errorKey(), QString("undefined_error"));
}
//-------------------------------------------------------------------------------------------------------------
void ADefault_Programs_VM_Test::newerFilterIgnoresLateResponse()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	Avm_Default_Programs catalog(&http);
	STest_Http_Response response;
	response.Body = "[{}]";
	response.Delay_Ms = 250;
	server.Enqueue_Response(response);
	response.Body = "[]";
	response.Delay_Ms = 0;
	server.Enqueue_Response(response);

	QSignalSpy replies(&http, &AsHttp_Client::requestFinished);
	catalog.load("strength", "", {});
	QTRY_COMPARE(server.Request_Count(), 1);
	catalog.load("fitness", "", {});
	QTRY_COMPARE(replies.size(), 2);
	QVERIFY(catalog.loaded());
	QVERIFY(catalog.errorKey().isEmpty());
}
//-------------------------------------------------------------------------------------------------------------
void ADefault_Programs_VM_Test::loadsSelectedWeekImagesFromThePublicCatalog()
{
	ATest_Http_Server server;
	QVERIFY(server.Start());
	AsHttp_Client http(server.Base_URL().resolved(QUrl("/api/v1")));
	QTemporaryDir directory;
	QVERIFY(directory.isValid());
	AsSql_Database database;
	QVERIFY(database.Open(directory.filePath("plan-media.sqlite")));
	AExercises_Repository exercises(&http, 0, &database);
	Avm_Default_Programs catalog(&http, &exercises);
	const QString program_id = "068a58aa-9345-4a1c-b951-e19894566198";
	const QString press_id = "aaaaaaaa-1111-2222-3333-444444444444";
	const QString squat_id = "bbbbbbbb-1111-2222-3333-444444444444";
	STest_Http_Response response;
	response.Body = R"({"id":"068a58aa-9345-4a1c-b951-e19894566198","name":"Upper","weeks_count":2,
		"workouts":[{"week_number":1,"template":{"exercises":[
			{"exercise_id":"aaaaaaaa-1111-2222-3333-444444444444","exercise_name":"Press"},
			{"exercise_id":"aaaaaaaa-1111-2222-3333-444444444444","exercise_name":"Press"}]}},
			{"week_number":2,"template":{"exercises":[
			{"exercise_id":"bbbbbbbb-1111-2222-3333-444444444444","exercise_name":"Squat"}]}}]})";
	server.Enqueue_Response(response);
	catalog.loadDetail(program_id);
	QTRY_VERIFY(!catalog.detailLoading());
	QVERIFY(catalog.detailErrorKey().isEmpty());

	response.Body = R"([{"id":"cccccccc-1111-2222-3333-444444444444","name":"Press"},
		{"id":"aaaaaaaa-1111-2222-3333-444444444444","name":"Press",
		"media":{"type":"image","presignedUrl":"https://minio.example/press.jpg"}}])";
	server.Enqueue_Response(response);
	catalog.loadWeekImages(1);
	QTRY_COMPARE(QUrl(catalog.exerciseImages().value(press_id).toString()).path(), QString("/press.jpg"));
	QCOMPARE(server.Request_Count(), 2);
	QVERIFY(server.Request_At(1).Target.contains("search=Press"));
	QVERIFY(!server.Request_At(1).Headers.contains("authorization"));

	response.Body = R"([{"id":"bbbbbbbb-1111-2222-3333-444444444444","name":"Squat",
		"media":{"type":"video","presignedUrl":"https://minio.example/squat.mp4"}}])";
	server.Enqueue_Response(response);
	catalog.loadWeekImages(2);
	QTRY_COMPARE(exercises.Media_For(squat_id).Type, QString("video"));
	QVERIFY(catalog.exerciseImages().isEmpty());
	catalog.loadWeekImages(1);
	QVERIFY(catalog.exerciseImages().contains(press_id));
	QCOMPARE(server.Request_Count(), 3);
}
//-------------------------------------------------------------------------------------------------------------
QTEST_GUILESS_MAIN(ADefault_Programs_VM_Test)
#include "tst_Default_Programs_VM.moc"
