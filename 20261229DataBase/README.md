# 정보를 깔끔하게 정리하는 디지털 서랍장 만들기

앱 게임을 주제로 만든 PostgreSQL 데이터베이스입니다. 어떤 게임이 발매됐고 누가 다운로드했는지, 최근에 접속했는지, 재화는 얼마나 있는지를 테이블 4개에 나눠 담고 SQL로 꺼내 봅니다.

PostgreSQL 17.12를 로컬에 설치해서 썼고 SQL은 `psql`과 DBeaver 26.3.1로 실행했습니다. 과제가 표준 SQL을 권장하는데 PostgreSQL이 표준을 잘 지키는 편이고, 실무에서 쓰는 DB를 한번 써 보고 싶기도 해서 골랐습니다. 과제 조건대로 백엔드 프레임워크와 뷰, 프로시저, 트리거는 쓰지 않았습니다.

## 1. 제출물

| 파일 | 내용 |
|---|---|
| [`schema.sql`](schema.sql) | 스키마 생성 |
| [`data.sql`](data.sql) | 샘플 데이터 입력 |
| [`queries.sql`](queries.sql) | 핵심 쿼리 15개 |
| [`bonus.sql`](bonus.sql) | 보너스 과제 |
| [`results/`](results) | 실행 결과 (텍스트, DBeaver 화면) |
| [`erd.png`](erd.png) | ERD 이미지 |

## 2. 설치와 실행

### 설치

```powershell
winget install --interactive PostgreSQL.PostgreSQL.17
winget install DBeaver.DBeaver.Community
```

설치 중에 정하는 `postgres` 계정 암호는 접속할 때 다시 쓰니 적어 둡니다. 설치가 끝나면 PostgreSQL이 Windows 서비스(`postgresql-x64-17`)로 등록되고 `localhost:5432`에서 접속을 받습니다.

### psql

이 폴더에서 PowerShell을 열고 실행합니다.

```powershell
$env:PATH += ";C:\Program Files\PostgreSQL\17\bin"
chcp 65001
$env:PGCLIENTENCODING = "UTF8"
$env:PGUSER = "postgres"

createdb -E UTF8 -T template0 game_app
psql -d game_app -a -f schema.sql
psql -d game_app -a -f data.sql
psql -d game_app -a -f queries.sql
```

`queries.sql`에는 UPDATE와 DELETE가 들어 있어서 한 번 돌리면 데이터가 바뀝니다. 보너스 과제는 데이터를 처음 상태로 돌려놓고 실행해야 README와 같은 값이 나옵니다.

```powershell
psql -d game_app -f schema.sql -f data.sql
psql -d game_app -a -f bonus.sql
```

출력은 `results/`에 텍스트로 저장했습니다. 에러는 `04_bonus.txt`에 하나 있는데 FK를 확인하려고 일부러 낸 것입니다.

### DBeaver

1. 새 연결에서 PostgreSQL을 고르고 Host `localhost`, Port `5432`, Database `game_app`, Username `postgres`와 암호를 넣습니다. 처음 연결할 때 드라이버를 내려받겠냐고 물으면 받습니다.
2. `queries.sql`을 열고 연결을 `game_app`으로 맞춥니다.
3. `Ctrl+Enter`는 커서가 있는 쿼리 하나를, `Alt+X`는 파일 전체를 실행합니다.

아래는 Q5를 실행한 화면입니다. `psql`과 똑같이 17행이 나왔습니다. `Alt+X`로 전체를 돌린 뒤에도 잠긴 재화 9행, 남은 접속 기록 17행으로 `psql` 결과와 일치했습니다.

![DBeaver에서 Q5를 실행한 화면](results/05_dbeaver_q5.png)

## 3. 테이블 설계

![ERD](erd.png)

| 테이블 | 담는 내용 | 행 수 |
|---|---|---|
| `game` | 게임 앱. `released_at`이 미래면 발매 예정 | 12 |
| `member` | 회원 | 10 |
| `download` | 회원이 다운로드한 게임과 그 게임의 재화 | 17 |
| `access_log` | 접속 기록 | 19 |

가운데에 있는 테이블은 `download`입니다. 게임 하나를 여러 회원이 받고 회원 한 명도 게임을 여러 개 받으니 `game`과 `member`를 바로 이을 수 없습니다. 그래서 `download`가 `game_id`와 `member_id`를 FK로 가지고 양쪽과 각각 1:N으로 이어집니다. 재화는 같은 회원이라도 게임마다 다르기 때문에 `member`가 아닌 `download`에 두었습니다.

`access_log`는 회원이나 게임이 아니라 `download.id`를 참조합니다. 이렇게 하면 다운로드하지 않은 게임에 접속했다는 기록은 아예 들어갈 수 없습니다. 이것까지 FK는 3개, 1:N 관계도 3개입니다.

