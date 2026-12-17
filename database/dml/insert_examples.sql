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
