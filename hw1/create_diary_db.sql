-- 1. Удаление существующих таблиц
DROP TABLE IF EXISTS submissions CASCADE;
DROP TABLE IF EXISTS submission_statuses CASCADE;
DROP TABLE IF EXISTS assignments CASCADE;
DROP TABLE IF EXISTS attendance CASCADE;
DROP TABLE IF EXISTS attendance_statuses CASCADE;
DROP TABLE IF EXISTS lessons CASCADE;
DROP TABLE IF EXISTS courses CASCADE;
DROP TABLE IF EXISTS users CASCADE;
DROP TABLE IF EXISTS roles CASCADE;

-- 2. Удаление представлений
DROP VIEW IF EXISTS v_course_leaderboard;
DROP VIEW IF EXISTS v_pending_reviews;
DROP VIEW IF EXISTS v_attendance_stats;
DROP VIEW IF EXISTS v_student_grades;

-- 3. Удаление триггеров
DROP TRIGGER IF EXISTS trg_check_course_teacher ON courses;
DROP TRIGGER IF EXISTS trg_check_attendance_student ON attendance;
DROP TRIGGER IF EXISTS trg_check_submission_student ON submissions;
DROP TRIGGER IF EXISTS trg_submission_lifecycle ON submissions;

-- 4. Удаление функций
DROP FUNCTION IF EXISTS fn_check_teacher_role();
DROP FUNCTION IF EXISTS fn_check_student_role();
DROP FUNCTION IF EXISTS fn_process_submission();

-- 5. Таблица ролей пользователей
CREATE TABLE roles (
    id SERIAL PRIMARY KEY,
    name VARCHAR(50) UNIQUE NOT NULL
);

-- Базовые роли
INSERT INTO roles (name) VALUES ('teacher'), ('student');

-- 6. Таблица пользователей (преподаватели и студенты)
CREATE TABLE users (
    id SERIAL PRIMARY KEY,
    last_name VARCHAR(100) NOT NULL,
    first_name VARCHAR(100) NOT NULL,
    middle_name VARCHAR(100),
    email VARCHAR(150) UNIQUE NOT NULL,
    role_id INTEGER NOT NULL,
    registered_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_user_role
        FOREIGN KEY (role_id) REFERENCES roles(id) ON DELETE RESTRICT
);

-- 7. Таблица курсов
CREATE TABLE courses (
    id SERIAL PRIMARY KEY,
    title VARCHAR(200) NOT NULL,
    description TEXT,
    teacher_id INTEGER NOT NULL,
    CONSTRAINT fk_course_teacher
        FOREIGN KEY (teacher_id) REFERENCES users(id) ON DELETE CASCADE
);

-- 8. Таблица занятий (для учёта посещаемости)
CREATE TABLE lessons (
    id SERIAL PRIMARY KEY,
    course_id INTEGER NOT NULL,
    topic VARCHAR(255) NOT NULL,
    lesson_date DATE NOT NULL,
    CONSTRAINT fk_lesson_course
        FOREIGN KEY (course_id) REFERENCES courses(id) ON DELETE CASCADE
);

-- 9. Таблица статусов посещаемости
CREATE TABLE attendance_statuses (
    id SERIAL PRIMARY KEY,
    name VARCHAR(50) UNIQUE NOT NULL
);

-- Статусы посещаемости
INSERT INTO attendance_statuses (name) VALUES ('present'), ('absent');

-- 10. Таблица посещаемости
CREATE TABLE attendance (
    id SERIAL PRIMARY KEY,
    lesson_id INTEGER NOT NULL,
    student_id INTEGER NOT NULL,
    status_id INTEGER NOT NULL,
    comment TEXT,
    CONSTRAINT uq_lesson_student UNIQUE (lesson_id, student_id),
    CONSTRAINT fk_attendance_lesson
        FOREIGN KEY (lesson_id) REFERENCES lessons(id) ON DELETE CASCADE,
    CONSTRAINT fk_attendance_student
        FOREIGN KEY (student_id) REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_attendance_status
        FOREIGN KEY (status_id) REFERENCES attendance_statuses(id) ON DELETE RESTRICT
);

-- 11. Таблица практических заданий
CREATE TABLE assignments (
    id SERIAL PRIMARY KEY,
    course_id INTEGER NOT NULL,
    title VARCHAR(200) NOT NULL,
    description TEXT,
    deadline TIMESTAMP,
    max_score INTEGER DEFAULT 100,
    CONSTRAINT fk_assignment_course
        FOREIGN KEY (course_id) REFERENCES courses(id) ON DELETE CASCADE
);

-- 12. Таблица статусов сдачи домашних заданий
CREATE TABLE submission_statuses (
    id SERIAL PRIMARY KEY,
    name VARCHAR(50) UNIQUE NOT NULL
);