가격, 재화, 플레이 시간(분)은 `INTEGER`이고 이름과 이메일은 `VARCHAR`입니다. 발매일이나 가입일은 날짜면 충분해서 `DATE`로 했는데 접속 기록은 하루에 여러 번 생길 수 있어 `TIMESTAMP`를 썼습니다.

모든 테이블의 PK는 `id`이고 모든 컬럼이 `NOT NULL`입니다. 게임 이름, 닉네임, 이메일에는 `UNIQUE`를 걸었습니다. `download`에는 `(member_id, game_id)`를 묶어 `UNIQUE`로 지정해 같은 게임을 두 번 등록하지 못하게 했습니다. 가격과 재화, 플레이 시간에 음수가 들어가거나 재화 상태에 `정상`, `잠김` 외의 값이 들어가면 `CHECK`에서 막힙니다.

## 4. 핵심 쿼리 15개

SQL과 전체 결과는 [`results/03_queries.txt`](results/03_queries.txt)에 있습니다. "최근 30일" 같은 조건이 실행하는 날마다 달라지지 않도록 기준일은 2026-12-29로 고정했습니다.

| 번호 | 범주 | 무엇을 확인하는 쿼리인지 | 사용한 문법 | 결과 |
|---|---|---|---|---|
| Q1 | 기본 조회 | 발매한 게임 앱 목록 | `WHERE`, `ORDER BY` | 10개 |
| Q2 | 기본 조회 | 최근 가입한 순서의 회원 | `ORDER BY` | 10명 |
| Q3 | 기본 조회 | 가장 비싼 게임 3개 | `ORDER BY`, `LIMIT` | 1위 검은 성의 기사 |
| Q4 | 기본 조회 | 최근 30일 접속 기록 | `WHERE`, `ORDER BY` | 11건 |
| Q5 | 조인 | 게임별 다운로드한 유저 | `INNER JOIN` | 17건 |
| Q6 | 조인 | 최근 30일에 누가 어떤 게임에 접속했는지 | `INNER JOIN` | 11건 |
| Q7 | 조인 | 다운로드가 없는 회원도 포함한 보유 재화 | `LEFT JOIN` | 18행 |
| Q8 | 조인 | 발매했지만 다운로드가 없는 게임 | `LEFT JOIN` | 블록 마스터 |
| Q9 | 집계 | 게임별 다운로드 수 | `COUNT`, `GROUP BY` | 1위 드래곤 키우기 4회 |
| Q10 | 집계 | 장르별 게임 수와 평균 가격 | `COUNT`, `AVG`, `GROUP BY` | 7개 장르 |
| Q11 | 집계 | 총 플레이 시간이 100분 이상인 회원 | `SUM`, `GROUP BY`, `HAVING` | 4명, 1위 밤샘러 400분 |
| Q12 | 서브쿼리 | 최근 30일 동안 접속하지 않은 회원 | `NOT EXISTS` | 느린거북, 달빛여우, 구경꾼, 새싹유저 |
| Q13 | 수정 | 30일 동안 접속하지 않은 게임의 재화를 잠김 상태로 변경 | `UPDATE` | 9행 변경 |
| Q14 | 삭제 | 1년이 지난 접속 기록 삭제 | `DELETE` | 2행 삭제, 17행 남음 |
| Q15 | 인덱스 | 접속 시각 인덱스 생성 | `CREATE INDEX` | 생성됨 |

Q15는 `access_log.accessed_at`에 인덱스를 만듭니다. 접속 기록은 계속 쌓이는데 최근 30일처럼 날짜 범위로 찾는 일이 많기 때문입니다.

표준 SQL이 아닌 문법은 세 군데에 썼습니다. `schema.sql`의 `DROP TABLE IF EXISTS`와 Q3, B3-2의 `LIMIT`, 그리고 Q15에서 조회하는 PostgreSQL 전용 `pg_indexes`입니다. SQL 파일에도 주석으로 적어 두었습니다.

## 5. 과제 목표 정리

### 엑셀과 무엇이 다른가

엑셀 시트 하나에 다운로드 기록을 적는다면 '드래곤 키우기'라는 이름을 네 번 써야 합니다. 이름이 바뀌면 네 칸을 다 고쳐야 하고 하나라도 빠뜨리면 서로 다른 게임처럼 보입니다. 테이블을 나누면 이름은 `game`에 한 번만 있고 `download`는 번호로 가리키기만 하니 한 행만 고치면 됩니다. 없는 게임 번호를 넣으면 DB가 거절한다는 점도 다릅니다. 6장에서 직접 확인했습니다.

### PK, FK와 1:N

