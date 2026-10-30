# 내가 만든 웹사이트를 인터넷에 올려 누구나 쓰게 하기

> AWS(서울 리전)에서 VPC → Subnet → IGW → Route Table → Security Group → EC2(Nginx) 순서로 웹 서비스 환경을 직접 구축하고, 외부 접속을 검증한 뒤 리소스를 정리한 기록입니다.
>
> **작성 방법**: `〈 〉`로 표시된 칸은 직접 수행한 뒤 실제 값/스크린샷/로그로 채우세요. 채우기 전 값을 그대로 제출하지 않도록, 제출 전 `〈` 문자열을 검색해 남은 칸이 없는지 확인합니다.

---

## 0. 요구사항 요약

| 구분 | 항목 | 충족 여부 | 증빙 위치 |
|---|---|---|---|
| 결과물 D1 | 아키텍처 다이어그램 | ☐ | `docs/architecture.png` |
| 결과물 D2 | 외부 접속 증빙 (A 또는 B 택1) | ☐ | 5장, S12 |
| 결과물 D3 | 트러블슈팅 보고서 1건 이상 | ☐ | `docs/troubleshooting.md` |
| 결과물 D4 | 리소스 정리 체크리스트 | ☐ | `docs/cleanup-checklist.md` |
| F1 | VPC 1, Public Subnet 1, IGW 연결, `0.0.0.0/0 → IGW`, 아웃바운드 curl 성공 | ☐ | 4-2, 4-5 |
| F2 | EC2 1대, SSH 접속, Nginx 실행, `curl localhost` 200 | ☐ | 4-4, 4-5 |
| F3 | SG: 80은 `0.0.0.0/0`, 22는 내 IP만, 전체 포트 개방 금지 | ☐ | 4-3 |
| F4 | IAM 사용자 1개, EC2/VPC/SG 범위로 제한, 관리자 권한 없음 | ☐ | 4-1, 6장 |
| F5 | 외부 접속 검증 방식(A/B) 명시 | ☐ | 5장 |
| F6 | 종료 후 리소스 정리 (EC2, EBS, EIP, IGW, VPC) | ☐ | 8장 |

**제약 조건**: 프리 티어 범위 / 루트 계정 콘솔 작업 금지(IAM 사용자만 사용) / 모든 리소스 서울 리전(`ap-northeast-2`) / micro급 1대 / EBS 8~10GiB / 키페어 1개

---

## 1. 개요

- 클라우드: AWS
- 리전: `ap-northeast-2` (서울)
- 작업자: 〈이름〉
- 작업 일자: 〈YYYY-MM-DD〉 ~ 〈YYYY-MM-DD〉
- OS / 인스턴스 유형: 〈예: Ubuntu 24.04 LTS / t3.micro〉
- 외부 접속 검증 방식: **〈A(브라우저) 또는 B(/health) 중 택1〉**

---

## 2. 아키텍처

![아키텍처](docs/architecture.png)

계획한 구성은 아래와 같습니다. (실제 값은 4장에서 확인한 ID와 IP로 다이어그램에 반영)

```
                       Internet
                          │
                 ┌────────┴────────┐
                 │ Internet Gateway │  mission-igw
                 └────────┬────────┘
┌─ VPC 10.0.0.0/16 (mission-vpc) ───┴─────────────────────────┐
│  Route Table (mission-public-rt): 0.0.0.0/0 → IGW           │
│  ┌─ Public Subnet 10.0.1.0/24 (ap-northeast-2a) ──────────┐ │
│  │  ┌─ Security Group (mission-web-sg) ─────────────────┐ │ │
│  │  │  IN: 80 ← 0.0.0.0/0, 22 ← 내 IP/32                │ │ │
│  │  │  EC2 (Nginx)  Public IP: 〈x.x.x.x〉               │ │ │
│  │  └───────────────────────────────────────────────────┘ │ │
│  └────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
```