-- Статусы сдачи заданий
INSERT INTO submission_statuses (name) VALUES
    ('pending'),
    ('submitted'),
    ('graded'),
    ('returned');

-- 12. Таблица сдачи и проверки заданий
CREATE TABLE submissions (
    id SERIAL PRIMARY KEY,
    assignment_id INTEGER NOT NULL,
    student_id INTEGER NOT NULL,
    github_url VARCHAR(500),
    status_id INTEGER NOT NULL DEFAULT 1, -- по умолчанию pending
    grade INTEGER,
    teacher_feedback TEXT,
    submitted_at TIMESTAMP,
    graded_at TIMESTAMP,
    CONSTRAINT uq_assignment_student UNIQUE (assignment_id, student_id),
    CONSTRAINT fk_submission_assignment
        FOREIGN KEY (assignment_id) REFERENCES assignments(id) ON DELETE CASCADE,
    CONSTRAINT fk_submission_student
        FOREIGN KEY (student_id) REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_submission_status
        FOREIGN KEY (status_id) REFERENCES submission_statuses(id) ON DELETE RESTRICT
);

-- 13. Индексы по внешним ключам
CREATE INDEX idx_users_role_id ON users(role_id);
CREATE INDEX idx_courses_teacher_id ON courses(teacher_id);
CREATE INDEX idx_lessons_course_id ON lessons(course_id);
CREATE INDEX idx_attendance_student_id ON attendance(student_id);
CREATE INDEX idx_attendance_status_id ON attendance(status_id);
CREATE INDEX idx_assignments_course_id ON assignments(course_id);
CREATE INDEX idx_submissions_student_id ON submissions(student_id);
CREATE INDEX idx_submissions_status_id ON submissions(status_id);


-- 14. Проверка, что создатель курса имеет роль teacher
CREATE OR REPLACE FUNCTION fn_check_teacher_role()
RETURNS TRIGGER AS $$
DECLARE
    v_role_name VARCHAR(50);
BEGIN
    SELECT r.name INTO v_role_name
    FROM users u
    JOIN roles r ON u.role_id = r.id
    WHERE u.id = NEW.teacher_id;

    IF v_role_name IS DISTINCT FROM 'teacher' THEN
        RAISE EXCEPTION 'Пользователь с ID % не является преподавателем (текущая роль: %)', 
            NEW.teacher_id, COALESCE(v_role_name, 'не найдена');
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_course_teacher
BEFORE INSERT OR UPDATE OF teacher_id ON courses
FOR EACH ROW
EXECUTE FUNCTION fn_check_teacher_role();


-- 15. Проверка, что в посещаемости и сдаче ДЗ указан пользователь с ролью student
CREATE OR REPLACE FUNCTION fn_check_student_role()
RETURNS TRIGGER AS $$
DECLARE
    v_role_name VARCHAR(50);
BEGIN
    SELECT r.name INTO v_role_name
    FROM users u
    JOIN roles r ON u.role_id = r.id
    WHERE u.id = NEW.student_id;

    IF v_role_name IS DISTINCT FROM 'student' THEN
        RAISE EXCEPTION 'Пользователь с ID % не является студентом (текущая роль: %)', 
            NEW.student_id, COALESCE(v_role_name, 'не найдена');
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_attendance_student
BEFORE INSERT OR UPDATE OF student_id ON attendance
FOR EACH ROW
EXECUTE FUNCTION fn_check_student_role();

CREATE TRIGGER trg_check_submission_student
BEFORE INSERT OR UPDATE OF student_id ON submissions
FOR EACH ROW
EXECUTE FUNCTION fn_check_student_role();


-- 16. Жизненный цикл сдачи ДЗ: авто-статусы, временные метки и проверка max_score
CREATE OR REPLACE FUNCTION fn_process_submission()
RETURNS TRIGGER AS $$
DECLARE
    v_max_score INTEGER;
    v_status_pending INTEGER;
    v_status_submitted INTEGER;
    v_status_graded INTEGER;
BEGIN
    -- получаем ID статусов из справочника
    SELECT id INTO v_status_pending FROM submission_statuses WHERE name = 'pending';
    SELECT id INTO v_status_submitted FROM submission_statuses WHERE name = 'submitted';
    SELECT id INTO v_status_graded FROM submission_statuses WHERE name = 'graded';

    -- если добавлена или обновлена ссылка на GitHub
    IF NEW.github_url IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.github_url IS DISTINCT FROM NEW.github_url) THEN
        NEW.submitted_at := CURRENT_TIMESTAMP;
        IF NEW.status_id = v_status_pending OR NEW.status_id IS NULL THEN
            NEW.status_id := v_status_submitted;
        END IF;
    END IF;

    -- если выставлена или изменена оценка
    IF NEW.grade IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.grade IS DISTINCT FROM NEW.grade) THEN
        SELECT max_score INTO v_max_score 
        FROM assignments 
        WHERE id = NEW.assignment_id;

        IF NEW.grade < 0 OR NEW.grade > v_max_score THEN
            RAISE EXCEPTION 'Оценка (%) выходит за допустимые пределы [0..%] для задания ID %', 
                NEW.grade, v_max_score, NEW.assignment_id;
        END IF;

        NEW.graded_at := CURRENT_TIMESTAMP;
        NEW.status_id := v_status_graded;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_submission_lifecycle
