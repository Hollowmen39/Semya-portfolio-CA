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
