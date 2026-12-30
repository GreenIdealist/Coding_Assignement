#!/bin/bash
# README의 실험 11개를 result.sh로 한꺼번에 측정한다. 결과는 logs/result/ 에 저장된다.
# 사용법: ./measure_all.sh [제한시간(초)]   (생략하면 180초)
# 예시:
#   ./measure_all.sh        -> 실험 11개를 동시에 실행, 실험마다 최대 180초
#   ./measure_all.sh 60     -> 실험 11개를 동시에 실행, 실험마다 최대 60초
# 생성 파일: logs/result/실험이름.app.log, .monitor.log, .ps.log, .exit.log
#   (deadlock_false는 바로 종료되어 .ps.log가 생기지 않는다.)

### 스크립트가 어느 경로에서 호출되더라도, 항상 이 스크립트 파일이 존재하는 디렉터리로 이동.
### 상대경로가 깨지는 것을 방지, 이동에 실패하면 즉시 종료(exit 1)
cd "$(dirname "$0")" || exit 1

### 이 스크립트는 두 가지 방식으로 실행됩니다.
### 첫 번째 인자($1)가 one이 아니면: 전체 실험을 시작하는 부분 (사용자가 실행)
### 첫 번째 인자($1)가 one이면: 실험 하나를 진행하는 부분 (아래 run 함수가 자기 자신을 다시 호출)
if [ "$1" != one ]; then
  ### 이전 로그가 있으면 덮어쓰거나 뒤에 덧붙지 않도록 종료합니다.
  ls logs/result/*.log > /dev/null 2>&1 && { echo "logs/result 에 이전 로그가 있습니다. 옮기거나 지운 뒤 실행하세요."; exit 1; }
  mkdir -p logs/result

  ### agent-leak-app을 실행하기 위한 환경변수를 설정합니다.
  export AGENT_HOME=$HOME/agent AGENT_PORT=15034
  export AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files AGENT_KEY_PATH=$AGENT_HOME/api_keys AGENT_LOG_DIR=$AGENT_HOME/logs
  ### 실험의 기본값입니다. 실험마다 다른 값은 run 함수의 추가 환경변수로 바꿉니다.
  export MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
  ### 첫 번째 인자($1)를 제한 시간(초)으로 받습니다. 인자가 없다면 180을 기본값으로 넣습니다.
  export LIMIT=${1:-180}

  set -m   # 백그라운드 실험에도 Ctrl+C(SIGINT) 신호가 전달되게 한다.

  ### run 이름 ulimit 실행파일 [추가 환경변수...]
  ### env "${@:4}" : 네 번째 인자부터는 그 실험에만 적용할 환경변수입니다.
  ### unshare : 실험마다 PID와 네트워크를 분리해, 같은 프로세스 이름과 같은 포트(15034)를 동시에 써도 겹치지 않게 합니다.
  ### 마지막의 & : 다음 실험을 기다리지 않고 백그라운드로 실행합니다.
  run() { env "${@:4}" unshare --user --map-current-user --net --pid --fork --mount-proc ./measure_all.sh one "$1" "$2" "$3" > /dev/null 2>&1 & }

  #   이름           ulimit      실행파일          추가 환경변수
  run ulimit_mem200  "-v 200000" ./agent-leak-app
  run ulimit_mem400  "-v 400000" ./agent-leak-app
  run mem_limit50    ""          ./agent-leak-app  MEMORY_LIMIT=50
  run mem_limit512   ""          ./agent-leak-app  MEMORY_LIMIT=512
  run ulimit_cpu15   "-t 15"     ./agent-leak-app
  run ulimit_cpu60   "-t 60"     ./agent-leak-app
  run cpu_occupy10   ""          ./agent-leak-app  CPU_MAX_OCCUPY=10
  run cpu_occupy100  ""          ./agent-leak-app  CPU_MAX_OCCUPY=100
  run app_mt_true    ""          ./agent-leak-app  MULTI_THREAD_ENABLE=true
  run deadlock_true  ""          ./deadlock.py     MULTI_THREAD_ENABLE=true
  run deadlock_false ""          ./deadlock.py     MULTI_THREAD_ENABLE=false

  ### 백그라운드 실험이 모두 끝날 때까지 기다린 뒤, 종료 기록을 화면에 출력합니다.
  wait
  cat logs/result/*.exit.log
  exit
fi

### 여기부터는 실험 하나입니다: one 이름 ulimit 실행파일
### proc는 실행 경로에서 파일 이름만 뽑은 값입니다. (./agent-leak-app -> agent-leak-app)
name=$2 limit=$3 app=$4 proc=$(basename "$4")

### 관제와 ps / top 수집은 괄호로 묶어 백그라운드에서 실행합니다.
(
  ### 앱이 실행될 때까지 1초 기다립니다.
  sleep 1
  ./monitor.sh "$proc" > "logs/result/$name.monitor.log" 2>/dev/null &
  ### 앱이 실행 중인 동안 5초마다 ps / top 결과를 뒤에 덧붙입니다.
  ### tail -n +7 은 top의 앞부분 요약을 제외하고 표만 남깁니다.
  while ids=$(pgrep -d, -x "$proc"); do
    { date '+===== %F %T'; ps -ef | grep "[/]$proc"; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> "logs/result/$name.ps.log"
    sleep 5
  done
  ### monitor.sh가 끝날 때까지 기다립니다.
  wait
) &

### ulimit 값이 있으면 이 괄호 안에서만 제한을 겁니다. (관제 스크립트에는 적용되지 않습니다.)
### timeout : 제한 시간이 지나면 SIGINT를 보냅니다. 앱 로그와 종료 기록은 result.sh가 저장합니다.
( [ -n "$limit" ] && ulimit $limit; exec timeout -s INT "$LIMIT" ./result.sh "$name" "$app" )
wait
