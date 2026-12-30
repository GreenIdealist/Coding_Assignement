# 시스템 장애 분석 및 이슈 리포트

- 환경: WSL2 Ubuntu 26.04
- 대상: `agent-app-linux-x86` (`agent-leak-app`은 Linux의 프로세스 이름 15자 제한 때문에 만든 복사본)

> `chmod +x agent-app-linux-x86` 명령어를 통해 실행 권한 부여.<br>
> `./agent-app-linux-x86 2>&1 | tee -i logs/agent-app-linux-x86.log` 명령어를 통해 logs 폴더에 로그 저장.<br>
> [logs/agent-app-linux-x86.log](./logs/agent-app-linux-x86.log)

메모리가 0에서 275MB까지 상승함. 그 이후 하강을 보여줍니다.

## 리포트 선요약

| 장애 | 관측 결과 | 원인 | 해결방법 |
|---|---|---|---|
| [OOM](#bug-oom---메모리-할당-실패-후-같은-오류를-반복) | 175MB에서 `OOM Detected` 반복 | `ulimit -v 200000`(약 200MB) 메모리 제한 | 제한 늘리기 |
| [CPU](#bug-cpu-과점유---누적-cpu-시간-제한으로-강제-종료) | 약 2분 뒤 `exit 137` | `ulimit -t` 초과로 SIGKILL | 제한 15초 → 60초 |
| [Deadlock](#bug-deadlock---락을-반대-순서로-잡아-30초간-무응답) | 30초 동안 두 스레드 정지 | 락 획득 순서가 반대 (재현 코드) | 멀티스레드 끄기 |

## 로그 구성

아래 리포트의 `logs/result/` 로그는 2026-12-30 22:29에 [`measure_all.sh`](./measure_all.sh)로 실험 11개를 동시에 실행해 수집했습니다. 실험마다 `result.sh`, `monitor.sh`, `ps` / `top`을 함께 실행하며, 제한 시간은 600초입니다. 동시에 실행해도 겹치지 않도록 `unshare`로 PID와 네트워크를 분리했으므로 PID가 11, 13처럼 작습니다.

```bash
./measure_all.sh
```

각 링크 위의 명령어는 실험을 하나씩 다시 실행할 때 씁니다. [준비 방법](#준비-방법-wsl)을 마친 뒤 입력하며, `monitor.sh`와 `ps` 명령어는 앱을 실행한 직후 다른 창에서 입력합니다. 다시 실행하면 같은 이름의 로그를 덮어쓰고, `.ps.log`에는 뒤에 덧붙입니다.

### `logs/result/` 파일 종류

파일 이름은 `실험이름.종류.log`입니다.

| 종류 | 담긴 내용 | 만든 방법 |
|---|---|---|
| `.app.log` | 앱이 출력한 실행 로그 (부팅 검사, 메모리와 CPU 단계, 오류) | `result.sh` |
| `.monitor.log` | 시각별 CPU 사용률, 메모리 사용률, 물리 메모리(RSS), 디스크 여유 공간. 프로세스가 사라지면 `NOT_RUNNING` | `monitor.sh` |
| `.ps.log` | 5초마다 확인한 프로세스와 스레드의 PID, 상태, 누적 CPU 시간, 대기 위치 | `ps -ef`, `ps -L`, `top -H` |
| `.exit.log` | 실험 조건, 시작·종료 시각, 종료 코드 | [실험 종료 로그 작성 방법](#실험-종료-로그-작성-방법) |

### 실험별 로그

| 실험이름 | 조건 | 앱 로그 | 관제 | ps / top | 종료 기록 |
|---|---|---|---|---|---|
| `ulimit_mem200` | OOM Before: `ulimit -v 200000` | [app](./logs/result/ulimit_mem200.app.log) | [monitor](./logs/result/ulimit_mem200.monitor.log) | [ps](./logs/result/ulimit_mem200.ps.log) | [exit](./logs/result/ulimit_mem200.exit.log) |
| `ulimit_mem400` | OOM After: `ulimit -v 400000` | [app](./logs/result/ulimit_mem400.app.log) | [monitor](./logs/result/ulimit_mem400.monitor.log) | [ps](./logs/result/ulimit_mem400.ps.log) | [exit](./logs/result/ulimit_mem400.exit.log) |
| `mem_limit50` | `MEMORY_LIMIT=50` | [app](./logs/result/mem_limit50.app.log) | [monitor](./logs/result/mem_limit50.monitor.log) | [ps](./logs/result/mem_limit50.ps.log) | [exit](./logs/result/mem_limit50.exit.log) |
| `mem_limit512` | `MEMORY_LIMIT=512` | [app](./logs/result/mem_limit512.app.log) | [monitor](./logs/result/mem_limit512.monitor.log) | [ps](./logs/result/mem_limit512.ps.log) | [exit](./logs/result/mem_limit512.exit.log) |
| `ulimit_cpu15` | CPU Before: `ulimit -t 15` | [app](./logs/result/ulimit_cpu15.app.log) | [monitor](./logs/result/ulimit_cpu15.monitor.log) | [ps](./logs/result/ulimit_cpu15.ps.log) | [exit](./logs/result/ulimit_cpu15.exit.log) |
| `ulimit_cpu60` | CPU After: `ulimit -t 60` | [app](./logs/result/ulimit_cpu60.app.log) | [monitor](./logs/result/ulimit_cpu60.monitor.log) | [ps](./logs/result/ulimit_cpu60.ps.log) | [exit](./logs/result/ulimit_cpu60.exit.log) |
| `cpu_occupy10` | `CPU_MAX_OCCUPY=10` | [app](./logs/result/cpu_occupy10.app.log) | [monitor](./logs/result/cpu_occupy10.monitor.log) | [ps](./logs/result/cpu_occupy10.ps.log) | [exit](./logs/result/cpu_occupy10.exit.log) |
| `cpu_occupy100` | `CPU_MAX_OCCUPY=100` | [app](./logs/result/cpu_occupy100.app.log) | [monitor](./logs/result/cpu_occupy100.monitor.log) | [ps](./logs/result/cpu_occupy100.ps.log) | [exit](./logs/result/cpu_occupy100.exit.log) |
| `app_mt_true` | 제공 앱, `MULTI_THREAD_ENABLE=true` | [app](./logs/result/app_mt_true.app.log) | [monitor](./logs/result/app_mt_true.monitor.log) | [ps](./logs/result/app_mt_true.ps.log) | [exit](./logs/result/app_mt_true.exit.log) |
| `deadlock_true` | `deadlock.py`, `true` | [app](./logs/result/deadlock_true.app.log) | [monitor](./logs/result/deadlock_true.monitor.log) | [ps](./logs/result/deadlock_true.ps.log) | [exit](./logs/result/deadlock_true.exit.log) |
| `deadlock_false` | `deadlock.py`, `false` | [app](./logs/result/deadlock_false.app.log) | [monitor](./logs/result/deadlock_false.monitor.log) | 없음 | [exit](./logs/result/deadlock_false.exit.log) |

`deadlock_false`는 앱이 바로 종료되어 `ps` 로그가 없습니다.

---

# [Bug] OOM - 메모리 할당 실패 후 같은 오류를 반복

## 1. Description (현상 설명)

| 항목 | 내용 |
|---|---|
| 어디서 | WSL2 Ubuntu 26.04 |
| 누가 | 일반 사용자 `grayliar`가 실행한 `agent-leak-app` |
| 무엇을 | 메모리가 175MB에서 더 늘지 않고 `OOM Detected during ramp-up!` 반복 |
| 어떻게 | `ulimit -v 200000`(약 200MB)을 걸고 실행 |
| 왜 | 다음 25MB 할당이 제한에 걸려 거절됨 |

프로세스는 종료되지 않지만 메모리를 내리는 단계(`RAMP DOWN`)로 넘어가지 못하고 약 6초마다 같은 오류를 냅니다.

## 2. Evidence & Logs (증거 자료)

> `(ulimit -v 200000; timeout -s INT 600 ./result.sh ulimit_mem200)` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/ulimit_mem200.app.log](./logs/result/ulimit_mem200.app.log)

600초 동안 OOM이 95번 나왔고 `Total`은 175MB가 최고였습니다.

**[logs/result/ulimit_mem200.app.log](./logs/result/ulimit_mem200.app.log) 파일 내용 (발췌)** : `./agent-leak-app`를 실행해 출력된 로그

```
2026-12-30 22:30:11,945 [INFO] [Memory] Increasing... (+25 MB) Total: 175 MB
2026-12-30 22:30:17,951 [CRITICAL] [Memory] OOM Detected during ramp-up!
2026-12-30 22:30:23,956 [CRITICAL] [Memory] OOM Detected during ramp-up!
2026-12-30 22:30:29,962 [CRITICAL] [Memory] OOM Detected during ramp-up!
2026-12-30 22:30:35,967 [CRITICAL] [Memory] OOM Detected during ramp-up!
2026-12-30 22:30:41,974 [CRITICAL] [Memory] OOM Detected during ramp-up!
```

> `./monitor.sh agent-leak-app > logs/result/ulimit_mem200.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/ulimit_mem200.monitor.log](./logs/result/ulimit_mem200.monitor.log)

물리 메모리(RSS)가 67MB에서 192MB까지 오른 뒤 내려가지 않았습니다.

**[logs/result/ulimit_mem200.monitor.log](./logs/result/ulimit_mem200.monitor.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행 중 `monitor.sh`가 수집한 결과

```
[2026-12-30 22:29:45] PROCESS:agent-leak-app CPU:13.0% MEM:0.8% RSS:67MB DISK:954G
[2026-12-30 22:29:58] PROCESS:agent-leak-app CPU:13.7% MEM:1.8% RSS:142MB DISK:954G
[2026-12-30 22:30:11] PROCESS:agent-leak-app CPU:17.0% MEM:2.5% RSS:192MB DISK:954G
[2026-12-30 22:39:40] PROCESS:agent-leak-app CPU:11.0% MEM:2.5% RSS:192MB DISK:954G
[2026-12-30 22:39:47] PROCESS:agent-leak-app NOT_RUNNING
```

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/ulimit_mem200.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/ulimit_mem200.ps.log](./logs/result/ulimit_mem200.ps.log)

**[logs/result/ulimit_mem200.ps.log](./logs/result/ulimit_mem200.ps.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행 중 `ps` / `top`으로 수집한 결과

```
    PID     TID STAT     TIME WCHAN                COMMAND
     11      11 S    00:00:00 do_wait              agent-leak-app
     13      13 SN   00:01:25 poll_schedule_timeou agent-leak-app
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
     11 grayliar  20   0    3000   2300   2072 S   0.0   0.0   0:00.11 agent-l+
     13 grayliar  30  10  198836 194468   7592 S   0.0   2.5   1:25.65 agent-l+
```

`VIRT`가 198836KB로 제한 200000KB에 거의 닿아 있습니다.

> `(ulimit -v 200000; timeout -s INT 600 ./result.sh ulimit_mem200)` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/ulimit_mem200.exit.log](./logs/result/ulimit_mem200.exit.log)

**[logs/result/ulimit_mem200.exit.log](./logs/result/ulimit_mem200.exit.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행이 끝난 뒤 `result.sh`가 남긴 기록

```
ulimit_mem200 app=./agent-leak-app ulimit_v=200000 ulimit_t=unlimited MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false / 시작 2026-12-30 22:29:44, 종료 2026-12-30 22:39:45 / exit 0
```

600초까지 스스로 종료되지 않아 `timeout`이 SIGINT를 보냈고, 앱이 정리한 뒤 `exit 0`으로 끝났습니다.

PDF 예시의 `Memory limit exceeded`, `SELF-TERMINATED` 로그는 **나오지 않았습니다.**

## 3. Root Cause Analysis (원인 분석)

- **직접 원인:** 앱은 25MB씩 메모리를 늘립니다. `ulimit -v`는 프로세스의 가상 메모리 크기를 제한하므로, 175MB를 쥔 상태에서 다음 25MB 요청이 거절됩니다.
- **프로세스가 살아 있는 이유:** 이 제한을 넘으면 커널은 프로세스를 죽이지 않고 할당 요청만 실패시킵니다. 앱은 실패를 기록하고 계속 실행합니다. 시스템 전체 메모리가 바닥났을 때 동작하는 커널 OOM Killer와는 다릅니다.
- **메모리를 반환하지 않는 이유(추정):** 제한이 넉넉하면 275MB에 도달한 뒤 `RAMP DOWN`으로 바뀝니다. 할당에 실패하면 그 지점에 닿지 못해 175MB를 쥔 채 머무는 것으로 보입니다.
- **메모리 누수 여부:** 이번 관측으로는 누수가 아닙니다. 제한이 넉넉하면 주기마다 0MB까지 반환됩니다([실행 로그](./logs/agent-app-linux-x86.log)).
- **시스템 영향:** 쥐고 있는 메모리만큼 다른 프로세스가 쓸 물리 메모리가 줄어듭니다. 누수처럼 계속 늘어나면 스왑이 시작되어 전체가 느려지고, 결국 OOM Killer가 동작합니다.

## 4. Workaround & Verification (조치 및 검증)

### 4-1. PDF가 지정한 `MEMORY_LIMIT` 비교

| | MEMORY_LIMIT | 최고 RSS | 정상 주기(PEAK) | 종료 |
|---|---|---|---|---|
| Before | 50 | 292MB | 6회 | 스스로 종료 안 함 (600초) |
| After | 512 | 292MB | 6회 | 스스로 종료 안 함 (600초) |

> `./monitor.sh agent-leak-app > logs/result/mem_limit50.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/mem_limit50.monitor.log](./logs/result/mem_limit50.monitor.log)

> `MEMORY_LIMIT=50 timeout -s INT 600 ./result.sh mem_limit50` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/mem_limit50.app.log](./logs/result/mem_limit50.app.log)

> `./monitor.sh agent-leak-app > logs/result/mem_limit512.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/mem_limit512.monitor.log](./logs/result/mem_limit512.monitor.log)

> `MEMORY_LIMIT=512 timeout -s INT 600 ./result.sh mem_limit512` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/mem_limit512.app.log](./logs/result/mem_limit512.app.log)

**차이가 없었습니다.** 50으로 설정해도 275MB까지 할당했으므로 제공된 앱은 이 값으로 프로세스를 종료하지 않는 것으로 판단됩니다.

### 4-2. 대체 조치: `ulimit -v` 비교

| | ulimit -v | 최고 `Total` | 최고 RSS | OOM 로그 | PEAK |
|---|---|---|---|---|---|
| Before | 200000 | 175MB | 192MB | 95번 | 0회 |
| After | 400000 | 275MB | 292MB | 0번 | 6회 |

> `./monitor.sh agent-leak-app > logs/result/ulimit_mem400.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/ulimit_mem400.monitor.log](./logs/result/ulimit_mem400.monitor.log)

> `(ulimit -v 400000; timeout -s INT 600 ./result.sh ulimit_mem400)` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/ulimit_mem400.app.log](./logs/result/ulimit_mem400.app.log)

