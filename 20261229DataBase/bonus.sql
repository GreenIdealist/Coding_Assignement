-- 보너스 과제 (PostgreSQL)
-- schema.sql, data.sql로 데이터를 초기화한 뒤 실행한다. 기준일은 2026-12-29이다.

-- [1. 같은 요구를 두 방식으로 풀기] '별빛 농장'을 다운로드한 회원을 확인한다.
-- B1-1. JOIN
SELECT m.nickname
FROM member m
INNER JOIN download d ON d.member_id = m.id
INNER JOIN game g ON g.id = d.game_id
WHERE g.title = '별빛 농장'
ORDER BY m.id;

-- B1-2. 서브쿼리
SELECT nickname
FROM member
WHERE id IN (
    SELECT member_id FROM download
    WHERE game_id = (SELECT id FROM game WHERE title = '별빛 농장')
)
ORDER BY id;

-- [2. 데이터 정합성 깨뜨려 보기]
-- B2-1. 없는 게임(999)을 다운로드한 것으로 입력한다. FK 에러가 나야 정상이다.
INSERT INTO download (id, member_id, game_id, downloaded_at, coin, coin_status)
VALUES (100, 9, 999, '2026-12-29', 0, '정상');

-- B2-2. 있는 게임(1)으로 고치면 입력된다. 아래 지표에 섞이지 않도록 ROLLBACK으로 되돌린다.
BEGIN;
INSERT INTO download (id, member_id, game_id, downloaded_at, coin, coin_status)
VALUES (100, 9, 1, '2026-12-29', 0, '정상');
ROLLBACK;

-- [3. 미니 리포트: 핵심 지표 3개]
-- B3-1. 월별 접속 유저 수 추이 (같은 달에 여러 번 접속한 유저는 한 번만 센다)
SELECT EXTRACT(YEAR FROM a.accessed_at) AS year, EXTRACT(MONTH FROM a.accessed_at) AS month,
       COUNT(DISTINCT d.member_id) AS active_members
FROM access_log a
INNER JOIN download d ON d.id = a.download_id
GROUP BY EXTRACT(YEAR FROM a.accessed_at), EXTRACT(MONTH FROM a.accessed_at)
ORDER BY year, month;

-- B3-2. 다운로드가 가장 많은 게임 TOP 3 (LIMIT: 표준 SQL이 아니며 PostgreSQL, MySQL, SQLite에서 쓰는 문법)
SELECT g.title, COUNT(*) AS download_count
FROM download d
INNER JOIN game g ON g.id = d.game_id
GROUP BY g.id, g.title
ORDER BY download_count DESC, g.id
LIMIT 3;

-- B3-3. 게임별 최근 30일 접속률(%): 다운로드한 유저 중 최근 30일 안에 접속한 유저의 비율
SELECT g.title, COUNT(DISTINCT d.id) AS download_count,
       ROUND(100.0 * COUNT(DISTINCT a.download_id) / COUNT(DISTINCT d.id)) AS active_rate
FROM game g
INNER JOIN download d ON d.game_id = g.id
LEFT JOIN access_log a ON a.download_id = d.id AND a.accessed_at >= DATE '2026-12-29' - INTERVAL '30' DAY
GROUP BY g.id, g.title
ORDER BY active_rate DESC, g.id;
