# EzWoW - Spell Control (`EzWoW-SpellControl`)

## CurseForge

- **Project ID / 프로젝트 ID:** `1755568`
- **Project page / 프로젝트 페이지:** [EzWoW-SpellControl](https://www.curseforge.com/wow/addons/ezwow-spell-control)

**[한국어](#한국어) · [English](#english)**

WoW Forever (`Interface: 16001`) · `/ezsc`

---

## 한국어

### 개요

파티 · 공격대에서 **빠진 버프 걸기 · 디버프 해제**를 마우스 클릭 한 번으로 하게 해 주는 작은 전술 보드입니다. 내 캐릭터가 마법책에서 **실제로 배운 액티브 주문만** 읽어서 `버프` / `해제` 두 칸에 필요한 대상만 보여 줍니다.

직업 기술 전문가를 한 번 열면 **레벨별로 배울 주문과 비용**을 저장해 두고, 별도 창(`/ezsc spells`) · 주문책 옆 패널 · 주문 툴팁 · 레벨업 알림으로 알려 줍니다.

특성 창에는 **추천 특성** 단추가 붙습니다. 직업별 추천 빌드를 고르면 남은 특성 포인트를 빌드 순서대로 넣어 줍니다(`/추천특성`).

### 화면 미리보기

![전술 보드, 마법책과 레벨별 배울 스킬](docs/images/ui_ko.png)

![설정창](docs/images/settings_ko.png)

> 왼쪽 위젯과 주문 툴팁은 파티 화면을 보여 주려고 애드온 코드로 다시 그린 예시입니다(파티원 이름은 지어낸 이름). 나머지는 실제 게임 화면입니다(WoW Forever, 한국어 클라이언트).

### 설치

1. `EzWoW-SpellControl` 폴더를 `Interface/AddOns/` 폴더에 넣습니다.
2. 캐릭터 선택 화면의 **애드온** 목록에서 켭니다.
3. 접속하면 전술 보드가 나타납니다. 설정은 `/ezsc` 또는 보드 제목 줄의 톱니바퀴.

### 사용법

| 번호 | 부분 | 설명 |
|---|---|---|
| ① | 제목 줄 | 마우스를 **1초 동안** 올려 두면 테두리와 **접기/펼치기 · 잠금/해제 · 설정(톱니바퀴)** 버튼이 나타나고, 마우스가 창 안에 있는 동안 유지됩니다. **Ctrl + 제목 좌클릭 드래그**로 언제든 이동하고, 오른쪽 아래 모서리로 크기를 바꿉니다. 잠금을 풀면 섹션 제목을 위 · 아래로 끌어 **섹션 순서**를 바꿀 수 있습니다. |
| ② | 버프 | 버프가 빠진 파티 · 공격대원, 나(솔로 표시 옵션), 소환수(주인 칸 바로 아래 작은 칸, 전투 중에도 주인을 따라감), 대상으로 잡은 파티 밖 우호적 플레이어 · 소환수만 보입니다. 대상 칸은 자리를 늘 두어 전투 중에 새로 잡은 대상에게도 1순위 버프를 걸 수 있습니다(버프 받을 대상이 아니면 빈칸). 칸 위쪽은 이름, 아래쪽은 배지입니다. 공격대에서는 **담당 공대 파티**로 고른 파티만 나오고 파티마다 새 줄에서 시작합니다. |
| ② | 해제 | 내가 지울 수 있는 디버프(마법 · 저주 · 질병 · 독)에 걸린 파티원만 바로 나타나고 알림음이 울립니다. 테두리 색이 디버프 종류입니다. 독 해제 · 질병 해제 같은 **지속형 해제가 이미 걸려 있으면 `해제중`**으로 표시해 마나 낭비를 막습니다. |
| ③ | 주문 툴팁 랭크 안내 | 배운 주문의 툴팁에 **다음 랭크: 랭크 N · Lv**, 아직 배우지 않은 랭크의 툴팁에 **배울 수 있는 레벨: N**이 붙습니다. |
| ④ | 레벨별 배울 스킬 (`/ezsc spells`) | 직업 기술 전문가 창을 열 때 저장한 목록을 모든 레벨에 걸쳐 보여 주고, **현재 레벨** 줄에서 열립니다. **지금 배울 수 있는 주문**은 강조색, 처음 배우는 주문은 노란 **(새 스킬)**, 나머지는 **(랭크 N)**, 이미 배운 주문은 흐리게 체크 표시, 오른쪽은 비용입니다. 위쪽에 지금 배울 수 있는 주문 수와 합계 비용, 제목 아래에 마지막 전문가 방문 시각이 나옵니다. |
| ⑤ | 주문책 옆 패널 | 주문책을 열면 같은 목록이 주문책 오른쪽에 붙습니다(줄마다 `Lv`). `<` 단추로 접고 `>`로 다시 펼칩니다. |
| ⑥ | 레벨업 알림 | 레벨이 오르면 새로 배울 수 있는 주문 수를 채팅창에 알려 줍니다(전투 중이면 전투가 끝난 뒤). |
| ⑦ | 추천 특성 (`/추천특성`) | 특성 창 검색창 왼쪽의 **추천 특성** 단추를 누르면 전문화별로 레벨업 순서와 만렙 빌드가 나옵니다. 하나를 고르면 남은 포인트를 넣고, **적용할지 한 번 더 묻습니다**. |

#### 클릭 조작

| 칸 | 좌클릭 | 우클릭 | 그 밖 |
|---|---|---|---|
| 버프 | 1순위 버프 (`좌:버프`) | 보조 버프 (`우:버프`, 가시 · 천상의 정신 · 내면의 열정 · 마법사 갑옷 등) | **Ctrl + 휠**: 좌클릭 버프 바꾸기 · **Alt + 좌클릭**: 대상 선택 |
| 해제 | 주력 해제 (`좌:마법`, `좌:저주` …) | 보조 해제 (`우:독`, `우:질병` …) | Alt + 좌클릭: 대상 선택 |

배지 뜻: `거리밖` 사거리 밖 · `완료` 버프 유지 중 · `오프` 오프라인 · `사망` 죽음/유령

칸 아이콘에는 좌클릭 주문의 재사용 대기(공용 재사용 대기 포함)가 행동 단축바처럼 돌아갑니다. 전투 중에도 표시됩니다.

#### 똑똑한 버프 고르기

- **직업별 맞춤**: 나에게만 거는 버프(내면의 열정, 얼음 갑옷, 정의의 격노, 번개 보호막, 악마의 갑옷 등)는 내 칸에서만 검사합니다. 마나가 없는 직업(전사 · 도적)에게는 지능 · 정신력 · 지혜의 축복을 권하지 않습니다. 성기사는 대상의 역할 · 직업에 맞춰 힘 · 지혜 · 왕의 축복을 고릅니다.
- **저레벨 대상 자동 하향**: 저레벨 파티원에게는 그 레벨이 받을 수 있는 가장 높은 단계(`주문이름(X 레벨)`)를 자동으로 계산해 겁니다.
- **단체 버프 자동 사용**: 야생의 선물, 신비한 총명함, 인내 · 정신력 · 암흑 보호의 기원 등을 배웠다면, 파티 · 공격대에서 그 버프가 빠진 사람이 3명 이상(받을 사람이 2명이면 둘 다)이고 재료가 가방에 있을 때 버프마다 단체 버프를 겁니다. 성기사의 상급 축복은 같은 직업 모두에게 걸리므로 직업마다 정합니다(축복은 1시간이라 같은 직업이 2명 이상일 때; 특성 "재료 경제학"이 있으면 한 명이어도). "재료 경제학"이 있으면 재료 없이도 단체 버프를 씁니다. 그 밖에는 1인 버프를 쓰고, 소환수 · 대상 칸은 늘 1인 버프입니다. 마나가 없는 소환수에게는 마나 버프를 권하지 않고, 소환수에게 걸리지 않는 버프는 한 번 실패하면 다시 권하지 않습니다. 재료가 5개보다 적으면 버프 제목 줄에 남은 수가 나옵니다.
- **만료 임박**: 남은 시간이 설정값(기본 3분)보다 짧은 버프는 빠진 것으로 보고 미리 다시 걸 수 있게 합니다.
- **랭크 자동 교체**: 새 랭크를 배우면 단축바에 있는 낮은 랭크를 새 랭크로 바꿉니다.
- **전투 중 버프 상태**: 전투 중에도 버프 칸은 버프가 다시 걸리면 바로 `완료`로 바뀌고, 풀리면 다시 빠진 상태로 보입니다.
- **전투 중에도 같은 조작**: 빠진 버프가 둘 이상이면 좌클릭은 시전에 성공할 때마다 다음 버프로 넘어갑니다(예: 야생의 징표 → 가시). 전투 중에도 그대로이고, 칸과 툴팁에 다음에 걸 버프가 나옵니다. **Ctrl + 휠**도 전투 중에 됩니다. 단, 전투 중에 같은 랭크의 버프를 다른 칸이나 단축바로 걸면 그 전투에서 이미 누른 칸의 순서도 함께 넘어갈 수 있습니다. 칸에는 다음 클릭에 걸릴 버프가 항상 나옵니다.

#### 추천 특성

- 특성 창을 열면 검색창 왼쪽에 **추천 특성** 단추가 생깁니다. `/추천특성`(`/eztalent`)으로 어디서나 같은 메뉴를 열 수 있습니다.
- 메뉴는 전문화(역할)별로 나뉩니다. 전문화마다 **레벨업 (Lv 10~60)** 순서 하나와 **만렙 빌드**가 있고, 만렙 빌드는 용도에 따라 여러 개입니다(던전·공격대, 던전용·공격대용, PvP, 다른 특성 섞음 등). 줄 끝의 숫자는 세 특성 계열에 들어가는 포인트입니다(예: `38/0/13`).
- 줄 앞의 **초록 점**은 지금 찍힌 특성 그대로 이어 갈 수 있는 빌드입니다. 회색 점은 빌드에 없는 특성에 포인트가 있다는 뜻입니다(마우스를 올리면 몇 포인트인지 나옵니다).
- 빌드를 고르면 남은 포인트를 빌드 순서대로 넣은 뒤 **적용 / 취소**를 묻습니다. 취소하면 넣은 포인트를 되돌립니다. 순서와 다르게 먼저 찍어 둔 특성이 있어도 빌드에 있는 특성이면 그대로 두고 나머지를 채웁니다. 아직 열리지 않은 특성은 건너뛰었다가 열리면 넣습니다.
- 레벨업 중에는 레벨이 오를 때마다 다시 누르면 이어서 찍습니다. 마지막으로 고른 빌드는 메뉴 맨 위 **이어서** 줄에 나옵니다.
- 레벨업 순서와 만렙 빌드는 다를 수 있습니다. 만렙 빌드대로 바꾸려면 특성을 초기화한 뒤 고르세요.
- 전투 중에는 특성을 바꿀 수 없습니다.

### 설정창 (`/ezsc`)

| 번호 | 항목 | 기본값 |
|---|---|---|
| ① | 빠진 버프 자동 추천 (성기사 직업별 맞춤 축복 포함) | 켬 |
| ① | 저레벨 대상에게 맞는 낮은 단계 버프 자동 시전 | 켬 |
| ① | 보조 버프(가시 · 정신력 · 내면의 열정 · 갑옷 등) 빠짐도 표시 | 켬 |
| ① | 파티 전체 버프 자동 사용 (3명 이상 빠지고 재료가 있을 때) | 켬 |
| ① | 해제할 디버프가 걸리면 알림음 재생 · 전투 중에도 알림음(게임 알림) | 켬 · 끔 |
| ① | 해제 클릭 시 시전 중인 주문 멈추기 | 켬 |
| ③ | "마우스 올릴 때만 표시"로 사라진 보드는 클릭을 받지 않고, 커서를 보드 자리로 가져가면 다시 나타납니다(전투 중에는 늘 보임) | - |
| ① | 혼자 있을 때(솔플)도 내 캐릭터 표시 · 파티원이 아닌 우호적 대상 표시 · 우호적 대상 칸 늘 두기 · 소환수 칸 표시 | 켬 |
| ① | 위로 펼치기 (창을 화면 아래쪽에 둘 때) | 끔 |
| ① | 새 주문 랭크를 배우면 단축바의 낮은 랭크를 자동 교체 | 켬 |
| ① | 담당 공대 파티 1~8 (끈 파티는 공격대에서 칸이 생기지 않음) | 모두 켬 |
| ② | 좌클릭 버프 / 우클릭 버프: 자동 추천 · 특정 버프 · 사용 안 함 | 자동 추천 |
| ② | 보유 버프 · 보유 해제 목록 · 언어(목록에서 자동 + 8개 언어) | 자동 |
| ③ | 파티 크기 · 공대 크기 · 한 줄 개수 · 불투명도 | 30 · 24 · 5 · 100% |
| ③ | 마우스 올릴 때만 표시 · 만료 임박(0~10분, 0 = 끔) | 끔 · 3분 |
| ④ | 창 잠금 · 창 숨기기 · 전체 펼치기 · 전체 접기 · 새로고침 · 위치 초기화 | - |
| ⑤ | 레벨별 배울 스킬 창 · 레벨업 때 배울 주문 알림 · 주문책 옆에 레벨별 스킬 표시 | - · 켬 · 켬 |
| ⑥ | 후원하기 · 주소 복사 | - |

### 명령어 (`/ezsc`, `/spellcontrol`, `/스펠컨트롤`, `/ezbc`, `/버프해제`)

| 명령어 | 설명 |
|---|---|
| `/ezsc` | 설정창 열기/닫기 |
| `/ezsc spells` (`spell`, `주문`, `스킬`) | 레벨별 배울 스킬 창 열기/닫기 |
| `/ezsc toggle` (`board`) | 전술 보드 표시/숨기기 |
| `/ezsc lock` | 보드 잠금/해제 |
| `/ezsc reset` | 보드 위치 · 크기와 섹션 순서 초기화 (전투 중이 아닐 때) |
| `/ezsc help` | 명령어 안내 |
| `/추천특성` (`/eztalent`) | 추천 특성 메뉴 열기 |

### 저장 데이터

- `EzWoW_SpellControlDB`: 설정, 보드 위치 · 크기, 섹션 순서 · 접힘, 직업별 좌/우클릭 버프 선택, 직업 기술 전문가에서 읽은 주문 목록(레벨 · 비용).

### 알아두면 좋은 점

- 보안 주문 버튼을 쓰기 때문에 **전투 중에는 칸 구성이 바뀌지 않습니다**(버프 칸의 `완료` 표시는 전투 중에도 바뀝니다). 전투가 끝나면 자동으로 다시 정리됩니다.
- 패시브 주문은 읽지 않습니다. 새 주문을 배웠는데 안 보이면 **새로고침**을 누르세요.
- 레벨별 배울 스킬 목록은 **직업 기술 전문가를 한 번 열어야** 채워집니다. 전문가를 다시 열 때마다 새로 저장합니다.

<!-- ezwow-pad-share -->
### 게임패드
- 게임패드 UI를 켜면 EzWoW 창을 패드로 다룰 수 있습니다. 방향키로 이동, A(✕)로 누르기, X(□)로 오른쪽 클릭, LB/RB로 스크롤, B(○)로 닫기입니다. 창 아래에 연결된 패드 모양으로 키 안내가 나옵니다.
- 블리자드 창이 열려 있지 않을 때 **보기(Back) / Create 버튼**을 누르면 화면의 EzWoW 프레임(유틸리티 바, 퀘스트 목록 등)으로 이동합니다. 다시 누르거나 B를 누르면 돌아갑니다.
- 다른 버튼을 쓰려면 설정 > 단축키 > 애드온 > EzWoW > "게임패드: EzWoW 창으로 이동/돌아가기"에 지정합니다(EzWoW-MapFinder가 설치돼 있을 때).

### 기록 공유
- 모든 EzWoW 애드온이 함께 쓰는 기록 공유가 **기본으로 켜져 있습니다**. 직접 확인한 퀘스트 NPC, 희귀 몬스터 목격, 아이템 드롭, 채집 위치를 다른 EzWoW 사용자와 나눕니다.
- `/ezshare` 또는 `/공유`: `on` / `off` 켜기·끄기, `channel on` / `channel off` 서버 채널 사용, `status` 현재 상태와 기록 수.
- 같은 기록을 되풀이해 보내지 않고, 상대에게 없는 기록만 주고받습니다. `/ezshare` 창의 사람 탭에서 상대가 쓰는 공유 버전과 EzWoW 애드온 버전을 볼 수 있습니다.

---

## English

### Overview

A small tactical board that lets you **buff missing members and cleanse debuffs** with a single click. It reads only **active spells you have actually learned** and shows just the units that need something in two sections: `Buffs` / `Cleanse`.

Open your class trainer once and it saves **the spells you can learn at each level and their cost**, shown in a window (`/ezsc spells`), a panel next to the spellbook, spell tooltips and a level-up notice.

The talent window gets a **Recommended** button: pick a recommended build for your class and your free talent points are spent in the build's order (`/eztalent`).

### Screenshots

![Tactical board, spellbook and spells by level](docs/images/ui_en.png)

![Settings window](docs/images/settings_en.png)

> The widget and spell tooltips on the left are a mock-up drawn from the addon code to show a party (made-up names). The rest are in-game screenshots with the addon set to English; the game client is Korean, so game text such as spell names stays Korean.

### Installation

1. Copy the `EzWoW-SpellControl` folder into `Interface/AddOns/`.
2. Enable it in the **AddOns** list on the character select screen.
3. The board appears after login. Settings: `/ezsc` or the gear on the board's title bar.

### How to use

| No. | Part | Description |
|---|---|---|
| ① | Title bar | Keep the mouse on it for **1 second** to bring up the frame and **fold/unfold · lock/unlock · settings (gear)**; they stay while the mouse is on the window. **Ctrl + left-drag the title** moves it any time; resize from the bottom-right corner. While unlocked, drag section headers up/down to **reorder sections**. |
| ② | Buffs | Only party/raid members missing a buff, yourself (solo option), pets (a small box right under the owner's cell, following its owner also in combat) and a targeted friendly player or summon outside the party. The target cell keeps its place, so a target picked in combat can get your first buff too (empty while the target is no such unit). Name on top of the cell, badge at the bottom. In a raid only the **raid groups** you picked get cells, each group on a new row. |
| ② | Cleanse | Members with a debuff you can remove (magic, curse, disease, poison) appear at once with a sound. Border colour = debuff type. If a periodic cleanse (Abolish Poison/Disease) is already running, the cell shows **`Active`** to save mana. |
| ③ | Rank hints in spell tooltips | Learned spells show **Next rank: Rank N · Lv**, ranks you have not learned show **Learnable at level: N**. |
| ④ | Spells by level (`/ezsc spells`) | The list saved from your class trainer, every level grouped, opening at **your level**. **Spells you can learn now** are highlighted, first ranks show a yellow **(new spell)**, others **(Rank N)**, learned ones are faded with a check, the cost is on the right. The top line shows how many you can learn now and the total cost; the title shows your last trainer visit. |
| ⑤ | Spellbook panel | Opening the spellbook docks the same list on its right (with `Lv` on each row). Fold it with `<`, unfold with `>`. |
| ⑥ | Level-up notice | On level-up, chat tells you how many new spells you can learn (after combat if you are fighting). |
| ⑦ | Recommended talents (`/eztalent`) | The **Recommended** button left of the talent search box lists, per spec, a leveling order and level-60 builds. Pick one to spend your free points; **you are asked once more before they are applied**. |

#### Click controls

| Cell | Left-click | Right-click | Other |
|---|---|---|---|
| Buff | Main buff (`L:Buff`) | Secondary buff (`R:Buff`: Thorns, Divine Spirit, Inner Fire, Mage Armor, …) | **Ctrl + wheel**: change the left-click buff · **Alt + left-click**: target |
| Cleanse | Main cleanse (`L:Mag`, `L:Cur` …) | Secondary cleanse (`R:Poi`, `R:Dis` …) | Alt + left-click: target |

Badges: `Range` out of range · `OK` buff active · `OFF` offline · `DEAD` dead/ghost

Cell icons show the cooldown of their left-click spell (global cooldown too), like action buttons, in combat as well.

#### Smart buff choice

- **Class-aware**: self-only buffs (Inner Fire, Ice Armor, Righteous Fury, Lightning Shield, Demon Armor, …) are checked on your own cell only. Intellect, Spirit and Blessing of Wisdom are not suggested for warriors and rogues. Paladins get Might, Wisdom or Kings matched to the target's role and class.
- **Auto-downranking**: for low-level members the highest rank they can receive (`Spell (Rank X)`) is calculated and cast.
- **Automatic group buffs**: with Gift of the Wild, Arcane Brilliance, Prayer of Fortitude / Spirit / Shadow Protection, … learned, each group buff is cast in a party or raid when 3 or more of the people it is for (both, if two) miss it and its reagent is in your bags. A paladin's Greater Blessing reaches everyone of one class, so it is decided per class (blessings last an hour, so for two or more of a class; with the Reagent Economy talent for a single member too). With Reagent Economy, group buffs need no reagent. Otherwise the single buff. Pets and the target cell always get the single buff. Pets without mana get no mana buffs, and a buff a pet can't take is not offered to pets again after it fails once. Under 5 reagents left, the buff header shows the count.
- **Expiring soon**: buffs with less time left than the setting (3 minutes by default) count as missing, so you can renew them early.
- **Rank replacement**: after you learn a new rank, lower ranks on your action bars are swapped for it.
- **Buff state in combat**: buff cells switch to `OK` as soon as the buff is back on, even in combat, and show as missing again when it falls off.
- **Same controls in combat**: with two or more buffs missing, the left click moves on to the next buff after each successful cast (e.g. Mark of the Wild → Thorns), in combat too; the cell and tooltip show the buff it casts next. **Ctrl + wheel** works in combat as well. In combat, casting the same rank of a buff from another cell or an action bar can also move on a cell you already clicked in that fight; the cell always shows what its next click casts.

#### Recommended talents

- Opening the talent window adds a **Recommended** button left of its search box. `/eztalent` (`/추천특성`) opens the same menu anywhere.
- The menu is grouped by spec (with its role). Each spec has a **Leveling (Lv 10-60)** order and **level-60 builds**, several where it matters (dungeon & raid, dungeon or raid only, PvP, hybrids). The numbers at the end are the points per talent tree (e.g. `38/0/13`).
- A **green dot** marks builds you can continue from your current talents; a gray dot means points sit in talents the build does not use (hover to see how many).
- Pick a build: your free points are spent in the build's order, then you choose **Apply / Cancel**. Cancel takes the placed points back. Talents you took out of order stay when they are part of the build; the rest is filled in, and a talent that is not open yet is taken once it opens.
- While leveling, click again after each level to continue. Your last build is listed at the top as **Continue**.
- The leveling order and the level-60 builds can differ: reset your talents before switching to a level-60 build.
- Talents cannot be changed in combat.

### Settings window (`/ezsc`)

| No. | Option | Default |
|---|---|---|
| ① | Auto-suggest missing buffs (includes Paladin class blessings) | On |
| ① | Auto-cast lower rank buffs on low-level targets | On |
| ① | Also check secondary buffs (Thorns, Spirit, Inner Fire, Armor) | On |
| ① | Group buffs when 3+ miss them and you have the reagent | On |
| ① | Play sound alert on dispellable debuff · Debuff sound in combat too (game alert) | On · Off |
| ① | Dispel click stops my current cast | On |
| ③ | With "Show only on mouseover" a faded board takes no clicks and comes back when the cursor moves onto its place (always shown in combat) | - |
| ① | Show my character when solo · Show friendly target outside party · Always keep the friendly target cell · Show pet cells | On |
| ① | Expand upward (when placed at bottom of screen) | Off |
| ① | Replace lower ranks on action bars when a new rank is learned | On |
| ① | Raid groups 1–8 (groups turned off get no cells in a raid) | All on |
| ② | Left-Click / Right-Click buff: Auto · a specific buff · none | Auto |
| ② | Learned buffs · cleanses · Language (Auto or one of 8 languages, picked from the list) | Auto |
| ③ | Party size · Raid size · Per row · Opacity | 30 · 24 · 5 · 100% |
| ③ | Show only on mouseover · Expiring soon (0–10 min, 0 = off) | Off · 3 min |
| ④ | Lock window · Hide window · Expand all · Collapse all · Refresh · Reset position | - |
| ⑤ | Spells by level window · Level-up spell notice · Show spells by level next to the spellbook | - · On · On |
| ⑥ | Support · Copy link | - |

### Slash commands (`/ezsc`, `/spellcontrol`, `/스펠컨트롤`, `/ezbc`, `/버프해제`)

| Command | Description |
|---|---|
| `/ezsc` | Open/close settings |
| `/ezsc spells` (`spell`) | Open/close the spells-by-level window |
| `/ezsc toggle` (`board`) | Show/hide the board |
| `/ezsc lock` | Lock/unlock the board |
| `/ezsc reset` | Reset board position, size and section order (out of combat) |
| `/ezsc help` | List the commands |
| `/eztalent` (`/추천특성`) | Open the recommended talents menu |

### Saved data

- `EzWoW_SpellControlDB`: settings, board position/size, section order and collapsed state, per-class left/right-click buffs, the spell list read from your class trainer (level and cost).

### Tips

- The board uses secure spell buttons, so **its cells cannot change during combat** (the `OK` state of buff cells still updates); it refreshes when combat ends.
- Passive spells are ignored. If a newly learned spell does not appear, press **Refresh**.
- The spells-by-level list fills in after you **open your class trainer once**; each visit saves it again.

### Gamepad
- With the gamepad UI on, EzWoW windows work with a gamepad: D-pad to move, A (✕) to press, X (□) for right-click, LB/RB to scroll, B (○) to close. A key guide in your pad's button style shows under the window.
- With no game window open, press **View (Back) / Create** to move to the EzWoW frames on screen (Utility Bar, quest list and more). Press it again or B to go back.
- To use another button, set Key Bindings > AddOns > EzWoW > "Gamepad: move to / leave the EzWoW frames" (with EzWoW-MapFinder installed).

### Record sharing
- Record sharing, used by all EzWoW addons, is **on by default**. Quest NPCs, rare monster sightings, item drops and gathering spots you have seen yourself are shared with other EzWoW users.
- `/ezshare`: `on` / `off` to turn it on or off, `channel on` / `channel off` for the server channel, `status` for the current state and record counts.
- Records are not sent again and again: players exchange only what the other side does not have yet. The Players tab of the `/ezshare` window shows each player's sharing version and EzWoW addon versions.

---

## Support / 후원

If you find this addon useful, you can support its development.

애드온이 도움이 되셨다면 개발 후원으로 응원해 주세요.

[Buy Me a Coffee ☕](https://buymeacoffee.com/qqhrqqhr2)

<a href="https://buymeacoffee.com/qqhrqqhr2"><img src="docs/images/bmc_qr.png" alt="Buy Me a Coffee 후원 QR 코드" width="220" /></a>