**[logs/result/ulimit_mem400.app.log](./logs/result/ulimit_mem400.app.log) 파일 내용 (발췌)** : `./agent-leak-app`를 실행해 출력된 로그

```
2026-12-30 22:30:42,067 [INFO] >>> PEAK REACHED (Max Load). Switching to RAMP DOWN. ▼ <<<
```

**검증 결과:** 같은 시간 동안 OOM이 사라지고 메모리를 올렸다 내리는 주기가 돌아왔습니다.

**근본 해결 제안:** 할당에 실패하면 바로 메모리를 반환하는 단계로 넘어가고, 재시도 횟수를 제한합니다.

---

# [Bug] CPU 과점유 - 누적 CPU 시간 제한으로 강제 종료

## 1. Description (현상 설명)

| 항목 | 내용 |
|---|---|
| 어디서 | WSL2 Ubuntu 26.04 |
| 누가 | 일반 사용자 `grayliar`가 실행한 `agent-leak-app` |
| 무엇을 | 앱 로그에 오류 없이 작업 도중 종료 |
| 어떻게 | `ulimit -t 15`(CPU 시간 15초)를 걸고 실행 |
| 왜 | 누적 CPU 사용 시간이 제한을 넘어 커널이 종료 |

## 2. Evidence & Logs (증거 자료)

