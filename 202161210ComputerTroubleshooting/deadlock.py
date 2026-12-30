#!/usr/bin/python3
##### py 파일 실행시 python3를 붙이기 않기 위한 방법.

#####
###데드락은 오류 창이 나타나는 형식이 아닙니다. 락이 풀릴때까지 대시하고 있는 상태
###데드락을 직접 보기 위해서 데드락이 났다는 함수를 통해 확인합니다.
#####

##### 파이썬으로 데드락을 구현하기 위한 구현 코드
import os, threading, time
from contextlib import ExitStack

### 딕셔너리 방식으로 뮤텍스 lock1, lock2를 만듭니다.(뮤텍스로 만드는 이유는 한 번에 1개 스레드만 접근하기 위해서)
### 뮤텍스는 이 코드에서 총 2개일뿐입니다.
##### 원한다면 추가 확장하면 됩니다.
locks = {
    "lock1": threading.Lock(),
    "lock2": threading.Lock()
    }

### 데드락을 구현하기 위해 작업을 정의. 배열로 튜플 형식을 통해 바꾸지 못하게 만든다.
### 배열을 통해 손쉽게 작업을 하기 위해서
##### 원한다면 추가 확장하면 됩니다.
jobs = [
    ("Worker-A", "lock1", "lock2"),
    ("Worker-B", "lock2", "lock1")
    ]

### 로그를 출력하는 함수
def log(name, msg):
    ### log 출력시 현재 로컬 시간을 YYYY-MM-DD HH:MM:SS 형식으로 시간을 출력
    ### flush는 print의 인자로, 기존 메모리에 모아놨다가 출력 하는 방식으로 바로 출력으로 변경
    ### 데드락, 프로세스가 강제 종료되면 원인 추적 로그가 파일에 남지 않을수도 있기 때문 
    print(time.strftime("%F %T"), f"[{name}] {msg}", flush=True)


###  *lock_num을 함으로써, 다음에 들어오는 인자들을 튜플로 받겠다고 선언.
def work(name, *lock_num):
    ### ExitStack함수는 클래스이며 from contextlib import ExitStack 가져왔다.
    ### with와 함께 작성한 이유는 코드가 끝나고 자동으로 stack.__exit__을 자동 호출하기 위해서
    with ExitStack() as stack:
        ### 초기 상태 로그 출력
        init_message = ", ".join(f"{k} 대기" for k in lock_num)
        log(name, init_message)

        for idx, key in enumerate(lock_num):

            ### lock 현상을 검출하기 전 상태 출력.
            if idx > 0 and locks[key].locked():

                ### 상태 저장 리스트
                status_list = []

                for i, k in enumerate(lock_num):
                    if i < idx:
                        status_list.append(f"{k} 보유 중")
                    elif locks[k].locked():
                        status_list.append(f"{k} 상대방이 소유(대기)")
                    else:
                        status_list.append(f"{k} 아무도 보유하지 않아서 비어 있음")
                log(name, ", ".join(status_list))

            ##### 여기서 부터 deadlock 구현
            ### acquire 함수가 3초 동안 잠근다는 코드
            acquired = locks[key].acquire(timeout=30)

            ### 잠궜는데 풀지 못했다면, deadlock 발생 증거 로그 출력!!!
            if not acquired:
                log(name, f"Deadlock 발생, {key} 획득 실패.\nExitStack 락 자동 해제")
                return

            ###종료 시점(with ExitStack() as stack)에서 뮤텍스락이 자동 해제 등록
            stack.callback(locks[key].release)
            log(name, f"{key} 잠김")

            ### worker-A가 첫 번째 lock을 잡고나서, worker-B가 두 번째 lock을 잡게 하기위해서.
            if idx == 0:
                ###멀티 쓰레드가 켜지 않았다면, time.sleep(1)을 할 필요가 없습니다.
                ###멀티 쓰레드가 켜지면서, worker-A가 lock1과 lock2를 모두 잡을 수 있어 sleep(1)을 하는 겁니다.
                time.sleep(1)

        ### for 문이 모두 잘 수행되었다는 증거
        log(name, "deadlock process complete!")


############### 여기 부터 main 함수 실행.

##### 환경 변수 설정에서 멀티 쓰레드를 사용하겠다고 바꾼다.
if os.environ["MULTI_THREAD_ENABLE"] == "true":
    ###jobs로 설정한 (worker-A, lock1, lock2)을 가져옵니다.
    for job in jobs:
        ### Threading.Tread Class가 있고 target(실행함수), args(인자)가 있습니다.
        threading.Thread(target=work, args=job).start()
else:
    print("멀티 쓰레드 환경을 실행할 수 없습니다.\n멀티쓰레드가 되는 환경에서 실행하세요")