PK는 한 행을 구분하는 번호이고 FK는 다른 테이블의 PK를 가리키는 컬럼입니다. 1:N에서 FK는 N쪽에 둡니다. `download`에서 `game_id`가 4인 행은 네 개인데 모두 드래곤 키우기를 받은 기록입니다.

### SELECT, INSERT, UPDATE, DELETE

조회는 SELECT, 새 행 추가는 INSERT입니다. 이미 있는 값을 바꿀 때는 UPDATE(Q13), 행을 지울 때는 DELETE(Q14)를 씁니다. 뒤의 둘은 `WHERE`를 빼먹으면 테이블 전체에 적용되니 조심해야 합니다.

### JOIN과 GROUP BY

`download`만 보면 번호뿐이라 누가 무엇을 받았는지 알기 어렵습니다. Q5처럼 `game`과 `member`를 JOIN하면 번호가 이름으로 바뀐 결과를 한 번에 볼 수 있습니다. 여기에 GROUP BY를 더하면 게임별로 묶어 셀 수 있고 그게 Q9입니다. Q9에서 LEFT JOIN을 쓴 건 다운로드가 0인 게임도 목록에 남기기 위해서입니다.

검색과 정렬, 랭킹도 이 안에서 풀립니다. 조건은 `WHERE`로 걸고, 순위는 `ORDER BY`로 줄 세운 뒤 `LIMIT`으로 자릅니다(Q3, B3-2).

### 인덱스

인덱스가 없으면 조건에 맞는 행을 찾으려고 테이블을 처음부터 끝까지 읽습니다. 책 뒤의 찾아보기처럼 위치를 미리 정리해 둔 것이 인덱스입니다. `WHERE`나 `JOIN`에 자주 나오고 값이 다양한 컬럼에 걸면 좋습니다. 행을 추가할 때마다 인덱스도 같이 고쳐야 해서 아무 데나 만들면 오히려 손해입니다.

## 6. 보너스 과제

전체 결과는 [`results/04_bonus.txt`](results/04_bonus.txt)에 있습니다.

### JOIN과 서브쿼리로 같은 문제 풀기

'별빛 농장'을 다운로드한 회원을 두 가지 방법으로 찾았습니다. 둘 다 하늘토끼, 퍼즐왕, 초코라떼가 나옵니다.

B1-1은 `member`, `download`, `game`을 JOIN한 다음 게임 이름으로 거릅니다. B1-2는 게임 번호를 찾고 그 게임을 받은 회원 번호를 찾아서 `member`를 거르는 서브쿼리입니다. 닉네임만 필요하면 서브쿼리도 읽기 편하지만 다운로드한 날짜까지 같이 보고 싶다면 JOIN을 써야 합니다. 서브쿼리 안쪽 테이블의 컬럼은 결과에 꺼낼 수 없기 때문입니다. 대신 JOIN은 조건에 따라 같은 회원이 여러 줄로 나올 수 있습니다. 게임 이름 조건을 빼면 하늘토끼는 다운로드한 게임 수만큼 세 번 나옵니다.

### 일부러 FK 에러 내기

999번 게임은 없는데 다운로드했다고 넣어 봤습니다(B2-1).

```
ERROR:  insert or update on table "download" violates foreign key constraint "download_game_id_fkey"
DETAIL:  Key (game_id)=(999) is not present in table "game".
```

`download.game_id`에는 `game.id`에 있는 값만 들어갈 수 있어서 막힌 것입니다. 그냥 들어갔다면 무슨 게임인지 알 수 없는 기록이 남았을 겁니다. 고치려면 있는 게임 번호를 쓰거나 `game`에 그 게임을 먼저 추가하면 됩니다. B2-2에서 1번 게임으로 바꾸니 들어갔고, 아래 지표에 섞이지 않게 `ROLLBACK`으로 되돌렸습니다.

### 핵심 지표 3개

| 지표 | 쿼리 | 결과 |
|---|---|---|
| 월별 접속 유저 수 | B3-1 | 2026년 10월 1명, 11월 2명, 12월 6명 |
| 다운로드 TOP 3 | B3-2 | 드래곤 키우기 4회, 별빛 농장 3회, 좀비 러시 2회 |
| 게임별 최근 30일 접속률 | B3-3 | 드래곤 키우기와 타워 디펜스 제로 100%, 별빛 농장 67%, 검은 성의 기사 50%, 나머지 0% |

퍼즐 아일랜드와 검은 성의 기사도 다운로드가 2회로 좀비 러시와 같습니다. 동점이면 `id`가 작은 게임을 먼저 뽑게 해서 TOP 3에는 빠졌습니다. 접속률도 타워 디펜스 제로는 다운로드한 사람이 한 명뿐이라 100%라고 해서 인기 있는 게임으로 보기는 어렵습니다.
