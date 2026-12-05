# v2.0.31

### 한국어
- 40명 공격대에서도 모든 공격대원, 소환수, 대상이 칸을 받습니다. 전투 중에 들어온 공격대원과 소환수도 바로 칸이 생깁니다.
- 전투 중에는 칸에 보이는 주문과 클릭으로 시전되는 주문이 늘 같습니다. 전투 중에 바꾼 설정은 전투가 끝나면 적용됩니다.
- 해제 클릭이 시전 중인 주문을 멈추고 바로 해제합니다(설정에서 끌 수 있음). 없거나 죽은 대상을 눌러도 대상 지정 커서가 뜨지 않습니다.
- 대상 칸이 적의 레벨에 맞춘 낮은 랭크를 쓰던 문제를 수정했습니다.
- "대상의 레벨이 너무 낮습니다"가 나오면 그 레벨에 맞는 랭크로 바꿔 시전합니다. 1랭크가 주문책에서 사라져도 낮은 랭크를 씁니다.
- 다른 성기사의 축복을 내 축복으로 잘못 세던 문제를 수정했습니다.
- 특성 "재료 경제학"이 있으면 재료 없이 묶음 버프를 쓰고 재료 부족 경고를 띄우지 않습니다. 상급 축복은 같은 직업이 2명 이상일 때 씁니다.
- 성역의 축복, 대지의 보호막, 정화의 영혼, 명령의 외침, 상급 저주 해제처럼 이 서버에서 배울 수 없는 주문을 목록에서 뺐습니다.
- 보드가 마우스 휠을 가로채지 않습니다. Ctrl+휠 버프 바꾸기는 칸 위에서만 동작합니다.
- 보이지 않는 부분은 클릭과 마우스 올림을 막지 않습니다. "마우스를 올릴 때만 표시"로 사라진 보드는 클릭을 받지 않고, 커서를 올리면 다시 나타납니다. 전투 중에는 늘 보입니다.
- 대상 칸은 우호 대상이 있을 때만 나타납니다(전투 중에 잡은 대상도).
- 전투 중 디버프 소리 설정을 추가했습니다(게임 알림, 기본 꺼짐).
- 직업 상급자 목록을 읽을 때 상급자 창의 필터를 바꾸지 않습니다. 추천 특성 적용 확인은 EzWoW 확인 창으로 묻습니다.
- 소환수 칸을 주인 칸 바로 아래 작은 칸으로 옮겼습니다. 마나가 없는 소환수에게는 마나 버프를 권하지 않고, 소환수에게 걸리지 않는 버프는 한 번 실패하면 다시 권하지 않습니다.

### English
- In a 40-player raid every member, pet and the target now gets a cell, and members or pets that join in combat get one right away.
- In combat a cell always shows the spell its click casts. Settings changed in combat apply when combat ends.
- A dispel click now stops your current cast and dispels at once (can be turned off in the settings). Clicking a missing or dead unit no longer brings up the targeting cursor.
- Fixed the target cell picking a low rank from an enemy's level.
- After "Target is too low level" the cell switches to a rank that fits that level. Lower ranks are still used when rank 1 has left the spellbook.
- Fixed another paladin's blessing being counted as yours.
- With the Reagent Economy talent, group buffs are used without reagents and no low-reagent warning is shown. Greater Blessings are used for two or more members of a class.
- Removed spells that can't be learned on this server, such as Blessing of Sanctuary, Earth Shield, Cleanse Spirit, Commanding Shout and Remove Greater Curse.
- The board no longer takes the mouse wheel. Ctrl + wheel switches buffs only while the mouse is on a cell.
- Parts that are not shown no longer block clicks or mouseover. With "Show only on mouseover" a faded board takes no clicks and comes back when the cursor moves onto it; in combat it stays shown.
- The target cell shows only while you have a friendly target (also one picked in combat).
- Added an option for a debuff sound in combat (game alert, off by default).
- Reading the class trainer list no longer changes the trainer window's filters. Applying recommended talents now asks in the EzWoW question window.
- Pet cells are now small boxes right under their owner's cell. Pets without mana are no longer offered mana buffs, and a buff a pet can't take is not offered to pets again after it fails once.