> `(ulimit -t 15; timeout -s INT 600 ./result.sh ulimit_cpu15)` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/ulimit_cpu15.app.log](./logs/result/ulimit_cpu15.app.log)

마지막 기록 뒤에 종료 메시지가 없습니다.

**[logs/result/ulimit_cpu15.app.log](./logs/result/ulimit_cpu15.app.log) 파일 내용 (발췌)** : `./agent-leak-app`를 실행해 출력된 로그

```
2026-12-30 22:31:37,221 [INFO] [Memory] Increasing... (+25 MB) Total: 100 MB
2026-12-30 22:31:37,221 [INFO] [CPU] Occupy core for 4s (Level 4)
```

> `(ulimit -t 15; timeout -s INT 600 ./result.sh ulimit_cpu15)` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/ulimit_cpu15.exit.log](./logs/result/ulimit_cpu15.exit.log)

종료 코드는 `exit 137`입니다.

**[logs/result/ulimit_cpu15.exit.log](./logs/result/ulimit_cpu15.exit.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행이 끝난 뒤 `result.sh`가 남긴 기록

```
ulimit_cpu15 app=./agent-leak-app ulimit_v=unlimited ulimit_t=15 MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false / 시작 2026-12-30 22:29:44, 종료 2026-12-30 22:31:39 / exit 137
```

> `./monitor.sh agent-leak-app > logs/result/ulimit_cpu15.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/ulimit_cpu15.monitor.log](./logs/result/ulimit_cpu15.monitor.log)

**[logs/result/ulimit_cpu15.monitor.log](./logs/result/ulimit_cpu15.monitor.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행 중 `monitor.sh`가 수집한 결과

```
[2026-12-30 22:29:45] PROCESS:agent-leak-app CPU:12.3% MEM:0.8% RSS:67MB DISK:954G
[2026-12-30 22:30:34] PROCESS:agent-leak-app CPU:12.3% MEM:3.8% RSS:292MB DISK:954G
[2026-12-30 22:31:35] PROCESS:agent-leak-app CPU:11.6% MEM:1.5% RSS:117MB DISK:954G
[2026-12-30 22:31:41] PROCESS:agent-leak-app NOT_RUNNING
```

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/ulimit_cpu15.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/ulimit_cpu15.ps.log](./logs/result/ulimit_cpu15.ps.log)

`top -H`의 누적 시간(`TIME+`)이 마지막 표본에서 15.16초로, 제한 15초에 도달했습니다.

**[logs/result/ulimit_cpu15.ps.log](./logs/result/ulimit_cpu15.ps.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행 중 `ps` / `top`으로 수집한 결과

```
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
     13 grayliar  30  10   70816  66408   7552 S   0.0   0.8   0:14.08 agent-l+
     13 grayliar  30  10   70800  66372   7552 S  20.0   0.8   0:14.43 agent-l+
     13 grayliar  30  10   96400  91972   7552 S  20.0   1.2   0:15.16 agent-l+
```

**CPU 급상승 구간은 없었습니다.** 이 실험의 관제 CPU 사용률은 4.7~17.7% 사이였습니다. `WATCHDOG`, `SIGTERM` 로그도 나오지 않았습니다.

## 3. Root Cause Analysis (원인 분석)

- **직접 원인:** 커널은 프로세스가 쓴 CPU 시간을 누적해서 세고, `ulimit -t` 한도를 넘으면 신호를 보냅니다. `exit 137`은 128 + 9로 SIGKILL을 뜻합니다.
- **로그가 끊긴 이유:** SIGKILL은 프로세스가 받아서 처리할 수 없으므로 종료 메시지를 남길 기회가 없습니다.
- **종료가 약 2분 뒤인 이유:** 제한은 경과 시간이 아니라 CPU를 실제로 쓴 시간입니다. 사용률이 평균 13% 수준이면 15초를 채우는 데 약 2분이 걸립니다.
- **시스템 지연과의 관계:** 한 프로세스가 CPU를 오래 점유하면 다른 프로세스가 실행 대기 큐에서 기다리는 시간이 늘어납니다. CPU 시간 제한은 이를 끊는 보호 장치입니다. 앱 내부 Watchdog과 목적은 같지만, `ulimit -t`는 순간 사용률이 아니라 누적 시간을 봅니다.
- **참고:** 앱은 시작할 때 `Process priority lowered (nice=10)`을 남기며, 스스로 우선순위를 낮춰 다른 작업에 CPU를 양보합니다.

## 4. Workaround & Verification (조치 및 검증)

### 4-1. PDF가 지정한 `CPU_MAX_OCCUPY` 비교

| | CPU_MAX_OCCUPY | 관제 CPU 범위 | 정상 주기(PEAK) | 종료 |
|---|---|---|---|---|
| Before | 10 | 1~22.3% | 6회 | 스스로 종료 안 함 (600초) |
| After | 100 | 1.3~21.9% | 6회 | 스스로 종료 안 함 (600초) |

> `./monitor.sh agent-leak-app > logs/result/cpu_occupy10.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/cpu_occupy10.monitor.log](./logs/result/cpu_occupy10.monitor.log)

