#pragma once

#include "Data/Program/Program_Repository_Base.h"
#include "Domain/Program_Service.h"
#include "Domain/Program_Template_Service.h"

#include <QHash>
#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QVector>

using namespace Program_Model;

//-------------------------------------------------------------------------------------------------------------
// Локальный репозиторий модели программы (срез W3, issue 23). Оркестрирует
// programs / goal_targets / program_schedule / program_days /
// program_day_exercises / program_revisions поверх AsSql_Database.
//
// Правки разделов (цели, срок, расписание, дни, состояние) транзакционны:
// валидируют вход, инкрементируют programs.revision и пишут строку
// program_revisions со снимком СТАРОГО состояния раздела. Снимок —
// единственное место, где сохраняется история плана: при замене дней FK
// переводит ссылки фактов (workouts/sets) в NULL, поэтому adherence и
// объяснение статистики считаются по журналам ревизий (`02-program-model.md`
// §3.9). Отсутствие снимка откатывает правку (Require_Snapshot): журнал
// без старого состояния бесполезен. Восстановление по снимку (откат) — W5.
//
// Read-only-состояния (completed/cancelled/archived) правки структуры
// отвергают (инвариант 24 §4, Is_Read_Only_State в базе). Ошибки —
// возврат false + Get_Last_Error(); журнал ревизий и оптимистическая
// блокировка — общие для всех репозиториев (AProgram_Repository_Base).
//-------------------------------------------------------------------------------------------------------------
class AProgram_Repository : public AProgram_Repository_Base,
                            public AProgram_Repository_Port,
                            public AProgram_Template_Repository_Port
{
	Q_OBJECT

public:
	explicit AProgram_Repository(AsSql_Database *in_database, QObject *in_parent = 0);
	QString Get_Last_Error() const override
	{
		return AProgram_Repository_Base::Get_Last_Error();
	}

	// Чтение. Отсутствие строки — false, детали — Get_Last_Error().
	bool Insert_Template_Draft(const QString &in_user_id, const SProgram_Template_Draft &in_draft) override;
	bool Copy_Program(const QString &in_user_id, const QString &in_program_id, QString &out_id);
	bool Set_Rep_Tolerance(const QString &in_program_id, int in_tolerance);
	bool Load_Program(const QString &in_program_id, SProgram &out_program);
	bool Load_Program_Full(const QString &in_program_id, SProgram &out_program, QVector<SGoal_Target> &out_targets,
	                       QVector<SProgram_Day> &out_days, QVector<SDay_Exercise> &out_exercises,
	                       QVector<SWeek_Slot> &out_slots);
	bool Get_Active_Program_Id(const QString &in_user_id, QString &out_program_id);
	// Шаг расписания замеров программы в днях (FR-T7, схема v10). Это
	// настройка, а не структура плана: версия программы не растёт, а прежние
	// программы получают значение по умолчанию (3 дня).
	bool Get_Measurement_Interval(const QString &in_program_id, int &out_interval_days);
	bool Set_Measurement_Interval(const QString &in_program_id, int in_interval_days);
	// Список всех программ пользователя (каталог, срез S1). Отличие от
	// Load_Program: отсутствие строк — не ошибка, а пустой список. Каталог на
	// первом запуске обязан звать создать программу, поэтому «нет ни одной
	// программы» — нормальное состояние, в отличие от промаха по id.
	// Порядок — по убыванию updated_at: первой идёт та, которую трогали последней.
	bool Load_Programs(const QString &in_user_id, QVector<SProgram> &out_programs);
	bool Load_Goal_Targets(const QString &in_program_id, QVector<SGoal_Target> &out_targets);
	bool Load_Days(const QString &in_program_id, QVector<SProgram_Day> &out_days);
	bool Load_Day_Exercises(const QString &in_program_day_id, QVector<SDay_Exercise> &out_exercises);
	bool Load_Schedule(const QString &in_program_id, QVector<SWeek_Slot> &out_slots);

	// Названия упражнений по их id. Карточка дня показывает название, а не
	// внутренний идентификатор; собственный репозиторий упражнений появится
	// в фазе B (issue 23), пока нужен только этот срез данных.
	bool Load_Exercise_Titles(const QVector<QString> &in_exercise_ids, QHash<QString, QString> &out_titles);
	bool Load_Server_Link(const QString &in_local_id, const QString &in_account, QString &out_id, bool &out_exists);
	bool Reserve_Server_Link(const QString &in_local_id, const QString &in_account);
	bool Resolve_Server_Link(const QString &in_local_id, const QString &in_account, const QString &in_id);
	bool Remove_Server_Link(const QString &in_account, const QString &in_server_id);
	bool Claim_Program_Sync_Owner(const QString &in_local_user, const QString &in_account);
	QStringList Pending_Server_Programs(const QString &in_local_user, const QString &in_account);
	QStringList Linked_Server_Ids(const QString &in_account);
	int Unconfirmed_Server_Creates(const QString &in_account);
	bool Mark_Server_Revision(const QString &in_local_id, const QString &in_account, int in_revision,
	                          const QJsonObject &in_snapshot = {});
	QStringList Pending_Server_Deletions(const QString &in_account);
	bool Clear_Server_Deletion(const QString &in_account, const QString &in_server_id);
	bool Queue_Server_Deletion(const QString &in_account, const QString &in_server_id);
	QVariantList Read_Server_Catalog(const QString &in_account);
	bool Save_Server_Catalog(const QString &in_account, const QVariantList &in_programs);
	QString Local_Program_For_Server(const QString &in_account, const QString &in_server_id);
	QJsonObject Server_Program_Snapshot(const QString &in_local_id);
	bool Save_Server_Records(const QString &in_account, const QJsonObject &in_records);
	QJsonObject Load_Server_Records(const QString &in_local_id);
	bool Should_Pull_Server_Program(const QString &in_account, const QString &in_server_id,
	                                const QString &in_updated_at);
	bool Load_Server_Week_Exercises(const QString &in_local_id, const QDate &in_start, const QDate &in_date,
	                                const QString &in_day_id, QVector<SDay_Exercise> &out_exercises);
	static SDay_Exercise Decode_Server_Exercise(const QJsonObject &in_row, const QString &in_day_id, int in_order);
	bool Import_Server_Program(const SProgram &in_program, const QVector<SProgram_Day> &in_days,
	                           const QVector<SDay_Exercise> &in_exercises, const QVector<SWeek_Slot> &in_slots,
	                           const QString &in_account, const QJsonObject &in_snapshot);
	bool Merge_Server_Program(const SProgram &in_program, const QVector<SProgram_Day> &in_days,
	                          const QVector<SDay_Exercise> &in_exercises, const QVector<SWeek_Slot> &in_slots,
	                          const QString &in_account, const QJsonObject &in_snapshot, bool in_structure_changed);

	// Запись. Created_At/Updated_At штампуются репозиторием, если пусты.
	// Insert_Program пишет журнал с ревизией in_program.Revision.
	bool Insert_Program(const SProgram &in_program);
	// Создание полной программы одной транзакцией и одной начальной ревизией.
	bool Insert_Program_Full(const SProgram &in_program, const QVector<SGoal_Target> &in_targets,
	                         const QVector<SProgram_Day> &in_days, const QVector<SDay_Exercise> &in_exercises,
	                         const QVector<SWeek_Slot> &in_slots) override;
	bool Replace_Goal_Targets(const QString &in_program_id, const QVector<SGoal_Target> &in_targets);
	bool Change_Term(const QString &in_program_id, const STerm &in_term);
	// Паспортные поля программы: название, цель и уровень. Отдельный метод,
	// а не Replace_Structure: структура и описание меняются независимо, и
	// правка заголовка не должна была бы трогать дни и предписания.
	bool Change_Profile(const QString &in_program_id, const QString &in_title, EProgram_Goal in_goal,
	                    EProgram_Level in_level);
	bool Replace_Schedule(const QString &in_program_id, const QVector<SWeek_Slot> &in_slots);
	bool Replace_Structure(const QString &in_program_id, const QVector<SProgram_Day> &in_days,
	                       const QVector<SDay_Exercise> &in_exercises, const QVector<SWeek_Slot> &in_slots,
	                       ERevision_Reason in_reason, const QString &in_summary);
	// Переходы состояний — только по §3.1: draft→active, active→paused→active,
	// active→completed|cancelled, completed|cancelled→archived. Активация
	// заполняет actual_start_date, если она пуста. Инкремент ревизии — с
	// оптимистичной проверкой (как во всех правках).
	bool Change_State(const QString &in_program_id, EProgram_State in_new_state) override;
	// Включение программы при инварианте «одна активная на пользователя»
	// (§2.3): прежняя активная переводится в паузу той же транзакцией, её
	// идентификатор возвращается наружу. Повторная активация активной
	// программы — не ошибка и ничего не меняет.
	bool Activate_Exclusive(const QString &in_program_id, QString &out_paused_program_id) override;

	// Удаление черновика (§3.1): брошенное создание не копится в каталоге
	// вечно. Удалять разрешено только Draft: активную программу пользователь
	// из редактора не удаляет — её состояния меняются переходами §3.1.
	// Дочерние строки (цели, дни, предписания, расписание, правила, журнал
	// ревизий) снимает каскад FK (`02-program-model.md` §3.2).
	bool Delete_Draft(const QString &in_program_id);

signals:
	void programsChanged();

private:
	bool Commit_Program_Change();
	bool Insert_Program_Draft(const SProgram_Template_Draft &in_draft, bool in_seed_exercises,
	                          const QJsonObject &in_week_plan = {});
	bool Cache_Server_Exercise_Titles(const QJsonObject &in_snapshot);
	bool Update_Program_Clock(const QString &in_program_id);
	bool Insert_Program_Full_Internal(const SProgram &in_program, const QVector<SGoal_Target> &in_targets,
	                                  const QVector<SProgram_Day> &in_days, const QVector<SDay_Exercise> &in_exercises,
	                                  const QVector<SWeek_Slot> &in_slots, bool in_manage_transaction);
	bool Check_Editable(const QString &in_program_id, SProgram &out_program);
	// Предписания всех дней программы одним запросом: используется
	// Load_Program_Full, где цикл с запросом на каждый день давал N+1.
	bool Load_Day_Exercises_By_Days(const QVector<SProgram_Day> &in_days, QVector<SDay_Exercise> &out_exercises);
	bool Insert_Targets_Internal(const QString &in_program_id, const QVector<SGoal_Target> &in_targets);
	bool Insert_Days_Internal(const QString &in_program_id, const QVector<SProgram_Day> &in_days,
	                          bool in_update = false);
	bool Insert_Day_Exercises_Internal(const QVector<SDay_Exercise> &in_exercises, bool in_update = false);
	bool Insert_Slots_Internal(const QString &in_program_id, const QVector<SWeek_Slot> &in_slots);
	// Валидация по §4: инвариант 8 (непустые цели активной измеримой
	// программы), инвариант 9 (direction ↔ start/target), инварианты 2, 3,
	// 5, 6 для расписания и структуры.
	bool Validate_Targets(const SProgram &in_program, const QVector<SGoal_Target> &in_targets);
	bool Check_Goal_Direction(const SGoal_Target &in_target);
	bool Validate_Structure(ESchedule_Kind in_kind, const QVector<SProgram_Day> &in_days,
	                        const QVector<SDay_Exercise> &in_exercises, const QVector<SWeek_Slot> &in_slots);
	bool Validate_Days(const QVector<SProgram_Day> &in_days, QSet<QString> &out_day_ids);
	bool Validate_Day_Exercises(const QVector<SDay_Exercise> &in_exercises, const QSet<QString> &in_day_ids);
	bool Validate_Slots(ESchedule_Kind in_kind, const QVector<SWeek_Slot> &in_slots, const QSet<QString> &in_day_ids);
	bool Validate_Slot_Day(const SWeek_Slot &in_slot, const QSet<QString> &in_day_ids);
	// Позиция слота в расписании: ISO-день недели либо индекс ротации.
	int Slot_Position(ESchedule_Kind in_kind, const SWeek_Slot &in_slot) const;

	QString Build_Goal_Targets_Snapshot(const QString &in_program_id);
	QString Build_Schedule_Snapshot(const QString &in_program_id);
	QString Build_Structure_Snapshot(const QString &in_program_id);
	// Снимок обязателен для каждой правки с журналом: пустой (ошибка
	// чтения старого состояния) → откат, а не тихая запись без истории.
	bool Require_Snapshot(const QString &in_snapshot, const QString &in_section);
};
//-------------------------------------------------------------------------------------------------------------
