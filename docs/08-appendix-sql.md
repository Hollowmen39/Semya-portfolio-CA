## Приложение 1. Вставка данных

Примеры для PostgreSQL, запускаются по порядку на пустых таблицах из раздела 5.

```sql
-- Роли
INSERT INTO family_roles (code, description) VALUES
('owner',  'Владелец: приглашает участников и задает лимиты'),
('member', 'Участник: заказывает в пределах лимита');

-- Пользователи: владелец и приглашенный
INSERT INTO users (user_id, first_action) VALUES
('u_1024', 'family_created'),
('u_2048', 'invitation_received');

-- Группа и ее владелец
WITH f AS (
    INSERT INTO families (owner_id) VALUES ('u_1024') RETURNING id
), m AS (
    INSERT INTO family_members (family_id, user_id, role_id)
    SELECT f.id, 'u_1024', r.id FROM f, family_roles r WHERE r.code = 'owner'
    RETURNING id
)
INSERT INTO family_member_events (member_id, event_type, actor_id)
SELECT id, 'joined', 'u_1024' FROM m;

-- Приглашение на 72 часа
INSERT INTO family_invitations (family_id, invited_by, invitee_user_id, expires_at)
SELECT id, owner_id, 'u_2048', now() + interval '72 hours'
FROM families WHERE owner_id = 'u_1024' AND status = 'active';
```

## Приложение 2. Изменение данных

```sql
-- 1. Участник принял приглашение: статус, запись участника, событие для Kafka
WITH i AS (
    UPDATE family_invitations
    SET status = 'accepted', responded_at = now()
    WHERE invitee_user_id = 'u_2048' AND status = 'sent' AND expires_at > now()
    RETURNING family_id, invitee_user_id
), m AS (
    INSERT INTO family_members (family_id, user_id, role_id)
    SELECT i.family_id, i.invitee_user_id, r.id
    FROM i, family_roles r WHERE r.code = 'member'
    RETURNING id, user_id
)
INSERT INTO family_member_events (member_id, event_type, actor_id, event_id, event_sent)
SELECT id, 'joined', user_id, gen_random_uuid(), false FROM m;

-- 2. Kafka подтвердила запись
UPDATE family_member_events
SET event_sent = true
WHERE event_type = 'joined' AND event_sent = false;

-- 3. Владелец задает новый лимит: старый закрывается, создается новый
BEGIN;
UPDATE family_limits l
SET valid_to = now()
FROM family_members m
WHERE l.member_id = m.id AND m.user_id = 'u_2048' AND m.status = 'active'
  AND l.limit_type = 'spending' AND l.valid_to IS NULL;

INSERT INTO family_limits (member_id, set_by, limit_type, amount)
SELECT m.id, f.owner_id, 'spending', 5000.00
FROM family_members m
JOIN families f ON f.id = m.family_id
WHERE m.user_id = 'u_2048' AND m.status = 'active';
COMMIT;

-- 4. Истекли приглашения без ответа
UPDATE family_invitations
SET status = 'expired', responded_at = now()
WHERE status = 'sent' AND expires_at <= now();
```

## Приложение 3. Выборка данных

```sql
-- 1. Состав группы: лимит, потрачено и остаток по каждому участнику
SELECT m.user_id,
       r.code AS role,
       cur.amount AS limit_amount,
       COALESCE(s.spent, 0) AS spent,
       CASE WHEN cur.amount IS NOT NULL
            THEN GREATEST(cur.amount - COALESCE(s.spent, 0), 0) END AS remaining
FROM family_members m
JOIN families f ON f.id = m.family_id
JOIN family_roles r ON r.id = m.role_id
LEFT JOIN family_limits cur
       ON cur.member_id = m.id AND cur.limit_type = 'spending' AND cur.valid_to IS NULL
LEFT JOIN LATERAL (
    SELECT sum(u.amount) AS spent
    FROM limit_usages u
    JOIN family_limits l ON l.id = u.limit_id
    WHERE l.member_id = m.id AND l.limit_type = 'spending'
) s ON true
WHERE f.owner_id = 'u_1024' AND f.status = 'active' AND m.status = 'active';

-- 2. Приглашения группы с оставшимся временем действия
SELECT i.invitee_user_id, i.status,
       GREATEST(i.expires_at - now(), interval '0') AS time_left
FROM family_invitations i
JOIN families f ON f.id = i.family_id
WHERE f.owner_id = 'u_1024'
ORDER BY i.created_at DESC;

-- 3. Неотправленные события для повторной публикации (раз в 5 минут)
SELECT e.event_id, m.family_id, m.id AS member_id, m.user_id, f.owner_id, m.joined_at
FROM family_member_events e
JOIN family_members m ON m.id = e.member_id
JOIN families f ON f.id = m.family_id
WHERE e.event_type = 'joined' AND e.event_sent = false;
```

---

[← 7. Итоги](07-results.md) | [README](../README.md) | [9. ТЗ на бэкенд →](09-backend-spec.md)