> `CPU_MAX_OCCUPY=10 timeout -s INT 600 ./result.sh cpu_occupy10` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/cpu_occupy10.app.log](./logs/result/cpu_occupy10.app.log)

> `./monitor.sh agent-leak-app > logs/result/cpu_occupy100.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/cpu_occupy100.monitor.log](./logs/result/cpu_occupy100.monitor.log)

> `CPU_MAX_OCCUPY=100 timeout -s INT 600 ./result.sh cpu_occupy100` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/cpu_occupy100.app.log](./logs/result/cpu_occupy100.app.log)

**차이가 없었습니다.** 10으로 설정해도 10%를 넘는 표본이 186개 중 176개였고 스스로 종료되지 않았습니다.

### 4-2. 대체 조치: `ulimit -t` 비교

| | ulimit -t | 생존 시간 | 결과 |
|---|---|---|---|
| Before | 15 | 115초 | 강제 종료 (`exit 137`) |
| After | 60 | 447초 | 강제 종료 (`exit 137`) |

> `./monitor.sh agent-leak-app > logs/result/ulimit_cpu60.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/ulimit_cpu60.monitor.log](./logs/result/ulimit_cpu60.monitor.log)

> `(ulimit -t 60; timeout -s INT 600 ./result.sh ulimit_cpu60)` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/ulimit_cpu60.app.log](./logs/result/ulimit_cpu60.app.log)

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/ulimit_cpu60.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/ulimit_cpu60.ps.log](./logs/result/ulimit_cpu60.ps.log)