**트래픽 흐름 설명** (자기 말로 고쳐 쓰기):
외부 사용자가 `http://퍼블릭IP`로 요청하면, (1) 퍼블릭 IP를 통해 VPC의 Internet Gateway로 들어오고, (2) 서브넷에 연결된 Route Table이 인터넷 방향 경로를 IGW로 안내하며, (3) Security Group이 80번 포트만 통과시켜, (4) EC2의 Nginx가 응답합니다. 이 중 하나라도 빠지면(IGW 미연결, 경로 없음, 퍼블릭 IP 없음, SG에서 80 미허용) 외부에서 접속할 수 없습니다.

---

## 3. 리소스 인벤토리

| 리소스 | 이름 | ID | 생성 시각 | 삭제 완료 |
|---|---|---|---|---|
| IAM 사용자 | mission-user | 〈–〉 | 〈〉 | 〈선택〉 |
| IAM 정책 | mission-ec2-vpc-minimal | 〈–〉 | 〈〉 | 〈선택〉 |
| VPC | mission-vpc | 〈vpc-〉 | 〈〉 | ☐ |
| Subnet | mission-public-subnet | 〈subnet-〉 | 〈〉 | ☐ |
| Internet Gateway | mission-igw | 〈igw-〉 | 〈〉 | ☐ |
| Route Table | mission-public-rt | 〈rtb-〉 | 〈〉 | ☐ |
| Security Group | mission-web-sg | 〈sg-〉 | 〈〉 | ☐ |
| Key Pair | mission-key | 〈–〉 | 〈〉 | ☐ |
| EC2 | mission-ec2 | 〈i-〉 | 〈〉 | ☐ |
| EBS Volume | (EC2 루트 볼륨) | 〈vol-〉 | 〈〉 | ☐ |
| Elastic IP | 〈사용 안 함이면 "미사용"〉 | 〈〉 | 〈〉 | ☐ |

---

## 4. 구축 과정

### 4-1. IAM 사용자 (F4)

- 루트 계정은 사용자 생성에만 사용하고, 이후 콘솔 작업은 `mission-user`로 수행했습니다.
- 권한: 커스텀 정책 `mission-ec2-vpc-minimal` 1개만 연결 (AdministratorAccess 없음)

| 증빙 | 파일 |
|---|---|
| S01: 사용자 권한 탭 (정책 1개, 관리자 권한 없음) | ![S01](docs/images/s01.png) |
| S02: IAM 사용자로 로그인한 콘솔 (사용자명 + 서울 리전) | ![S02](docs/images/s02.png) |

**겪은 이슈/메모**: 〈로그인 오류 등 있었다면 기록. 트러블슈팅 후보〉

### 4-2. 네트워크 (F1)

| 설정 | 값 |
|---|---|
| VPC | `mission-vpc`, `10.0.0.0/16` |
| Subnet | `mission-public-subnet`, `10.0.1.0/24`, `ap-northeast-2a`, 퍼블릭 IPv4 자동 할당 활성화 |
| IGW | `mission-igw` → `mission-vpc`에 Attach |
| Route Table | `mission-public-rt`: `0.0.0.0/0 → mission-igw`, Subnet 명시적 연결 |

| 증빙 | 파일 |
|---|---|
| S03: VPC 상세 | ![S03](docs/images/s03.png) |
| S04: IGW (Attached) | ![S04](docs/images/s04.png) |
| S05-1: 라우팅 탭 | ![S05-1](docs/images/s05-1.png) |
| S05-2: 서브넷 연결 탭 | ![S05-2](docs/images/s05-2.png) |

### 4-3. 보안 그룹 (F3)

| 방향 | 프로토콜/포트 | 소스 | 이유 |
|---|---|---|---|
| Inbound | TCP 80 | `0.0.0.0/0` | 누구나 웹 접속 |
| Inbound | TCP 22 | 〈내 공인 IP〉/32 | 관리자(나)만 SSH |
| Outbound | 전체(기본값) | `0.0.0.0/0` | 패키지 설치, 외부 통신 |

전체 포트(0-65535)를 `0.0.0.0/0`에 여는 규칙은 만들지 않았습니다.

| 증빙 | 파일 |
|---|---|
| S06: 인바운드 규칙 | ![S06](docs/images/s06.png) |

### 4-4. EC2 생성과 SSH 접속 (F2)