BEFORE INSERT OR UPDATE ON submissions
FOR EACH ROW
EXECUTE FUNCTION fn_process_submission();


-- 17. Журнал успеваемости студентов
CREATE OR REPLACE VIEW v_student_grades AS
SELECT 
    sub.id AS submission_id,
    c.id AS course_id,
    c.title AS course_title,
    u.id AS student_id,
    CONCAT_WS(' ', u.last_name, u.first_name, u.middle_name) AS student_full_name,
    a.id AS assignment_id,
    a.title AS assignment_title,
    st.name AS status,
    sub.grade,
    a.max_score,
    sub.github_url,
    sub.submitted_at,
    sub.graded_at,
    sub.teacher_feedback
FROM submissions sub
JOIN users u ON sub.student_id = u.id
JOIN assignments a ON sub.assignment_id = a.id
JOIN courses c ON a.course_id = c.id
JOIN submission_statuses st ON sub.status_id = st.id;


-- 18. Сводка посещаемости по курсам и студентам
CREATE OR REPLACE VIEW v_attendance_stats AS
SELECT 
    c.id AS course_id,
    c.title AS course_title,
    u.id AS student_id,
    CONCAT_WS(' ', u.last_name, u.first_name, u.middle_name) AS student_full_name,
    COUNT(att.id) AS total_marked_lessons,
    COUNT(att.id) FILTER (WHERE st.name = 'present') AS present_count,
    COUNT(att.id) FILTER (WHERE st.name = 'absent') AS absent_count,
    ROUND(
        (COUNT(att.id) FILTER (WHERE st.name = 'present')::NUMERIC / NULLIF(COUNT(att.id), 0)) * 100, 
        2
    ) AS attendance_percent
FROM attendance att
JOIN lessons l ON att.lesson_id = l.id
JOIN courses c ON l.course_id = c.id
JOIN users u ON att.student_id = u.id
JOIN attendance_statuses st ON att.status_id = st.id
GROUP BY c.id, c.title, u.id, u.last_name, u.first_name, u.middle_name;


-- 19. Очередь работ на проверку для преподавателей
CREATE OR REPLACE VIEW v_pending_reviews AS
SELECT 
    sub.id AS submission_id,
    c.title AS course_title,
    CONCAT_WS(' ', t.last_name, t.first_name) AS teacher_name,
    a.title AS assignment_title,
    CONCAT_WS(' ', s.last_name, s.first_name, s.middle_name) AS student_full_name,
    sub.github_url,
    sub.submitted_at,
    a.deadline,
    CASE 
        WHEN a.deadline IS NOT NULL AND sub.submitted_at > a.deadline THEN TRUE 
        ELSE FALSE 
    END AS is_late
FROM submissions sub
JOIN assignments a ON sub.assignment_id = a.id
JOIN courses c ON a.course_id = c.id
JOIN users t ON c.teacher_id = t.id
JOIN users s ON sub.student_id = s.id
JOIN submission_statuses st ON sub.status_id = st.id
WHERE st.name = 'submitted'
ORDER BY sub.submitted_at ASC;


-- 20. Рейтинг студентов по каждому курсу (Leaderboard)
CREATE OR REPLACE VIEW v_course_leaderboard AS
SELECT 
    c.id AS course_id,
    c.title AS course_title,
    u.id AS student_id,
    CONCAT_WS(' ', u.last_name, u.first_name, u.middle_name) AS student_full_name,
    COUNT(sub.id) FILTER (WHERE st.name = 'graded') AS graded_assignments,
    COALESCE(SUM(sub.grade), 0) AS total_score,
    COALESCE(SUM(a.max_score) FILTER (WHERE sub.grade IS NOT NULL), 0) AS max_possible_for_graded,
    ROUND(
        (COALESCE(SUM(sub.grade), 0)::NUMERIC / NULLIF(SUM(a.max_score) FILTER (WHERE sub.grade IS NOT NULL), 0)) * 100,
        2
    ) AS avg_score_percent
FROM submissions sub
JOIN users u ON sub.student_id = u.id
JOIN assignments a ON sub.assignment_id = a.id
JOIN courses c ON a.course_id = c.id
JOIN submission_statuses st ON sub.status_id = st.id
GROUP BY c.id, c.title, u.id, u.last_name, u.first_name, u.middle_name
ORDER BY c.id, total_score DESC;