> `(ulimit -t 60; timeout -s INT 600 ./result.sh ulimit_cpu60)` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/ulimit_cpu60.exit.log](./logs/result/ulimit_cpu60.exit.log)

**[logs/result/ulimit_cpu60.exit.log](./logs/result/ulimit_cpu60.exit.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행이 끝난 뒤 `result.sh`가 남긴 기록

```
ulimit_cpu60 app=./agent-leak-app ulimit_v=unlimited ulimit_t=60 MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false / 시작 2026-12-30 22:29:44, 종료 2026-12-30 22:37:11 / exit 137
```

**[logs/result/ulimit_cpu60.monitor.log](./logs/result/ulimit_cpu60.monitor.log) 파일 내용 (발췌)** : `./agent-leak-app` 실행 중 `monitor.sh`가 수집한 결과

```
[2026-12-30 22:37:06] PROCESS:agent-leak-app CPU:12.7% MEM:2.8% RSS:217MB DISK:954G
[2026-12-30 22:37:12] PROCESS:agent-leak-app NOT_RUNNING
```

**검증 결과:** 생존 시간이 약 3.9배로 늘었습니다. 다만 누적 시간 제한이므로 한도를 올려도 `exit 137`로 종료됩니다. 마지막 표본의 `TIME+`는 1:00.28로 제한 60초에 도달했습니다.

**근본 해결 제안:** 부하 단계 사이의 쉬는 시간을 늘려 CPU 사용량 자체를 줄입니다.

---

# [Bug] Deadlock - 락을 반대 순서로 잡아 30초간 무응답

> **제공된 앱이 아니라 직접 작성한 [`deadlock.py`](./deadlock.py)로 재현한 결과입니다.** 제공된 앱은 `MULTI_THREAD_ENABLE=true`로 600초를 실행해도 프로세스마다 스레드가 하나뿐이었고 데드락이 나지 않았습니다.

> `MULTI_THREAD_ENABLE=true timeout -s INT 600 ./result.sh app_mt_true` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/app_mt_true.app.log](./logs/result/app_mt_true.app.log)

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/app_mt_true.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/app_mt_true.ps.log](./logs/result/app_mt_true.ps.log)

## 1. Description (현상 설명)

| 항목 | 내용 |
|---|---|
| 어디서 | WSL2 Ubuntu 26.04 |
| 누가 | `deadlock.py`의 작업 스레드 Worker-A, Worker-B |
| 무엇을 | PID는 있지만 로그가 30초 동안 멈춤 |
| 어떻게 | `MULTI_THREAD_ENABLE=true`로 실행 |
| 왜 | 두 스레드가 락을 서로 반대 순서로 획득 |

`deadlock.py`는 `acquire(timeout=30)`을 사용합니다. 그래서 데드락은 **30초 동안 유지된 뒤** 한쪽이 포기하면서 풀립니다. 영구 정지를 재현한 것은 아닙니다.

## 2. Evidence & Logs (증거 자료)

