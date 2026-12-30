#!/bin/bash
# 앱을 실행하고 실행 로그와 종료 기록을 logs/result/ 에 저장한다.
# 사용법: ./result.sh 이름 [실행파일]   (환경변수와 ulimit은 실행 전에 설정)
# 예시:
#   ./result.sh mem_limit50                    -> ./agent-leak-app 실행, logs/result/mem_limit50.app.log 와 mem_limit50.exit.log 생성
#   ./result.sh deadlock_true ./deadlock.py    -> ./deadlock.py 실행, logs/result/deadlock_true.app.log 와 deadlock_true.exit.log 생성

### 스크립트가 어느 경로에서 호출되더라고, 항상 이 스크립트 파일이 존재하는 디렉토리로 이동.
### 상대경로가 깨지는 것을 방지, 이동에 실패하면 즉시 종료(exit 1)
cd "$(dirname "$0")" || exit 1
### 첫 번째 인자($1)을 받습니다. 만약에 인자가 없다면, 에러 메시지를 출력합니다.
name=${1:?사용법: ./result.sh 이름 [실행파일]}
### 두 번째 인자($2)로 실행 경로를 받습니다. 인자가 없다면, ./agent-leak-app를 기본값으로 넣습니다.
app=${2:-./agent-leak-app}
### 로그를 저장할 기본 경로입니다. 
out=logs/result/$name
mkdir -p logs/result

# Ctrl+C는 앱에 전달되고, 이 스크립트는 남아서 종료 기록을 쓴다.
trap : INT

###프로그램 실행 시작 시간
start=$(date '+%F %T')
### $app라는 두 번째 인자를 출력과 에러를 기록해서 out.app.log에 저장한다. "$app"이라고 적은 이유는 경로에 띄어쓰기나 특수문자가 있는 경우 오류를 내지 않기 위해서
"$app" 2>&1 | tee -i "$out.app.log"
### "$app"의 종료를 저장
code=${PIPESTATUS[0]}

###마지막 종료 log에 저장합니다.
echo "$name app=$app ulimit_v=$(ulimit -v) ulimit_t=$(ulimit -t) MEMORY_LIMIT=$MEMORY_LIMIT CPU_MAX_OCCUPY=$CPU_MAX_OCCUPY MULTI_THREAD_ENABLE=$MULTI_THREAD_ENABLE / 시작 $start, 종료 $(date '+%F %T') / exit $code" | tee "$out.exit.log"