| 설정 | 값 |
|---|---|
| 이름 | `mission-ec2` |
| AMI | 〈Ubuntu Server 24.04 LTS 등〉 |
| 유형 | 〈t3.micro 등〉 |
| 키 페어 | `mission-key` (.pem, 저장소에 미포함) |
| 네트워크 | `mission-vpc` / `mission-public-subnet` / 퍼블릭 IP 자동 할당 |
| 보안 그룹 | `mission-web-sg` |
| 스토리지 | 〈8〉GiB gp3 |
| 퍼블릭 IPv4 | 〈x.x.x.x〉 |

접속 명령:
```bash
ssh -i mission-key.pem ubuntu@〈퍼블릭IP〉
```

| 증빙 | 파일 |
|---|---|
| S07: 인스턴스 상세 | ![S07](docs/images/s07.png) |
| S08: SSH 접속 성공 터미널 | ![S08](docs/images/s08.png) |

로그: [`logs/step4-ssh.txt`](logs/step4-ssh.txt)

### 4-5. Nginx 설치와 내부/아웃바운드 검증 (F2, F1)

```bash
sudo apt update && sudo apt install -y nginx
sudo systemctl enable --now nginx
systemctl status nginx --no-pager
curl -I http://localhost          # 내부 200 확인
curl -I https://example.com       # 아웃바운드 확인
echo OK | sudo tee /var/www/html/health   # (방식 B용) 헬스체크 파일
curl -i http://localhost/health
```

| 증빙 | 파일 |
|---|---|
| S09: nginx active (running) | ![S09](docs/images/s09.png) |
| S10: `curl -I http://localhost` → 200 | ![S10](docs/images/s10.png) |
| S11: `curl -I https://example.com` 성공 | ![S11](docs/images/s11.png) |

로그: [`logs/step5-nginx.txt`](logs/step5-nginx.txt)

---

## 5. 외부 접속 증빙 (D2, F5)

- **선택한 방식**: 〈A 또는 B〉
- **접속 정보**: `http://〈퍼블릭IP〉` 〈B라면 `/health` 포함〉
- **검증 위치**: 〈내 PC 브라우저 / 스마트폰 LTE 등〉

![S12](docs/images/s12.png)

결과: 〈예: "Welcome to nginx!" 표시 / HTTP 200 + 본문 OK〉

---

## 6. IAM 최소권한 (F4)

**Security Group과 IAM의 차이**: Security Group은 서버로 들어오고 나가는 *네트워크 트래픽*의 허용 여부를 정하고, IAM은 *AWS 서비스(API)를 누가 무엇까지 조작할 수 있는지*를 정합니다.

**최소 권한 적용**: 실습에 필요한 EC2/VPC/SG 관련 액션만 허용하고, S3·RDS 등은 부여하지 않았습니다. 리전 조건(`aws:RequestedRegion = ap-northeast-2`)으로 서울 외 리전 사용도 막았습니다. 문제가 생기면 오류 로그로 부족한 액션을 확인해 최소한으로 추가합니다.

