-- 앱 게임 DB 스키마 (PostgreSQL)
-- 다시 실행할 수 있도록 자식 테이블부터 삭제 (IF EXISTS: 표준 SQL이 아니며 PostgreSQL, MySQL, SQLite에서 쓰는 문법)
DROP TABLE IF EXISTS access_log;
DROP TABLE IF EXISTS download;
DROP TABLE IF EXISTS member;
DROP TABLE IF EXISTS game;

CREATE TABLE game (
    id          INTEGER PRIMARY KEY,
    title       VARCHAR(100) NOT NULL UNIQUE,
    genre       VARCHAR(30)  NOT NULL,
    price       INTEGER      NOT NULL CHECK (price >= 0),
    released_at DATE         NOT NULL  -- 미래 날짜면 발매 예정
);

CREATE TABLE member (
    id        INTEGER PRIMARY KEY,
    nickname  VARCHAR(30)  NOT NULL UNIQUE,
    email     VARCHAR(100) NOT NULL UNIQUE,
    joined_at DATE         NOT NULL
);

-- 회원이 다운로드한 게임과 그 게임에서 가진 재화
CREATE TABLE download (
    id            INTEGER PRIMARY KEY,
    member_id     INTEGER     NOT NULL REFERENCES member(id),
    game_id       INTEGER     NOT NULL REFERENCES game(id),
    downloaded_at DATE        NOT NULL,
    coin          INTEGER     NOT NULL CHECK (coin >= 0),
    coin_status   VARCHAR(10) NOT NULL CHECK (coin_status IN ('정상', '잠김')),
    UNIQUE (member_id, game_id)
);

CREATE TABLE access_log (
    id           INTEGER PRIMARY KEY,
    download_id  INTEGER   NOT NULL REFERENCES download(id),
    accessed_at  TIMESTAMP NOT NULL,
    play_minutes INTEGER   NOT NULL CHECK (play_minutes >= 0)
);