> `MULTI_THREAD_ENABLE=true timeout -s INT 600 ./result.sh deadlock_true ./deadlock.py` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/deadlock_true.app.log](./logs/result/deadlock_true.app.log)

**[logs/result/deadlock_true.app.log](./logs/result/deadlock_true.app.log) 파일 내용 (발췌)** : `./deadlock.py`를 실행해 출력된 로그

```
2026-12-30 22:29:45 [Worker-A] lock1 대기, lock2 대기
2026-12-30 22:29:45 [Worker-A] lock1 잠김
2026-12-30 22:29:45 [Worker-B] lock2 대기, lock1 대기
2026-12-30 22:29:45 [Worker-B] lock2 잠김
2026-12-30 22:29:46 [Worker-A] lock1 보유 중, lock2 상대방이 소유(대기)
2026-12-30 22:29:46 [Worker-B] lock2 보유 중, lock1 상대방이 소유(대기)
2026-12-30 22:30:16 [Worker-A] Deadlock 발생, lock2 획득 실패.
ExitStack 락 자동 해제
2026-12-30 22:30:16 [Worker-B] lock1 잠김
2026-12-30 22:30:16 [Worker-B] deadlock process complete!
```

PDF의 `WAITING ... BLOCKED`에 해당하는 로그는 `상대방이 소유(대기)`입니다.

> `while ids=$(pgrep -d, -x deadlock.py); do { date '+===== %F %T'; ps -ef | grep '[/]deadlock.py'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/deadlock_true.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/deadlock_true.ps.log](./logs/result/deadlock_true.ps.log)

PID 11이 남아 있고, 스레드 3개가 모두 락 대기(`futex_do_wait`) 상태입니다.

**[logs/result/deadlock_true.ps.log](./logs/result/deadlock_true.ps.log) 파일 내용 (발췌)** : `./deadlock.py` 실행 중 `ps` / `top`으로 수집한 결과

```
grayliar      11       7  0 22:29 pts/0    00:00:00 /usr/bin/python3 ./deadlock.py
    PID     TID STAT     TIME WCHAN                COMMAND
     11      11 Sl   00:00:00 futex_do_wait        deadlock.py
     11      13 Sl   00:00:00 futex_do_wait        Thread-1 (work)
     11      14 Sl   00:00:00 futex_do_wait        Thread-2 (work)
```

> `./monitor.sh deadlock.py > logs/result/deadlock_true.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/deadlock_true.monitor.log](./logs/result/deadlock_true.monitor.log)

CPU와 메모리가 멈춘 동안 변하지 않았습니다.

**[logs/result/deadlock_true.monitor.log](./logs/result/deadlock_true.monitor.log) 파일 내용 (발췌)** : `./deadlock.py` 실행 중 `monitor.sh`가 수집한 결과

```
[2026-12-30 22:29:46] PROCESS:deadlock.py CPU:0.0% MEM:0.1% RSS:11MB DISK:954G
[2026-12-30 22:29:49] PROCESS:deadlock.py CPU:0.0% MEM:0.1% RSS:11MB DISK:954G
[2026-12-30 22:29:52] PROCESS:deadlock.py CPU:0.0% MEM:0.1% RSS:11MB DISK:954G
```

> `MULTI_THREAD_ENABLE=true timeout -s INT 600 ./result.sh deadlock_true ./deadlock.py` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/deadlock_true.exit.log](./logs/result/deadlock_true.exit.log)

**[logs/result/deadlock_true.exit.log](./logs/result/deadlock_true.exit.log) 파일 내용 (발췌)** : `./deadlock.py` 실행이 끝난 뒤 `result.sh`가 남긴 기록

```
deadlock_true app=./deadlock.py ulimit_v=unlimited ulimit_t=unlimited MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true / 시작 2026-12-30 22:29:45, 종료 2026-12-30 22:30:16 / exit 0
```

## 3. Root Cause Analysis (원인 분석)

Worker-A는 lock1을 쥔 채 lock2를 기다리고, Worker-B는 lock2를 쥔 채 lock1을 기다립니다. 메인 스레드는 두 스레드가 끝나기를 기다리므로 함께 멈춥니다.

| 교착상태 조건 | 이 코드에서 |
|---|---|
| 상호 배제 | 락 하나는 한 스레드만 가질 수 있음 |
| 점유 대기 | 락 하나를 쥔 채 다른 락을 기다림 |
| 비선점 | 상대의 락을 강제로 뺏을 수 없음 |
| 순환 대기 | A는 B를, B는 A를 기다림 |

락을 얻지 못한 스레드는 futex 대기 상태로 잠듭니다. 실행할 일이 없어 CPU가 0%이고, 오류가 아니므로 프로세스도 죽지 않습니다. 30초가 지나면 한 스레드가 획득을 포기하고 `ExitStack`이 쥐고 있던 락을 풀어 순환 대기가 깨집니다. 이는 **타임아웃을 이용한 교착 회복**입니다.

## 4. Workaround & Verification (조치 및 검증)

`MULTI_THREAD_ENABLE`을 `true`에서 `false`로 바꿨습니다.