<details>
<summary>적용한 정책 JSON</summary>

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "MissionEc2VpcOnlyInSeoul",
      "Effect": "Allow",
      "Action": [
        "ec2:Describe*", "ec2:GetConsoleOutput",
        "ec2:CreateVpc", "ec2:DeleteVpc", "ec2:ModifyVpcAttribute",
        "ec2:CreateSubnet", "ec2:DeleteSubnet", "ec2:ModifySubnetAttribute",
        "ec2:CreateInternetGateway", "ec2:AttachInternetGateway",
        "ec2:DetachInternetGateway", "ec2:DeleteInternetGateway",
        "ec2:CreateRouteTable", "ec2:CreateRoute", "ec2:DeleteRoute",
        "ec2:AssociateRouteTable", "ec2:DisassociateRouteTable", "ec2:DeleteRouteTable",
        "ec2:CreateSecurityGroup", "ec2:DeleteSecurityGroup",
        "ec2:AuthorizeSecurityGroupIngress", "ec2:RevokeSecurityGroupIngress",
        "ec2:CreateKeyPair", "ec2:DeleteKeyPair",
        "ec2:RunInstances", "ec2:StartInstances", "ec2:StopInstances", "ec2:TerminateInstances",
        "ec2:AllocateAddress", "ec2:AssociateAddress", "ec2:DisassociateAddress", "ec2:ReleaseAddress",
        "ec2:DeleteVolume", "ec2:CreateTags", "ec2:DeleteTags"
      ],
      "Resource": "*",
      "Condition": { "StringEquals": { "aws:RequestedRegion": "ap-northeast-2" } }
    }
  ]
}
```
</details>

> 실제 수행 중 정책을 수정했다면 이 JSON을 최종본으로 바꾸고, 무엇을 왜 추가했는지 아래에 적습니다: 〈〉

---

## 7. 트러블슈팅 (D3)

요약: 〈실제로 겪은 문제 한 줄. 예: "SG에 80 규칙이 없어 외부 접속 타임아웃"〉

상세 보고서: [docs/troubleshooting.md](docs/troubleshooting.md)

---

## 8. 리소스 정리 (D4, F6)

상세 체크리스트: [docs/cleanup-checklist.md](docs/cleanup-checklist.md)

| 증빙 | 파일 |
|---|---|
| S14-1: EC2 Terminated | ![](docs/images/s14-1.png) |
| S14-2: 볼륨 목록 비어 있음 | ![](docs/images/s14-2.png) |
| S15-1: 탄력적 IP 목록 | ![](docs/images/s15-1.png) |
| S15-2: VPC 목록 (mission-vpc 없음) | ![](docs/images/s15-2.png) |
| S16: (선택) Billing 또는 리소스 목록 | ![](docs/images/s16.png) |

---

## 9. 학습 정리 (과제 목표 1~5)

아래 문장은 초안입니다. 실습하며 이해한 내용으로 **자기 말로 고쳐 쓰세요.**

1. **VPC/Subnet/Route Table/IGW**: VPC는 내 전용 가상 네트워크, Subnet은 그 안의 IP 구획, Route Table은 트래픽이 어디로 갈지 정하는 규칙표, IGW는 VPC와 인터넷을 잇는 출입구입니다. 서브넷 라우팅에 `0.0.0.0/0 → IGW`가 있어야 "퍼블릭 서브넷"이 됩니다. 〈본인이 확인한 점 추가〉
2. **SG vs IAM, 최소권한**: 4-3과 6장 참조. 〈본인 경험 추가〉
3. **외부 요청이 EC2까지 닿는 조건**: 라우팅(IGW 경로) + 퍼블릭 IP + 보안 그룹(80 허용) + 서버에서 Nginx 실행. 〈실제로 어느 하나를 빼 보았을 때의 결과〉
4. **트러블슈팅 방식**: 증상 → 가설 → 검증(로그/설정 확인) → 조치 → 결과 → 재발방지. 〈7장 사례 연결〉
5. **과금 요인과 정리 순서**: 실행 중인 EC2, 남은 EBS, 미연결 Elastic IP, 퍼블릭 IPv4, NAT Gateway, ELB, RDS가 대표 요인입니다. 의존성 때문에 EC2 종료 → EBS/EIP → SG → IGW 분리·삭제 → Subnet/RT → VPC 순서로 지웁니다. 〈본인 정리 경험〉

---

## 10. 보너스 (선택)

- ☐ B1 HTTPS: 〈도메인, 인증서 적용 결과, 스크린샷〉
- ☐ B2 Docker: 이미지 〈nginx〉 / 실행 명령 〈〉 / 포트 매핑 〈80:80〉 / 스크린샷 2장 이상 (`docker ps`, 외부 접속)

---

## 제출 전 점검

- [ ] 문서에 `〈` 가 남아 있지 않다
- [ ] `docs/architecture.png`, `docs/troubleshooting.md`, `docs/cleanup-checklist.md` 존재
- [ ] 방식 A/B와 접속 정보 기재, 외부 접속 스크린샷 1장 이상
- [ ] 스크린샷의 계정 ID 가림, `.pem`/비밀번호 `.csv` 미포함 (`.gitignore`에 `*.pem` 추가)
- [ ] 모든 리소스 삭제 완료
