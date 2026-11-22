# 내가 만든 웹사이트를 인터넷에 올려 누구나 쓰게 하기

> AWS 서울 리전(`ap-northeast-2`)에서 IAM 사용자 -> VPC -> Subnet -> Internet Gateway -> Route Table -> Security Group -> EC2 -> 접속 후 nginx 설치 순서로 웹 서버 환경을 직접 구축

---

## 1. 개요

| 항목 | 내용 |
|---|---|
| 클라우드 / 리전                | AWS / `ap-northeast-2` (서울)        |
| OS / 인스턴스 유형             | Ubuntu Server 26.04 LTS / `t3.micro` [인증](docs/images/Ubuntu.png)|
| 스토리지                       | 8 GiB gp3 (기본값)                   |
| 외부 접속 검증 방식            | **내부 접속(curl -I http://localhost), 외부 접속(curl -I https://example.com)** |

## 제약 조건과 준수 여부

| 제약 | 준수 방법 |
|---|---|
| 루트 계정으로 콘솔 작업 금지 | 루트는 IAM 사용자 생성에만 1회 사용, 이후 `mission-user`로 로그인 [인증](docs/images/User01.png)|
| 관리자 권한 금지 | `AdministratorAccess` 미부여, EC2/VPC 관련 정책만 연결 [AmazonVPCFullAccess(VPC 전체 권한), AmazonEC2FullAccess(EC2 전체 권한), IAMUserChangePassword(본인 비밀번호 변경 권한) 부여](docs/images/Authority.png)|
| 서울 리전 고정 | 모든 리소스를 `ap-northeast-2`에 생성 [인증1](docs/images/t3.png) [인증2](docs/images/seoul.png)|
| 프리 티어 | micro급 인스턴스 1대, EBS 8 GiB [인증](docs/images/t3.png)|
| 전체 포트 개방 금지 | 인바운드는 80(전체)과 22(내 IP)만 허용 [인증](docs/images/InBound.png)|

---

## 2. 아키텍처

[아키텍처](docs/images/Architecture.png)

```
                       Internet
                          │
                 ┌────────┴────────┐
                 │ Internet Gateway │  mission-igw
                 └────────┬────────┘
┌─ VPC 10.0.0.0/16 (mission-vpc) ───┴─────────────────────────┐
│  Route Table: 0.0.0.0/0 → mission-igw                       │
│  ┌─ Public Subnet 10.0.1.0/24 (ap-northeast-2a) ──────────┐ │
│  │  ┌─ Security Group (mission-web-sg) ─────────────────┐ │ │
│  │  │  IN: HTTP 80 ← 0.0.0.0/0, SSH 22 ← 내 IP          │ │ │
│  │  │  EC2 mission-web-server (Nginx)  Public IP: 〈x〉 │ │ │
│  │  └───────────────────────────────────────────────────┘ │ │
│  └────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
```

**트래픽 흐름**: 사용자가 `http://퍼블릭IP`로 요청하면
   1. Internet Gateway로 들어옵니다.
   2. 서브넷의 Route Table이 `0.0.0.0/0 → IGW` 경로로 안내합니다.
   3. Security Group이 80번 포트만 통과
   4. EC2의 Nginx가 응답합니다. 이 중 하나라도 빠지면(IGW 미연결, 경로 없음, 퍼블릭 IP 없음, SG에서 80 미허용) 외부에서 접속할 수 없습니다.

---

## 3. 웹 서비스 외부 접속 증빙

1. 브라우저로 http://[Public IP] 접속 [인증1](docs/images/WebSuccess01.png) [인증2](docs/images/WebSuccess02.png)
2.  GET http://<퍼블릭IP>/health 호출 [인증1](docs/images/health01.png)

## 4. 트러블 슈팅 보고서
1.증상 [window shell을 통해 ip 접속이 되지 않음] [사진](docs/images/Error01.png)

2.Bad owner or permissions on C:\Users\minsu/.ssh/config 오류 증상 원인 확인

3.원인은 과도한 접근 권한(상속 권한). Windows OpenSSH는 보안 정책상 .ssh 폴더 내의 config 파일이 현재 로그인한 사용자(minsu) 본인 외의 다른 계정(예: SYSTEM, Administrators 그룹 등)에게 수정·접근 권한이 열려 있으면 파일 변조 위험이 있다고 간주해 실행을 즉시 중단합니다.

4.이 문제를 config 파일의 권한 및 소유자 초기화를 시도

5.해결 입력방법
```powershell
icacls "C:\Users\minsu\.ssh\config" /reset
icacls "C:\Users\minsu\.ssh\config" /grant:r "$($env:USERNAME):(F)" /inheritance:r
```

6.해결 결과 [이미지](docs/images/Error03.png)

7.재발방지 : window powershell을 실행할 때, 관리자 권한으로 실행되는것으로 확인. window powershell 파일의 속성에서 시작 위치를 C:\Users 로 설정.

## 5. 기능 요구사항 및 삭제 체크

| 기능 | 이름 | 인증 | 삭제 완료 |
|---|---|---|---|
| VPC | `mission-vpc` | [사진](docs/images/VPC.png) | ■ |
| Subnet | `mission-public-subnet` | [사진](docs/images/PublicSubnet.png) | ■ |
| Internet Gateway | `mission-igw` | [사진](docs/images/InternetGateway.png) | ■ |
| Route Table | `Route Table` | [사진](docs/images/routTable.png) | ■ |
| Security Group | `Security Group` | [사진](docs/images/SecurityGroup.png) | ■ |
| Key Pair | `mission-key` | [사진](docs/images/KeyPair.png) | ■ |
| EC2 | `mission-web-server` | [사진](docs/images/EC2.png) | ■ |

---

## 6. 구축 과정


### Step 1. 최소 권한 IAM 사용자 생성

1. [AWS Management Console](https://console.aws.amazon.com)에 **루트 사용자**로 로그인합니다.
2. 검색창에 `IAM` 입력 → **IAM** 클릭.
3. 왼쪽 메뉴 **액세스 관리 (Access management) → 사용자 (Users)** → 오른쪽 위 **사용자 생성 (Create user)**.
4. **사용자 이름**에 `mission-user` 입력.
5. **AWS Management Console에 대한 사용자 액세스 권한 제공**을 체크하고, 두 라디오 버튼 중 **I want to create an IAM user (IAM 사용자를 생성하고 싶음)** 을 선택합니다. (Identity Center 항목은 선택하지 않음)
6. **사용자 지정 암호**를 입력하고, "다음 로그인 시 새 암호 생성" 체크는 해제 후 **다음 (Next)**.
7. 권한 옵션에서 **직접 정책 연결 (Attach policies directly)** 을 선택하고 아래 두 정책만 체크합니다. **`AdministratorAccess`는 체크하지 않습니다.**
   - `AmazonEC2FullAccess`
   - `AmazonVPCFullAccess`
8. **다음 → 사용자 생성**. 완료 화면의 **콘솔 로그인 URL**을 저장하고, 로그아웃한 뒤 `mission-user`로 다시 로그인합니다.

| 증빙 | 파일 |
|---|---|
| S01: 사용자 권한 탭 (정책 3개, 관리자 권한 없음) | [인증](docs/images/Authority.png) |
| S02: IAM 사용자로 로그인한 콘솔 (서울 리전) | [인증](docs/images/IAM_User.png) |

### Step 2. 리전 확인 및 네트워크(VPC) 구축

1. 화면 오른쪽 위 리전이 **아시아 태평양(서울) `ap-northeast-2`** 인지 확인합니다.
2. **VPC 생성**: VPC → 사용자 VPC (Your VPCs) → VPC 생성 (Create VPC)
   - 생성할 리소스: **VPC만 (VPC only)**
   - 이름 태그: `mission-vpc` / IPv4 CIDR: `10.0.0.0/16`
3. **서브넷 생성**: 서브넷 (Subnets) → 서브넷 생성 (Create subnet)
   - VPC: `mission-vpc` / 이름: `mission-public-subnet` / 가용 영역: `ap-northeast-2a` / CIDR: `10.0.1.0/24`
   - **(중요)** 생성 후 서브넷 선택 → 작업 (Actions) → 서브넷 설정 편집 (Edit subnet settings) → **퍼블릭 IPv4 주소 자동 할당 활성화 (Enable auto-assign public IPv4 address)** 체크 → 저장.
4. **인터넷 게이트웨이**: 인터넷 게이트웨이 (Internet gateways) → 생성 → 이름 `mission-igw` → 생성 직후 **VPC에 연결 (Attach to a VPC)** → `mission-vpc` 선택.
5. **라우팅 테이블**: 라우팅 테이블 (Route tables)에서 VPC 열이 `mission-vpc`인 행 선택 → 라우팅 (Routes) 탭 → 라우팅 편집 (Edit routes) → 라우팅 추가 (Add route)
   - 대상: `0.0.0.0/0` / 타겟: **인터넷 게이트웨이 → `mission-igw`** → 변경 사항 저장.

| 증빙 | 파일 |
|---|---|
| VPC 상세 | [인증](docs/images/VPC.png) |
| IGW (Attached) | [인증](docs/images/IGW_Map.png) |
| S05: 라우팅 탭 (`0.0.0.0/0 → igw`) | [인증](docs/images/routTable.png) |

### Step 3. 보안 그룹과 EC2 생성

**보안 그룹** (EC2 → 네트워크 및 보안 → 보안 그룹 → 생성)

| 방향 | 유형 | 소스 | 이유 |
|---|---|---|---|
| Inbound | HTTP (TCP 80) | `0.0.0.0/0` (Anywhere-IPv4) | 누구나 웹 접속 |
| Inbound | SSH (TCP 22) | 내 IP (My IP, `/32`) | 관리자(나)만 SSH |
| Outbound | 전체 (기본값) | `0.0.0.0/0` | 패키지 설치, 외부 통신 |

- 이름 `mission-web-sg`, VPC는 기본 VPC를 지우고 **`mission-vpc`** 선택.
- 전체 포트(0-65535)를 `0.0.0.0/0`에 여는 규칙은 만들지 않았습니다.

**EC2 인스턴스** (EC2 → 인스턴스 → 인스턴스 시작)

| 설정 | 값 |
|---|---|
| 이름 | `mission-web-server` |
| AMI | Ubuntu Server 26.04 LTS (프리 티어 사용 가능) |
| 인스턴스 유형 | `t3.micro` |
| 키 페어 | 새로 생성, 이름 `mission-key.pem` (`.pem`은 로컬에만 보관, 저장소 미포함해야 합니다.) |
| 네트워크 | VPC `mission-vpc` / 서브넷 `mission-public-subnet` / 퍼블릭 IP 자동 할당 **활성화** [인증](docs/images/IGW_Map.png)|
| 방화벽 | 기존 보안 그룹 선택 → `mission-web-sg` [인증](docs/images/SecurityGroup.png)|
| 스토리지 | 8 GiB gp3 (기본값) [인증](docs/images/Volume_Size_GiB.png)|

| 증빙 | 파일 |
|---|---|
| S06: 보안 그룹 인바운드 규칙 | [인증](docs/images/InBound.png) |
| S07: 인스턴스 상세 (Running, 3/3 검사 통과) | [인증](docs/images/StatusCheck.png) |

### Step 4. SSH 접속, Nginx 설치와 검증

1. 인스턴스 상태가 **실행 중 (Running)**, 상태 검사가 **3/3 통과**가 되면 **연결 (Connect) → SSH 클라이언트** 탭의 안내를 따릅니다.
2. 내 PC 터미널에서 `.pem` 파일이 있는 폴더로 이동해 접속합니다.
   ```bash
   ssh -i "mission-key.pem" ubuntu@ <퍼블릭IP>
   ```
3. 서버에서 Nginx를 설치하고 실행합니다.
   ```bash
   sudo apt update && sudo apt install -y nginx
   sudo systemctl start nginx
   ```
4. **내부/아웃바운드 검증** (서버 터미널)
   ```bash
   curl -I http://<PublicIP>   # 내부 웹 서버 응답 (HTTP/1.1 200 OK)
   curl -I https://example.com   # 외부 인터넷 통신 (HTTP/2 200)
   ```
   [내부 검증](docs/images/health01.png)

   [외부 검증01](docs/images/WebSuccess01.png)

   [외부 검증02](docs/images/WebSuccess02.png)

| 증빙 | 파일 |
|---|---|
| S08: SSH 접속 성공 터미널 | [인증](docs/images/Error03.png) |
| S09: `curl -I http://localhost` → 200 | [인증](docs/images/LocalHost.png) |
| S10: `curl -I https://example.com` → 200 | [인증](docs/images/Example.png) |



## 5. 외부 접속 증빙

> 실습 종료 후 과금 방지를 위해 인스턴스를 삭제했으므로 위 주소는 현재 접속되지 않습니다. 그리고 보안을 위해서, 모든 사진에서 정보를 얻을 정보는 전부 마스킹 처리했습니다.

## 6. 리소스 정리 (과금 방지)

스크린샷을 모두 저장한 뒤, 의존성 순서대로 삭제했습니다.

**계정은 Root 계정으로 접속할 필요없이. IAM 계정으로 접속해서 삭제해도 됩니다.**

1. **EC2 종료**: 인스턴스 `mission-web-server` 선택 → 인스턴스 상태 (Instance state) → 인스턴스 종료(삭제) (Terminate) → **Terminated** [확인](docs/images/Terminated.png)
2. **EBS 볼륨 확인**: EC2 → 볼륨 (Volumes)에 남은 볼륨이 있으면 삭제 [확인](docs/images/Volume.png)
3. **Security Group 확인** : Security Group에서 만든 규칙 삭제 [확인](docs/images/DeleteSecurityGroup.png)
4. **KeyPair 확인** : Key Pair에서 만든 키 삭제 [확인](docs/images/DeleteKeyPair.png)
5. **IGW 분리 및 삭제**: `mission-igw` 선택 → 작업 → **VPC에서 분리 (Detach from VPC)** → 다시 작업 → **인터넷 게이트웨이 삭제** [확인01](docs/images/DeleteGateWay01.png) [확인02](docs/images/DeleteGateWay02.png)
6. **VPC 삭제**: `mission-vpc` 선택 → 작업 → **VPC 삭제** (연결된 서브넷·라우팅 테이블 함께 삭제) [확인01](docs/images/DeleteIAM_User01.png) [확인02](docs/images/DeleteIAM_User02.png)
7. **과금 최종 확인**: 계정 이름 → 결제 및 비용 관리 (Billing and Cost Management)에서 활성 리소스·예상 요금 [확인](docs/images/BillingCost.png)
8. IAM User 삭제 [확인01](docs/images/DeleteVPC01.png) [확인02](docs/images/DeleteVPC02.png)


## 7. 학습 정리

1. **VPC / Subnet / Route Table / IGW**
   - VPC는 내 전용 가상 네트워크이고, Subnet은 그 안의 IP 구획입니다.
   - Route Table은 트래픽이 어디로 갈지 정하는 규칙표이고, IGW는 VPC와 인터넷을 잇는 출입구입니다.
   - 서브넷의 라우팅에 `0.0.0.0/0 → IGW`가 있어야 퍼블릭 서브넷이 됩니다. 서브넷 설정에서 퍼블릭 IPv4 자동 할당도 켜야 EC2가 퍼블릭 IP를 받습니다.
2. **Security Group vs IAM, 최소 권한**
   - Security Group은 서버로 오가는 *네트워크 트래픽*(포트, 출발지 IP)을 통제하고, IAM은 *AWS 리소스를 누가 어디까지 조작할 수 있는지*를 통제합니다.
   - 루트 계정은 IAM 사용자 생성에만 쓰고, 이후에는 `mission-user`에 `AmazonEC2FullAccess`, `AmazonVPCFullAccess`만 부여해 작업했습니다. 리소스 삭제도 IAM 사용자로 할 수 있었습니다.
   - SSH(22)는 내 IP로만 제한하고, 80만 전체에 열었습니다.
3. **외부 요청이 EC2에 닿는 조건**
   - 라우팅(`0.0.0.0/0 → IGW`) + 퍼블릭 IP + Security Group의 80 허용 + 서버의 Nginx 실행, 이 네 가지가 모두 갖춰져야 합니다.
   - 서버 안에서 `curl`이 성공해도 앞의 세 가지 중 하나가 빠지면 외부에서는 접속되지 않습니다. 그래서 내부 검증과 외부 검증을 따로 했습니다.
4. **트러블슈팅 방식**
   - 증상 → 원인 확인 → 조치 → 결과 → 재발 방지 순서로 정리했습니다.
   - 4장의 사례에서는 SSH 접속이 안 되는 증상에서 `Bad owner or permissions on .ssh/config` 오류 메시지를 확인했고, 원인이 상속된 파일 권한임을 알아내 `icacls`로 권한을 초기화해 해결했습니다.
   - 오류 메시지를 그대로 읽는 것이 원인을 찾는 가장 빠른 방법이었습니다.
5. **과금 요인과 정리 순서**
   - 실행 중인 EC2, 남은 EBS 볼륨, 미연결 Elastic IP, 퍼블릭 IPv4, NAT Gateway 등이 과금 요인입니다.
   - 리소스끼리 의존하기 때문에 EC2 종료 → EBS 확인 → Security Group → Key Pair → IGW 분리·삭제 → VPC 삭제 순서로 지웠고, 마지막에 Billing에서 과금 항목이 없는지 확인했습니다.

---

## 폴더 구조

```
.
├── README.md
├── .gitignore               # *.pem, *.csv, .DS_Store 제외
└── docs/
    └── images/              # 증빙 스크린샷 (PNG)
        ├── Architecture.png     # 아키텍처 다이어그램
        ├── IAM / 권한          # User01, IAM_User, Authority
        ├── 네트워크            # VPC, PublicSubnet, InternetGateway, IGW_Map, routTable
        ├── 보안 그룹 / EC2     # SecurityGroup, InBound, KeyPair, EC2, StatusCheck, Volume_Size_GiB, t3, Ubuntu, seoul
        ├── 접속 검증           # LocalHost, Example, health01, WebSuccess01~02
        ├── 트러블슈팅          # Error01, Error03
        └── 리소스 정리         # Terminated, Volume, DeleteSecurityGroup, DeleteKeyPair,
                                #  DeleteGateWay01~02, DeleteVPC01~02, BillingCost
                                 # DeleteIAM_User01.png, DeleteIAM_User02.png 
```

> 저장소에 `.pem` 키, 비밀번호 `.csv`, AWS 계정 ID가 포함된 로그인 URL을 올리면 안됩니다. 스크린샷의 계정 ID, IP 주소, 사용자명도 가렸습니다.