| | MULTI_THREAD_ENABLE | 대상 | 결과 |
|---|---|---|---|
| Before | true | `deadlock.py` | 30초 동안 정지 |
| After | false | `deadlock.py` | 데드락 없음. 단, 스레드를 만들지 않고 안내 문구만 출력 후 종료 |
| 참고 | false | 제공 앱 | 메모리 상승과 하강 주기를 정상 수행 |

> `MULTI_THREAD_ENABLE=false timeout -s INT 600 ./result.sh deadlock_false ./deadlock.py` 명령어를 통해 앱 로그 저장.<br>
> [logs/result/deadlock_false.app.log](./logs/result/deadlock_false.app.log)

**[logs/result/deadlock_false.app.log](./logs/result/deadlock_false.app.log) 파일 내용 (발췌)** : `./deadlock.py`를 실행해 출력된 로그

```
멀티 쓰레드 환경을 실행할 수 없습니다.
멀티쓰레드가 되는 환경에서 실행하세요
```

> `MULTI_THREAD_ENABLE=false timeout -s INT 600 ./result.sh deadlock_false ./deadlock.py` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/deadlock_false.exit.log](./logs/result/deadlock_false.exit.log)

> `./agent-app-linux-x86 2>&1 | tee -i logs/agent-app-linux-x86.log` 명령어를 통해 logs 폴더에 로그 저장.<br>
> [logs/agent-app-linux-x86.log](./logs/agent-app-linux-x86.log)

**한계:** `deadlock.py`의 `false`는 작업을 하지 않으므로 "false에서 정상 처리"를 증명하지는 못합니다. 데드락 경로를 실행하지 않았다는 것만 확인했습니다.

**근본 해결 제안:** Worker-B도 lock1, lock2 순서로 잡게 하면 순환 대기가 생기지 않아 멀티스레드를 켠 채 쓸 수 있습니다. `false`일 때는 두 작업을 차례로 실행하도록 고칩니다.

---

# 나머지 측정 로그

## 실험 종료 로그 작성 방법

실험 종료 로그는 앱이 출력하는 로그가 아닙니다. 실험이 끝난 뒤 **어떤 조건으로 실행했고, 언제 어떻게 끝났는지**를 적은 한 줄 기록이며, 파일 이름은 `실험이름.exit.log`입니다.

[`result.sh`](#resultsh로-실행하고-측정하기)로 앱을 실행하면 앱이 끝날 때 자동으로 작성됩니다.

1. [준비 방법](#준비-방법-wsl)을 마칩니다.
2. `./result.sh 실험이름`처럼 입력해 실행합니다. 제한 시간을 두려면 `timeout -s INT 600 ./result.sh 실험이름`처럼 입력합니다.
3. 앱이 끝나거나 `Ctrl+C`로 끝내면 `logs/result/실험이름.exit.log`가 만들어집니다.

기록에는 실험이름, 실행파일, `ulimit` 값, 환경변수, 시작 시각, 종료 시각, 종료 코드가 담깁니다.

## 본문에서 인용하지 않은 로그

아래는 실험 종료 로그뿐 아니라 `ps` / `top`, 관제 로그도 함께 모은 것입니다.

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/ulimit_mem400.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/ulimit_mem400.ps.log](./logs/result/ulimit_mem400.ps.log)

> `(ulimit -v 400000; timeout -s INT 600 ./result.sh ulimit_mem400)` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/ulimit_mem400.exit.log](./logs/result/ulimit_mem400.exit.log)

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/mem_limit50.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/mem_limit50.ps.log](./logs/result/mem_limit50.ps.log)

> `MEMORY_LIMIT=50 timeout -s INT 600 ./result.sh mem_limit50` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/mem_limit50.exit.log](./logs/result/mem_limit50.exit.log)

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/mem_limit512.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/mem_limit512.ps.log](./logs/result/mem_limit512.ps.log)

> `MEMORY_LIMIT=512 timeout -s INT 600 ./result.sh mem_limit512` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/mem_limit512.exit.log](./logs/result/mem_limit512.exit.log)

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/cpu_occupy10.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/cpu_occupy10.ps.log](./logs/result/cpu_occupy10.ps.log)

> `CPU_MAX_OCCUPY=10 timeout -s INT 600 ./result.sh cpu_occupy10` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/cpu_occupy10.exit.log](./logs/result/cpu_occupy10.exit.log)

> `while ids=$(pgrep -d, -x agent-leak-app); do { date '+===== %F %T'; ps -ef | grep '[/]agent-leak-app'; ps -L -o pid,tid,stat,time,wchan:20,comm -p $ids; top -H -b -n1 -p $ids | tail -n +7; } >> logs/result/cpu_occupy100.ps.log; sleep 5; done` 명령어를 통해 ps / top 출력 저장.<br>
> [logs/result/cpu_occupy100.ps.log](./logs/result/cpu_occupy100.ps.log)

> `CPU_MAX_OCCUPY=100 timeout -s INT 600 ./result.sh cpu_occupy100` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/cpu_occupy100.exit.log](./logs/result/cpu_occupy100.exit.log)

