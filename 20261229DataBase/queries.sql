-- 핵심 쿼리 15개 (PostgreSQL, 순서대로 실행)
-- 언제 실행해도 결과가 같도록 기준일을 2026-12-29로 고정했다.

-- [기본 조회]
-- Q1. 지금까지 발매한 게임 앱 목록을 확인한다.
SELECT title, genre, price, released_at
FROM game
WHERE released_at <= DATE '2026-12-29'
ORDER BY released_at;

-- Q2. 회원을 최근 가입한 순서로 확인한다.
SELECT nickname, joined_at FROM member ORDER BY joined_at DESC;

-- Q3. 가장 비싼 게임 3개를 확인한다. (LIMIT: 표준 SQL이 아니며 PostgreSQL, MySQL, SQLite에서 쓰는 문법)
SELECT title, price FROM game ORDER BY price DESC LIMIT 3;

-- Q4. 최근 30일 동안의 접속 기록을 확인한다.
SELECT id, download_id, accessed_at, play_minutes
FROM access_log
WHERE accessed_at >= DATE '2026-12-29' - INTERVAL '30' DAY
ORDER BY accessed_at;

-- [조인]
-- Q5. 게임별로 다운로드한 유저를 확인한다. (INNER JOIN)
SELECT g.title, m.nickname, d.downloaded_at
FROM download d
INNER JOIN game g ON g.id = d.game_id
INNER JOIN member m ON m.id = d.member_id
ORDER BY g.id, m.id;

-- Q6. 최근 30일 동안 누가 어떤 게임에 접속했는지 확인한다. (INNER JOIN)
SELECT m.nickname, g.title, a.accessed_at
FROM access_log a
INNER JOIN download d ON d.id = a.download_id
INNER JOIN member m ON m.id = d.member_id
INNER JOIN game g ON g.id = d.game_id
WHERE a.accessed_at >= DATE '2026-12-29' - INTERVAL '30' DAY
ORDER BY a.accessed_at;

-- Q7. 다운로드가 없는 회원도 포함해 회원별 보유 재화를 확인한다. (LEFT JOIN)
SELECT m.nickname, d.game_id, d.coin
FROM member m
LEFT JOIN download d ON d.member_id = m.id
ORDER BY m.id, d.game_id;

-- Q8. 발매했지만 아무도 다운로드하지 않은 게임을 확인한다. (LEFT JOIN)
SELECT g.title, g.released_at
FROM game g
LEFT JOIN download d ON d.game_id = g.id
WHERE d.id IS NULL AND g.released_at <= DATE '2026-12-29';

-- [집계]
-- Q9. 게임별 다운로드 수를 확인한다. (COUNT)
SELECT g.title, COUNT(d.id) AS download_count
FROM game g
LEFT JOIN download d ON d.game_id = g.id
GROUP BY g.id, g.title
ORDER BY download_count DESC, g.id;

-- Q10. 장르별 게임 수와 평균 가격을 확인한다. (COUNT, AVG)
SELECT genre, COUNT(*) AS game_count, ROUND(AVG(price)) AS avg_price
FROM game
GROUP BY genre
ORDER BY game_count DESC, avg_price DESC;

-- Q11. 총 플레이 시간이 100분 이상인 회원을 확인한다. (SUM, HAVING)
SELECT m.nickname, SUM(a.play_minutes) AS total_minutes
FROM access_log a
INNER JOIN download d ON d.id = a.download_id
INNER JOIN member m ON m.id = d.member_id
GROUP BY m.id, m.nickname
HAVING SUM(a.play_minutes) >= 100
ORDER BY total_minutes DESC;

-- [서브쿼리]
-- Q12. 최근 30일 동안 접속하지 않은 회원을 찾는다.
SELECT m.nickname
FROM member m
WHERE NOT EXISTS (
    SELECT 1
    FROM download d
    INNER JOIN access_log a ON a.download_id = d.id
    WHERE d.member_id = m.id AND a.accessed_at >= DATE '2026-12-29' - INTERVAL '30' DAY
)
ORDER BY m.id;

-- [수정 및 삭제]
-- Q13. 최근 30일 동안 접속하지 않은 게임의 재화를 잠김 상태로 바꾸고, 바뀐 행을 확인한다.
UPDATE download SET coin_status = '잠김'
WHERE id NOT IN (
    SELECT download_id FROM access_log
    WHERE accessed_at >= DATE '2026-12-29' - INTERVAL '30' DAY
);

SELECT id, member_id, game_id, coin, coin_status FROM download WHERE coin_status = '잠김' ORDER BY id;

-- Q14. 1년이 지난 접속 기록을 지우고, 남은 행 수를 확인한다.
DELETE FROM access_log WHERE accessed_at < DATE '2025-12-29';

SELECT COUNT(*) AS remaining FROM access_log;

-- [인덱스]
-- Q15. 접속 시각 인덱스를 만들고, 만들어졌는지 확인한다.
-- 적용 이유: 접속 기록은 계속 쌓이고, 최근 30일처럼 accessed_at 범위로 자주 찾기 때문이다.
CREATE INDEX idx_access_log_accessed_at ON access_log (accessed_at);

-- pg_indexes는 PostgreSQL 전용 시스템 뷰이다.
SELECT indexname FROM pg_indexes WHERE tablename = 'access_log' ORDER BY indexname;
