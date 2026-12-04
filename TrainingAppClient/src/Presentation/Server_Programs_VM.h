#pragma once

#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QTimer>
#include <QVariant>

class AExercises_Repository;
class AProgram_Repository;
class AsAuth_Session;
class AsNetwork_Monitor;
class QJsonArray;
class QJsonObject;
struct SHttp_Response;

//-------------------------------------------------------------------------------------------------------------
// Черновики, созданные из серверного каталога, принадлежат текущей сессии.
//-------------------------------------------------------------------------------------------------------------
class Avm_Server_Programs : public QObject
{
	Q_OBJECT
	Q_PROPERTY(bool authenticated READ authenticated NOTIFY changed)
	Q_PROPERTY(bool busy READ busy NOTIFY changed)
	Q_PROPERTY(QString errorKey READ errorKey NOTIFY changed)
	Q_PROPERTY(QVariantList drafts READ drafts NOTIFY changed)
	Q_PROPERTY(QVariantMap draft READ draft NOTIFY changed)
	Q_PROPERTY(QVariantList unlinkedPrograms READ unlinkedPrograms NOTIFY changed)
	Q_PROPERTY(QVariantMap syncDiagnostics READ syncDiagnostics NOTIFY syncChanged)

public:
	explicit Avm_Server_Programs(AsAuth_Session *in_session, AExercises_Repository *in_exercises,
	                             AProgram_Repository *in_programs, QObject *in_parent = 0);

	bool authenticated() const;
	bool busy() const;
	QString errorKey() const;
	QVariantList drafts() const;
	QVariantMap draft() const;
	QVariantList unlinkedPrograms() const;
	QVariantMap syncDiagnostics() const;
	QString syncErrorKey() const;
	void Enable_Background_Sync(AsNetwork_Monitor *in_network, const QString &in_local_user);

	Q_INVOKABLE void loadDrafts();
	Q_INVOKABLE void loadDraft(const QString &in_id);
	Q_INVOKABLE bool openUserProgram(const QString &in_id);
	Q_INVOKABLE void createDraft(const QString &in_template_id, const QVariantList &in_days);
	Q_INVOKABLE void startDraft(const QString &in_id);
	Q_INVOKABLE void finishProgram(const QString &in_id);
	Q_INVOKABLE void deleteDraft(const QString &in_id);
	Q_INVOKABLE void saveRecords(const QString &in_id, const QVariantList &in_records);
	Q_INVOKABLE void prepareWorkout(int in_week, int in_day);

signals:
	void changed();
	void syncChanged();
	void accountChanged();
	void draftCreated(const QString &programId);
	void draftDeleted();
	void userProgramReady(const QString &localProgramId);
	void userProgramNeedsRecords(const QString &serverProgramId);
	void localProgramSaved(const QString &programId);
	void workoutReady(const QString &programId, int week, int day, const QString &title, const QVariantList &plan);

private:
	enum class EOperation
	{
		List,
		Detail,
		Create,
		Start,
		Finish,
		Delete,
		Records,
		Workout_Records,
		Create_Local,
		Patch_Local,
		Put_Local,
		Delete_Local
	};

	void Send_Read(EOperation in_operation, const QString &in_path);
	void Send_Post(EOperation in_operation, const QString &in_path, const QJsonObject &in_body);
	void Send_Mutation(EOperation in_operation, const QByteArray &in_method, const QString &in_path,
	                   const QJsonObject &in_body);
	void Handle_Response(int in_id, const SHttp_Response &in_response);
	void Handle_Local_Save(const SHttp_Response &in_response);
	void Send_Local(EOperation in_operation, const QByteArray &in_method, const QString &in_path,
	                const QJsonObject &in_body);
	void Finish_Local_Save(const QString &in_error, bool in_retry = false);
	void Flush_Local_Programs();
	void Save_Local_Program(const QString &in_id, const QString &in_local_user);
	void Finish_Workout_Plan(const QJsonArray &in_records);
	void Load_Next_Workout_Exercise();
	void Handle_Workout_Exercise(int in_request_id, const QString &in_exercise_id);
	void Fail_Workout_Preparation();
	void Reset_Session();
	QString Import_Program(const QJsonObject &in_row);
	void Pull_Next_Program();
	void Refresh_Personal_Records();

	AsAuth_Session *Session;
	AExercises_Repository *Exercises_Repository;
	AProgram_Repository *Program_Repository;
	QVariantList Drafts;
	QVariantMap Draft;
	QString Error_Key;
	QString Draft_Id;
	QVariantList Workout_Plan;
	QStringList Missing_Workout_Exercises;
	int Workout_Exercise_Request = 0;
	int Workout_Week = 0;
	int Workout_Day = 0;
	EOperation Operation = EOperation::List;
	int Request_Id = 0;
	AsNetwork_Monitor *Network = 0;
	QString Sync_Local_User;
	QTimer Sync_Timer;
	QString Sync_Error;
	QSet<QString> Skipped_Programs;
	int Pending_Count = 0;
	int Local_Request = 0;
	int Local_Revision = 0;
	int Pull_Request = 0;
	int Records_Request = 0;
	QString Pull_Program_Id;
	QList<QPair<QString, QString>> Programs_To_Pull;
	bool Server_List_Loaded = false;
	bool Server_List_Requested = false;
	bool Open_In_Library = false;
	EOperation Local_Operation = EOperation::Create_Local;
	QString Local_Program_Id;
	QString Local_Account;
	QString Local_Server_Id;
	QJsonObject Local_Structure;
};
//-------------------------------------------------------------------------------------------------------------