> `./monitor.sh agent-leak-app > logs/result/app_mt_true.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/app_mt_true.monitor.log](./logs/result/app_mt_true.monitor.log)

> `MULTI_THREAD_ENABLE=true timeout -s INT 600 ./result.sh app_mt_true` 명령어를 통해 실험 종료 로그 저장.<br>
> [logs/result/app_mt_true.exit.log](./logs/result/app_mt_true.exit.log)

> `./monitor.sh deadlock.py > logs/result/deadlock_false.monitor.log` 명령어를 통해 관제 로그 저장.<br>
> [logs/result/deadlock_false.monitor.log](./logs/result/deadlock_false.monitor.log)

# 준비 방법 (WSL)

`agent-app-linux-x86`, `deadlock.py`, `monitor.sh`, `result.sh`, `measure_all.sh`가 있는 폴더에서 아래와 같이 입력합니다.


```
chmod +x agent-app-linux-x86 monitor.sh deadlock.py result.sh measure_all.sh
```
실행 권한을 부여합니다.


```
cp agent-app-linux-x86 agent-leak-app
```
Linux는 프로세스 이름을 15자까지만 저장합니다. `agent-app-linux-x86`(19자)은 `monitor.sh`처럼 이름으로 프로세스를 찾는 스크립트에서 찾을 수 없으므로, 14자인 `agent-leak-app`으로 복사합니다.


```
mkdir -p logs/result ~/agent/upload_files ~/agent/api_keys ~/agent/logs
```
1. logs/result 폴더로 저장하는 명령어가 있습니다.
2. 첨부파일의 agent-leak-app 파일을 실행하기 위해서 환경변수 AGENT_UPLOAD_DIR 생성 필요.
3. 첨부파일의 agent-leak-app 파일을 실행하기 위해서 환경변수 AGENT_KEY_PATH 생성 필요.
4. 첨부파일의 agent-leak-app 파일을 실행하기 위해서 AGENT_LOG_DIR 디렉터리 (존재 + 쓰기 권한) 생성 필요.


```
echo agent_api_key_test > ~/agent/api_keys/secret.key
```
첨부파일의 agent-leak-app 파일을 실행하기 위해서 secret.key 생성 필요. 파일 내용은 agent_api_key_test


```
export AGENT_HOME=$HOME/agent AGENT_PORT=15034
```
첨부파일의 agent-leak-app 파일을 실행하기 위해서 AGENT_HOME은 $HOME/agent로 설정. AGENT_PORT는 15034로 설정.


```
export AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files AGENT_KEY_PATH=$AGENT_HOME/api_keys AGENT_LOG_DIR=$AGENT_HOME/logs
```
첨부파일의 agent-leak-app 파일을 실행하기 위해서 AGENT_UPLOAD_DIR은 $AGENT_HOME/upload_files로 설정. AGENT_KEY_PATH는 $AGENT_HOME/api_keys로 설정. AGENT_LOG_DIR는 $AGENT_HOME/logs로 설정


```
export MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
```
첨부파일의 agent-leak-app 파일을 실행하기 위해서 MEMORY_LIMIT은 256, CPU_MAX_OCCUPY는 50, MULTI_THREAD_ENABLE은 false로 설정. 데드락을 실행할 때는 명령어 앞에 `MULTI_THREAD_ENABLE=true`를 붙이므로 그 실행에만 true가 적용됩니다.

## `result.sh`로 실행하고 측정하기

[`result.sh`](./result.sh)는 앱을 실행해 화면에 보여 주면서 `logs/result/이름.app.log`에 저장하고, 앱이 끝나면 `logs/result/이름.exit.log`에 실험 조건, 시작·종료 시각, 종료 코드를 남깁니다.

```bash
./result.sh 이름 [실행파일]    # 실행파일을 생략하면 ./agent-leak-app
```

위의 준비를 마친 터미널(첫 번째 창)에서 실험을 하나씩 실행합니다.

```bash
# OOM: Before / After
(ulimit -v 200000; timeout -s INT 600 ./result.sh ulimit_mem200)
(ulimit -v 400000; timeout -s INT 600 ./result.sh ulimit_mem400)

# CPU: Before / After
(ulimit -t 15; timeout -s INT 600 ./result.sh ulimit_cpu15)
(ulimit -t 60; timeout -s INT 600 ./result.sh ulimit_cpu60)

# Deadlock: Before / After
MULTI_THREAD_ENABLE=true ./result.sh deadlock_true ./deadlock.py
MULTI_THREAD_ENABLE=false ./result.sh deadlock_false ./deadlock.py
```

앱이 시작되면 두 번째 창에서 관제 로그를 저장합니다. `이름`은 첫 번째 창과 맞추고, 데드락은 `agent-leak-app` 대신 `deadlock.py`를 씁니다.

```bash
./monitor.sh agent-leak-app | tee logs/result/ulimit_mem200.monitor.log
```

- 직접 끝낼 때는 첫 번째 창에서 `Ctrl+C`를 누릅니다. 종료 기록은 그대로 남습니다.
- `exit 137`은 SIGKILL로 강제 종료된 것입니다. `timeout`이나 `Ctrl+C`로 끝낸 경우 앱이 스스로 정리하고 `exit 0`을 남길 수 있으므로, 종료 원인은 `.app.log`의 마지막 줄과 함께 확인합니다.
- 같은 `이름`으로 다시 실행하면 이전 파일을 덮어씁니다.
- 11개를 한 번에 측정하려면 `./measure_all.sh`를 실행합니다. `logs/result/`에 이전 로그가 있으면 실행하지 않습니다.
