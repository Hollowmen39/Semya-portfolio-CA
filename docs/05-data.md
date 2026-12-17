## 5. Данные

База состоит из 8 таблиц; центральная — family_members, она связывает пользователя, группу и роль. Персональные данные берутся из сервиса профилей по user_id. Записи физически не удаляются.

### 5.1. ER-диаграмма

![Схема 2. ER-диаграмма базы данных фичи «Семья»](../images/er-diagram.png)

Схема 2. ER-диаграмма базы данных фичи «Семья»

### 5.2. Описание таблиц

**users** — пользователи, взаимодействовавшие с фичей: создали группу, получили приглашение или открыли раздел. Персональные данные берутся из сервиса профилей.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| user_id | VARCHAR(20) | PK | u_2048 |
| first_interaction_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | 2026-11-18 12:01:00+03 |
| last_interaction_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | 2026-11-20 10:15:00+03 |
| is_active | BOOLEAN | NOT NULL, DEFAULT true | true |
| first_action | VARCHAR(30) | NOT NULL, CHECK: family_created / invitation_received / feature_opened | invitation_received |

**families** — семейные группы, у каждой один владелец.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| id | INTEGER | PK | 1 |
| owner_id | VARCHAR(20) | FK → users.user_id, NOT NULL | u_1024 |
| max_members | INTEGER | NOT NULL, DEFAULT 5, CHECK > 0 | 5 |
| status | VARCHAR(20) | NOT NULL, DEFAULT 'active', CHECK: active / deleted | active |
| created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | 2026-11-18 12:00:00+03 |
| deleted_at | TIMESTAMPTZ |  | пусто, пока группа действует |

**family_roles** — справочник ролей внутри группы.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| id | INTEGER | PK | 1 |
| code | VARCHAR(20) | NOT NULL, UNIQUE | owner |
| description | TEXT |  | Владелец группы: приглашает и удаляет участников, задает лимиты |

**family_members** — связь пользователя, группы и роли, текущее состояние участника. UNIQUE (family_id, user_id) для активных записей.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| id | INTEGER | PK | 10 |
| family_id | INTEGER | FK → families.id, NOT NULL | 1 |
| user_id | VARCHAR(20) | FK → users.user_id, NOT NULL | u_2048 |
| role_id | INTEGER | FK → family_roles.id, NOT NULL | 2 |
| status | VARCHAR(20) | NOT NULL, DEFAULT 'active', CHECK: active / left / removed | active |
| joined_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | 2026-11-18 12:05:00+03 |
| left_at | TIMESTAMPTZ | CHECK: left_at > joined_at | пусто, пока участник в группе |

**family_member_events** — журнал действий по участникам. Поля event_id и event_sent нужны для надежной отправки в Kafka.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| id | INTEGER | PK | 301 |
| member_id | INTEGER | FK → family_members.id, NOT NULL | 10 |
| event_type | VARCHAR(20) | NOT NULL, CHECK: joined / role_changed / left / removed | joined |
| actor_id | VARCHAR(20) | FK → users.user_id, NOT NULL | u_2048 |
| event_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | 2026-11-18 12:05:00+03 |
| event_id | UUID | заполняется для joined | 6f1c2a9e-3b7d-4e58-a1c4-9d0e5b7f2a13 |
| event_sent | BOOLEAN | false при создании записи joined | false |

**family_invitations** — приглашения в группу.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| id | INTEGER | PK | 100 |
| family_id | INTEGER | FK → families.id, NOT NULL | 1 |
| invited_by | VARCHAR(20) | FK → users.user_id, NOT NULL | u_1024 |
| invitee_user_id | VARCHAR(20) | FK → users.user_id, NOT NULL | u_2048 |
| status | VARCHAR(20) | NOT NULL, DEFAULT 'sent', CHECK: sent / accepted / declined / expired / cancelled | accepted |
| created_at | TIMESTAMPTZ | NOT NULL, DEFAULT now() | 2026-11-18 12:01:00+03 |
| expires_at | TIMESTAMPTZ | NOT NULL, CHECK: expires_at > created_at | 2026-11-21 12:01:00+03 |
| responded_at | TIMESTAMPTZ |  | 2026-11-18 12:05:00+03 |

**family_limits** — лимиты участников с историей изменений.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| id | INTEGER | PK | 7 |
| member_id | INTEGER | FK → family_members.id, NOT NULL | 10 |
| set_by | VARCHAR(20) | FK → users.user_id, NOT NULL | u_1024 |
| limit_type | VARCHAR(20) | NOT NULL | spending |
| amount | NUMERIC(12,2) | NOT NULL, CHECK >= 0 | 5000.00 |
| valid_from | TIMESTAMPTZ | NOT NULL, DEFAULT now() | 2026-11-18 12:10:00+03 |
| valid_to | TIMESTAMPTZ | CHECK: valid_to > valid_from | пусто, пока лимит действует |

**limit_usages** — расход лимита по операциям участника.

| Столбец | Тип | Ограничения | Пример |
| --- | --- | --- | --- |
| id | INTEGER | PK | 501 |
| limit_id | INTEGER | FK → family_limits.id, NOT NULL | 7 |
| amount | NUMERIC(12,2) | NOT NULL, CHECK > 0 | 1200.00 |
| operation_at | TIMESTAMPTZ | NOT NULL | 2026-11-18 14:00:00+03 |

### 5.3. Правила заполнения

- expires_at = created_at + 72 часа (БР-6).
- responded_at заполняется, когда статус приглашения меняется с sent.
- У участника не больше одного действующего лимита каждого типа: valid_to пустое.
- При изменении лимита старая строка закрывается и создается новая.
- Остаток = лимит минус учтенные расходы; при смене лимита расходы не обнуляются (БР-4).
- Участник уникален в группе среди активных записей: (family_id, user_id).

---

[← 4. Архитектура](04-architecture.md) | [README](../README.md) | [6. Интеграции →](06-integrations.md)
