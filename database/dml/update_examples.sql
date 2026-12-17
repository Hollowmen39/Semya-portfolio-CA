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
