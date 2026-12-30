#!/bin/bash
### bash 명령어를 입력하지 않고 바로 실행되도록 만든다.

### export LC_ALL=C 시스템의 언어, 숫자, 형식을 기본 영문(C)으로 고정합니다.
### 환경이 달라 소수점이나, 헤더가 깨질수 있고, awk가 숫자와 글자를 안정적으로 읽게 하기 위한 방법
export LC_ALL=C
### name 변수는 shell script 첫 번째 인자를 받는다. 만약에 인자가 없다면, agent-leak-app이 기본값
name=${1:-agent-leak-app}

### pids 변수에 이름은 줄바꿈이 아닌 -d(,쉼표)로 출력하고, -x(정확히 일치)로 출력
while pids=$(pgrep -d, -x "$name"); do
	### disk 변수에 df -h --output=avail / 읽기 쉬운 단위로 출력합니다.
	### tail -1 아래 결과에서 맨 마지막 1줄만 출력합니다.
	### 앞 뒤에 붙은 공백을 전부 제거 합니다.
  disk=$(df -h --output=avail / | tail -1 | tr -d ' ')

##### awk는 조건 {실행할 작업} 구조로 동작.
### top -b -n2 -d3 -e m -p "$pids" -b (순수 텍스트 모드로), -n2 -d3(3초 간격으로 총 2번 측정)
### -e m (메모리 단위를 mb메가바이트 고정), -p "$pids" pgrep으로 만든 pid 목록을 출력
  top -b -n2 -d3 -e m -p "$pids" | awk -v now="$(date '+%F %T')" -v disk="$disk" -v name="$name" '
	#####(조건)
	### /^top/ ^줄의 맨처음, top이라는 글자가 있을때만 실행. cpu, mem, rss 변수 모두 0입력.
	### 첫 번째 화면의 값은 부정확할 수 있어 버려야 합니다.
    /^top/          { cpu = mem = rss = 0 }
	### $1 현재 줄을 공백으로 나눴을 때, 첫 번째 칸
	### ^ 처음 부터 $ 끝까지 숫자(0~9)가 1개 이상(+)
	### cpu 사용률, 메모리 사용률, 물리 메모리를 계속 더한다.
    $1 ~ /^[0-9]+$/ { cpu += $9; mem += $10; rss += $6 }
	### 실제 물리 메모리 사용률(rss)이 0이 아니라면, 출력합니다.
	### top -b -n2 -d3 -e m -p "$pids" | awk 가 끝나고, END로 진입
    END { if (rss) printf "[%s] PROCESS:%s CPU:%.1f%% MEM:%.1f%% RSS:%dMB DISK:%s\n", now, name, cpu, mem, rss, disk }'
done

### while을 실행하다가 실행이 중단되면, ehco를 통해 출력됩니다.
### log는 run.sh가 monitor.sh를 실행할 때 로그 파일로 저장해서 로그로 저장됩니다.
echo "[$(date '+%F %T')] PROCESS:$name NOT_RUNNING"
