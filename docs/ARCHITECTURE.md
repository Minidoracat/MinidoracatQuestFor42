# MinidoracatQuestFor42 架構與介面契約

實作的權威依據。改網路指令、資料形狀、facade 或檔案擁有者前，先改這份。

## 0. 原則

- **伺服器權威**：統計、任務進度、積分、成就、名次都在伺服器算。客戶端只能讀資料、換任務、設偏好與稱號、送兌換與管理指令；沒有任何指令能加進度。
- **單一全域** `MinidoracatQuest`，檔頭一律 `MinidoracatQuest = MinidoracatQuest or {}`，模組掛在它底下（`MinidoracatQuest.Stats` …）。對其他 MOD 的 facade 是 `MinidoracatQuest.v1`，所有伺服器模組載入成功後才賦值。
- **多人專用伺服器為主，單機也能用**：SP 的 `sendServerCommand` 是 no-op，回覆經 `Net.send` 直接呼叫客戶端接收函式（KnoxPass 寫法）；SP 一律視為管理員；兌換在 SP 關閉（經濟系統只支援多人）。
- **Lua 原始碼只用 ASCII**。顯示文字走翻譯鍵：`IGUI_MQ_*`（`IG_UI.json`）、`Sandbox_MinidoracatQuest_*`（`Sandbox.json`）。伺服器只送鍵與參數，不送成品字串。
- **Kahlua**：沒有 `next`、`xpcall`、`math.random`（亂數用 `ZombRand` 或本 MOD 的種子亂數）；`table.sort` 的比較器必須嚴格弱序、不得對同一元素回 true；`os.date` 固定 UTC；`getTimestampMs()` 是現實時間。`verify_mod.py` 會掃。
- **玩家身分**：見 §5.2。進度、未讀、消費、推播一律按原登入名。遊戲的登入、白名單與管理角色設定不變。
- **安全邊界**：每個指令都在伺服器重新檢查欄位型別、範圍、權限；限流與冷卻在伺服器做，客戶端節流只是體驗。

## 1. 設計稿沒寫清楚、已在這裡裁定的細節

| # | 項目 | 裁定 |
|---|---|---|
| C1 | 榜單數 | 16 個內建榜。`skill_total`（技能總等級）只有總榜，其餘 15 個有本季與總榜，共 31 份名次。職業類由 facade `board=true` 的統計加入，內建 0 個 |
| C2 | 兌換退款 | 經濟系統回 `cap_exceeded`／`rate_limited`／`not_ready`／沒回應 → 排隊；其他錯誤一律退回積分並記稽核 `exchange_refused` |
| C3 | 每天換任務 | `daily.swapsPerDay = 1` 次免費，只限個人任務（全服任務不能換）；免費用完後可以付積分再換（`shop.swap`，§5.8，服主 2026-11-12） |
| C4 | 改偏好 | 不限次數；今天的任務已經產生就從下次換日生效，還沒產生就立刻生效 |
| C5 | 成就數 | 內建約 110 項（目標 105～115），各類項數以 `Catalog.lua` 為準 |
| C6 | 職業 | 原版 25 個（含無業） |
| C7 | 稱號 | 每一級都能設稱號（`titles[tier]`），內建只在第 4 級（白金 IV；一般成就共 5 級，第 5 級只多積分）與部分隱藏成就給；facade 的 `title` 套在該成就最後一級 |
| C8 | 共同目標輪替 | 5 種：擊殺、製作、開車里程、釣魚、收成，依週次輪流 |
| C9 | 限時活動 | 管理員排程：名稱（純文字）、開始與結束（現實時間）、主題（11 個之一或 `all`）、倍率 1.5／2／3（1～5）。只乘「每日／每週任務」的積分，不影響成就與共同目標；同時最多 3 個 |
| C10 | 城鎮 | 內建原版城鎮至少 12 個（範圍取自原版地圖資料），服主可在管理面板加自訂城鎮（名稱＋矩形） |
| C11 | 難度 | 預設值寫在 `Catalog.lua`，不寫正式服數字。快速難度：輕鬆 ×0.6、普通 ×1、困難 ×1.6，只乘門檻與任務目標，不改積分。有上限的統計（`Catalog.scalable` 為假：單位 `level` 的技能等級／總等級／最高等級，與 `town.visited`）不乘，伺服器 `Achievements.scale` 與客戶端 `Client.scale` 同一規則 |
| C14 | 事件記錄檔 | §3.5 私有目錄的 `events-YYYYMMDD.json`，每行一個 JSON 物件（NDJSON）；不壓縮，由服主封存 |
| C15 | 熱鍵 | 登記 `MinidoracatQuest_Toggle`，預設不綁（家族鍵表已沒有合格的單鍵）；Dock 入口帶 `bind` |
| C16 | 賽季結算時刻 | 結算時刻＝某天的每日重置時刻。畫面寫成前一天 23:59（`endsAt - 60000` 再格式化），凍結時間寫重置時刻 |
| C17 | 排隊重試 | 每小時重試一次，經濟系統換日後立刻重試一次；畫面文字寫「經濟系統今天的額度用完了，會自動補發」 |
| C18 | 新手任務 | 每個帳號一次（第一次看到帳號時開始），死亡不重來；舊帳號（匯入時存活超過 24 小時，或任何統計已超過新手門檻）跳過 |
| C19 | 儲存 | 共用表 `MinidoracatQuest`＋16 張帳號表 `MinidoracatQuest_A00`～`A15`（帳號名 hash 取 16 的餘數）。共用表不放帳號 |
| C21 | 分類字彙 | 三套各自獨立，見 §4.1：主題 11 個（每日任務與偏好）、成就分類 9 個、榜單分類 8 個 |
| C22 | 冷門任務 | 任務樣板帶 `rare = true` 的給 20 分，內建冷門：釣魚、誘捕、畜牧、縫紉、搜尋的任務 |
| C23 | 連續天數 | 一天完成 4 個中的 3 個算一天；每週一可補 1 次（漏的那天算寬限，仍計入天數）；週一重置寬限；玩家可以先用積分買 1 天保護（`shop.shield`，手上最多 1 天），漏掉而寬限不夠時自動用掉，一次換日最多補 2 天（寬限 1＋保護 1，§5.8）；換日時補不滿 → 歸零（保護不扣）；里程碑 3／7／14／30 天每次連續各領一次，歸零後重新累積可再領 |
| C24 | 全服任務算不算 | 算，4 個裡任 3 個 |
| C26 | 帳號欄位 | 補齊 `prefs`、`imported`、`hidden`、`titles`、`unseen` 等，見 §3.2 |
| C27 | 全服通知門檻 | 以等級序號判斷：`tier >= broadcast.minTier`（預設 3）。等級少於 3 的成就（隱藏成就、facade 加的）在最後一級解鎖時也通知 |
| C28 | 通知合併 | 同一位玩家 2 秒內的解鎖合成一則（「解鎖 N 項成就」＋前 3 個名稱）；同時最多 3 則由框架處理 |
| C29 | 參加獎 | 本季賺到 ≥ 250 的人都拿參加獎，前 10 名另拿名次獎（疊加）。有異常紀錄的帳號只標示、不預設排除；管理員排除要寫原因；24 小時沒處理就照凍結名單扣掉已排除的人發放 |
| C30 | 結算 | 到期時凍結名次（`frozen = { no, atMs, rows, firsts, firstInfo }`）並**立刻開新季**（季數 +1、新的起訖），所以審核期間賺的積分算進新季、不會掉；審核與發獎都用 `frozen.no` 那一季的凍結名單 → 發獎 → 寫歷史（最近 12 季：季數、起訖、前 10 名、各榜第 1 名）。帳號的本季欄位懶重置：讀到 `acc.sno ~= 目前季數` 時才清 `season` 與 `points.season`。季末各榜第 1 名在凍結時一併記下（`firsts`），連同那個人當時的本季積分與異常筆數（`firstInfo`；進新季就歸零，審核時讀不到）；他們也能排除，排除後那個榜的稱號不發、不遞補 |
| C31 | 任務樣板 | 見 §4.4 |
| C32 | 兩個不活躍門檻 | 各自獨立：30 天沒上線清掉 `day`／`week` 暫存；180 天沒上線不上榜（資料保留） |
| C33 | 兌換 | `exchange = { enabled = true, rate = 1, perDay = 100, min = 10 }`；「全部可換」＝ `min(餘額, 今天剩下的額度)` |
| C34 | 經濟系統 `rewardDay` | 本 MOD 以 `type(E.rewardDay) == "function"` 探測，不靠 `API_REVISION`；經濟系統那邊的版本規則由該 repo 決定 |
| C35 | 新手步驟 | 不分先後；在每日頁最上面顯示到完成或滿 7 天為止。伺服器上做不到的步驟不算（`Catalog.statOn`）：多人伺服器 `SleepAllowed` 關閉時沒有睡覺那一步，其餘做完就完成；先前停在 4／5 的帳號在下一次 `Quests.ensure` 完成（服主 2026-10-29） |
| C36 | 每分鐘上限 | 用伺服器牆鐘（`getTimestampMs`）切每分鐘的窗；超量時每個帳號每個統計每分鐘只記一筆稽核 |

## 2. 檔案與擁有者

路徑相對 `MOD/MinidoracatQuestFor42/Contents/mods/MinidoracatQuestFor42/42/media/`。

| 檔案 | 擁有者 | 內容 |
|---|---|---|
| `lua/shared/MinidoracatQuest/Contract.lua` | Core | 常數：`MOD_ID`、`MODULE`、`PROTOCOL`、`LIMIT`、`CODE`（錯誤碼）、表名、主題／分類／榜單分類 id 清單 |
| `lua/shared/MinidoracatQuest/Util.lua` | Core | `hash(str)`（32 位元）、種子亂數 `rng(seed)`（`:int(a,b)`）、`pick`、`clamp`、`round`、JSON `encode`／`decode`（有大小與深度上限）、`logSafe` |
| `lua/shared/MinidoracatQuest/Sandbox.lua` | Core | 沙盒讀值（§9） |
| `lua/shared/MinidoracatQuest/Catalog.lua` | Catalog | 統計、成就、任務樣板、每週樣板、共同目標、新手、連續、稱號、榜單、內建城鎮、預設設定（§4） |
| `lua/server/MinidoracatQuest/Store.lua` | Core | Global ModData 共用表與 16 張帳號表、帳號存取、遷移 |
| `lua/server/MinidoracatQuest/Identity.lua` | Core | `principal(player)`，辨識主玩家登入名與同一物件改名 |
| `lua/server/MinidoracatQuest/Clock.lua` | Core | 日界線、週界線、經濟系統 `rewardDay` 探測 |
| `lua/server/MinidoracatQuest/Audit.lua` | Core | `writeLog` 稽核、拒絕聚合、共用表的稽核環（500 筆） |
| `lua/server/MinidoracatQuest/EventLog.lua` | Core | 每日事件記錄檔（花積分、發獎、管理指令在操作結束時寫出，其他每秒；§3.5） |
| `lua/server/MinidoracatQuest/Config.lua` | Core | 有效設定＝Catalog 預設＋管理員覆寫；預覽、套用、復原、歷史 20 筆、`config.json` 同步（§3.5） |
| `lua/server/MinidoracatQuest/Stats.lua` | Core | `add`／`max`／`seed`、每分鐘上限、三個範圍、監聽者 |
| `lua/server/MinidoracatQuest/Points.lua` | Core | 發積分、扣積分、退回，三個數字的規則 |
| `lua/server/MinidoracatQuest/Shop.lua` | Core | 用積分買的東西：連續保護、積分稱號、稱號顏色租用（指令 `buyShield`、`buyTitle`、`titleColor`；§5.8） |
| `lua/server/MinidoracatQuest/Contracts.lua` | Systems | 小隊合約：發起、加入、退出、開始、進度、結算、停機不算時限、狀態與紀錄（指令 `contractStart`、`contractJoin`、`contractLeave`、`contractGo`；§5.11） |
| `lua/server/MinidoracatQuest/Net.lua` | Core | 送出（含 SP 直呼）、全服廣播、對在線帳號推播 |
| `lua/server/MinidoracatQuest/Server.lua` | Core | 指令分派（照 Safehouse `S.define`）與玩家指令 `hello`／`watch`／`seen`／`title`／`anon`／`records`／`hordeResult`；管理 op `cfg.*`、`acct.view`、`anom.list`、`towns.here` |
| `lua/server/MinidoracatQuest/Sync.lua` | Core | 組 `state`／`catalog`／`delta`，節流推送，通知佇列與合併 |
| `lua/server/MinidoracatQuest/API.lua` | Core | `MinidoracatQuest.v1`（`registerPack`、`pack.add`、`registerHordeKind`），最後一個載入 |
| `lua/server/MinidoracatQuest/Quests.lua` | Systems | 每日（偏好）、全服任務、換任務、連續、每週、共同目標、新手、限時活動 |
| `lua/server/MinidoracatQuest/Achievements.lua` | Systems | 等級判定、解鎖、稱號、通知、自訂成就、匯入舊進度、撤銷 |
| `lua/server/MinidoracatQuest/Exchange.lua` | Systems | 經濟系統整合、排隊、重試、退回 |
| `lua/server/MinidoracatQuest/Seasons.lua` | Systems | 賽季狀態機、改長度預覽與套用、結算審核、發獎、歷史 |
| `lua/server/MinidoracatQuest/Boards.lua` | Systems | 榜單定義、重算排程、快取、分頁、隱藏帳號 |
| `lua/server/MinidoracatQuest/Balance.lua` | Systems | 任務完成率、中位時間、調整建議 |
| `lua/server/MinidoracatQuest/Report.lua` | Systems | 管理「報表」頁：每日總數（`root.daily`）、帳號快照（一 tick 一張分表）、匯出 JSON |
| `lua/server/MinidoracatQuest/Trackers.lua` | Catalog | 遊戲事件、動作完成、每分鐘輪詢 → `Stats` |
| `lua/server/MinidoracatQuest/Towns.lua` | Catalog | 城鎮範圍（內建＋自訂）、座標查城鎮 |
| `lua/server/MinidoracatQuest/Hordes.lua` | Systems | 限時屍潮：時段與每小時擲骰、排定、預告、開始前提醒、生成、擊殺歸屬、清除、發積分、參加統計、最近場次、管理 op `horde.*`、種類登記（§5.10） |
| `lua/server/MinidoracatQuest/Donate.lua` | Systems | 全服捐獻：`donate` 指令、`root.donate`、湊滿排定那一場、到時排進 `Hordes`、state part `donate`（§5.10） |
| `lua/client/MinidoracatQuest/*.lua` | ClientUI | 狀態快取、Dock、主視窗、玩家各頁、兌換視窗、通知、屍潮的小地圖整合（`HordeMap.lua`）、自己的屍體標記（`CorpseMark.lua`） |
| `lua/client/MinidoracatQuest/Admin*.lua` | AdminUI | 管理各頁 |
| `ui/MinidoracatQuest/**.png` | Icons | 成就圖示、Dock 圖示 |
| `sandbox-options.txt` | Core | §9 |

`Translate/*` 不由各切片直接改，見 §10。

伺服器載入順序：每個模組自己 `require` 它用到的模組；指令由擁有該資料的模組在載入時用 `Server.define`／`Server.defineAdmin` 登記（`swap`、`prefs`、`board`、`exchange` 與賽季、活動、撤銷、隱藏、平衡、難度、屍潮的管理 op 由 Systems 登記；`hello`、`watch`、`seen`、`title`、`anon`、`records`、`hordeResult` 與 `cfg.*`、`acct.view`、`anom.list`、`towns.here` 由 Core 登記）。`API.lua` 依序 `require` 全部伺服器模組（Core、Systems、Catalog 的檔名照上表，`Hordes` 在 `Towns` 之後），都成功後才賦值 `MinidoracatQuest.v1`。

離線測試檔的擁有者：`scripts/smoke_harness.lua`、`scripts/harness/env.lua`、`scripts/harness/modules.lua` 是 Core 的；各切片只寫自己的情境檔 `scripts/harness/t_core.lua`、`t_systems.lua`、`t_catalog.lua`、`t_client.lua`、`t_admin.lua`、`t_report.lua`、`t_hordes.lua`（屍潮伺服器）、`t_hordes_ui.lua`（屍潮客戶端）、`t_files.lua`（私有檔）、`t_upgrade.lua`（新舊資料夾）（可以再 `dofile` 自己的子檔 `t_<切片>_*.lua`）。runner 依固定順序載入存在的情境檔。

## 3. 資料

### 3.1 Global ModData

- 共用表 `MinidoracatQuest`（`ModData.getOrCreate`，在 `OnInitGlobalModData` 取得）：

```lua
root = {
  schema = 1,
  config = { overrides = {}, rev = 0 },      -- 管理員覆寫（§3.4），rev 每次套用 +1
  history = { },                              -- 最近 20 筆 { id, at, actor, summary, changes = { { path, before, after } } }；伺服器自寫的摘要：`event.add <id> <name>`、`event.remove <id> <name>`、`horde.now <id> <name>`、`horde.stop <id> <name>`（後兩個不能復原）、`season.length <天>`、`undo #<id>`，客戶端翻譯（舊列的活動摘要沒有 name，顯示 `#id`）
  season = { no = 1, startMs, endMs, lengthDays = 28, state = "running",   -- running | review | paying
             frozen = nil,                    -- { atMs, rows = { { user, pts, anomalies } }, firsts = { boardId = user }, firstInfo = { user = { pts, anomalies } } }；rows 的順序就是發獎名次，只當某個榜第 1 名的人不放進 rows
             excluded = {},                   -- user -> reason
             reviewDeadlineMs = nil },
  seasons = { },                              -- 最近 12 季 { no, startMs, endMs, top = { { user, pts } }, firsts = { boardId = user } }
  shared = { day = "2026-11-10", tid, stat, target, pts, done = 0 },
  goal = { week = "2026-W46", stat, target, progress = 0, minContrib, pts, reached = false, paid = false },
  weekTotals = { week = "2026-W45", totals = { [stat] = n } },  -- 上週全服量，算本週目標
  audit = { head = 0, items = {} },           -- 環形 500 筆 { at, kind, actor, user, detail }
  balance = { },                              -- tid -> { day -> { given, done, swaps, minutes = { ... 最多 64 筆 } } }，保留 14 天（週任務看上一個已結束的週）
  exchange = { day, coins = 0, days = {} },   -- 全服今天兌換量、最近 7 天
  daily = { },                                -- 報表每日總數，保留 30 天（§6.5）：dayKey -> { active, fresh, dGiven, dDone, dPlayers, wGiven, wDone, swaps = { tid = n }, pts = { kind = n }, coins, tiers }
  events = { },                               -- 限時活動 { id, name, theme, mult, startMs, endMs }
  hordes = { seq = 0,                         -- 屍潮（§5.10）；設定在 config 的 hordes 組，這裡只放即時狀態。seq 也輪流寫進私有檔 horde-seq-1.txt／horde-seq-2.txt（§3.5），排定時取三者最大的 + 1
             roll = { [rollKey] = { day, ws, slot = 0 } },  -- 每個時段一份；rollKey＝Hordes.winKeys(windows) 的第 i 個：winKey（from .. "-" .. to .. "-" .. days），完全相同的時段第 2、3…個加 "#2"、"#3"，各有自己的格與機率；day：時段所屬的當地日期 "YYYY-MM-DD"；ws：那天時段的開始 ms；slot：已擲過的小時格數；設定裡沒有的鍵在下次擲骰時拿掉
             perDay = { [day] = n },         -- 每個當地日期自動排了幾場（所有時段一起算），只留最近 3 天；舊版的單一 roll { day, n } 開服時搬進來
             cur = nil,                       -- 同時最多一場，形狀見下
             log = { },                       -- 結束的場次，新的在後，最多 20 筆（形狀見下）
             corpses = { { x, y, z, h, o, t } },   -- 伺服器認到的屍潮殭屍屍體（h＝屍潮 id、o＝ObjectID、t＝死亡時間），舊的在前；hordes.corpses.max 為 0 時清空、不記
             parked = { { x, y, z, h, o, t } },    -- 修剪時那格沒載入的項目，留給地點的掃描；不算進 max，超過 max 筆丟最舊
             sweeps = { { x, y, z, h, at, tries } } },   -- 每個地點最多一筆待掃（最多 Hordes.SWEEPS 32 筆）：at 起清掉地點周圍 h 以前、記在 corpses／parked 的屍體；tries 是重掃過幾輪（舊存檔的 row／col／miss 不再用）
  -- hordes 另有（贊助屍潮，§5.10）：fund = nil | { by = { [user] = pts }, total, pts, startMs, expireAt, state = "open" | "ready",
  --   tier, name, preset, hp, limitMin?, elite, terms, rewardPct, backPct }：發起當下那一級難度（hordes.paid.tiers[tier]）的複本，terms 是那一級方案的整份複本（U.copy(presetOf)），rewardPct／backPct 是當下的比例（審查 r2 A2-1），之後改設定、刪方案都不影響這次募集；0.8.0 開發期間留下、沒有 terms 等欄位的募集用當下的方案與比例；0.7.0 留下的募集沒有 tier 等欄位，照第一級的方案、x1 打；
  --   paidDay = { [day] = n }：每個當地日期排定了幾場贊助場，只留最近 3 天
  contracts = { seq = 0, beat = nil,         -- 小隊合約（§5.11）；beat：最後一個 tick 的時間（開機時補回停機的長度）
                list = { [id] = Contract },   -- 招人中與進行中的
                log = { … 最新 20 筆 } },      -- 結束的：{ id, tpl, size, target, prog, won, at, startMs, stake, need, back, bonus, members = { [user] = 擊殺 } }，新的在後
  -- Contract = { id, tpl, stat, stake, perMember, limitMin, returnPct, bonusPct, sharePct（發起時從設定複製）, leader,
  --   order = { user… }, members = { [user] = 擊殺 }, size, state = "open" | "active", openUntil, startMs, endsAt, target, prog }
  donate = { total, n, by = { [user] = pts }, round,   -- 全服捐獻（§5.10）：這一輪已湊多少、幾筆、誰捐多少、第幾輪；第一次用到時建立
             hordeAt,                                  -- 湊滿後排定的那一場開始時刻（ms），排進 Hordes 後清掉
             next = { preset, hp, target, leadMin, waitMin },   -- hordeAt 那一場的條件：湊滿時從設定複製（Donate.terms），之後改設定不影響
             later = { { at, terms } } | nil,         -- 排在 hordeAt 後面的輪次：捐獻場沒打成、而下一輪已經排定時（Donate.unplayed）
             last = { round, n, at } },                -- 最近一輪湊滿：第幾輪、幾筆、什麼時候
}
```

屍潮 `cur`（排定時從時段（或「開一場」）與它的方案複製設定，之後改設定不影響這場）：

```lua
{ id, auto = bool, actor = user | "auto", name, x, y, z, town = townId | nil,   -- town：排定時的 Towns.at
  state = "planned" | "announced" | "waiting" | "active" | "rest",
  announceAt, startMs, expireAt (= 這一波等人的期限：第 1 波 startMs + waitMin，之後每波＝休息結束 + waitMin), reminded = bool,
  holdUntil,                                  -- 開服當下已有的這一場，這個時刻前不開波（Hordes.hold；舊的場次與開服後才排定的沒有）
  resume = true | nil,                        -- 開服時打到一半的那一波：開波時不重算隻數，剩下的 left 隻再生成（Hordes.boot）
  preset,                                     -- 方案名稱字串（排定時的 name；預設方案是 ""），管理頁狀態列顯示
  waves = { { base, perPlayer } }, wave = 1,                 -- wave：目前（或下一個）波次，從 1 起
  weights = { [kindId] = 權重 }, points = { [kindId] = 每隻積分 }, hp = { [kindId] = 耐打倍率 },   -- hp 缺的種類＝1
  cap, limitMin, waitMin, restSec, maxAlive,  -- waitMin：時段或「開一場」的等人分鐘；其餘來自方案
  -- 目前這一波
  size, queued, spawned, left (= 活著 + queued), killed,
  mix = { { kind, n, nameKey } }, queue = { [kindId] = 還沒生成的隻數 }, angle, endsAt, nextAt, tries,
  -- 整場
  firstSpawnAt, totalSpawned, totalKilled, cleared, kills = { [user] = n },   -- kills：整場（含失敗那一波）
  waveGot = { [user] = pts }, waveKills = { [user] = n },   -- 這一波的擊殺價值與擊殺數，清光才併進 got／gotKills
  got = { [user] = pts },                     -- 清光的波次的擊殺價值（發獎依據，未套上限）
  gotKills = { [user] = n },                  -- 清光的波次的擊殺數（hordePaid 通知的 kills）
  held = { [user] = n },                      -- 每人有擊殺的已清波數；舊場次沒有此欄，不補推
  deaths = { { u, wave, at } } }              -- 開打後死在地點 CLEAR_RANGE 格內的玩家，每個帳號只記第一次、最多 Hordes.DEATHS_MAX（50）筆；舊的場次沒有這欄，第一次有人死時補
```

開服第一個 tick（`Hordes.boot`）`cur` 沒有 `waves`（0.2.0 排定的）就補成新形狀：一波 `max(1, count)` 隻、`perPlayer = 0`，`weights` 取自舊 `mix` 的隻數，`points`／`cap`／`restSec`／`maxAlive` 等沒複製到的值取 `Hordes.presetOf(目前設定, "default")`，`hp = {}`，`totalSpawned`／`totalKilled`／`firstSpawnAt` 取舊的 `spawned`／`killed`／`spawnAt`，`size` 也取舊的 `spawned`（0.2.0 開打時一次生成整波，還沒開打的是 0；被重開打斷的那一波接著打時，已清的照「已清 n／size」顯示），拿掉 `count`、`perZombie`、`split`、`spawnAt`，照常進行。補好之前 `Hordes.stateHordes` 不送沒有 `waves` 的 `cur`。接著處理重開（或崩潰回到上次存檔）：`active` 的那一波改回 `waiting`、`resume = true`，存檔時還活著的隻數（`left − queued`）先從 `totalSpawned` 扣掉，等再生成時加回；然後 `Hordes.hold`（§5.10）。

`log[i]`：`{ id, auto, name, town, state = "success" | "failed" | "cancelled", why, startMs, spawnAt (= firstSpawnAt), endedAt, waves (= 波數), cleared, spawned (= totalSpawned), killed (= totalKilled), pool, capped, paid = { [user] = pts }, kills = { [user] = n }, announced = bool, joined (= 參加人數), mvp = { user … }（沒有 MVP 是 {}）, deaths = cur.deaths }`。`why`：失敗是 `time`（這一波時限到）、`nobody`（這一波 `expireAt` 前沒人到 30 格內）、`admin`（管理員停止）、`spawn`（這一波連續 10 批生成 0 隻、一隻都沒出來）；`restart`（進行中時伺服器重開）只出現在改版前的舊紀錄，現在重開會接著打（plan `quest-horde-restart-corpses-1101`）；取消一律 `admin`。`announced = false` 是預告前就取消的場次，玩家看不到。玩家的屍潮任務頁從這裡讀最近 10 場（`Hordes.recent`），結算視窗也從這裡組（`Hordes.result`）。改版前的舊紀錄（沒有 `waves`）載入時由 `Store` 的 `fillRoot` 補成新形狀：`waves = 1`、`cleared` 成功是 1 否則 0、`pool`＝`paid` 的總和（實際發出的）、拿掉 `split`；沒有 `capped`。0.3.1 以前的紀錄沒有 `joined`、`mvp`、`deaths`：`Hordes.recent` 的 `joined` 改數 `kills` 裡 ≥ 1 的帳號，結算沒有 MVP 與死亡標記。殭屍物件只在記憶體（`Hordes.live[z] = { horde, onlineId, kind }`），不進存檔。

- 帳號表 `MinidoracatQuest_A00`～`MinidoracatQuest_A15`：`{ schema = 1, accounts = { [user] = Account } }`。分表＝`Util.hash(user) % 16`，兩位數十進位補零。
- 每張表的 `schema` 比程式新 → 整份唯讀、不改寫；比程式舊 → 就地升級。第一天就有 `schema`。
- 客戶端能 `ModData.request` 整張表（引擎行為），所以這些表不放 SteamID、不放管理員私人資料。匿名只在本 MOD 的榜單畫面生效，README 要寫這個限制。

### 3.2 Account

```lua
Account = {
  v = 1,
  firstMs, seenMs,                              -- 第一次看到、最後上線
  seenDay = nil,                                -- 報表：最後有活動的 dayKey（統計、任務進度、hello），一天只算一次 active
  total = {}, life = {}, season = {},           -- stat -> number；season 屬於第 sno 季
  sno = 1,
  points = { season = 0, total = 0, balance = 0 },
  day = { key = "2026-11-10", quests = { Quest, Quest, Quest, Quest }, swaps = 1, done = 0, offline = nil },   -- offline：玩家不在線時產生（§4 經驗任務），上線時重抽
  week = { key = "2026-W46", quests = { Quest, Quest, Quest }, goalPart = 0 },
  streak = { days = 0, best = 0, last = nil, graceUsed = false, graceWeek = nil, paid = {} },  -- paid[3]=true …
  newbie = { startMs, steps = { false, false, false, false, false } },  -- nil：完成或跳過
  towns = {},                                   -- townId -> true
  achv = {},                                    -- achId -> 最高已解鎖等級
  achvOff = nil,                                -- achId -> 撤銷時從累計扣掉的量（累計－保留級門檻）；判定、成就卡片、追蹤面板都用「值－achvOff」（issue #7）
  achvSeason = {},                              -- achId -> 本季算進 `season["achv.tiers"]` 的級數；撤銷時本季成就數最多只扣這麼多。換季與死亡清成績時清空；沒有這個欄位＝舊版開始的那一季，第一次用到時把當下的本季數記在 `"*"`（不知道是哪項成就的）
  achvOver = nil,                               -- achId -> 位元和（第 t 級＝2^(t-1)）：超過 `achv.tiers` 每分鐘上限、沒算進成就數的級；撤銷時累計與本季都不扣這些級
  achvNoRank = nil,                             -- achId -> 位元和（第 t 級＝2^(t-1)）：`rules.achvNoRank` 開著時解鎖、積分沒進本季的級；撤銷時本季不扣這些級（issue #8）
  titles = {}, title = nil,                     -- titleId -> true；目前使用的稱號
  titleAt = nil,                                -- titleId -> 第一次拿到的伺服器時間（ms）；所有發稱號的地方都走 Store.grantTitle，撤銷時一起刪；設計稿 r13 之前拿到的沒有時間，不回補
  titleSrc = nil,                               -- titleId -> 發它的來源（第一次）："a:<achId>:<tier>"、"streak:<days>"、"newbie"、"season:<no>:<rank>"、"first:<boardId>"、"horde:<top|hold>:<場次 id>"；撤銷依它刪（服主 2026-10-27）；0.2.0 之前拿到的沒有，不回補
  prefs = {},                                   -- 最多 3 個主題 id
  anon = false,                                 -- 玩家自己選匿名
  hidden = nil,                                 -- 管理員移出排行榜：{ reason, actor, at }
  ex = { day, used = 0, seq = 0, queue = {}, log },  -- queue: { { seq, amount, coins, state = "queued", at, tries, day, sseq, rid } }；log：結束的兌換 { at（結束時間）, amount, coins, state = "paid"|"refunded", sseq, rid }（`sseq`＝那筆請求用掉的 `spendSeq`，`rid`＝它的 `requestId`；`Exchange.made` 靠這兩個回答「再問一次」，遷移或清理時要留著），新的在前，最多 10 筆（`Exchange.LOG`）
  unseen = 0,                                   -- Dock 徽章：還沒看過的完成與解鎖數
  pins = {},                                    -- 追蹤面板：最多 LIMIT.MAX_PINS（5）個，"d1"～"d4" 今天的每日格、"w1"～"w3" 本週格、"a:<achId>"
  imported = false,
  anomalies = 0,                                -- 本季超量次數（結算名單標示用）
  spent = {},                                   -- 用積分買東西的紀錄，新的在前、最多 10 筆：{ at, what, n, ref }；n < 0 花掉、n > 0 退回；what：swap／shield／title／horde／hordeRefund／hordeBack（清光拿回，ref horde:<id>）／donate／contract／contractRefund／contractBack／contractBonus（合約獎勵，`Points.note`，積分本身走 award）／color（§5.5 `Points.pay`）
    spendSeq = 0,                                 -- 花費序號：spend 指令每評估一筆加一（Server.onClientCommand）
  contract = nil,                               -- 所在的小隊合約 id（一次一個；§5.11）
  contractDay = nil,                            -- { key = dayKey, n }：這一天用掉的合約次數（開始、主動退出、隊長解散各算一次；每日任務同一個換日）
  titleColor = nil,                             -- 租用的稱號顏色 { c, untilMs, told }（told：到期前一天的通知已送；§5.8）
}
```

Quest（每日、全服、每週共用）：

```lua
Quest = { tid, stat, theme, target, prog = 0, pts, state = "active", shared = nil, startMs, doneMs = nil, got = nil }
-- state: active | done | swapped | expired；pts 是基礎分，got 是完成時實際入帳（pts × 當下活動倍率，四捨五入，`Quests.questPts`）
```

### 3.3 範圍與重置

- `total`：跨角色累計，成就看這欄。`life`：這條命，死亡時清空（伺服器 `OnCharacterDeath`，`OnPlayerDeath` 在專用伺服器不觸發）。`season`：本季，懶重置（C30）。
- 帳號層級統計（Catalog `S(…, account = true)`：`quest.daily`、`quest.weekly`、`streak.best`、`achv.tiers`、`goal.done`、`season.joined`、`horde.joined`、`horde.wins`、`horde.kills`、`horde.mvp`、`horde.sponsored`、`contract.wins`）不寫 `life`；我的紀錄頁「這條命」欄顯示「-」，跟「賺到的積分」一樣。
- 每日任務的進度是「指派之後的增量」，不是統計總量。

### 3.4 設定

有效設定＝`Catalog.DEFAULTS` 深層合併 `root.config.overrides`。路徑字串用點分隔（`achievements.zombie_kills.tiers`）。

```lua
DEFAULTS = {
  daily = { swapsPerDay = 1, pts = 15, rarePts = 20, sharedPts = 20, pool = { [tid] = { enabled, target = { min, max }, pts } } },
  weekly = { count = 3, pts = 60, pool = { [tid] = { enabled, target = { min, max }, pts } } },
  quests = { playerList = false },                      -- 玩家在設定頁看得到各主題的任務（管理員一律看得到）；客戶端判斷，§7
  goal = { enabled = true, pts = 50, growth = 1.1, rotation = { "zombie.kills", "craft.count", "drive.km", "fish.caught", "farm.harvest" },
           limits = { [stat] = { min, max, minContrib } } },
  streak = { need = 3, gracePerWeek = 1, milestones = { { days = 3, pts = 15 }, { days = 7, pts = 40 }, { days = 14, pts = 80 }, { days = 30, pts = 150, title = "streak_30" } } },
  newbie = { enabled = true, pts = 100, title = "newbie", days = 7 },
  achievements = { [achId] = { enabled = true, tiers = { … }, pts = { … }, titles = { [tier] = titleId } } },   -- titles 整份取代預設（SCHEMA 葉節點）：沒寫的級不給稱號（服主 2026-10-27）
  custom = { [customId] = { name = "純文字", cat, stat, tiers = { … }, pts = { … }, titles = { } } },
  difficulty = { preset = "normal", mult = 1 },          -- easy 0.6 | normal 1 | hard 1.6 | custom
  season = { lengthDays = 28 },                          -- 只能經賽季指令改，§5.9
  rewards = { top1 = 600, top3 = 400, top10 = 200, participation = 100, participationMin = 250, firstTitles = true },
  exchange = { enabled = true, rate = 1, perDay = 100, min = 10 },
  broadcast = { enabled = true, minTier = 3, perMinute = 1 },
  boards = { inactiveDays = 180, rebuildSeasonMs = 300000, rebuildTotalMs = 1800000 },
  rules = { deathWipe = false, ownLevels = false, achvNoRank = false },   -- 都預設關（服主 2026-11-15、2026-12-30）；§5.4 resetLife、§5.9 ownBase、§5.5 award
  towns = { custom = { }, disabled = { } },              -- custom: { { id, name, rects = { { x1=, y1=, x2=, y2= } } } }
  ceilings = { },                                        -- stat -> 每分鐘上限覆寫
  hordes = { enabled = false,
             windows = { { days = "1234567", from = "19:00", to = "23:00", chance = 30, preset = "default", leadMin = 15, waitMin = 60 } },
             maxPerDay = 1,
             resumeMin = 10,                            -- 重啟前排定或打到一半的屍潮，開服後幾分鐘內不開波（使用者 2026-11-01：預設 10，讓玩家先連回來）
             corpses = { max = 500, afterMin = 10 },    -- 屍潮屍體最多留幾具（0＝不清）、結束後幾分鐘清掉地點其餘的（§5.10）
             presets = { default = { name = "", waves = { { base = 30, perPlayer = 50 } }, kinds = { vanilla = 80, runner = 20 },
                 points = { vanilla = 5, runner = 8 }, hp = { }, limitMin = 15, restSec = 30, maxAlive = 200, cap = 500 } },
             spots = { } },                             -- presets：方案 id -> 方案（name "" 時客戶端顯示翻譯的「預設」）；spots：{ { name, x, y, z } }；§5.10
}

-- 積分的用途（設計稿 temp/plan-points-sinks-1112，服主 2026-11-12）
shop = { swap   = { enabled = true, pts = 50, perDay = 3 },          -- 付費換任務：每次積分 1～10000、每天最多 1～10 次
         shield = { enabled = true, pts = 200, perWeek = 1 },        -- 連續保護：積分 1～10000、每週最多買 1～7 次；手上最多 1 天
         titles = { enabled = true, season = 1500,                   -- 每季限定 `s<季數>_patron` 的價格 0～100000，0＝不賣
                    list = { spend_1 = 1000, spend_2 = 2000, spend_3 = 3500, spend_4 = 5000 } },   -- 固定四個鍵，值 1～100000
         color = { enabled = true, pts = 300, days = 7 } },          -- 稱號顏色租用（團體玩法設計稿 2026-11-12 第 4 節）：pts 1～100000、days 1～90
-- 小隊合約（團體玩法設計稿 temp/plan-points-play-1112、修訂稿 1113）
contracts = { enabled = true, returnPct = 50, bonusPct = 30, sharePct = 30, perDay = 3, joinMin = 10,
              minSize = 2, maxSize = 6, maxActive = 10,
              list = { hunt  = { enabled = true, perMember = 150, limitMin = 60,  stake = 100 },
                       melee = { enabled = true, perMember = 100, limitMin = 60,  stake = 150 },
                       long  = { enabled = true, perMember = 400, limitMin = 120, stake = 250 } } },
-- returnPct／bonusPct／sharePct 0～100 而且 returnPct + bonusPct <= 95（validateAll，why contractPct）；perDay 1～20；joinMin 1～60；
-- minSize 2～6、maxSize 2～12、minSize <= maxSize（why contractSize）；maxActive 1～50；perMember 1～100000；limitMin 5～600；stake 1～100000。
-- 每個樣板數的統計是 Catalog.contracts（hunt、long＝zombie.kills，melee＝zombie.kills.melee），不是設定
hordes.paid = { enabled = false, minPledge = 50, fundMin = 30, maxPerDay = 1, rewardPct = 50, backPct = 10, leadMin = 15, waitMin = 60,
                tiers = { { name = "normal", preset = "default", pts = 600, hp = 1 },
                          { name = "hard", preset = "default", pts = 1200, hp = 2, limitMin = 20 },
                          { name = "nightmare", preset = "default", pts = 2500, hp = 3, limitMin = 25 } } },
-- minPledge 1～10000；fundMin 5～240 分；maxPerDay 1～24；rewardPct 0～90；backPct 0～50，rewardPct + backPct ≤ 90（why paidBack）；leadMin 0～MAX_LEAD；waitMin 1～240
-- tiers 整組替換，1～4 級，每級 { name（0～32 字）, preset（存在的方案）, pts 100～100000, hp 0.1～10, limitMin? 1～120 }；pts 不遞減（tierOrder）；有名字的不重複（tierSame）；最後一級（2 級以上時）是 elite
-- 預設每波時限：普通照方案（15 分），困難 20、惡夢 25（E2E `horde-hp-mp` 2026-11-14：單人、技能 0、邊退邊打，30 隻最長 9.1／16.2／13.4 分）
donate = { enabled = false, target = 10000, min = 10, day = 6, time = "21:00", preset = "default", hp = 3, leadMin = 30, waitMin = 60 }
-- target 100～1e7；min 1～10000；day 1～7（1＝星期一）；time H:MM；preset 存在的方案；hp 0.1～10；leadMin 0～MAX_LEAD；waitMin 1～240；
-- 開著時 round(方案 cap × hp) 要小於 target（why donateCap，路徑 donate.target：發回的不能比收進的多）
```

- 修改單位是 change：`{ op = "set" | "del", path, value }`。`Config.validate` 依路徑家族檢查型別與範圍（門檻嚴格遞增且 1～1e9、積分 0～10000、等級最多 10、倍率 0.1～10、天數 7～180…）。
- `hordes` 的 `resumeMin` 整數 0～60；`corpses` 分支 `{ max, afterMin }`：`max` 整數 0～5000（0＝不記、不清），`afterMin` 整數 0～240。
- `hordes` 組：`enabled` 布林；`windows` 整組替換，1～8 個，每個正好 `{ days, from, to, chance, preset, leadMin, waitMin }`：`days` 字串 `1`～`7`（1＝星期一、7＝星期日）各最多一次、1～7 字，`from`／`to` 字串 `H:MM` 或 `HH:MM`（時 0～23、分 0～59；`to < from` 跨午夜，相等＝整天），`chance` 整數 0～100（每小時一次的機率），`preset` 方案 id，`leadMin` 0～`Contract.LIMIT.MAX_LEAD`（120），`waitMin` 1～240（每一波等人的分鐘）；`maxPerDay` 1～24（所有時段合計）；`presets` 分支，鍵是方案 id，值 `{ name, waves, kinds, points, hp, limitMin, restSec, maxAlive, cap }`：`name` 字串 0～32 字（Kahlua 的 `#` 以 UTF-16 字元計，中文也是 32 字；家族 `pitfalls.md`），不含控制字元；`waves` 整組替換，1～10 個，每個正好 `{ base, perPlayer }`：`base` 1～9999、`perPlayer` 0～1000（每多 1 人加 `base` 的幾 %）；`kinds` 分支，鍵是種類 id（`[%w_:-]`，最長 64，外掛種類是 `<modId>:<id>`），值整數 0～100（相對權重，不必加到 100）；`points` 同樣的鍵，值整數 0～1000（每隻積分，沒有的種類用 `points.vanilla`）；`hp` 同樣的鍵，值 0.1～10 的數（耐打倍率，可小數；沒有的種類＝1）；`limitMin` 1～120（每一波的時限）；`restSec` 0～600；`maxAlive` 10～2000；`cap` 1～1000000（單場積分上限）。方案 id（`presets` 的鍵與時段的 `preset`）是 `Config.child()` 的另一種 key 規則，只有 `hordes.presets` 用：`^%a[%w_%-]*$`、最長 64，英文字母開頭，不能有冒號。純數字的鍵會被 JSON 解碼成 number、數字開頭的 id 在 `parsePath` 會出錯，所以兩種都擋成 `unknown`／`path`；客戶端產生的 `p2`～`p8` 符合。路徑例：`hordes.presets.p2.limitMin`、`hordes.presets.default.kinds.runner`、`hordes.presets.p2.hp.runner`、`hordes.presets.p2`（整個方案 set／del），最長 5 段。del 預設以外方案的 `kinds`／`points`／`hp` 裡最後一個鍵時，那張表留成空表 `{}`（`delAt` 不往上剪；空的 `kinds`＝全部一般殭屍）；預設方案的空表照常剪掉，由 Catalog 逐鍵補回。`spots` 整組替換，最多 32 個 `{ name = 1～64 字不含控制字元, x = 0～100000, y = 0～100000, z = -32～31 }`，不能有其他鍵。`hordes` 底下的未知鍵（含 2026-10-27 拿掉的 `from`、`to`、`chance`、`count`、`perZombie`、`split`，與 2026-10-28 搬進方案與時段的頂層 `leadMin`、`waitMin`、`waves`、`kinds`、`points`、`limitMin`、`restSec`、`maxAlive`、`cap`）一樣驗證失敗。`validateAll` 在套用後的有效設定上另外檢查（接在自訂成就數量檢查之後），依序：方案數 ≤ `Contract.LIMIT.MAX_PRESETS`（8），否則 `{ why = "presets" }`；接著依 id 排序（`U.sort`）逐一檢查方案：預設以外的方案缺 `waves`、`kinds`、`points`、`cap`、`limitMin`、`restSec`、`maxAlive` → `{ why = "presetPart", path = "hordes.presets.<id>.<第一個缺的欄位，照前面的順序>" }`（`hp` 可以不寫＝全部 1 倍；例：從面板 del `hordes.presets.p2.kinds`）；預設以外的方案名稱沒寫、空字串或只有空白字元 → `{ why = "presetName", path = "hordes.presets.<id>.name" }`；兩個方案的名稱字串完全相同（只比非空的，大小寫不同不算同名，預設方案有名稱也一起比）→ `{ why = "presetSame", path = "hordes.presets.<id 排序在後的那個>.name" }`；最後每個時段的 `preset` 都在 `presets` 裡，否則 `{ why = "preset", path = "hordes.windows.<i>.preset" }`。同時有好幾種錯時，回報的是照這個順序最先遇到的那一個。所以預設以外的方案一定完整、名稱非空且不重複；管理頁的同樣檢查（§7）只是立即提示。`default` 在 `Catalog.DEFAULTS` 裡，del 它的覆寫只會回到預設值，所以一定在。
- 屍潮設定搬家：`Config.migrate(tree)`（純函式，overrides 形狀，改了回 true）把 `hordes` 的舊鍵就地改成新形狀，分三步。第一步（2026-10-27，0.2.0 的鍵）：舊鍵只在「新鍵還沒有、而且舊值過得了舊版驗證」時換掉並刪除：`from`／`to`／`chance` 有任何一個、沒有 `windows`，補上預設後（`from` 或 "19:00"、`to` 或 "23:00"、`chance` 或 30）兩個時刻都是 `H:MM`／`HH:MM`（00:00～23:59）、`chance` 是 0～100 的整數 → `windows = { { days = "1234567", from, to, chance } }`，三個舊鍵刪掉；`count` 是 2 個 1～100 的整數 `{ a, b }`、`a ≤ b`、沒有 `waves` → `waves = { { base = floor((a + b) ÷ 2 + 0.5), perPlayer = 0 } }`；`perZombie = p` 是 0～1000 的整數、沒有 `points` → `points` 的 `vanilla`、`runner` 與 `kinds` 的每個鍵都是 `p`；`split` 一律刪掉（只剩照擊殺價值分）。第二步（2026-10-28，方案制）：頂層有覆寫的 `waves`、`kinds`、`points`、`cap`、`limitMin`、`restSec`、`maxAlive` 搬進 `presets.default.<鍵>`，那個鍵已經有值就不搬；頂層的 `leadMin`／`waitMin` 各自只在值過得了舊驗證（`leadMin` 0～120、`waitMin` 1～240 的整數）、而且所有時段都還沒有自己這個鍵時才搬：`windows` 沒有覆寫時先照 `Catalog.DEFAULTS.hordes.windows` 建一份，每個時段填頂層的值，搬完才刪掉頂層鍵。值不合法（例如 `false`、超出範圍）或有時段已經有自己的這個鍵（舊鍵在新鍵旁邊）時，頂層鍵留著，整份在 `hordes.leadMin`／`hordes.waitMin` 驗證失敗、檔案不改寫，不用預設值替換。時段缺的 `preset` 填 `"default"`，缺的 `leadMin`／`waitMin`（頂層沒有可搬的值時）填舊預設 15／60；頂層鍵留著被拒的情況下這些填值不會生效。第三步：預設以外的方案缺的欄位（`name`、`hp` 除外）照 `Catalog.DEFAULTS.hordes.presets.default` 補上整份的值（`U.copy`），補過就算改過，`applyFile` 下次開服把完整的形狀寫回 `config.json`（§3.5）。前兩步涵蓋：0.2.0 的形狀（`from`／`to`／`chance`、`count`、`perZombie`、`split`、`kinds`、`leadMin`、`waitMin`、`limitMin`）與方案制之前的開發版形狀（頂層 `windows`／`waves`／`points`／`cap`／`restSec`／`maxAlive`、`leadMin`、`waitMin`）。換不了的舊鍵留著，整棵樹在它的路徑驗證失敗（`status.json` 寫出那個 `path`）：舊值本來就不合法時不悄悄改用新預設，新舊鍵同時在時（照舊形狀改的檔案）也不丟掉那次修改。開服時（`Config.fileBoot`）先對 `root.config.overrides` 跑一次（改了就 `invalidate` 並記一行 log）；讀 `config.json` 時對解析出的樹先跑再比較，改過的檔案等下次開服重寫（§3.5）。`cfg.undo` 復原前先照套用的規則驗證，舊路徑或舊值回 `BAD_CONFIG`、不寫。
- 第四步（2026-11-14，難度分級）：`hordes.paid` 有舊的 `pts` 或 `preset`、沒有 `tiers`，而且舊值過得了舊驗證（`pts` 100～100000 整數、`preset` 字串）→ `tiers = { { name = "normal", preset = preset or "default", pts = pts or 600, hp = 1 } }`，兩個舊鍵刪掉；只寫 `paid.enabled` 的拿到預設三級；舊值不合法或和 `tiers` 並存就留著，套用時在那個路徑被擋。overrides（開服）與 `config.json`（讀檔時）都會搬，搬過的 `config.json` 下次開服用新形狀寫回（§3.5）。 同一步：0.7.0 的 `rewardPct` 是 0～90 的整數、沒寫 `backPct`、而且 `rewardPct + 預設 backPct（10）> 90`（0.7.0 允許 81～90）→ 寫入 `backPct = 90 − rewardPct`，否則整份設定會在 `paidBack` 被擋、贊助場卻照 `rewardPct + 10` 發回（審查 r1 A-3）；`backPct` 已寫或 `rewardPct` 不合法就不動。
- 套用時把每個 change 的舊值記進 `history`（最近 20 筆），復原就把舊值寫回，復原本身也是一筆歷史。
- 已解鎖的成就不因門檻提高而收回（只影響之後）。
- 限時活動 `events` 與賽季長度不走 `config`（它們有自己的狀態與指令），但同樣寫歷史與稽核。

### 3.5 私有檔

- 私有目錄：`<cachedir>/mod_storage/minidoracatquestfor42/MinidoracatQuest/<serverKey>/`（`getModStorage()`，`versionMin=42.23.0`）；42.22.2 以前的舊根 `<cachedir>/Lua/MinidoracatQuest/<serverKey>/` 只讀不寫。`serverKey`：專服用 `getServerName()`，單人用 `sp_<getWorld():getWorld()>`，`[%w_-]` 以外換成 `_`，取不到時用 `default`。
- 兩根怎麼選（issue #5，使用者 2026-12-22 選的方案；全程不停用、不要服主動手）：新根有檔就用新根的；新根沒有、也沒有收據才讀舊根。舊根唯讀，留作凍結備份。收據 `<檔名>.migrated.txt` 只表示「這一對看過了」，永遠最後才寫；有收據後舊檔不再參與，新檔不見也不退回；寫到一半的收據不算，下次重看、補寫。兩根都有檔、沒有收據時（0.10.0 以前的版本已在 42.23 開過服：寫入只到新根、新根有檔後讀取不再退回舊根，42.23.0 `Lua/ModStorage.java:175-185,217-231`；或複製到一半當機），第一次用到時照檔案種類決定：
  - `events-*.json`（`Store.journal`）：新檔接著寫；只有舊檔時整份原樣複製再接著寫；新檔是空的就刪掉、改用舊檔（刪不掉就接著寫在裡面，舊檔留在舊根）。舊檔是空的、或空的新檔刪不掉時，寫進第一列後才補收據。不管新舊檔，讀不成文字、超過 1,000,000 列或 2 GiB 以上時，當天改寫 `events-YYYYMMDD-2.json`（再不行就 `-3`）。升級那天的兩段留在兩根，不合併：沒有程式會讀回事件檔，合併要先刪新檔，不值得。
  - `config.json`（`Config.syncFile`）：以 `root.config.overrides`（生效中）為準。檔案不能套用，或是用 `history` 倒推得到的舊狀態（`past`；兩根都有檔而且歷史推不到頭時，推不到也當成舊的：滿 `LIMIT.HISTORY` 筆，或碰到現在已經沒有的設定鍵），就不採用，用生效中的設定重寫：新根的舊狀態另存 `config.json.kept.txt`，不能套用的另存 `config.json.bad.txt`；只有舊檔、又分不出是不是手改時也另存一份。比對時兩邊都先搬成現在的格式，再去掉空的組（空的清單是設定，留著）、數字照寫檔的位數（`asFile`）。其他內容當成服主手改，照常驗證、套用；採用當下不改寫檔案（開服、每分鐘讀檔都一樣），舊格式等到開服時世界已經存有同一份設定才整理，免得改寫中斷電弄丟手改。
  - `marks.json`、`horde-seq-*.txt`（`Store.readParsed`）：用新根的，解析不了就另存 `<檔名>.bad.txt` 再讀舊根。只有舊檔時，第一次改寫成功後補收據（`Store.rewrite`）。
  - 另存（`Store.setAside`）用位元組複製，大小相符才刪原檔；名稱用過就改 `<檔名>.2.bad.txt`、`<檔名>.2.kept.txt`，不覆寫先前留的（舊根的檔已有內容相同的另存時不再抄一次）。整份讀完、內容不是文字或超過列數才算壞（`Store.readLines` 的第二個回傳值）；開不了、讀到一半出錯只是現在讀不到，先記在記憶體、每分鐘重試，不另存、不建新檔去遮住舊檔。
  - harness `t_upgrade` 對每次檔案操作各當機一次；改 `Store` 私有檔、`Config.syncFile`、`EventLog.flush`、`Hordes` 的 marks／seq 後，跑 `lua scripts/smoke_harness.lua upgrade`（全部情境，1 分多鐘；整套 harness 只跑其中幾組當機）。
- `identity.txt` 及其收據是舊版的私有綁定檔。現在不再讀寫；舊檔留在原處隨世界成套備份。帳號資料原本就以登入名存在 Global ModData，不重建、改名或搬移。
- 每日記錄在該日第一次寫入時讀完整份。追加以實際位元組位置核對完整行，只重送未確認的尾段；檔尾和寫入的對不上時停一分鐘，再從檔尾接著寫（對得上的前段不重送，斷掉那一列會再寫一次），其他日期獨立。寫完還沒核對檔案就不見時，先等一分鐘看它會不會原樣回來，滿一分鐘就立刻重寫。這一分鐘與每秒的節流遇到伺服器時鐘往回調時，都從調過後的時間重新算，不會等到時間追上。緩衝上限 2,000 筆，未寫出的事件不跨程序保留，不能用作發獎帳本。
- 每日記錄的寫入時機（issue #6，使用者 2026-12-23 選「操作一結束就寫，每秒再確認一次」）：花積分、發獎、管理指令（`EventLog` 的 `AT_ONCE`：`spend`、`exchange`、`points`、`quest_done`、`week_done`、`goal_paid`、`streak`、`achv`、`season`、`admin`、`revoke`、`hide`）在那次操作結束時整批接寫一次；`over`、`deathWipe`、`horde`、`contract` 等下一個 tick（每秒一次），排在前面的會跟著一起寫出。專服收到關服指令後還會處理一批玩家指令，之後不再有 tick 就結束程序（42.23.0 `ServerMap.java:438,544`），所以不能等到 tick 或幀尾才寫。
  - 一次操作＝最外層的 `EventLog.batch(fn, …)`：客戶端指令、統計觸發的任務與成就（`Stats` 的 `notify`）、`Trackers` 一次記多項統計的事件與動作、`Trackers`／`Sync`／`Quests`／`Exchange`／`Seasons`／`Contracts`／`Hordes` 的 tick。操作中出錯也照樣寫出，錯誤再往外丟。沒包到的呼叫點不會漏，只是每筆各寫一次。原版動作途中同步觸發的 `AddXP`／`LevelPerk` 算另一次操作：原版函式不包進 `batch`，不然它出錯會記兩次、堆疊指到本 MOD。
  - 寫入（`Store.send`）約 0.2 ms，讀回核對（`Store.verify`）約 5 ms，所以核對留給下一個 tick；上一批沒核對前不接著寫，同一秒的第二次操作先核對再寫。舊檔第一列之後的收據當場補，不延後。
  - 仍可能少的：寫不進去或讀不回來的那段時間（留在緩衝，每秒再試；當天第一次就讀不到檔、或檔尾對不上，是一分鐘後再試）；當天的檔不能用、換到 `-2` 檔的那一次（等下一次寫入）；緩衝滿 2,000 筆被擠掉的。
- `marks.json` 讀不到或寫不進去時留在記憶體、每分鐘重試；讀不到的期間有變動的帳號（`Hordes.marksSince`，含標記不見的）以記憶體為準，其他人的標記讀到後補送給他。
- `horde-seq-*.txt` 任一槽被鎖住時不分配新序號，槽裡沒有數字就不算它。輪替覆寫中斷留下的空槽仍由另一槽復原。
- `events-YYYYMMDD.json`：§1 C14。行格式 `{"t":<ms>,"k":"<kind>","u":"<user>",…}`，kind：`quest_done`、`week_done`、`goal_paid`、`streak`、`achv`、`points`、`spend`、`exchange`、`season`、`admin`、`over`、`deathWipe`、`revoke`、`hide`、`contract`、`horde`（屍潮結束：`{ id, state, why, spawned, killed }`，沒有 `u`）。
- `config.json`：管理員覆寫（和 `root.config.overrides` 同一棵樹，排序、縮排兩格）。開服與每 60 秒（`Config.POLL_MS`，掛在 `Server.onTick`，沒人在線也跑）讀一次；文字變了就解析、驗證，整份可用才套用：每個和目前不同的頂層組 `set`、檔案沒寫的組 `del`，記一筆操作者與摘要都是 `config.json` 的變更紀錄（可以復原），稽核與事件記錄寫 `admin`／`cfg.file`。忽略前導 BOM，只接受物件。驗證不過整份不套用，`Config.file.status` 記下 `why`、`line` 或 `path`。面板套用與復原會同步寫回（`source = "panel"`）；沒有檔案時用生效中的設定重建。
- `defaults.json`：每次開服重寫，`Catalog.DEFAULTS` 裡屬於 `Config.SCHEMA` 的組（不含 `season`，含 `hordes`），形狀和 `config.json` 相同。
- `status.json`：`Config.file.status` 的檔案版：`ok`、`source`（`boot`／`file`／`panel`）、`at`、`time`（UTC）、`rev`，失敗時加 `why`、`line`、`path`。`kept=true`：旁邊有沒採用的 `config.json.kept.txt` 或 `config.json.bad.txt`（含帶編號的），「變更紀錄」頁多一行說明（`cfg.get` 每次重看，檔案刪掉就不顯示）。
- `horde-seq-1.txt`、`horde-seq-2.txt`：各一行，屍潮 id，`Hordes.plan` 每次排定時覆寫其中一個（id 是偶數寫 1、奇數寫 2），寫完讀回（寫入器會吞掉寫入錯誤）。讀回對不上就不排這一場：id 不發出、`seq` 不動、console 記 `horde not planned, horde id file not written`；自動擲骰不算當天的場數，「開一場」回 `FILE_ERROR`。不然這個 id 在下一次世界存檔前崩潰時，可能再發一次（2026-11-02 審查）。崩潰時 Global ModData 回到上次存檔，`root.hordes.seq` 跟著倒退，事件記錄檔不會；排定時取 `seq` 與兩個檔的最大值 + 1，新的屍潮不會用到記錄檔裡已有的 id（E2E `quest-rs-1101a` 出現兩筆 `ref horde:1`）。輪流寫兩個檔，是因為覆寫會先把檔案清空：清空後還沒寫完就崩潰時，另一個檔還留著前一個 id，下次排定取它 + 1，正好是當機時正在寫、還沒發出去的那個 id（Lua 不能改檔名，做不到先寫暫存檔再換名）。
- `marks.json`：一行 JSON 陣列，屍潮中死亡的屍體標記（§5.10，計畫 `quest-corpse-highlight-1102`），每個帳號最多一筆 `{ u, key, at, t, state, x, y, z, oid, dt }`：`key`＝`"死亡毫秒-序號"`（也寫在屍體 modData 的 `Contract.MARK_KEY`；不含帳號名，別的客戶端載入那一區後拿得到屍體 modData，匿名的人也一樣），`at`＝死亡時間，`t`＝這個狀態開始的時間；`state`＝`body`（玩家屍體）／`walker`（屍變的殭屍，x／y 是它起身的格子）／`zbody`（那隻殭屍的屍體）；`oid`＝屍體的 ObjectID、`dt`＝屍體死亡時間的字串（伺服器比對用，0.9.3 起；兩者在還沒找到、`walker` 或剛改 `zbody` 時都沒有）。不放 Global ModData：任何登入的客戶端都能向伺服器要一整張 Global ModData 表（`GlobalModDataRequestPacket.java:15` 只要求 `LoginOnServer`，`GlobalModData.java:171-191` 整張送出），標記只給死者本人。陣列而不是以帳號為鍵：JSON 會把全是數字的帳號名解成數字鍵（`Config.lua:184`）。第一次用到時讀檔，每次改變整份重寫；寫不出檔案時 console 記 `corpse marks: marks.json not written`，這次開服照常運作。重寫會先清空檔案，清空後崩潰就丟掉所有標記（24 小時的輔助資料，不另做雙檔）。

## 4. Catalog（`shared/MinidoracatQuest/Catalog.lua`）

`MinidoracatQuest.Catalog` 是純資料＋小工具，兩端都載。翻譯鍵由 id 推出，不在資料裡寫成品字串。

### 4.1 三套分類

- 主題（每日任務、偏好）11 個：`combat`、`build`、`craft`、`cook`、`tailor`、`farm`、`animal`、`fishtrap`、`forage`、`mech`、`explore`。鍵 `IGUI_MQ_Theme_<id>`。沒有偏好時三格依序從三組各抽一個：`combat`；`build craft cook tailor mech`；`farm animal fishtrap forage explore`。
- 成就分類 10 個：`combat`、`survival`、`skill`、`production`、`nature`、`explore`、`quest`、`horde`、`hidden`、`job`。鍵 `IGUI_MQ_AchCat_<id>`。
- 榜單分類 8 個：`overall`、`combat`、`survival`、`skill`、`life`、`explore`、`quest`、`job`。鍵 `IGUI_MQ_BoardCat_<id>`。

### 4.2 統計

```lua
stats[id] = { id = "zombie.kills", kind = "count" | "max", ceil = 120, unit = "count" | "km" | "days" | "xp" | "level" }
```

- 鍵 `IGUI_MQ_Stat_<id 的點換成底線>`。`kind = "max"` 的統計（技能等級、單命存活天數、最長連續）用 `Stats.max`，不吃每分鐘上限。
- 內建 id 由 Catalog 擁有者定案，至少涵蓋：擊殺（總、近戰、槍械、車撞、各武器類）、狩獵、存活天數、技能等級（42.21.0 實際可升級的 35 個，`PerkFactory.java:98-141`）與總等級、經驗、製作、建造、烹飪、縫紉、鍛造、修車、接電、讀書、包紮、室內睡覺、播種、收成、釣魚、誘捕、搜尋、屠宰、擠奶、剪毛、撿蛋、步行、開車、擺放家具、造訪城鎮，任務類（每日完成、每週完成、最長連續、成就等級數），以及屍潮（參加、清光、擊殺、單場最多擊殺；§5.10）。
- `Catalog.perks`：35 個技能 id；`Catalog.statOrder`：統計的顯示順序（我的紀錄、管理面板的統計清單用）。

### 4.3 成就

```lua
achievements[i] = { id = "zombie_kills", cat = "combat", stat = "zombie.kills",
                    tiers = { 100, 1000, 5000, 20000, 50000 }, pts = { 10, 20, 30, 50, 80 },
                    titles = { [4] = "zombie_kills_4" }, icon = "zombie_kills", hidden = nil,
                    scope = nil }   -- 選用：scope = "life" 表示看這條命的統計（單命類成就），省略＝total
```

- 鍵：名稱 `IGUI_MQ_Ach_<id>`、說明 `IGUI_MQ_AchDesc_<id>`（`%1`＝門檻）、隱藏提示 `IGUI_MQ_AchHint_<id>`、稱號 `IGUI_MQ_Title_<titleId>`、等級 `IGUI_MQ_Tier_1`～`_4` 與 `IGUI_MQ_Tier_Legend`（`%1`＝羅馬數字）。
- 內建一般成就 5 級：積分 10／20／30／50／80，稱號在第 4 級。數量類第 5 級＝第 4 級 ×2.5；技能等級 2／4／6／8／10（體能、力量 6～10）、技能總等級 300（上限 35×10＝350）、造訪城鎮第 5 級 11（12 個是隱藏成就 `h_all_towns`）、存活與室內睡覺天數 730、成就等級數 450（全部 97×5＋17＝502 級）。
- 屍潮類 3 個（設計稿 r12）：`horde_wins`（`horde.wins`，3／10／25／50／125）、`horde_kills`（`horde.kills`，25／100／300／800／2000）、`horde_mvp`（`horde.mvp`，1／3／8／20／50）。
- 隱藏成就 17 個；`h_horde`（統計 `horde.wins` ≥ 1，帶同名稱號）是第一次參與成功的屍潮（§5.10）。
- 設定裡的 `pts` 比 `tiers` 短（4 級時代只改過積分的覆寫）時，缺的那幾級用內建積分補（`Catalog.fillPts`，伺服器、客戶端與管理面板同一規則）；`tiers` 只寫 4 個的覆寫照樣有效，那項成就就是 4 級。
- 補發已達到的等級：`hello` 在匯入之後、`Trackers.pollPlayer` 每分鐘的最後，對整份清單跑一次 `Achievements.evaluate(acc, user, { noBroadcast = true })`，補上新預設或調低的門檻已經給的等級；積分照一般成就發（本季、累計、餘額；`rules.achvNoRank` 開著時不加本季，§5.8），通知本人、不發全服通知。只往上補，已拿的等級不重算，所以不會重發。每分鐘那一次是服主 2026-12-24 選的（issue #7）：線上的人不用重登。補發連帶解鎖的 `achv_tiers` 也不發全服通知；調低後、下一次輪詢前統計剛好又前進時，這次前進之前就達到的等級一樣算補發，只有這次才跨過的門檻照常公告：`onStat` 對這筆統計的所有成就先用前進前的值跑一趟（不公告），再用現在的值跑一趟，連帶的 `achv.tiers` 也因此分成兩次。`achv_tiers` 自己的等級也算進 `achv.tiers`，它的解鎖裡會再跑一次 `onStat`：外層還在處理的實玩增量用 `opts.rise` 帶進去，裡面判定補發時一起扣掉，免得把玩出來的等級當成補發。存檔唯讀時 `evaluate` 與 `Import.baseline` 都不動帳號。
- 稱號補發（issue #4，服主 2026-12-19）：接著跑 `Achievements.backfillTitles(acc)`，替 `1..acc.achv[id]` 每一級補發事後才設的稱號（管理面板改 `titles`）：不加積分、不通知、不廣播，`titleSrc` 照記 `a:<achId>:<tier>`。該級已有 `titleSrc` 紀錄（服主改過文字）、或那一級的 `defTitles` 已擁有而沒有紀錄（`titleSrc` 之前發的）就算發過，不發第二個；被撤銷的級數在 `acc.achv` 之上，不補；停用的成就、設定已經沒有的級數（`tiers` 縮短後）不補；存檔唯讀（schema 比程式新）時不補。限制：`titleSrc` 之前發的自訂文字稱號沒有紀錄，服主再改名時會補新名。
- 圖示 `media/ui/MinidoracatQuest/ach/<icon>.png`（128×128、透明底、只畫主體；等級框由 UI 畫）。缺檔時退回 UI 框架圖示或文字。
- 新增等級的預設：門檻＝上一級 ×2.5（取整到 2 位有效數字），積分＝上一級 ×1.5（取整到 10）。
- 隱藏成就只有 1 級，`hidden = true`，解鎖前客戶端只看到提示。
- 自訂成就（管理員）與 facade 成就合併進同一份清單，id 前綴分別是 `c:` 與 `<modId>:`。

### 4.4 任務樣板

```lua
daily[i]  = { tid = "d_kill", theme = "combat", stat = "zombie.kills", target = { 20, 40 }, step = 5, rare = nil }
weekly[i] = { tid = "w_kill", theme = "combat", stat = "zombie.kills", target = { 120, 180 }, step = 10 }
newbie    = { { stat = "zombie.kills", target = 5 }, { stat = "craft.count", target = 1 }, { stat = "book.read", target = 1 },
              { stat = "newbie.leave", target = 1 }, { stat = "sleep.indoor", target = 1 } }
```

- 名稱鍵 `IGUI_MQ_Q_<tid>`（`%1`＝目標）。積分由設定決定（§3.4），不寫在樣板。
- 同一天的個人任務不重複統計；全服任務只用日期當種子，從 `daily` 裡 `shared ~= false` 的樣板抽，目標取區間中位數。`xp.*` 樣板一律 `shared = false`：經驗是乘過職業加成的值（沒有加成 ×0.25、加成 3 級 ×1.66），同一個目標對非對口職業約難 6.6 倍。不是人人做得到的樣板（指定武器、開車撞、狩獵、夜釣）也是 `shared = false`。內建每日 47 個、每週 24 個。
- 經驗任務（服主 2026-10-27）：統計是 `xp.<Perk>` 的每日樣板（含其他 MOD 的；`xp.total` 不算）只派給 `Quests.xpEligible(player, perk)` 為真的玩家：`getXp():getPerkBoost(perk) >= 1` 且 `getPerkLevel(perk) < 10`。10 級引擎不再給經驗也不觸發 `AddXP`（42.21.0 `IsoGameCharacter.java:17455-17456`），沒加成多數技能 ×0.25（`:17464-17479`）。`genDay` 與 `swap` 都先用 `playerPool` 濾掉不符合的，`pickT` 照常退到同主題的其他樣板；玩家用 `Net.playerOf` 找，不在線就當不符合。不在線時產生的一天（共同目標、賽季結算經 `Stats.add(使用者名稱)` 觸發 `ensure`）記 `day.offline`，先不算進報表與平衡的派發數；`onStat` 讓其中一格第一次有進度時才記派發並清旗標（`countGiven`），`ensure` 看到旗標還在且玩家在線就重抽。全服任務不抽 `xp.<Perk>`（其他 MOD 的任務沒有 `shared` 欄位）。
- 選樣板時先找格子的主題；那個主題沒有不重複統計的樣板時，先從格子的備選主題找（偏好格：其他偏好主題；沒偏好的每日格與每週格：同一組），最後才是全部主題（`Quests.lua` 的 `pickT`、`slotAlts`）。
- 每個主題至少 3 個每日樣板、至少 1 個每週樣板（harness `t_catalog` 檢查）。

### 4.5 榜單

```lua
boards[i] = { id = "kills", cat = "combat", stat = "zombie.kills", periods = { "season", "total" } }
-- stat "@points" = 賺到的積分（本季用 points.season、總榜用 points.total）
```

內建 16 個：`points`（overall）；`kills`、`kills_melee`、`kills_firearm`（combat）；`life_days`（survival）；`skill_total`（只有 total）、`xp`（skill）；`crafted`、`built`、`harvested`、`fish`、`drive_km`（life）；`towns`（explore）；`daily_done`、`streak_best`、`achv_tiers`（quest）。鍵 `IGUI_MQ_Board_<id>`。

### 4.6 城鎮

`towns[i] = { id = "muldraugh", rects = { { x1 = 10540, y1 = 9240, x2 = 11160, y2 = 10760 } } }`（矩形一律用具名欄位），鍵 `IGUI_MQ_Town_<id>`。座標是 B42 世界方格座標，矩形含邊界。自訂城鎮在設定 `towns.custom`，用 `name` 純文字。

## 5. 伺服器模組 API

全部是 `MinidoracatQuest.<Module>.<fn>`。`acc` 是 Account，`user` 是 `principal` 回傳的帳號名。

### 5.1 Store（Core）

- `Store.ready()` → bool。`Store.root()` → 共用表。
- `Store.account(user, create, bare)` → acc 或 nil。create 為 true 時建新帳號並填預設欄位（報表 `fresh + 1`、`newbie.enabled` 沒關就建 `newbie`）。`bare = true`（和 create 一起）：這個帳號只是為了把欠的積分發回去才建（小隊合約的退款與獎勵 `Contracts` 的 `payee`、贊助屍潮的 `Hordes.refund`／`Hordes.payBack`；押過積分的人帳號卻不在了），不是新玩家：不算 `fresh`、不建 `newbie`，其餘欄位一樣（審查 2026-11-14 第 2 輪 B2-1）。已經在的帳號，`bare` 沒有作用。
- `Store.each(fn)`：逐帳號呼叫 `fn(user, acc)`（跨 16 張表）。只給榜單重算、結算與管理查詢用。`Store.eachIn(i, fn)`：只走第 i 張表（0～15），報表快照一 tick 走一張。
- `Store.touch(user, acc)`：更新 `seenMs`，季數不同時懶重置本季欄位。

### 5.2 Identity（Core）

- `Identity.principal(player)` → 原登入名或 nil。只收主玩家，不收動物或分割畫面的其他座位。多人用伺服器玩家物件的 `getUsername()`，區分大小寫、不裁切、不套用新註冊過濾器。名稱不可為空白、含控制字元或超過 64 字元。單人沿用原帳號。
- 多人先用 `getPlayerByOnlineID` 確認是伺服器登記的同一物件，排除建立人物時尚未連線的暫時角色，再記住初次觀察的名稱；之後不符就拒絕此物件。指令即時檢查，另每秒掃描在線名單、釋放離線物件。重生或重連不繼承舊物件。登入名不是驗證憑據，純 Lua 無法保證同名刪帳重建、重生或遊戲內主持時的原登入者（42.23.0：IsoPlayer.java:6427、UdpConnection.java:325、CreatePlayerPacket.java:296）。
- 任意指令的 `result` 首次回 `IDENTITY_UNVERIFIED` 就清除舊畫面、停止自動重試、忽略延遲推播，重新加入後重送 hello。沒有額外授權介面或辨識資訊。管理權仍查目前角色，延後完成的報表在送出時再查。

### 5.3 Clock（Core）

- `Clock.now()` → ms。`Clock.dayKey(ms)` → `"YYYY-MM-DD"`、`Clock.nextResetMs(ms)`。有裝經濟系統且有 `rewardDay` 時用它，否則用沙盒 `ResetHour`＋`TimezoneOffset`。
- `Clock.weekKey(ms)` → `"YYYY-Www"`（週一開始，ISO 週）、`Clock.weekResetMs(ms)`、`Clock.weekday(ms)` → 1（週一）～7。
- 不變式：`floor((ms - shiftMs(ms)) / DAY)` 必須是當地日期的日數，週幾、週次、週界線都靠它。有 `rewardDay` 時位移要用 `nextMs - (key 的日數 + 1) × DAY` 推；只取 `nextMs % DAY` 會落在 0～1 天，UTC 以東的日數少 1，UTC+8 會變成週二才換週（2026-10-24 在 E2E 截圖發現，harness clock 段有回歸測試）。

### 5.4 Stats（Core）

- `Stats.add(who, stat, n, opts)`：`who` 是 player 或 user 字串。`n` 必須是有限正數；超過每分鐘上限的部分丟掉並 `Audit.over`。依序更新 `total`／`life`／`season`（帳號層級統計跳過 `life`，§3.3；`Stats.max` 同），然後呼叫監聽者。`opts.quiet` 給匯入用（不通知）。`opts.calm`（只有 facade `built` 用，§8）：用自己的一份每分鐘視窗（同一個上限值），超過的丟掉、不 `Audit.over`、不加 `anomalies`，也不佔一般呼叫的額度。
- `Stats.max(who, stat, value, opts)`：三個範圍各取最大值。
- `Stats.seed(acc, user, stat, value, life)`：匯入用，寫 `total`（取最大值）；`life` 為真時 `life` 也取最大值（角色自己帶的計數，例如擊殺數）。不觸發任務、只觸發成就判定（安靜）。
- `Stats.resetLife(user)`（`OnCharacterDeath`，動物不算）：清 `life` 與 `acc.base`（這個角色的起始等級，§5.9）。`rules.deathWipe` 開著時另外清 `acc.season`、`acc.achvSeason` 與 `acc.points.season`（和換季的 `lazySeason` 不同：`anomalies` 不清，死亡不能洗掉結算名單要看的異常筆數）：事件記錄 `deathWipe { pts }`、`Boards.dirtyPeriod("season")`（每個本季榜標成要重算並把下次重算時間歸零，和 `dirtyAll` 一樣由 tick 一次重算一個）、個人通知 `{ kind = "deathWipe", pts }`。`points.balance`、`points.total`、`total`、成就、稱號、任務進度（看 `total` 的增量）、連續天數都不動。這個處理在 `Trackers.onCharacterDeath` 之前跑（Stats 先載入），所以這次死亡的 `deaths` 與它解鎖的成就積分（`rules.achvNoRank` 關著時）算在清空之後的本季；死前的擊殺在死後才發的積分（屍潮結束、小隊合約）也算在清空之後。
- `Stats.listen(name, fn)`：`fn(acc, user, stat, delta, opts)`；監聽者在 pcall 裡執行，錯誤寫 log 不中斷。Systems 在載入時登記 `quests`、`goal`、`newbie`、`achievements`、`boards`。

### 5.5 Points（Core）

- `Points.award(acc, user, amount, kind, ref, opts)`：`kind` ∈ `quest`、`shared`、`week`、`goal`、`streak`、`achv`、`newbie`、`season`、`import`、`admin`、`horde`（屍潮獎勵，`ref` 是 `horde:<id>`）。
  - 一般：本季、累計、餘額都加。`opts.noRank`：不加本季（只有 `Achievements` 的解鎖會帶，見 §5.8）。
  - `import`：只加累計。`season`（賽季獎勵）：只加餘額。
  - 限時活動倍率由呼叫端算好再傳。寫事件記錄 `points`（因為 `opts.noRank` 沒加本季的那筆帶 `noRank: true`，其他一律省略；`import`、`season` 本來就不加本季，也不帶）。標記 `points` 榜為 dirty。
- `Points.spend(acc, amount)` → bool（只扣餘額）。`Points.refund(acc, amount)`。兌換用這兩個，自己記 `ex.log`。
- `Points.pay(acc, user, amount, what, ref)` → bool：其他用途一律走這裡。`spend` 成功後在 `acc.spent` 前插一筆（留 10 筆）、寫事件記錄 `spend { what, ref, n }`、`Report.add("spent", what, amount)`、`Sync.dirty(user, "all")`。`Points.unpay(acc, user, amount, what, ref)`：`refund`＋`acc.spent` 記一筆正數＋事件 `spend`（`n` 為負）＋報表從它原本用途那一格扣（`Points.UNPAY_COLUMN`：`hordeRefund`、`hordeBack` → `horde`；`contractRefund`、`contractBack` → `contract`；其他照 `what`）。兩個都只動餘額，本季、累計與榜單不變。`Points.note(acc, user, what, n, ref)`：只在 `acc.spent` 記一筆（小隊合約的獎勵 `contractBonus`：積分本身走 `award` kind `contract`，算賺到的）。
- `award` 的 kind 另有 `contract`（小隊合約達標而且有出力的獎勵，`ref` 是 `contract:<id>`；本季、累計、餘額都加）。

### 5.6 Net、Sync（Core）

- `Net.send(player, cmd, payload)`：MP 用 `sendServerCommand(player, MODULE, cmd, payload)`；SP 直呼 `MinidoracatQuest.Client.receive(cmd, payload)`。
- `Net.toUser(user, cmd, payload)`：送給在線、身分通過的該帳號。`Net.broadcast(cmd, payload)`：送給所有身分通過的在線玩家。
- `Sync.state(user, acc, player)` → `state` payload（§6.3），管理權取決於該次收件者的角色，未讀數來自帳戶。`Sync.dirty(user, part)`：part ∈ `day`、`week`、`goal`、`points`、`achv`、`streak`、`newbie`、`trk`、`pins`、`hordes`、`contracts`、`all`；`user = nil` 標給所有開著視窗或追蹤面板的人。`contracts` 和 `hordes` 一樣走 `delta`，開著視窗與只開追蹤面板的人都收。
- `Sync.tick(now)`：每秒最多一輪，一輪只走一次在線名單。開著視窗（`watch`）的人收 `delta`，`delta` 帶不了的部分改送完整 `state`；只開追蹤面板（`track`）的人只收追蹤中的進度：有追蹤那一格的 `day`／`week`、`trk`、`pins`，以及 `hordes`（追蹤面板的屍潮列）與 `contracts`（追蹤面板的合約列）（`all`、`events` 仍送完整 `state`）；兩者都沒有的人只收 `unseen`。
- 追蹤：`Sync.track(user, on)`、`Sync.pin(acc, user, id, on)` → ok, code（加入時檢查 `Sync.pinValid`：今天／本週還在進行的格、還有下一級的非隱藏成就；滿 5 個回 `TOO_MANY_PINS`；拿掉一律成功）、`Sync.unpin(acc, user, id, prefix)`（換日 `"d"`、換週 `"w"` 用 prefix 一次清掉；`Quests.swap` 清掉那一格；`Achievements.unlock` 到最高級清掉該成就）。`Sync.trk(acc)` → `{ [achId] = { t, v, off } }`：追蹤中成就的已解鎖等級、數值（scope `life` 取這條命，其餘取累計；原值，舊客戶端照原樣顯示）與收回扣的量（`acc.achvOff`，沒有就是 nil；客戶端顯示「v－off」。只開追蹤面板的人收不到新的 `state.achvOff`，所以跟著 `trk` 走）。`Sync.track(user, true)` 會標 `all`：面板關著時漏掉的變動（任務進度、活動倍率、收回扣的量、屍潮、合約）下一輪補一份完整 `state`；登入時客戶端開面板也走這裡，所以登入後會多收一份。唯讀存檔只標 `pins`（完整 `state` 會替帳號換日）。`Sync.state` 先跑各部分、最後才取其餘的帳號欄位：換日會拿掉昨天的追蹤，也可能發積分與稱號。`Achievements.unlock` 與 `Stats.resetLife` 也標 `trk`。`Stats.listen("track")` 只在變動的統計屬於追蹤中的成就時標 `trk`（`Sync.pinStats`，熱路徑只查表）。
- 稱號：`Sync.titles()` → `map, colors`：在線玩家 `{ [user] = titleId }` 與其中顏色還沒到期的 `{ [user] = { c, cu } }`；`Sync.titleChanged(user, acc)` 對所有人廣播 `titles { u, t, c, cu }`（`c`／`cu` 只在顏色還沒到期時帶；`hello`、`title` 指令、`titleColor` 指令、`Achievements.revoke` 拿掉戴著的稱號時）。到期時伺服器不另外推，客戶端照伺服器時鐘換回金色。
- `Sync.toast(user, t)`：t＝`{ kind, … }`（§6.3），2 秒內同一人的 `achv` 合併。`Sync.broadcastToast(t, achiever)`：全服通知，每位成就者每分鐘最多 1 則；成就者匿名時，一般玩家收到的那份沒有 `titleId`（頭上與聊天的稱號會認出是誰），管理員那份帶 `a` 與 `titleId`。
- `Sync.catalogChanged()`：設定改了以後對在線玩家廣播 `catalog`。

### 5.7 Server（Core）

- `Server.define(name, spec)`：同 Safehouse `S.define`。`spec = { kind = "query" | "mutation", fields = { f = "type" | "type?" }, admin = bool, cooldownMs, run = function(ctx) end }`。
- `Server.defineAdmin(op, spec)`：登記 `admin` 指令底下的一個 op。`spec` 同上（不用寫 `admin`，一律需要管理員），`fields` 是 `op` 以外的欄位；`kind = "mutation"` 的 op 成功後由 Server 統一寫稽核（`Audit.add("admin", actor, nil, { op = op })`）與事件記錄，回覆走 `admin` 推送 `{ op, ok, code, requestId, … }`。
- `ctx = { player, user, args, now, admin, command, requestId }`；`run` 回 `true, data` 或 `false, code, data`。管理 op 回 `true, Server.LATER` 表示現在不回覆，由 op 之後自己送 `admin { op, ok, code, requestId, … }`（報表快照要跨 tick 建）。
- 欄位型別：`int`、`num`、`bool`、`str`（≤ 64）、`text`（≤ 256）、`json`（≤ 32,000 bytes，伺服器端解碼成 table）。
- 每人 5 秒 20 個指令；每指令冷卻預設 300 ms（`board` 0.5 秒、`exchange` 3 秒）；冷卻中直接丟、不回覆。客戶端查榜每次至少隔 0.6 秒（`Client.BOARD_GAP_MS`），連點時只送最後一個。mutation 用 `requestId` 冪等（60 秒）。
- 管理員：SP 一律是；MP 看角色名是否在沙盒 `AdminRoles`（預設 `admin`），`getRole()` 為 nil 時不是。

### 5.8 Systems 模組（Systems 擁有）

- `Quests.ensure(acc, user, now)`：換日／換週時處理過期、連續天數結算、產生新任務、共同目標換週，回傳是否有變；換了任務清單就標 `all`（delta 只帶進度，不帶 `tid`／`target`，開著視窗的人改收完整 `state`）。`hello`、`Stats` 監聽、`Quests.tick` 都會呼叫。
- `Quests.swap(acc, user, slot, pay, at)` → ok, code。`at`（選填）＝玩家看到的那一格任務的 `startMs`，格子裡已經是別的任務回 `STALE`。免費次數還有時照舊；用完後付費（`shop.swap`）：關閉或 `day.paid >= perDay` → `NO_SWAPS`，`pay ~= pts` → `PRICE_CHANGED`，先抽到新任務才 `Points.pay(…, "swap", 舊 tid)`（抽不到不扣），成功 `day.paid + 1`；亂數種子含 `day.paid`（付費時 `day.swaps` 一直是 0）。`Quests.setPrefs(acc, list)` → ok, code。
- `Quests.rollStreak`（換日）：`missed`＝`last` 之後漏掉的日子（最多看 3 天）。`grace`＝本週寬限還沒用（只看昨天那一週）；`need = #missed −（grace 有 1）`；`#missed > 2` 或 `need > streak.shield` → 歸零，保護不扣；否則由舊到新補記，昨天那天有寬限時記 `grace`，其餘記 `shield` 並扣保護。沒買保護的人和以前一樣。
- `Shop.buyShield(acc, user, pay, now)`：`SHOP_OFF`／`SHIELD_HELD`（手上已有）／`SHIELD_WEEK`（這週買滿 `perWeek`）／`PRICE_CHANGED`／`NOT_ENOUGH_POINTS`。`Shop.buyTitle(acc, user, id, pay)`：id 只能是 `spend_1`～`spend_4` 或本季的 `s<目前季數>_patron`（`season > 0`），否則 `NOT_FOUND`；`TITLE_OWNED`／`PRICE_CHANGED`／`NOT_ENOUGH_POINTS`；成功 `Store.grantTitle(acc, id, "shop:" .. id)`，不自動戴上。客戶端一律送它顯示的價格 `pay`，和伺服器設定不同就拒絕（管理員剛改價時不會照舊價扣）。
- 稱號顏色（團體玩法設計稿 2026-11-12 第 4 節，服主 2026-11-13 選租用）：`Shop.titleColor(acc, user, c, pay, now)`（指令 `titleColor`）：`c == ""` 改回金色（`pay` 要是 0，否則 `BAD_ARGS`；不收積分、剩下的時間不退；設定關掉時也能改回）；否則 `shop.color` 關閉 → `SHOP_OFF`、不是 `Contract.TITLE_COLORS`（blue、green、purple、red、white）之一 → `BAD_ARGS`、`pay ~= pts` → `PRICE_CHANGED`、`Points.pay(…, "color", c)` 不夠 → `NOT_ENOUGH_POINTS`；成功 `acc.titleColor = { c, untilMs = now + days }`（還沒到期再換也從現在重新算）並 `Sync.titleChanged`。`Shop.colorSoon(acc, user, now)`（`hello` 時）：還剩一天以內、這次租用還沒通知過 → 個人通知 `colorSoon { c, untilMs }`，在那次租用的表記 `told`。排行榜上的稱號不帶顏色。
- `Quests.tick(now)`：換日時處理全服任務、共同目標結算發獎（達成時貢獻 ≥ minContrib 的帳號各得 pts），並對開著視窗的玩家呼叫 `ensure`，視窗在重置那一刻就換成新任務。
- `Achievements.list()` → `list, byStat, all`：合併內建、自訂、facade 的有效清單（含設定覆寫的門檻）；`all` 是 id → 定義，含停用的（撤銷用）。每個定義帶 `defTitles`（定義本身的稱號，撤銷時給沒有 `titleSrc` 的舊稱號用）。`Achievements.evaluate(acc, user, opts)`：判定所有統計相關的成就，`opts.quiet` 時不通知、不發本季積分（只發累計）；`opts.noBroadcast` 不發全服通知；`opts.less`＝判定時統計少算多少（用前進前的值判定），`opts.rise`＝外層還在處理的實玩增量，單位是那筆統計；解鎖的成就本身看 `achv.tiers` 時才往下傳給它加的 `achv.tiers`，其他統計不傳（見「補發已達到的等級」）。`Achievements.backfillTitles(acc)`：`hello` 用，安靜補發已達級數事後才設的稱號，回補發數（規則見「稱號補發」）。`Achievements.revoke(user, achId, toTier, reason, actor)`：停用的成就也能撤（服主 2026-10-27）；刪 `titleSrc` 是 `a:<achId>:<被撤的級>` 的稱號，沒有紀錄的稱號另刪那一級現在設定的 id 與 `defTitles` 的 id（有別的來源紀錄的不刪）。
- `rules.achvNoRank`（issue #8，服主 2026-12-30，預設關，管理面板「賽季」分頁）：開著時解鎖的成就積分只加累計與餘額，不加本季。看解鎖那一刻的設定，開、關都不追溯。匯入（`quiet`）照舊只加累計、不記號。
  - `acc.achvNoRank[achId]` 記哪幾級沒進本季；`Achievements.revoke` 的累計照扣全部，本季只扣沒記號的級，再清掉收回的那幾級的記號。事件 `revoke` 帶 `noRank`＝收回的積分裡沒進本季的分數，是 0 就省略。
  - 玩家看到的：開著時，本季綜合榜（`points` 榜、本季）與成就頁各一行 `IGUI_MQ_UI_AchvNoRank`；那個榜沒有人時的說明只提每日任務。
- 撤銷也扣成就數（`achv.tiers`，卡 #829，服主 2026-12-30）：`total` 扣撤掉的級數，不含 `acc.achvOver` 記號的（當初超過每分鐘上限、沒算進去）；`season` 只扣 `acc.achvSeason[achId]` 記到的（前幾季、匯入、死亡清成績之前拿的不在本季的數裡），最低 0。重新拿到時照常加回。
  - 舊版開始的那一季：更新前算進去的分不出是哪項成就，記在 `achvSeason["*"]`，撤銷時這項成就自己的不夠扣就從這裡扣（所以那一季撤前幾季拿的，仍可能扣到更新前的本季數）；更新後拿到的分得出來，不會被別項的撤銷扣掉。
  - 其他看 `achv.tiers` 的成就不連帶收回；之前撤銷過、有 `achvOff` 的，差額跟著調小，進度最低停在保留等級的門檻（門檻後來調高的，不高於撤銷前的進度；剩下的累計本身低於門檻時就是累計，不補），不會變成要多拿一次。
  - 改版前撤銷而多算的不補扣：累計多算＝`total["achv.tiers"]` 減 `acc.achv` 各等級的和，再加回 `acc.achvOver` 記號的級數（這一版之前超過上限的沒有記號，算出來會偏少）；本季的只能從 `events-*.json` 的 `revoke` 對。
- `Import.baseline(acc, user, player)`：每個帳號一次（`hello` 時）。目前角色的擊殺數、存活天數、35 個技能等級寫進 `total`，擊殺數與存活天數也寫進 `life`（原版的這兩個數是這個角色的）；擊殺數是 0 時，存活天數同時匯入 `pacifist.days`（不匯入的話，下一次輪詢會當成玩出來的，發可兌換的積分；服主 2026-12-24，issue #7）。符合的成就安靜解鎖。其他統計沒有舊值，從裝上那天開始算。
- `Exchange.init()`：`OnServerStarted` 探測 `MinidoracatEconomy.v1`，須支援 `CAPABILITIES.loginNameOnly == true` 才可兌換；缺席或版本不符不新增扣點、不重送、不退款，已排隊交易保留 `ex:<登入名>:<序號>`。就緒後才 `registerSource({ modId = "MinidoracatQuestFor42", nameKey = "IGUI_MQ_Name", displayName = { EN = "Quests & Achievements" }, currencies = { "survivor" }, reasonCodes = { "mq_exchange" } })`。經濟系統的管理台用 `IGUI_MinidoracatEconomy_Reason_<原因碼>` 顯示原因（`ECWidgets.lua` `U.reasonText`，找不到鍵才寫「其他模組的原因：<碼>」）；這個鍵放在本 MOD 的 16 種語言翻譯檔，原因碼加 `mq_` 前綴，避免和其他整合來源的碼共用同一個鍵。`Exchange.available()`。`Exchange.request(acc, user, amount, sseq, rid)` → ok, code, { state, coins }。`Exchange.made(acc, sseq, rid)` → { state, coins } 或 nil（`exchange` 指令的 `done`，規則在 §5.10）。`Exchange.tick(now)`：排隊重試，有一筆結束就標記 `points` 與 `exchange` 要重送。
- `Seasons.current()`、`Seasons.tick(now)`、`Seasons.previewLength(days)` → `{ endMs, nextStartMs }` 或 nil, code（新結算時刻至少在 24 小時後）、`Seasons.applyLength(days, actor)`、`Seasons.review()`、`Seasons.exclude(user, on, reason, actor)`、`Seasons.confirm(actor)`。
- `Boards.dirty(stat)`、`Boards.dirtyAll()`（`Config.apply`／`undo` 動到 `boards.*` 時呼叫：所有榜在接下來的 tick 重算，之後照新間隔排）、`Boards.tick(now)`（每 tick 最多重排一個榜）、`Boards.page(boardId, period, user, admin)`、`Boards.setHidden(user, on, reason, actor)`。
- `Balance.given(tid, now)`、`Balance.swapped(tid, now)`（換掉的那個樣板）、`Balance.done(tid, startMs, doneMs)`、`Balance.report(now)`：完成率＝done ÷（given − swaps），分母 0 時 `rate` 為 nil；每日樣板看近 7 天，每週樣板只看上一個已結束的週；(given − swaps) ≥ `Balance.MIN_GIVEN`（10）才給建議。
- `Report.add(field, key, n)`：今天那一列 `field += n`（key 不為 nil 時 `field[key] += n`）。`Report.seen(acc)`：`acc.seenDay` 不是今天時 `active + 1`。掛點：`Stats.add`、`hello` → `seen`；`Store.account` 建帳號 → `fresh`；`Quests` 產生每日（含全服、換來的）→ `dGiven`、每週 → `wGiven`，完成 → `dDone`／`wDone`，當天第一個每日完成 → `dPlayers`，`swap` → `swaps[tid]`；`Points.award`（`import` 除外）→ `pts[kind]`；`Exchange` 入帳 → `coins`；`Achievements` 非匯入解鎖 → `tiers`。全部 O(1)，換日時才重算 dayKey 並刪掉 30 天前的列。

### 5.9 Trackers、Towns（Catalog 擁有）

- `Trackers.install()`：在 `OnServerStarted` 掛事件與包裝原版動作的 `complete()`／`ISBuildIsoEntity:create`；原動作先跑，紀錄包在 `Trackers.guard`（pcall，每個掛點第一次出錯印一行 `[MinidoracatQuestFor42] Trackers: <掛點> failed: …`，記在 `Trackers.failed`）。42.21 封窗是建造實體（CraftRecipe 分類 `Barricades`），`ISBuildIsoEntity:create` 依分類記 `barricade.count` 或 `build.count`。燒屍（`ISBurnCorpseAction:complete`）不管有沒有起火都回 true、照扣汽油與打火機，所以 complete 前屍體那格沒在燒、complete 後有火才記 `corpse.count`（`IsoFire.CanAddFire` 在多人 `NoFire`、不准用火的安全屋、水上、那格已在燒時不放火；服主 2026-10-29）。擠奶、剪毛一次動作有擠到、剪到才記 1：多人伺服器自己結束時 `forceComplete` → `complete`；單人在每個 tick 裡呼叫 Lua 的 `forceStop`（擠奶 `getDuration` 是 -1，單人永遠到不了 complete；剪毛受驚可能先停、同一個 tick 還剪到毛），所以 `forceStop` 只做記號，由那個 tick 的包裝（`milk`、`update`）看完扣量再記，`mqCounted` 讓一次動作只記一次；玩家取消由 Java 停掉動作、不經 Lua 的 `forceStop`，不算。每分鐘輪詢在線玩家（開車與步行里程、存活天數、城鎮、室內睡覺、新手「帶武器離開起始城鎮」）；一段里程換算的速度超過步行 0.5 km／分鐘或開車 4 km／分鐘就視為瞬移、整段不記。輪詢只處理 `imported` 的帳號、不建帳號：`hello` 的匯入要先安靜解鎖舊進度，先輪詢的話技能等級與存活天數會照一般解鎖（全服通知、本季積分）。
- `Trackers.onZombieCreate(z)`（`OnZombieCreate`，`install` 時掛）：`z:setAttackedBy(nil)`，清掉這個物件的 `seen`／`hitBy`／`hitWith`。引擎重用殭屍物件時不清攻擊者（`VirtualZombieManager.java:266-300`、`IsoZombie.resetForReuse`），專用伺服器從擁有者客戶端得知死亡時 `die()` → `Kill(getAttackedBy())`（`NetworkZombiePacker.java:92-93`、`IsoGameCharacter.java:14623-14626`），不清就把擊殺記給上一輪打過這個物件的玩家（2026-11-08 Discord 回報）。清的是引擎物件本身，伺服器上每隻殭屍都生效；`Trackers.onZombieDead` 與 `Hordes.onZombieDead` 的擊殺歸屬都靠它。
- 擊殺的武器分類（`Trackers.onZombieDead`）：取同一位玩家在這隻殭屍這一輪最後一次有傷害的命中（`OnWeaponHitXp`）或爆炸（`Trackers.onHitZombie`，`OnHitZombie`）的武器，都沒有才看主手；沒有紀錄而人在車上算車撞。炸彈（`HandWeapon:getExplosionRange() > 0`：土製炸彈、噴霧罐炸彈，丟的、放的、遙控的都算）炸死的只記 `zombie.kills`，不記近戰、徒手、槍械與各武器類（服主 2026-11-10）。爆炸走 `IsoTrap.explosion` → `Hit(炸彈, 投擲者)`，只觸發 `OnHitZombie`、不觸發 `OnWeaponHitXp`（42.22.2 `IsoTrap.java`、`IsoZombie.Hit`，42.21 相同）；`OnHitZombie` 每一次武器命中都觸發（推擠也有），所以只收炸彈那幾筆。
- 起始等級（`rules.ownLevels`，服主 2026-11-15，預設關）：`Trackers.ownBase(p, acc, make)` 回這個角色的起始等級表 `acc.base = { ["level.<Perk>"] = 等級 }`；規則關著回 nil（不建表）。表在匯入後的第一次輪詢建（`make = true`），`Stats.resetLife` 在死亡時清掉。開著時 `skillTotals` 只算等級高過起始值的技能（`level.<Perk>` 記當下等級，`skill.total`、`skill.max` 只加這些技能）；`onLevelPerk` 在表還沒建時不記（新角色的起始等級也是升級事件），等第一次輪詢。`Import.baseline` 在規則開著而且角色存活不到 24 小時時不匯入等級。開關打開時已經在玩的角色，以第一次輪詢當下的等級當起始值；已記下的 `total` 不降。
- `Towns.list()`、`Towns.at(x, y)` → townId 或 nil。

### 5.10 Hordes（Systems 擁有）

設定全在 `Config` 的 `hordes` 組（§3.4，`config.json` 一起同步），即時狀態在 `root.hordes`（§3.1）。時段管「什麼時候、預告多久、等人多久、用哪個方案」，方案管「怎麼打」：波次、種類、積分、耐打、時限、休息、場上上限與單場積分上限。每天最多幾場仍是所有時段合計。

- 時段與擲骰（純函式，harness 用固定時鐘測）：時區用沙盒 `TimezoneOffset`（小時），不用經濟系統的換日。每個時段 `win = { days, from, to, chance, preset, leadMin, waitMin }` 各自算，下面的 `leadMin` 都是那個時段自己的 `win.leadMin`：當地日 `d`（UTC＋tz 的日數）的星期＝`Hordes.weekday(d)`＝`(d + 3) % 7 + 1`（1＝星期一），只有 `days` 裡的星期開；時段 `ws = d × DAY − tz × HOUR + from`、`we = ws + 長度`（`to > from`：`to − from`；`to < from`：`to + 1440 − from`；相等：1440 分），時段屬於它開始的那一天。`Hordes.windowOf(win, d, tz)` → ws, we；`Hordes.window(win, now, tz)` → d, ws, we, K（找 d+1、d、d−1 中第一個是它的星期、`ws − win.leadMin ≤ now < we` 的，晚的那天優先；K＝`ceil(長度 ÷ 1 小時)`），不在時段回 nil；`Hordes.slot(ws, we, k, leadMin)`（呼叫端傳 `win.leadMin`）→ 第 k 格的開始 `S = ws + k 小時`、結束 `min(S + 1 小時, we)`、擲骰時刻 `S − leadMin`。`Hordes.winKey(win)`＝`from-to-days`；`Hordes.winKeys(windows)` → 每個時段的 roll 鍵：`winKey`，完全相同的時段第 2、3…個加 `#2`、`#3`，所以它們各擲各的（`roll` 與 `nextRoll` 都用它）。
- `Hordes.roll(now, cfg, tz)`（每 tick）：逐個時段（鍵＝`winKeys` 的第 i 個），`roll[鍵]` 不是這天、這個 `ws` 就重設 `{ day, ws, slot = 0 }`（管理員改了 `from` 是新的鍵，從第 0 格擲）；擲骰時刻已到的格依序取走（`slot + 1`），下列情況跳過不擲：格已結束（停機錯過的小時不補擲）、`enabled` 關、沒有地點、已有 `cur`、`perDay[那天] ≥ maxPerDay`（所有時段共用）；否則 `ZombRand(100) < win.chance` 中了就在 `[max(S, now + win.leadMin), 格結束)` 挑整分鐘當開始時間（區間空的話不排），用這個時段的方案、`leadMin`、`waitMin` 排定，排定成功（`plan` 沒回 nil）才 `perDay[那天] + 1`（只留最近 3 天）。設定裡沒有的鍵，`roll` 那一份拿掉。`Hordes.nextRoll(cfg, now, tz, roll, perDay)` → 所有時段裡最早的下一次擲骰（管理頁；往後找 7 天，各時段用自己的 `leadMin`），關閉或沒地點時 nil；不改存檔。
- `Hordes.presetOf(cfg, id)` → `cfg.presets[id] or cfg.presets.default`，不另外補欄位：預設以外的方案一定完整（讀檔時補齊、`validateAll` 擋 `presetPart`，§3.4），`default` 由 `Catalog.DEFAULTS` 合併；`hp` 沒寫＝全部 1 倍。
- `Hordes.plan(cfg, startMs, actor, win)`：`win = { preset, leadMin, waitMin }` 是排到的那個時段，或 `startNow` 組出來的同形狀表。`id`＝`max(seq, 兩個 horde-seq 檔的值) + 1`，先寫進其中一個私有檔並讀回（§3.5），對得上才寫回 `seq`、建 `cur`；對不上回 `nil, FILE_ERROR`。隨機地點，從 `presetOf(cfg, win.preset)` 複製 `waves`、`kinds`（→ `weights`）、`points`、`hp`、`cap`、`limitMin`、`restSec`、`maxAlive`，`preset`＝方案的 `name`（預設方案是 `""`），`waitMin = win.waitMin`，`wave = 1`，`announceAt = startMs − win.leadMin`，`state = "planned"`。`actor` nil＝自動。`Hordes.startNow(actor, now, lead, presetId, wait)`（`horde.now`）＝`plan(cfg, now + lead 分, actor, { preset = presetId, leadMin = lead, waitMin = wait })`：預告立刻發，不算進 `perDay`；`plan` 回 nil 時回它的錯誤碼；省略時 `lead` 0、`wait` 60、`presetId` `"default"`。
- 耐打：`spawnAt` 把殭屍記進 `Hordes.live` 之後，`mult = cur.hp and cur.hp[種類] or 1`；`mult ~= 1` 時 `z:setHealth(math.min(z:getHealth() × mult, Hordes.HP_MAX))`，`HP_MAX = 30`；贊助場與捐獻場再乘 `cur.hpMult`。內建種類（`addZombiesInOutfitArea`）生成時血量固定 1.0，沙盒的殭屍韌性（`ZombieLore.Toughness`）不影響它們（42.22.2 `LuaManager.java:10398`、`:10681`：`addZombiesInOutfit` 生成時直接 `setHealth(health)`，短版重載傳 `1.0F`；E2E `horde-hp-mp` 54 隻都是 1.000），所以 1 倍就是 1.0、2 倍是 2.0。其他 MOD 的種類乘在它 `spawn` 裡設好的血量上。上限的原因：殭屍封包把 `health × 1000` 轉成 short 送出，超過 32.767 會繞成負數（`NetworkZombieAI.java:169`、`NetworkZombiePacker.java:243`）。玩家端的預告、追蹤面板與結果通知不顯示耐打。
- `Hordes.mix(weights, count)` → `{ { kind, n, nameKey } }`：已登記的種類照 `Catalog.hordeMix`（權重 > 0 的、依 `kindList` 順序；先取整，餘數一隻一隻給權重大的，同權重依 id；沒有可用權重時全是 vanilla）。`Catalog.hordeWaveSize(base, perPlayer, players)`＝`max(1, floor(base × (1 + perPlayer ÷ 100 × (max(players, 1) − 1)) + 0.5))`；管理頁的預覽用同兩個函式。
- `Hordes.tick(now)`（`OnTickEvenPaused`，每秒最多一次）：Store 就緒後第一個 tick 跑 `Hordes.boot`（§3.1：`cur` 沒有 `waves` 先補成新形狀；`active` 那一波改回 `waiting`＋`resume`；然後 `Hordes.hold`），之後 `roll`、`step`、`corpseTick`。重開不讓屍潮失敗：重開或崩潰後，伺服器 Lua 沒有關機前事件可以收尾，活著的屍潮殭屍被殭屍人口重建成一般殭屍（速度、血量照沙盒重算，modData 不留，`ZombiePopulationManager.java:638-696`），留在地點；接著打的那一波照樣補滿剩下的隻數（計畫 `quest-horde-restart-corpses-1101` 已寫明，使用者 2026-11-01 選「同一波接著打」）。
  - `planned`：到 `announceAt` → `announced`，全服通知 `soon`；已經到 `startMs`（預告 0 分或手動）→ 直接 `waiting`，通知 `open`。這時離開始 ≤ 2 分（`Hordes.REMIND_MS`）就記成已提醒（`reminded`），預告本身就是提醒。
  - `announced`：到 `startMs − REMIND_MS` 而且還沒提醒 → 個人通知 `remind`（一次，只給地點 30 格內活著的在線玩家：開始時有人在附近就會出波，讓不想參加的人離開）；到 `startMs` → `waiting`。
  - `rest`：到 `nextAt` → `wave + 1`、`waiting`、`expireAt = now + waitMin`。
  - `waiting`：到 `expireAt` → 失敗 `nobody`；還沒到 `holdUntil`（開服後）不開波；地點 30 格內（2D，`Hordes.RANGE`）有身分通過、活著的在線玩家（`Hordes.nearCount(cur, range)`，`range` 省略＝`RANGE`）→ 開波：`size = Catalog.hordeWaveSize(base, perPlayer, 人數)`、`mix = Hordes.mix(weights, size)`、`queue`、`queued = left = size`、`spawned = killed = tries = 0`、隨機 `angle`、`endsAt = now + limitMin`、`state = "active"`，通知 `spawn`，同一個 tick 接著跑 `active`。`resume` 的那一波不重算：`size`、`mix`、`killed`、`waveGot`／`waveKills` 照舊，`queue`＝`left` 隻照 `mix` 的比例分種類（`Catalog.hordeMix`），`queued = left`、`spawned = size − left`、`tries = 0`、新的 `angle`、`endsAt = now + limitMin`（完整時限），拿掉 `resume`；`left > 0` 才通知 `resume`（存檔前已經全部打死、當時附近沒人判清光的那一波，同一個 tick 由 `active` 判清光）。
  - `active`（每秒）：(1) 活著＝這場的 `live` 項目裡 `onlineId` 還是生成時那個（不是 −1：`removeFromWorld` 會把它設成 −1；物件被引擎重用時會拿到新的）且 `not isDead()` 的；其餘從 `live` 拿掉（被引擎收起來的不追，變一般殭屍）。不看 `isExistInTheWorld()`：專用伺服器上剛生成的屍潮殭屍，所在格子的 moving objects 不列它，生成後 0～1.5 秒都是 false（E2E `quest-hz-1026e`）；第一版有這項，每一場都在下一個 tick 判成功、0 擊殺（`quest-hz-1026c`／`d`）。也不看 persistent outfit id：沒給外觀名稱生成的殭屍被標記「之後隨機穿衣」（`LuaManager.java:10661-10665`），穿上時會換 id。(2) 補殭屍：這批最多 `min(maxAlive − 活著, queued, Hordes.BATCH = 40)` 隻，用 `Catalog.hordeMix(mix 的種類, queue, n)` 照剩下的比例分種類，輪流放到 `Hordes.exits(cur)` 的各出口，每個（出口, 種類）一次 `pcall(kind.spawn, ex, ey, z, k)`；沒有出口就在地點（舊做法）。`spawn` 出錯時每場每種類只記一行 log（`Hordes.spawnErr[種類] = 場次 id`，只在記憶體；不然壞掉的種類每批每個出口都記），出錯前收下的照算。只收 `instanceof(z, "IsoZombie")`、最多 k 隻，先 `setOwner(nil)`、`setOwnerPlayer(nil)` 再記進 `Hordes.live[z] = { horde, onlineId, kind }`（只在記憶體）。清擁有者是因為引擎重用殭屍物件時不清上一輪的網路擁有者：被殺死時歸某個客戶端管的物件，再拿出來時還掛在那個客戶端名下、那個客戶端的清單裡卻沒有它，伺服器就不送給任何客戶端（E2E `quest-hzloop-1026e`：生成時帶擁有者的 17 隻兩端都沒看到；清掉之後 `1026d` 40 隻都看到）；沒有擁有者時下一次 `NetworkZombieManager.updateAuth` 照常指派。一批收到 0 隻（`queued > 0`）→ `tries + 1`，有收到就歸 0；連續 `Hordes.MAX_TRIES`（10）批：這一波一隻都沒出來 → 失敗 `spawn`，否則剩下的不出了（`queued = 0`）。(3) 活著 > 0 時每 `Hordes.LURE_MS`（5000）`pcall(addSound, nil, x, y, z, r, r)`（出錯每場只記一次），`r = Hordes.lureRadius()`＝`ceil(LURE_REACH ÷ 倍率)` 夾在 `LURE_REACH`（48＝`RING_MAX` 40＋`SPREAD` 8）～`LURE_MAX`（49），倍率 ≤ 0 時 49：讓聽力打折後還盡量傳到 48 格。上限 49：半徑 50 起聲音也會驚動虛擬（沒載入的）人口，把 `maxAlive` 以外的野生殭屍帶進來（`ZombiePopulationManager.java:489-505`）；已載入、在範圍內的野生殭屍照樣會來。倍率＝`Hordes.lureMult()`＝沙盒 `ZombieLore.Hearing`（1：×3；2 與讀不到：×1；3 與隨機的 4／5：×0.45。聽距是每隻殭屍自己的聽力算的，4 每隻擲 1～3、5 擲 2～3（`IsoZombie.java:3904-3907`），總有一部分聽力差，所以照差算；`WorldSoundManager.java:511-523`）×天氣（`1 − 雨 × 0.33 − 霧 × 0.1`，`IsoGameCharacter.java:15224-15227`），最小 0。晴天、聽力普通時 `r` 是 48。伺服器不跑殭屍 AI，聲音送到擁有這些殭屍的客戶端，殭屍走向地點（E2E `quest-lure-1027b`／`c`，速度 2：45／45 每 5 秒，30～40 格外的 32 隻 60 秒內全到、8 個方向；30／30（等於大雨）只到 7／32；不發聲音不動；伺服器 `setTarget` 30 秒就被擁有者客戶端蓋掉、沒有用）。(4) `left = 活著 + queued`；`queued = 0`、活著 0 隻、地點 `Hordes.CLEAR_RANGE`（50）格內（2D，`nearCount(cur, 50)`）有玩家 → 這一波清光（不用開波的 30：出口 30～40 格、散布 8 格，追出去殺最後幾隻的人也算）：`waveGot` 併進 `got`、`waveKills` 併進 `gotKills`，兩者清空、`cleared + 1`；還有下一波 → `rest`、`nextAt = now + restSec`，通知 `rest`；最後一波 → 成功。(5) 到 `endsAt` → 失敗 `time`。
    單機（`not isServer()`）沒有 `onlineId`（只有專用伺服器發，`VirtualZombieManager.java:207-221`，每隻都是 −1），(1) 的「活著」改成殭屍還在 `getCell():getZombieList()` 裡且 `not isDead()`：生成那一幀就在、`removeFromWorld` 拿掉（`IsoZombie.java:4366`），`OnZombieDead` 時也還在；單機的 `isExistInTheWorld()` 生成那一幀同樣是 false、0.5 秒後才 true。修正前（E2E `quest-hsp-pre-1027a`）每一波在下一個 tick 判清光、0 擊殺，整場「成功」不發積分。被卸載、又在同一秒內被引擎重用成別隻的物件，在 `OnZombieCreate`（`Hordes.onZombieCreate`；引擎只在 `VirtualZombieManager.java:202` 觸發，早於 `spawnAt` 登記新的屍潮殭屍）就從 `live` 拿掉，不會被當成同一隻（專用伺服器也一樣處理）。
- `Hordes.hold(cur, now)`：`holdUntil = now + resumeMin 分`（單機與 `resumeMin` 0 不等：`holdUntil = now`）。停機期間過了的期限從這裡重算：`planned`／`announced` 晚了多少，`startMs`、`announceAt` 一起往後移多少，`expireAt = startMs + waitMin`（`startMs` 本來就在 `holdUntil` 之後的不動）；`waiting` 的 `expireAt = holdUntil + waitMin`；`rest` 的 `nextAt = max(nextAt, holdUntil)`。標 dirty。只管開機時已有的 `cur`：開機時沒有屍潮就不等，之後新排的照自己的預告（自動擲中的開始時間不早於 `now + leadMin`，見 `roll`；管理員「開一場」預告填 0 就馬上開）。
- `Hordes.exits(cur)`：先算 `Hordes.exitMax()`＝`min(RING_MAX 40, floor(lureRadius × lureMult) − SPREAD 8)`（生成散在出口周圍 11 × 11 格，角落離出口 7.07 格，也要聽得到誘餌；晴天、聽力普通或靈敏是 40）；`exitMax < RING_MIN`（30：倍率約 0.78 以下，例如大雨、下雨又起濃霧、沙盒聽覺「差」或隨機）時回 `{}`，那一波在地點生成。否則從 `cur.angle` 起 `Hordes.EXITS`（8）個方向，每個離地點 `RING_MIN`～`exitMax` 格（`ZombRand`）；保留離每位活著的在線玩家都 ≥ `GAP`（25，歐氏）、離至少一位 ≤ `REACH`（43，Chebyshev：最小的客戶端只保證載入 48 格，留 5 格給生成的 11 × 11 散布），而且那一格載入了、可以站（伺服器的 `getCell():getGridSquare` 在沒載入的 cell 回 nil，`IsoCell.java:3190-3192`；`isFree(false)`：有地板、沒有 solid／樹，`IsoGridSquare.java:3394`；不是水 `isWaterSquare()`，生成本來就拒絕水，`VirtualZombieManager.java:254-255`）的點。在 pcall 裡呼叫，出錯記 log、當成沒有出口。
- `Hordes.onZombieDead(z)`（自己的 `OnZombieDead`，Trackers 照樣記一般擊殺）：先 `Hordes.markZombieDead(z)`（下一條的屍體標記）；`live[z]` 存在就拿掉（同一隻的第二次事件因此不算）；不是同一隻（`same`：被重用或 `onlineId` 已是 −1）就到此為止。是同一隻時交給 `Hordes.corpseDied(z, t)`，等它的屍體建好再記（下面「屍潮的屍體」）。接著是這場、`active` 時 `killed + 1`、`totalKilled + 1`、`left − 1`；`getAttackedBy()`（這一輪的最後一擊；重用物件帶來的舊攻擊者已由 `Trackers.onZombieCreate` 清掉，§5.9）是 IsoPlayer 時 `Identity.principal` 的帳號 `kills + 1`、`waveKills + 1`、`waveGot + points[種類]`（沒有就 `points.vanilla`，再沒有 0）、`Stats.add(user, "horde.kills", 1)`。燒死等沒有攻擊者的算清掉、不算任何人的擊殺。
- 屍體標記（`marks.json`，§3.5；計畫 `quest-corpse-highlight-1102`，使用者 2026-11-02「挑選成本最低的方式」）：`Hordes.onDeath` 判定是屍潮中的死亡、拿到帳號後（在「每個帳號只記一次」之前），`Hordes.markDeath(user, c)` 在玩家 modData 寫 `Contract.MARK_KEY`＝新 key，取代這個帳號的舊標記（`state = "body"`、死亡的格子）並送給本人。`OnCharacterDeath`（`Kill` → `onKilled`）比 `die()` → `new IsoDeadBody` 早，屍體深拷貝玩家 modData（`IsoDeadBody.java:386`）；兩者之間可能隔著倒地動畫（`PlayerOnGroundState.java:28-33`），所以還沒找到過屍體的標記等 `Hordes.MARK_WAIT_MS`（30 秒）才算屍體不見。屍變時 `reanimate` 把屍體 modData 拷給新殭屍（`:1989`），那隻殭屍死時 `Hordes.markZombieDead` 看到 key 就改 `zbody`、`oid` 與 `dt` 清掉、位置換成它倒下的格子，它的屍體再拷一次。`Hordes.markTick(now)`（每秒，`corpseTick` 之後）：超過 `MARK_MS` 刪；`body`／`zbody` 且那格載入時，在周圍 1 格找它的屍體（還沒讀到 `oid` 時找帶 key 的；讀到之後只認 ObjectID 與死亡時間，0.9.3 起：ObjectID 會繞回，死亡時間存成 `string.format("%.6f", getDeathTime())` 的字串 `dt`，因為 `marks.json` 的數字只寫 6 位小數；0.9.2 留下有 `oid`、沒有 `dt` 的標記，要 ObjectID 與 key 都對才認，認到時補上 `dt`）：找到就記它的 ObjectID、死亡時間與格子（變了才送）；沒找到但 cell 的殭屍清單有帶 key、還活著的殭屍＝屍變，改 `walker`、`oid` 與 `dt` 清掉（剛被殺、屍體還沒建的殭屍 `isDead()`，不算）；都沒有時，找到過屍體或已過 `MARK_WAIT_MS` 就刪。`walker` 只等 `markZombieDead`。每次改變與刪除都重寫 `marks.json` 並 `Net.toUser(user, "corpseMark", …)`，`hello` 也送一次（`Hordes.markOf`，§6.3）。已知上限：`walker` 的位置是它起身的格子，伺服器到它死時才知道新位置（屍變的玩家殭屍卸載時由 `ReanimatedPlayers` 留著同一個物件，`ReanimatedPlayers.java:33-69`，所以回來後死掉照樣接得上；跨重開會不會保留 modData 沒查）；拖動屍體會先變成殭屍（`reanimateZombieForGrapple`），同樣算 `walker`，放下時那隻殭屍 `die()`（`ZombieOnGroundState.java:85`），觸發 `OnZombieDead`，標記改 `zbody`、接到放下後的屍體。
- 屍潮的屍體（`hordes.corpses`，計畫 `quest-horde-restart-corpses-1101`；0.9.3 起只清伺服器自己認到的屍體）：
  - 認屍：`Hordes.corpseDied(z, t)` 在清屍體開著時把殭屍的物品容器（`z:getInventory()`）對到 `{ h = 屍潮 id, z = 殭屍, onlineId }`，放進記憶體的 `Hordes.dying`，不寫 modData。`OnZombieDead` 在 `DoZombieInventory` 之後觸發（`IsoZombie.java:5383-5387`）；建屍可能在同一個呼叫裡，也可能隔幾秒（倒地後），建屍時把殭屍的容器交給屍體（`IsoDeadBody.java:328`，`setContainer` 把容器的 parent 指到屍體，`IsoObject.java:1919-1922`），再給殭屍一個新容器（`:334`）。`corpseTick` 每 tick 先走 `dying`：容器的 `getParent()` 是 `IsoDeadBody`、而且殭屍的 `isOnKillDone()` 還是 true 就把它所在的格子（`getSquare()`）、`getObjectIDAsLong()`（`o`）、`getDeathTime()`（`t`）記進 `corpses` 並拿掉那筆；屍體不在任何一格或擊殺狀態已清掉就只拿掉。容器還不在屍體上、殭屍卻已不在世界（`same`：伺服器比 online id，單機看 cell 的殭屍清單）時也拿掉、不記：沒建屍就離開世界的，或屍體在下一個 tick 前就被拖起的（拖動把容器交給拖動用的殭屍，`IsoDeadBody.java:1979`）。拖起後在下一個 tick 前就放下的：放下時拖動用的殭屍 `die()`（`ZombieOnGroundState.java:85`），`Hordes.onZombieDead` 看到不是那筆記的殭屍拿著 `dying` 裡的容器，就拿掉那筆。離開世界的死殭屍至少 5 秒後才回引擎的重用池（`VirtualZombieManager.java:138-150`、`:723-737`），池裡直接做成現成屍體的兩條路（`:193-200`、`:229-236`）不觸發 `OnZombieCreate`；重用會清掉擊殺狀態（`:280`；`Kill` 在 `OnZombieDead` 之後才設，`IsoGameCharacter.java:14863-14866`），所以就算伺服器卡住超過 5 秒、池在下一個 tick 前就把它做成屍體，也不記。物件重用不換容器（`IsoZombie.java:4357-4476`），所以 `Hordes.onZombieCreate` 也拿掉它目前容器的那筆：沒建屍就被重用的不再等。已建好屍體的那筆（舊容器）留著：下一個 tick 前物件被重用、又被殺的照樣記下；被重用後還活著的，擊殺狀態已清掉，不記（建屍後的 5 秒隔離內不會發生）。不設牆鐘逾時（單機暫停時遊戲不跑）。單機與伺服器同一條路。
  - 清除：`corpseTick(now)` 每 tick 最多移除 `Hordes.CORPSE_BATCH`（100）具（實測一次清 2,750 具，客戶端那一幀 461 ms，E2E `quest-cperf-main-1101a`）。`Hordes.removeListed(格, e)` 只移除那一格 `getObjectIDAsLong() == e.o` 而且 `getDeathTime() == e.t` 的屍體（ObjectID 只有 16 位元、會繞回，`ObjectIDManager.java:104-125`），一律 `sq:removeCorpse(body, false)`：伺服器上 `bRemote` 為 false 才 `sendToRelative` 送 `RemoveCorpseFromMap` 給附近的客戶端（`IsoGridSquare.java:3010-3032`）；`removeFromWorld`／`removeDeadBody` 不送封包，不能用。屍體上的物品一起清掉（使用者 2026-11-01 選）。
  - 修剪：`corpses` 超過 `max` 時從最舊的看（查格預算和掃描共用，見下）：那一格載入就 `removeListed` 並拿掉那筆（屍體不在也拿掉：拖動過、或撿起後放到別格的）；沒載入就移到 `parked`。`parked` 超過 `max` 筆時丟最舊的（每 tick 檢查，不論這次有沒有修剪）。
  - 掃描：第一筆到了 `at`、地點那一格已載入（附近有玩家）的 `sweeps`，走 `corpses` 與 `parked` 裡同一層、地點周圍 `SWEEP_R`（60）格內、`h` 以前的項目（之後在同一地點開的新一場不清）：那一格載入就 `removeListed` 並拿掉那筆，預算用完的留到下一個 tick。那一格沒載入的項目留著、算 miss：伺服器只保證玩家周圍約 48 格載入（`ServerMap.java:260`，`onlineChunkGridWidth / 2 × 8`，以 64 格的 cell 為單位），掃描範圍是 60 格，玩家站在地點上，邊緣也可能沒載入。已載入的 chunk 只有 z = 0 每格都在（`IsoChunk.java:2404-2406`），別的層只有建了東西的格，所以項目不在 z = 0、那一格是 nil、同一格的 z = 0 在時，就是沒建、不會有屍體，項目直接拿掉（修剪也一樣）。一輪有 miss 時 `Hordes.SWEEP_RETRY_MS`（1 分鐘）後再走一輪，最多 `Hordes.SWEEP_TRIES`（30）輪；沒有 miss 或到上限就拿掉這筆 sweep，沒載入的項目留著（`corpses` 的等修剪，`parked` 的等筆數上限）。地圖邊界 60 格內的地點，界外的格永遠是 nil（`ServerMap.java:630`），帳本不會有那裡的項目。
  - 掃描與修剪合計每 tick 約查 `2 × CORPSE_BATCH` 次格子（`getGridSquare`：地點那一格、不在 z = 0 的項目另查的 z = 0 都算，最後一筆可能多 1 次），用完的留到下一個 tick。這一輪查過、沒載入的項目記在記憶體的 `Hordes.passSeen`，這一輪不再查，所以排在前面的大批沒載入項目不會讓一輪走不完；一輪結束或那筆 sweep 拿掉時清掉。一輪走完、`dying` 裡還有這一場或更早的屍潮殭屍沒建好屍體時，也算 miss，1 分鐘後再走一輪（`afterMin` 0 時最後一具常在結束後才建屍）。
  - `max` 為 0 時清空 `corpses`、`parked`、`sweeps`、`dying`、`passSeen`，什麼都不記、不清。不清的屍體：0.9.3 以前記的項目（缺 `o` 或 `t` 的那筆，Store 載入時丟掉）、拖動過或撿起後放到別格的、`max` 為 0 期間死的、沒建屍就離開世界或被重用的、被擠出 `parked` 的。
- `Hordes.onDeath(c)`（自己的 `OnCharacterDeath`；專用伺服器不觸發 `OnPlayerDeath`）：`instanceof(c, "IsoPlayer")` 而且不是動物（`isAnimal()`，同 `Trackers.onCharacterDeath`）、有 `cur`、已經生成過（`firstSpawnAt`）、`state` 是 `waiting`／`active`／`rest`、死亡位置離地點 ≤ `CLEAR_RANGE`（50，2D）、`Identity.principal` 有值，才記進 `cur.deaths`（`{ u, wave = cur.wave, at }`；同一帳號同一場只記第一次，最多 `Hordes.DEATHS_MAX` 50 筆）。同時放進記憶體裡的合併緩衝 `Hordes.deathQ = { horde, due, users }`：第一筆起 `Hordes.DEATH_MS`（2000）內的死亡合成一則，`Hordes.step` 到期送全服通知 `death`；`finish` 在送結果通知前先送出還在緩衝的。名字照帳號的 `anon`（同 `Boards.page`）：匿名的只算進 `anon` 人數。
- `Hordes.finish(result, why, now)`：先 `cur = nil`（後面哪一步出錯，下一個 tick 也不會再結算、再發一次）。任何結果都發清光的波次：`value = sum(got)`、`pool = min(value, cap)`、`capped = value > cap`；每人 `floor(pool × got ÷ value)`，餘下的一分一分給小數部分大的（同分依帳號名），總和正好 `pool`；> 0 才 `Points.award(…, "horde", "horde:<id>")` 與個人通知 `hordePaid`（`kills`＝`gotKills`，清光的波次裡的擊殺；失敗那一波的 `waveGot`／`waveKills` 不算）。參加者＝擊殺 ≥ 1 的帳號（`kills`，整場），不論結果各 `horde.joined + 1`（取消的場次在生成前，沒有參加者）；只有成功時 `horde.wins + 1`，參加者 2 人以上時擊殺最多的（並列都算）`horde.mvp + 1`，這些帳號就是 `log.mvp`。`active` 時失敗 → 先拿掉 `live` 項目再對還活著的呼叫 `Hordes.clearZombie(z)`（`removeFromWorld` + `removeFromSquare`，唯一的清除函式；清除不算擊殺），清掉的 onlineId 送一次 `hordeClear`（§6.3）。先送出緩衝裡的 `death`，再全服通知結果（成功且有 MVP 時，`win` 之後再送一則 `mvp`），事件記錄 `horde`（`spawned`、`killed` 是整場）、寫進 `log`；生成過的場次（`firstSpawnAt`）排一筆屍體掃描 `Hordes.sweepAdd`（`at = now + afterMin`，同一地點的舊一筆換掉）。最後，成功或失敗而且生成過的場次，對結束當下在線、活著、離地點 ≤ `CLEAR_RANGE` 的玩家各推一份 `hordeResult`（`Hordes.result`，`push = true`；管理員照 `Server.isAdmin`）；其他人自己從屍潮頁查（使用者 2026-10-29 裁定）。
- 單場稱號：清波時逐帳號把有擊殺的波次計入 `held`。只有成功且完成原有結算與推送後才判定：至少兩人 `got > 0` 時，`got` 最高者（封頂前，含並列）得 `horde_top`，不看 MVP 或實發積分；`held` 等於總波數且 `gotKills ≥ 10` 得 `horde_hold`，單人也能取得。舊場次無 `held`，只評首席。以同場帳號合計，離線照發；不另記積分、成就或榜單，重查結算不補發。
- `Hordes.cull()`：伺服器上的沙盒 `SandboxVars.ZombieConfig.ZombiesCountBeforeDelete`（42.21.0 `SandboxOptions.java:2044`，0～5000，0＝關；一位玩家附近超過這個數，引擎刪掉遠處沒有目標的殭屍，被刪的屍潮殭屍算走掉），讀不到是 nil；給 `horde.status`，管理頁在 `maxAlive` 旁顯示。
- 每次狀態改變、擊殺、`left` 改變、結束都 `Sync.dirty(nil, "hordes")`。
- 種類：`Hordes.kinds[id] = { id, nameKey, spawn = fn(x, y, z, n) → ArrayList | Lua 陣列, modId? }`。內建 `vanilla`（`addZombiesInOutfitArea(x−5, y−5, x+5, y+5, z, n, nil, 50)`，再對每隻 `setUseless(false)`：引擎重用殭屍物件時不重設 `useless`（`VirtualZombieManager.java:271-329`），帶著它的殭屍不理聲音也不追人（`IsoZombie.java:1594`、`:2060`），會一直站在出口；E2E `quest-hz-1027l`。42.22 起 `addZombiesInOutfit*` 回傳前自己 `setUseless(false)`，這一步留著給 42.21）與 `runner`（同上，再對每隻 `doSprinter()`；不用 `doZombieSpeed(1)`，它會擲骰），鍵 `IGUI_MQ_Horde_Kind_<id>`。其他 MOD 登記的種類不清，旗標由它們自己設（可能是故意要站著的）。`Hordes.registerKind(spec)`＝facade `registerHordeKind`（§8）。`Hordes.kindList()` → `{ { id, nameKey, builtin } }`，內建依 `Contract.HORDE_KINDS`，其餘依 id。
- `Hordes.stateHordes(acc, user, now)`：Sync provider `hordes`，見 §6.3。
- `Hordes.recent(user, n)`：`log` 裡預告過的最近 n 場（`Hordes.RECENT` 10），新的在前，每場帶這個帳號的擊殺 `mine`、得分 `got` 與參加人數 `joined`；`records` 回覆的 `hordes`（§6.3）。全服共用 `log`，不另存每個帳號的紀錄。
- `Hordes.logged(id)` → `log` 裡預告過的那一場或 nil；`Hordes.result(e, user, admin)` → 給這個人看的結算（形狀見 §6.3 `hordeResult`）：參加者依擊殺多到少、同分照帳號名（同 `Boards` 的排序），最多 `Hordes.RESULT_ROWS`（100）列；自己在 100 名外時，自己那列另外附在最後（帶真正的名次 `r`）。匿名帳號（`anon`）的列與死亡名單沒有 `n`、帶 `anon = true`，`admin` 時多 `a`＝帳號。
- 贊助屍潮（設計稿 `temp/plan-points-sinks-1112`，服主 2026-11-12；設定 `hordes.paid`，預設關）：`Hordes.pledge(acc, user, n, total, now)`（指令 `pledge`）：關閉或沒有地點 `FUND_OFF`；沒有募集而今天（屍潮的當地日）`paidDay >= maxPerDay` → `FUND_DAY`；募集已 `ready` → `FUND_FULL`；`total` 不是這次募集的目標 → `PRICE_CHANGED`；實收 `min(n, 目標 − 已湊)`，少於 `min(minPledge, 剩下的)` → `BAD_ARGS`；`Points.pay(…, "horde")` 不夠 → `NOT_ENOUGH_POINTS`。第一筆建立 `fund`（目標＝當下的 `pts`，`expireAt = now + fundMin`）並全服通知 `fund`；湊滿 → `ready`。`Hordes.tick`：`open` 到期 → 每位贊助者 `Points.unpay(…, "hordeRefund")`（不在線也退；帳號不在就用 `Store.account(user, true)` 建立再退，唯讀存檔建不了時只記 log）＋個人通知 `fundRefund`；`ready` 而且沒有 `cur` → 沒有地點就全退，否則 `plan(cfg, now + leadMin, "fund", { preset, leadMin, waitMin })`（回 nil 也全退），`cur.cap = min(方案的 cap, floor(total × rewardPct ÷ 100))`、`cur.sponsors = fund.by`、`paidDay + 1`，不算進 `perDay`。`ready` 之後就算管理員關掉也照開（積分已收）。`cap` 可以是 0：沒有人得分。誰都能打，獎勵照擊殺分；`soon`／`open` 通知帶 `sponsors = { names, anon }` 與 `capPts`。`fund` 存在 Global ModData，跟著世界存檔；停機期間過期的在開機後第一個 tick 退回。
  - 審查後補的規則（2026-11-12）：`pledge` 先看募集是否已過期（`open` 而且 `now >= expireAt`），過期的先全退，這一筆再照第一筆開新的募集；贊助場在第一隻殭屍出現前結束（`Hordes.finish` 時 `cur.firstSpawnAt == nil`：取消、停止、沒人到場、生不出來）→ `Hordes.refund(cur.sponsors, "ended")` 全額退回、`paidDay` 不減；`horde.sponsored` 在打過的贊助場結束時才加；`state.hordes.paid.cap`＝`min(方案的 cap, floor(pts × rewardPct ÷ 100))`，玩家頁的「這一場最多發」用它。設定套用後 `Sync.catalogChanged` 另外把完整 `state` 推給開著視窗或追蹤面板的人。會扣積分（或用掉免費次數）的指令在 `Server.define` 標 `spend = true`（哪些指令以這個標記為準，這裡不逐一列舉）。帳號有一個花費序號 `acc.spendSeq`（和餘額一起存檔），客戶端只從完整的 `state` 取（`state.spendSeq`；`delta` 與 `records` 也帶一個，只用來標明它們屬於哪一份 state）。這些指令的請求必須帶 `seq`＝玩家確認時畫面上那份 state 的 `spendSeq`：`Server.onClientCommand` 在驗證與 `NOT_READY` 之後比對，不相等回 `STALE`、不執行、不動序號；相等就先把 `acc.spendSeq` 加一再執行，不管結果是成功、拒絕還是丟錯。所以同一個畫面上做出的請求，不論幾筆、到達順序、延遲多久、伺服器有沒有重啟，最多一筆被執行；不靠結果快取（`CACHE_TTL_MS`／`CACHE_PER_ACTOR`）、逾時或封包順序（`ClientCommand` 是 RELIABLE、不是 RELIABLE_ORDERED：42.22.2 `PacketTypes.java:508`）。過了序號檢查的請求（含 `STALE`）回覆之後一律推完整 `state`。欄位驗證的 `BAD_ARGS`、`RATE_LIMITED`、`NOT_READY`、cooldown 丟棄都不動序號（指令自己回的 `BAD_ARGS`，例如 `pledge` 低於最少金額，是在序號加一之後）；`NOT_READY` 不進結果快取。`Points.spend` 只能在這類指令執行中呼叫（`Points.open`），忘了標的新指令第一次用就丟錯。客戶端不重送花費請求，唯一的例外是兌換視窗的「再問一次」（重送同一個封包，見後）：`Client.sendSpend` 一次只讓一筆等回覆（另一筆還在等時不送並跳通知；兌換視窗自己用 `Client.send`），逾時（`NO_REPLY`）後玩家重新按、重新確認；`seq` 在確認框打開時就取（`Draw.askSpend`、`PageDaily.onSwap`），確認框開著時到的 state 不會讓舊畫面的確認被執行。`swap` 另帶 `at`＝那一格任務的 `startMs`，格子裡已經是別的任務（跨日）回 `STALE`。兌換視窗的「再問一次」重送同一個封包（同 `requestId`、同 `seq`）：快取命中時回原結果；沒命中時照下面的規則查。兌換的每一列記下它用掉的序號與那筆請求的 `requestId`（`row.sseq`、`row.rid`；一個序號只會被一筆請求用掉，但同一個畫面上的每筆請求都帶同一個序號，所以要兩個都對上才是「同一筆再問一次」），指令的 `done = Exchange.made`：序號對不上時伺服器先用請求的 `seq` 與 `requestId` 找那筆兌換，找到就回它現在的結果（`ok`、`replay = true`、`state`、`coins`），找不到（那筆請求被拒絕或沒被執行過；或是同一個舊畫面上另送的新請求，例如逾時後關掉視窗重開再送）才回 `STALE`。所以「再問一次」不論隔多久都得到那筆兌換的實際結果，客戶端不從畫面上的紀錄猜；已結束的列只留最近 `X.LOG` 筆，更早的查不到時回 `STALE`。視窗的回覆只給送出它的那一次（關掉重開後舊回覆不動新視窗）。配戴稱號不是花費，走一般的 `Client.send`。
- 難度分級（契約 `temp/plan-group-play-1114/spec.md` A1）：`pledge` 多一個 `tier`（沒帶＝1，加入已開的募集時＝募集那一級）；`tier` 不在 1～#tiers、`total` 不是那一級的 `pts`、或和已開募集的級數不同 → `PRICE_CHANGED`。開新募集時另比 `sig`（審查 r1 A-2）：`Hordes.tierView(cfg, p, t, i)` 算出玩家看到的第 i 級（`state.hordes.paid.tiers[i]`：`name`、`pts`、`hp`、`waves`、`kinds`、`limitMin`、`cap`、`elite`＝2 級以上的最後一級，對話框標「有專屬成就」的那一級，審查 r2 A2-2），`sig`＝這些欄位接起來的 `Util.hash`（十進位字串）；請求的 `sig` 沒帶或不同 → `PRICE_CHANGED`（在 `Points.pay` 之前），所以對話框開著時管理員改了那一級、它的方案或級數（多加一級，原本的最後一級就不再有專屬成就），玩家不會照沒看過的條件開募集。加入已開的募集不比（募集打它自己的複本）。客戶端一律送它顯示的那一級的 `sig`，加入時也送：募集剛好在這一秒過期、這一筆改開新募集時，條件沒變就照開。`fund` 複製那一級、它的方案（`terms`）與 `rewardPct`／`backPct`（見 §3.1；`fund.elite` 取同一個 `tierView` 的值）。`fundTick` 排定時 `Hordes.plan(…, { terms = fund.terms, … })`：`plan` 有 `win.terms` 就照它、沒有才 `presetOf(win.preset)`，所以募集中或排隊時管理員改方案、改比例或刪方案，打的都是贊助者確認過的條件。排定時 `Hordes.toughen(cur, hp)`：`cur.hpMult = hp`（生成血量再乘它，仍以 `HP_MAX` 為上限）、每隻積分 × hp 四捨五入（原本 > 0 的至少 1）、`cur.cap = min(round(方案 cap × hp), floor(total × fund.rewardPct ÷ 100))`、`cur.backPct = fund.backPct`；有 `limitMin` 時取代方案的每波分鐘。`cur` 帶 `tier`、`tierName`、`elite`；elite 清光時每位擊殺 ≥ 1 的人加 `horde.eliteWins`（成就 `horde_elite`）。hp 為 1 時不設 `hpMult`，和 0.7.0 一樣。
- 清光拿回（A2）：贊助場 `success` 結束時 `Hordes.payBack(cur)`：每位贊助者 `floor(出的 × backPct ÷ 100)`（`backPct` 在排定時存進 `cur`，0.7.0 留下的 `cur` 用目前設定），> 0 才 `Points.unpay(…, "hordeBack", "horde:<id>")` 並送個人通知 `fundBack`（不在線也給；帳號不在就建立，同 `Hordes.refund`）。失敗、取消、開場前結束都不給；`finish` 開頭就把 `h.cur` 清掉，中途出錯也不會在下一次 tick 再發一次。
- 全服捐獻（A3，`Donate.lua`，設定 `donate`，預設關）：`Donate.donate(acc, user, n, total, now)`（指令 `donate`，和 `pledge` 一樣標 `spend = true`、帶 `seq`）：關閉或沒有屍潮地點 `DONATE_OFF`；`n < min` → `BAD_ARGS`；`total` 不是 `target` → `PRICE_CHANGED`；`Points.pay(…, "donate")` 不夠 → `NOT_ENOUGH_POINTS`；成功加 `donate.points`（成就 `donate_points`）。沒有排定的場次而 `total >= target` 時 `Donate.fill`：`total − target` 留給下一輪、`last`、`round + 1`、`hordeAt＝Donate.nextAt`（下一個 `day` 星期的 `time`，至少 24 小時後，時區同屍潮）、`next＝Donate.terms(donate)`（這一輪的 `preset`、`hp`、`target`、`leadMin`、`waitMin` 複本，審查 r1 A-5）、全服通知 `donateDone { at }`。`Hordes.tick` 每秒呼叫 `Donate.tick`：照 `next`（沒有複本的：當下設定）：`now >= hordeAt − leadMin`、沒有 `cur`、也沒有湊滿的贊助募集時 `plan(cfg.hordes, max(hordeAt, now + leadMin), "donate", { preset, leadMin, waitMin })`（方案已刪：`presetOf` 用預設）＋`toughen(hp)`，`cap = min(方案 cap × hp, target − 1)`：湊滿後關掉捐獻、改方案或倍數，也發不到比收進的多；`cur.donate` 留著複本。不算 `perDay`、`paidDay`；排定後清 `hordeAt`／`next`，有排在後面的輪次（`later`）就換它上來，否則這時又已湊滿就排下一輪。捐獻場在第一隻殭屍出現前結束（取消、沒人到場、生不出來；`Hordes.finish` 看 `cur.actor == "donate"` 與 `firstSpawnAt == nil`）→ `Donate.unplayed`：沒有排定的場次時 `hordeAt＝nextAt(now)`、`next＝cur.donate`；已排了下一輪時排進 `later`，時間是最後一個排定時刻之後的下一個 `day`／`time`（至少 24 小時後）；全服通知 `donateMoved { at }`（審查 r1 A-4）。出過殭屍的不重排。state part `donate` 的 `hp` 在有排定場次時是那一場複本的倍數。排不成（沒地點、id 檔寫不進）保留 `hordeAt`，`Donate.RETRY_MS`（60 秒）後再試；關掉捐獻不影響已湊滿的那一場。

### 5.11 Contracts（Systems 擁有）

小隊合約（設計稿 `temp/plan-points-play-1112` 第 2 節、修訂稿 `1113`；服主 2026-11-13：押 100～250、達標退回一半、有出力的另拿押金 30% 當賺到的積分、沒達標不退、每人每天 3 個）。資料在 §3.1 `root.contracts` 與 §3.2 `acc.contract`／`contractDay`，設定在 §3.4 `contracts`。

- `Contracts.on(cfg)`：`contracts.enabled` 而且 `isServer()`（專用伺服器或多人主機的伺服器；單人存檔兩者都不是，`Hordes.lua` 也用 `isServer()` 分辨）。單人時 `state.contracts.on = false`：玩家頁與「積分」頁的那一列都不出現，`contractStart`／`contractJoin` 回 `CONTRACT_OFF`（審查 2026-11-14 第 1 輪 B-6）。
- `Contracts.sig(cfg, t)`：樣板顯示給玩家的全部條件串成一個字串（`stake:perMember:limitMin:returnPct:bonusPct:sharePct`），放在 `state.contracts.tpls[i].sig`。確認框打開時連同顯示的數字一起取，`contractStart` 送回來；伺服器用當下設定重算，不同就 `PRICE_CHANGED`（在 `Points.pay` 之前）。管理員在確認框開著時改了比例、目標或時限，玩家不會照沒看過的條件被扣押金（B-3）。`contractJoin` 不帶：招人中的合約在發起時已複製全部條件、之後不變，加入的確認框顯示的就是那份複本（`open[i]` 的欄位）。
- `Contracts.start(acc, user, tpl, pay, sig, now)`（指令 `contractStart`）、`Contracts.join(acc, user, id, pay, now)`（`contractJoin`），兩個都 `spend = true`。檢查順序：`Contracts.on` 為假 → `CONTRACT_OFF`；樣板不在 `Catalog.contracts` 或關閉／合約（先 `Contracts.settle`）不在招人 → `NOT_FOUND`；已在合約裡（自己的招人中合約也先 `settle`）→ `CONTRACT_IN`；今天已用掉 `perDay` 個 → `CONTRACT_DAY`；發起時招人中＋進行中的已有 `maxActive` 個 → `CONTRACT_MAX`；加入時 `size >= maxSize` → `CONTRACT_FULL`；`pay ~= stake`（發起另加 `sig` 不符）→ `PRICE_CHANGED`；`Points.pay(…, "contract", tpl)` 不夠 → `NOT_ENOUGH_POINTS`。發起時押金、目標、時限與三個比例從設定複製進合約，之後改設定不影響它；報表 `contracts["<tpl>:open"] + 1`。加入後人滿 `maxSize` 立刻開始。
- `Contracts.settle(id, now)`：招人時間已過（`now >= openUntil`）的招人中合約照 tick 的規則先處理（人數 ≥ `minSize` 就 `begin`，否則 `disband(c, "small")`），回傳處理後的合約（解散了是 nil）。tick 與 `contractJoin`、`contractLeave`、`contractGo` 共用，所以 tick 還沒跑的那一秒裡，指令看到的也是 tick 會留下的狀態：已開始的 `contractGo` 回 `NOT_FOUND`、`contractLeave` 回 `FORBIDDEN`，已解散的都回 `NOT_FOUND`（B-2）。開機後的停機補時（見 tick）也在這裡先做一次，指令比第一個 tick 早到時不會把停機的時間算進招人時間。
- `Contracts.leave(acc, user, id, now)`（`contractLeave`，不扣積分）：先 `settle`；只有招人中能退（進行中 → `FORBIDDEN`，不在裡面 → `NOT_FOUND`），押金全額 `Points.unpay(…, "contractRefund", tpl)`（失敗寫 log，和解散一樣）；隊長退出＝解散（`Contracts.disband(c, "leader")`），每個人都退回並收到 `contract { ev = "refund", why = "leader" }`。主動退出的人與解散隊伍的隊長本人各算當天一次（`contractDay.n + 1`，B-4：不然發起再退出不算次數，可以一直灌事件檔、佔同時上限）；招人不夠被解散（`small`）不算，被隊長解散的其他隊員也不算。客戶端兩個都先開確認框：隊長的按鈕是「解散隊伍」（`danger`；寫所有人的押金都會退回、會用掉你今天的一次），隊員的「退出並拿回 N 積分」寫押金會退回、會用掉今天的一次（B-5）。`Contracts.go(user, id, now)`（`contractGo`）：先 `settle`；不在招人 → `NOT_FOUND`，只有隊長（`FORBIDDEN`），人數 < `minSize` → `CONTRACT_SMALL`。
- `Contracts.begin(c, now)`：`target = perMember × size`、`endsAt = now + limitMin`，每位隊員 `contractDay.n + 1`（日界線＝`Clock.dayKey`，和每日任務同一個換日），事件 `contract { ev = "start", id, tpl, size, target, startMs }`。
- 進度：`Stats.listen("contracts", Contracts.onStat)`：沒有 `acc.contract` 的人第一行就回（擊殺是最熱的路徑，不讀 `root.contracts`）；`opts.quiet`（匯入）、別的統計、`delta <= 0`、已過 `endsAt` 都不算。屍潮裡的擊殺也算（同一套統計）。進度只標隊員 `contracts`；招人清單變動（發起、加入、退出、開始、結算）標所有人。
- `Contracts.tick(now)`（`OnTickEvenPaused`，每秒最多一次）：開機後第一個 tick（或比它早到的合約指令：`settle`，以及 `Contracts.start` 開頭也先做一次，否則開機後第一個 tick 前發起的新合約也會被往後推，B2-2）把每個合約的 `openUntil`／`endsAt` 往後移 `now − beat`（停機的長度；當機回到舊存檔時 `beat` 也回去，存檔後到當機的時間也不算），之後每個 tick 記 `beat`。招人時間到：和 `settle` 同一個處理，不夠的全額退回（不在線的也退）。進行中時間到：結算（沒達標）。
- `Contracts.finish(c, won, now)`：先 `detach`（從 `list` 拿掉、清掉每個人的 `acc.contract`）再發錢，中途出錯不會再結算一次。達標：每位隊員 `back = floor(stake × returnPct ÷ 100)` 走 `Points.unpay(…, "contractBack", tpl)`；自己的擊殺 ≥ `need = ceil(perMember × sharePct ÷ 100)` 的另得 `bonus = floor(stake × bonusPct ÷ 100)`（`Points.award(…, "contract", "contract:<id>")`＋`Points.note(…, "contractBonus", bonus, tpl)`）與 `contract.wins + 1`。沒達標：不退。每位隊員一則個人通知 `contract`（§6.3），結果記進 `log`（最新 20 筆）、報表 `contracts["<tpl>:won"|"<tpl>:lost"]`、事件 `contract { ev = "won"|"lost", id, tpl, size, target, prog, startMs }`。
- 發錢的帳號（`disband` 的退款、`finish` 達標的退回與獎勵）用 `Store.account(u, true, true)`：帳號不在（例如被管理員清掉）就建立再發，押金不會跟著消失；建出來的帳號不算新玩家（`bare`：不算 `fresh`、沒有新手任務，B2-1）；唯讀存檔時建立不了，寫 log（B-1）。沒達標的不建立帳號。
- 已知限制（B-7）：合約 id 是 `root.contracts.seq`，跟著 Global ModData 存檔；當機回到舊存檔時 `seq` 倒回、之後的合約會重用 id，事件檔不會倒回。所以事件 `contract` 的每一筆都帶 `startMs`（`start`、`won`、`lost`），分析時用 `id`＋`startMs` 分開兩個同號的合約；招人中就解散的合約不寫事件。不改 id 的做法：結算、退款都只看 `root.contracts` 裡的合約本身，重用的 id 不會碰到舊合約。
- 狀態 provider `contracts`：`{ on, perDay, today, returnPct, bonusPct, sharePct, joinMin, minSize, maxSize, tpls = { { id, stake, perMember, limitMin, sig } }（啟用的，固定順序 hunt、melee、long）, open = { { id, tpl, size, leader, openUntil, stake, perMember, limitMin, returnPct, bonusPct, sharePct } }（自己不在的招人中隊伍）, mine = { id, tpl, state, size, lead, openUntil, startMs, endsAt, target, prog, stake, perMember, limitMin, returnPct, bonusPct, sharePct, members = { { me | n | anon, a, k, lead } } } | nil }`（`on` 見 `Contracts.on`）。名字照屍潮結算的規則：自己是 `me`，匿名帳號 `anon = true` 不給名字，管理員另拿 `a`。`Contracts.recent(user)`（`records` 回覆的 `contracts`）：這個人最近 10 個合約，新的在前 `{ at, tpl, size, won, prog, target, back, bonus, mine, need, full, stake }`（`need`＝拿獎勵要自己殺到的數、`full`＝全隊達標且 `mine >= need`，和結算同一個判斷；頁面「你」那欄用。2026-12-12 以前的版本回的紀錄沒有這三欄，客戶端照舊只寫退回與獎勵）。
- 成就 `contract_wins`（分類 `quest`，1／5／15／40／100，第 4 級給稱號）看帳號層統計 `contract.wins`。單人存檔沒有小隊合約，`Catalog.statOn("contract.wins")` 在不是伺服器也不是客戶端時為 false，成就頁不列它，「已解鎖／總數」也不算它（已經解鎖的照樣列，和睡眠成就同一個規則；B2-3）。

## 6. 網路協定

模組名 `MinidoracatQuest`。客戶端 `sendClientCommand(player, "MinidoracatQuest", cmd, args)`，`args.protocol = 1`，mutation 另帶 `requestId`（8～64 字 `[%w_-]`）。

### 6.1 客戶端 → 伺服器

| cmd | kind | 欄位 | 伺服器回應 |
|---|---|---|---|
| `hello` | query | — | `catalog`、`state`、`titles { full, map, colors }`、`corpseMark { mark }`；其他人收到 `titles { u, t, c, cu }`；稱號顏色剩一天以內時個人通知 `colorSoon` |
| `watch` | query | `on: bool` | 開著視窗才收 `delta` |
| `track` | query | `on: bool` | 追蹤面板開著：視窗關著也收追蹤中的進度；`on = true` 時下一輪推送補一份完整 `state` |
| `pin` | mutation | `id: text`、`on: bool` | `result`＋`state`；`BAD_ARGS`（不能追蹤的項目）、`TOO_MANY_PINS` |
| `seen` | mutation | — | `result`；`unseen` 歸零 |
| `swap` | mutation | `slot: int`（1～3）、`pay: int?`（付費時客戶端顯示的價格）、`at: int?`（那一格任務的 `startMs`）、`seq: int` | `result`＋`state`；付費時另有 `PRICE_CHANGED`、`NOT_ENOUGH_POINTS` |
| `buyShield` | mutation | `pay: int`、`seq: int` | `result`＋`state`（§5.8） |
| `buyTitle` | mutation | `id: str`、`pay: int`、`seq: int` | `result`＋`state`（§5.8） |
| `pledge` | mutation | `n: int`、`total: int`（客戶端顯示的目標）、`tier: int?`（難度，1 起；沒帶＝1 或已開募集的那一級）、`sig: str?`（對話框顯示的那一級的 `state.hordes.paid.tiers[i].sig`；開新募集時必須等於伺服器重算的）、`seq: int` | `result { n = 實收 }`＋`state`（§5.10） |
| `contractStart` | mutation | `tpl: str`、`pay: int`（客戶端顯示的押金）、`sig: str`（確認框顯示的那個樣板的 `sig`）、`seq: int` | `result { id }`＋`state`（§5.11） |
| `contractJoin` | mutation | `id: int`、`pay: int`、`seq: int` | `result`＋`state`（§5.11） |
| `contractLeave` | mutation | `id: int` | `result`＋`state`；招人中才能退，隊長退出＝解散；算當天一次（§5.11） |
| `contractGo` | mutation | `id: int` | `result`＋`state`；只有隊長、人數夠才開始（§5.11） |
| `titleColor` | mutation | `c: str`（`""`＝改回金色）、`pay: int`（改回金色時 0）、`seq: int` | `result`＋`state`；所有人收到 `titles { u, t, c, cu }`（§5.8） |
| `donate` | mutation | `n: int`、`total: int`（客戶端顯示的目標）、`seq: int` | `result { n }`＋`state`；`DONATE_OFF`、`BAD_ARGS`、`PRICE_CHANGED`、`NOT_ENOUGH_POINTS`（§5.10） |
| `prefs` | mutation | `themes: str`（逗號分隔，最多 3 個） | `result`＋`state` |
| `title` | mutation | `id: str?`（空＝不用） | `result`＋`state`；所有人收到 `titles { u, t }` |
| `anon` | mutation | `on: bool` | `result`＋`state` |
| `board` | query | `board: str`、`period: str` | `board` |
| `records` | query | — | `records` |
| `hordeResult` | query | `id: int` | `hordeResult`；`log` 裡沒有這一場（只留最近 20 場，或預告前就取消）回 `NOT_FOUND` |
| `exchange` | mutation | `amount: int`、`seq: int` | `result`（含 `state`＝`paid`／`queued`／`refunded`、`coins`）＋`state` |
| `admin` | 依 op | `op: str`＋該 op 的欄位 | `admin` |

`seq`（花費序號，`Server.define` 標 `spend = true` 的指令必填）：客戶端確認當下那份完整 state 的 `spendSeq`；規則在 §5.10「會扣積分…的指令」。`delta` 與 `records` 回覆各帶一個 `spendSeq`，說明它們屬於哪一份 state：`spendSeq` 和目前 state 不同的 `delta` 整份丟棄（較舊的是花費前的畫面；較新的代表它的 state 還在路上，而那份 state 是在這個 delta 之前建的，所以這個 delta 的變動要到下一次帶同一部分的 delta（delta 只帶這次有變的部分：`day`／`week`／`goal`／`points`／`trk`／`pins`／`hordes`／`contracts`）或下一份完整 state 才會出現在畫面上：只影響顯示，要封包亂序才會發生），`records` 只是不把 `points` 放進 state；兩者都絕不更新 `state.spendSeq`。完整 `state` 的 `spendSeq` 比目前的小時整份忽略（封包不保序，舊的不能蓋掉新的；序號在一次連線裡只會變大，重新連線會清掉 state）。

`contractLeave`、`contractGo` 不扣積分，不帶 `seq`。

錯誤碼（`Contract.CODE`，客戶端用 `IGUI_MQ_Code_<CODE>`）：`OK`、`PROTOCOL_MISMATCH`、`BAD_ARGS`、`IDENTITY_UNVERIFIED`、`NOT_READY`、`FORBIDDEN`、`RATE_LIMITED`、`NO_SWAPS`、`BAD_SLOT`、`BAD_THEME`、`TOO_MANY_PREFS`、`TOO_MANY_PINS`、`TITLE_LOCKED`、`EXCHANGE_OFF`、`EXCHANGE_MIN`、`EXCHANGE_DAY_LIMIT`、`NOT_ENOUGH_POINTS`、`ECONOMY_MISSING`、`BAD_BOARD`、`BAD_CONFIG`、`BAD_SEASON_LENGTH`、`TOO_SOON`、`NOT_FOUND`、`FILE_ERROR`、`INTERNAL`、`HORDE_BUSY`、`NO_SPOTS`、`CONFIG_CHANGED`、`PRICE_CHANGED`、`SHOP_OFF`、`SHIELD_HELD`、`SHIELD_WEEK`、`TITLE_OWNED`、`FUND_OFF`、`FUND_DAY`、`FUND_FULL`、`STALE`（花費請求的 `seq` 不是帳號現在的 `spendSeq`，或 `swap` 的 `at` 對不上：沒有執行）。

小隊合約另有：`CONTRACT_OFF`（關閉）、`CONTRACT_IN`（已在一個合約裡）、`CONTRACT_DAY`（今天的次數用完）、`CONTRACT_MAX`（同時的合約已滿）、`CONTRACT_FULL`（隊伍人滿）、`CONTRACT_SMALL`（人數不夠，不能開始）。

### 6.2 管理 op（`admin = true`，mutation 都寫稽核與事件記錄）

| op | 欄位 | 回應 data |
|---|---|---|
| `cfg.get` | — | `overrides`、`rev`、`history`（id、時間、操作者、摘要）、`file`（`config.json` 的同步狀態，同 `status.json`）、`dir`（相對於 §3.5 的 root，變更紀錄頁補上位置） |
| `cfg.preview` | `changes: json`、`rev: int?` | `rows = { { path, before, after } }`、`ok`；`rev` 不是目前的 `config.rev` 時 `CONFIG_CHANGED`（附目前的 `rev`） |
| `cfg.apply` | `changes: json`、`summary: text`、`rev: int?` | `historyId`、`rev`；`rev` 不是目前的 `config.rev` 時 `CONFIG_CHANGED`（附目前的 `rev`），什麼都不寫 |
| `cfg.undo` | `historyId: int`、`rev: int?` | `historyId`、`rev`；`rev` 不是目前的 `config.rev` 時 `CONFIG_CHANGED`（附目前的 `rev`），什麼都不寫 |
| `diff.preview` | `preset: str`、`mult: num?` | `changes`、`rows`、`estimate` |
| `season.preview` | `days: int` | `endMs`、`nextStartMs` |
| `season.apply` | `days: int` | `endMs` |
| `season.review` | — | `state`、`frozenAt`、`rows = { { rank, user, pts, anomalies, excluded, reason, boards? } }`、`firsts?`（只當其他榜第 1 名的人，同樣的欄位但沒有 `rank`；舊版凍結的那一季沒有 `pts`、`anomalies`）。`boards`＝這個人第 1 名的榜 id |
| `season.exclude` | `user: str`、`on: bool`、`reason: text?` | — |
| `season.confirm` | — | — |
| `event.add` | `name: text`、`theme: str`、`mult: num`、`startMs: num`、`endMs: num` | `id` |
| `event.remove` | `id: int` | — |
| `ex.status` | — | `enabled`、`rate`、`perDay`、`todayCoins`、`estimate`（今天以前 7 個日曆天的平均，沒兌換的日子算 0；這 7 天都沒有兌換時用今天的量；乘上未來 24 小時最高的活動倍率）、`ecAvailable`、`ecOutdated`（需更新經濟系統時為 true，暫停兌換時不顯示額度警告）、`ecCap`（拿不到為 nil） |
| `anom.list` | `days: int` | `rows = { { at, user, stat, n, ceil } }` |
| `acct.view` | `user: str` | 帳號摘要（三個積分、成就數、異常數、隱藏狀態） |
| `achv.revoke` | `user: str`、`achId: str`、`tier: int`、`reason: text` | — |
| `board.hide` | `user: str`、`on: bool`、`reason: text?` | — |
| `balance.report` | — | `rows = { { tid, given, done, swaps, rate, medianMin, suggest } }`（`rate` 不算換掉的，分母 0 時 nil）、`minGiven` |
| `report.get` | `days: int`（7 或 30） | §6.5 |
| `report.export` | — | `path`（相對於 §3.5 的 root）；全文讀回不符或寫入失敗回 `FILE_ERROR` |
| `towns.here` | — | 管理員目前座標與所在城鎮（加自訂城鎮用） |
| `horde.status` | — | `cur`（完整的 `cur`，含 `planned`、`preset`、`waves`、`weights`、`hp`、`mix`、`queue`、`kills`、`got`）、`roll = { n（今天，當地日）, max, nextAt, enabled }`、`log`（最近 10 筆，新的在前）、`kinds = { { id, nameKey, builtin } }`、`cull`（`Hordes.cull()`，讀不到為 nil） |
| `horde.now` | `lead: int?`（分，0～120，`Contract.LIMIT.MAX_LEAD`）、`wait: int?`（分，1～240）、`preset: str?`（方案 id） | `id`；已有一場 `HORDE_BUSY`、沒有地點 `NO_SPOTS`、`lead`／`wait` 超出範圍或 `preset` 不在套用中的設定 `BAD_ARGS`。開始時間＝現在＋`lead` 分：0 時立刻通知 `open`，大於 0 時立刻預告 `soon`；每一波等人 `wait` 分；用 `preset` 的方案。省略時 `lead` 0、`wait` 60、`preset` `"default"`。不算進 `perDay`；歷史 `horde.now <id> <name>`（不能復原） |
| `horde.stop` | `id: int` | —；不是目前那場 `NOT_FOUND`。`planned`／`announced` → 取消（預告過才通知 `cancel`）；`waiting`／`rest` → 失敗 `admin`；`active` → 失敗 `admin` 並清掉剩下的；清光的波次照發；歷史 `horde.stop <id> <name>`（不能復原） |

自訂成就、自訂城鎮、任務池、每週任務、共同目標、連續獎勵、兌換設定、廣播設定、稱號顯示（`titles.head`、`titles.chat`），都是 `cfg.preview`／`cfg.apply` 的路徑。

`cfg.preview`／`cfg.apply`／`cfg.undo` 的 `rev` 是這些變更（或變更紀錄清單）是在哪一版設定上看到的；不帶就不檢查（腳本、harness）。管理面板一律帶（2026-10-28：面板開著時 `config.json` 換了屍潮地點，面板還列著舊地點，在上面移除一個地點會把整份舊清單寫回去）：

- 草稿的變更帶草稿的起點 `P.baseRev`：草稿是空的時候，它跟著面板顯示的版本，第一筆修改就把它定下來。地點、時段、波次這類整份取代的清單，是照當時顯示的設定複製的。
- 面板拿到新設定（`cfg.get` 或推送）時，草稿每條路徑的值新舊都一樣，起點就跟著前進：別處改的是別的設定，或自己的套用、復原沒碰到草稿。有一條變了，起點留在舊版，套用時被拒。確認畫面也一樣：裡面每條變更的路徑都沒變，它的版本（套用時送出的 `rev`）就跟著前進。
- 被拒時，起點還在舊版的草稿整份清掉，底部列說清掉幾項（`IGUI_MQ_Admin_DraftDropped`）；已經跟上的留著，底部列說再試一次（`IGUI_MQ_Code_CONFIG_CHANGED`）。面板重新載入；重新載入失敗時，原因接在後面。
- 不是草稿來的變更（建議值、`diff.preview` 的難度）帶面板顯示的版本 `P.rev`。「變更紀錄」的復原帶清單載入時的版本 `P.historyRev`：推送只換設定，不換清單。
- 每次設定寫入都會廣播 `catalog`（整份覆寫與 `rev`），開著的面板收到就換上，確認畫面開著時也一樣。欄位裡打到一半的有效值先收進草稿；有無效值時先不換。客戶端留著最新一次推送（`Client.catalog`），面板在打開、切分頁、按套用、每次 `cfg.get` 回覆之後補上（回覆的變更紀錄照收，`P.historyRev` 是回覆的版本）。會改草稿的按鈕不補：它們照畫面上的列號改清單，補上會讓列號對到新清單的另一列。
- 推送進來時畫面會重排，所以先存在草稿以外的東西另外處理：移除地點要先確認，確定時照對話框打開時那個地點的內容找，不照列號；成就分級編輯器有自己的暫存，儲存時那項成就已經和打開時不同，就擋下並用新的內容重開。
- 數字欄位最多顯示 4 位小數；文字沒動過的欄位收進草稿時用真正的值，不用顯示的文字。
- 每次打開也重新 `cfg.get`（變更紀錄、`config.json` 狀態），但距離上一次 `cfg.get` 不到冷卻的兩倍（`COOLDOWN_MS` × 2）時不送：伺服器在冷卻內收到的請求直接丟掉、不回覆，面板會等 10 秒才逾時。已經顯示設定時重新載入失敗，底部列說明。

### 6.3 伺服器 → 客戶端

- `result`：`{ ok, code, command, requestId, … }`。
- `catalog`：`{ rev, overrides = { achievements = {…}, daily = {…}, weekly = {…}, streak = {…}, rewards = {…}, exchange = {…} }, custom = { … }, packs = { … }, towns = { … } }`。客戶端拿 shared Catalog 的預設合併。
- `state`：

```lua
{ v = 1, user, admin, now, dayKey, resetAt, weekKey, weekResetAt,
  points = { season, total, balance },
  day = { quests = { … 4 個 Quest＋ptsNow }, swaps, paid, done, sharedDone },   -- ptsNow：進行中＝基礎分 × 現在的活動倍率；完成＝got（客戶端沒有這欄就顯示 pts）；paid：今天付費換了幾次
  week = { quests = { … 3 個，同上 }, goalPart },
  goal = { stat, target, progress, minContrib, pts, endsAt, reached } | nil,
  streak = { days, graceUsed, shield（手上的保護 0／1）, shieldLeft（這週還能買幾次）, week = { 7 個 "done" | "grace" | "shield" | "miss" | "" }, today = 1..7（週一＝1，`Clock.weekday`；客戶端金圈標示）, next = { days, pts } | nil },
  newbie = { steps = { … 5 個 bool }, pts } | nil,
  achv = { [achId] = tier }, titles = { titleId… }, titleAt = { [titleId] = ms } | nil, titleSrc = { [titleId] = src } | nil, title, prefs = { … }, anon,
  achvOff = { [achId] = n } | nil,              -- §3.2；成就卡片顯示「records 的值－n」，追蹤面板用 `trk` 自己帶的 `off`。舊伺服器沒有這兩欄，照原值顯示。`achv` 或 `achvOff` 和上一份 state 不同、或換了角色，手上（和還在路上）的 records 就算過期；換到一定要新資料的頁、按重新整理、屍潮或合約剛結束也一樣（`requestRecords(true)`）。離上次詢問和上次回覆（含失敗的、太舊而不用的）都至少 1 秒才再問（伺服器冷卻 `COOLDOWN_MS` 內的查詢會被丟掉）；逾時後已經再問、前一筆的回覆卻先到時先顯示那一份，仍等後一筆，它回覆或逾時後再多問一次（它可能撞上冷卻而沒有回覆）；還要再問時逾時不顯示錯誤，再問的那筆也沒回覆才顯示。以上由 `Client.requestRecords` 統一擋，還不能問時記著，視窗開著由 `Client.onTick` 補問；關著時下次開頁再問
  season = { no, startMs, endsAt, state },
  exchange = { available, enabled, rate, perDay, used, min, queued, hist },   -- hist：排隊中的（新的在前，at＝申請時間）接著 ex.log，合計最多 10 筆；兌換頁的「兌換紀錄」
  events = { { name, theme, mult, endsAt } },
  hordes = { on, cur = HordeView | nil, last = HordeLast | nil,   -- §5.10；on：玩家「屍潮任務」頁要不要列出（贊助或捐獻開著而且有地點、或有募集時也是 true）
             paid = { on, tiers = { { name, pts, hp, waves, kinds = { { id, nameKey } }, limitMin, cap, elite, sig } }, minPledge, rewardPct, backPct, leadMin, left },
                                                -- 贊助屍潮：on＝開著而且有地點；每級的 cap＝照目前設定一場最多發幾分；elite＝2 級以上的最後一級；sig＝前面欄位的雜湊（§5.10，開新募集時送回）；left＝今天還能開幾場；只有一級時客戶端畫面和 0.7.0 一樣
             fund = { total, pts, n, mine, expireAt, state, tier, name, hp, backPct } | nil },    -- 募集：n＝贊助人數，mine＝我出的；別人各出多少不送；backPct＝這次募集開始時複製的回饋率（結算用它，服主之後改設定不影響）。HordeView 另有 paid、sponsorN、capPts、tier、tierName、hp
  donate = { on, total, target, min, mine, n, hordeAt, hp, last = { round, n, at } | nil },   -- 全服捐獻（Donate.lua，§5.10）；不是 delta 的欄位，變動時開著視窗的人收完整 state
  spent = { { at, what, n, ref } … ≤ 10 },      -- §3.2；「積分」頁的積分紀錄
  titleColor = { c, untilMs, told } | nil,      -- 租用的稱號顏色（§5.8）；過了 untilMs 客戶端當作沒有
  contracts = { on, perDay, today, returnPct, bonusPct, sharePct, joinMin, minSize, maxSize, tpls, open, mine },   -- 小隊合約（§5.11 provider）
  spendSeq,                                     -- 花費請求要帶的序號（§5.10 會扣積分的指令）；delta 與 records 也帶，但只標明屬於哪一份 state，客戶端不拿來更新這一欄
  unseen,
  pins = { … }, trk = { [achId] = { t, v, off } } }     -- 追蹤面板（§5.6）
```

- `delta`：`{ day = { [i] = { prog, state, ptsNow } }, week = { [i] = { prog, state, ptsNow } }, goal = { progress, reached }, points = { … }, unseen, trk = { … }, pins = { … }, hordes = { on, cur, last }, contracts = { … 同 state }, spendSeq }`（`spendSeq`＝它屬於哪一份 state，見 §6.1），只帶有變的欄位（`ptsNow` 只在完成時帶 `got`；活動開始或結束時 `Quests.watchEvents` 讓開著視窗的人收到完整 `state`）。只開追蹤面板的人不收 `goal`、`points`；`hordes`、`contracts` 兩種人都收（合約進度只標隊員）。
- `hordes.on`：自動屍潮開著（`hordes.enabled`）、`log` 有紀錄或目前有一場（不含 `planned`）時為 true；套用設定不推 `hordes`，管理員剛打開自動屍潮時，玩家下次開視窗（`watch` 送完整 `state`）或下一次屍潮推送才看到分頁。`HordeView`（`planned` 時不給玩家）：`{ id, name, town, x, y, z, state, kinds = { { id, nameKey } }, announceAt, startMs, expireAt, endsAt, nextAt, wave, waves（波數）, size（這一波隻數，開波前 0）, left, killed（這一波）, limitMin, mine（我的擊殺）, got（我在清光的波次的擊殺價值，未套上限）, joined（到現在擊殺 ≥ 1 的人數，＝結算的參加人數）, holdUntil（開服後這個時刻前不開波）, resume（開服時打到一半的那一波，`left` 是剩下的隻數） }`。`HordeLast`：最新一筆 `log`，結束後 10 分鐘內（`Hordes.LAST_MS`；預告前就取消的不給）：`{ id, name, town, state, why, endedAt, waves, cleared, spawned, killed, pool, capped, mine, got（我拿到的積分，沒拿到為 nil） }`。
- `titles`：`{ full = true, map = { [user] = titleId }, colors = { [user] = { c, cu } } }`（登入時，在線玩家；`colors` 只有還沒到期的，沒有時整欄不在）或 `{ u, t, c, cu }`（一人換了稱號或顏色或剛登入；`t` 為 nil 表示不戴，`c` 為 nil 表示金色）。客戶端照伺服器時鐘（`Client.serverNow`）在 `cu` 換回金色。
- `corpseMark`：`{ mark = { u, key, at, t, state, x, y, z, oid, dt } }`（`marks.json` 的那一筆，§3.5）或 `{ mark = false }`（沒有或剛刪掉；不能送空表：`sendServerCommand` 把空表當成沒有參數，客戶端 `OnServerCommand` 拿到 nil，`GameServer.java:3501`、`GameClient.java:1059-1071`），只送給死者本人（`Net.toUser`）：標記改變、刪除與 `hello` 時。不走 `Sync`：`hordes` 部分只送給開著視窗或追蹤面板的人。
- `toast`：`{ kind = "achv", id, tier, pts }`、`{ kind = "achvMany", ids = { … 最多 3 }, n }`、`{ kind = "quest", tid, target, pts }`、`{ kind = "week", tid, target, pts }`（帶 `target`：視窗關著時客戶端的任務清單是登入時的快照，跨日後查不到新任務）、`{ kind = "goal", stat, pts }`、`{ kind = "streak", days, pts }`、`{ kind = "newbie", pts }`、`{ kind = "exchange", state, coins }`、`{ kind = "season", no, rank, pts }`、`{ kind = "broadcast", who, a, id, tier, titleId }`（`who` 為匿名時是 nil；`a` 是匿名者的帳號，只在送給管理員的那份，客戶端顯示「名字（匿名）」）。
- 屍潮通知：全服 `{ kind = "horde", ev, id, name, town, … }`，`ev`：`soon`（`startMs`、`kinds = { { id, nameKey } }`、`waves`，不帶隻數）、`open`（同 `soon`；預告 0 分或手動開始）、`spawn`（每一波：`wave`、`waves`、`size`、`endsAt`、`limitMin`）、`resume`（開服時打到一半的那一波接著打，`left > 0` 才送：`wave`、`waves`、`left`＝剩下的隻數、`endsAt`、`limitMin`）、`rest`（一波清光、還有下一波：`wave`＝清光的那一波、`waves`、`nextAt`）、`death`（屍潮中有人死，2 秒內的合成一則：`names`＝不匿名的帳號、`anon`＝匿名人數、`wave`、`waves`）、`win`（`waves`、`spawned`、`killed`、`pool`、`capped`、`n`＝參加人數）、`mvp`（成功且有 MVP 時接在 `win` 後：`names`、`anon`、`kills`＝最高擊殺）、`fail`（`why`、`wave`＝失敗的那一波、`waves`、`cleared`、`pool`＝清光的波次發出的、`capped`）、`cancel`（只在預告過的場次）。個人 `{ kind = "horde", ev = "remind", id, name, town, startMs }`（開始前 2 分，地點 30 格內的人）與 `{ kind = "hordePaid", id, name, town, pts, kills, capped }`（`kills`＝清光的波次裡的擊殺 `gotKills`，就是這筆積分算的那些；失敗那一波的擊殺只在 `log.kills`）。客戶端把 `startMs` 寫成「N 分鐘後」（至少 1），不寫時刻：玩家會當成遊戲內時間。
- 單場稱號首次取得時，每個稱號各加 1 未讀、同步帳號狀態，個人 `toast` 為 `{ kind = "hordeTitle", id, title }`（場次 id、稱號 id）。不廣播，離線不補通知。
- 贊助屍潮的通知（§5.10）：全服 `{ kind = "horde", ev = "fund", total, pts, expireAt }`（第一筆贊助建立募集時；一人出滿也送）；贊助場的 `soon`／`open` 多帶 `sponsors = { names = { 不匿名的帳號 }, anon = 匿名人數 }` 與 `capPts`（這一場的積分上限）；個人 `{ kind = "fundRefund", pts, why }`（`why`：`expired` 到期沒湊滿、`spots`／`file` 湊滿了但開不成、`ended` 贊助場在殭屍出現前結束；只送給在線的人，不在線的在「積分紀錄」看到退回那一筆）。
- 小隊合約的個人通知（§5.11）：`{ kind = "contract", ev = "won", tpl, size, target, mins（花了幾分鐘）, back, bonus, mine（自己的擊殺）, need, full（有出力） }`、`{ kind = "contract", ev = "lost", tpl, prog, target, stake }`、`{ kind = "contract", ev = "refund", tpl, pts, why = "small" | "leader" }`；只送給在線的人，不在線的在「小隊合約」頁的最近合約與「積分紀錄」看到。稱號顏色：`{ kind = "colorSoon", c, untilMs }`（`hello` 時剩一天以內，每次租用一次）。
- 難度與捐獻的通知（§5.10）：全服 `fund` 多帶 `name`、`tier`（那一級）與 `tiers`（目前幾級；客戶端 2 級以上時在內文第一行寫 `IGUI_MQ_UI_FundTier`，1 級時和 0.7.0 一樣不寫）；個人 `{ kind = "fundBack", pts, mine }`（清光拿回多少、當初出多少）；全服 `{ kind = "donateDone", at }`（湊滿，那一場的開始時刻）；全服 `{ kind = "donateMoved", at }`（捐獻場沒打成，改到哪個時刻）。
- `hordeClear`：`{ ids = { onlineId … } }`，每場一次：失敗時還在場上而被伺服器清掉（`Hordes.clearZombie`）的屍潮殭屍，送給位置在這些殭屍外框 120 格內的玩家（客戶端只拿得到 96 格內的殭屍，42.21.0 `GameServer.java:2808-2809`、`UdpConnection.java:224-226`；onlineId 是會繞回的 short 計數，`IsoObjectID.java:48-54`，遠方客戶端可能有別隻同 id 的殭屍）。伺服器的 `removeFromWorld` 不送引擎的刪除封包，客戶端照引擎 `ZombieDeleteOnClient` 的做法（`ZombieDeleteOnClientPacket.java:44-47`）自己移除這些 id 的殭屍（自己擁有的也移除）；不送的話客戶端要等遠端殭屍逾時（`IsoZombie.java:3294-3295`）才清掉，200 隻圍著玩家時 15～91 秒。只在專用伺服器送：單機只有一個世界，`clearZombie` 已經移除；而且單機每隻殭屍的 id 都是 −1，送了客戶端會把 cell 裡每一隻殭屍都刪掉。
- `board`：`{ board, period, status = "ok", season = { no, endsAt }, rows = { { r, n, a, v, t, d } … ≤ 50 }, me = { r, v, d } | nil, count }`。`n` 是名字（匿名時 nil，客戶端顯示「匿名倖存者」），`a` 是匿名那一列的帳號（只送給管理員，客戶端顯示「名字（匿名）」），`t` 稱號 id（匿名那一列只送給管理員：同一個稱號在頭上與聊天認得出是誰），`d` 名次變化（正＝上升，nil＝新上榜）。
- `records`：`{ rows = { { stat, season, life, total } … }, points = { season, total, balance }, spendSeq, requestId（查詢帶的；客戶端丟掉比手上那份更早問的回覆，舊伺服器沒有就照收）, hordes = { { id, name, town, state, why, endedAt, waves, cleared, spawned, killed, mine, got, joined } … ≤ 10 }, contracts = { { at, tpl, size, won, prog, target, back, bonus, mine, need, full, stake } … ≤ 10 } }`（`hordes`：`Hordes.recent`；`contracts`：`Contracts.recent`，都是新的在前）。客戶端不列沒有定義的統計（pack 移除後留下的 id）。
- `hordeResult`（`Hordes.result`）：`{ id, name, town, state, why, spawnAt, endedAt, waves, cleared, spawned, killed, pool, capped, joined, me, rows = { { r, n, anon, a, k, p, mvp, dead } … }, deaths = { { n, anon, a, wave } … }, push }`。`rows` 依擊殺排（`r` 名次、`k` 擊殺、`p` 拿到的積分、`mvp`／`dead` 只在是的時候帶 true），最多 100 列，自己在 100 名外時多附自己那一列；`me`＝自己在 `rows` 的第幾列（沒有擊殺是 nil）。匿名的列與死亡沒有 `n`、帶 `anon = true`，`a`（帳號）只在送給管理員的那份。`push = true` 只在結束時推給在場的人那份（§5.10 `finish`），查詢回的不帶。
- `admin`：`{ op, ok, code, … }`。

### 6.4 單機

- `Net.send` 在 SP 直呼 `MinidoracatQuest.Client.receive(cmd, payload)`；客戶端的 `OnServerCommand` 處理函式也呼叫同一個 `receive`。
- 客戶端第一次送 `hello` 要等到 `OnGameStart` 之後的第一個 `OnTick`。

### 6.5 報表（`report.get`／`report.export`）

- 帳號快照：`report.get`／`report.export` 遇到沒有快照或快照超過 5 分鐘時，開始一輪走訪（`Report.start`），`OnTickEvenPaused` 每 tick 走一張分表，16 tick 後一次回覆所有等待中的請求（`Server.LATER`）；5 分鐘內的請求直接用快照。快照同時算 7 天與 30 天兩個窗：窗內有活動的帳號是 `seenMs` 在窗內或 `seenDay` ≥ 窗的第一天。
- `report.get` 回覆：

```lua
{ days, at,                                   -- at：快照時間
  rows = { { day, active, fresh, dGiven, dDone, dPlayers, wGiven, wDone, swaps, pts, coins, tiers, spent } },  -- days 列，舊的在前，最後一列是今天；swaps、pts 是當天合計
  sum = { fresh, dGiven, dDone, dPlayers, wGiven, wDone, coins, tiers, swaps, pts,
          swapsBy = { tid = n }, ptsBy = { kind = n },
          spent, spentBy = { what = n },      -- 用積分買東西花掉的（§5.5 `Points.pay`；what：swap／shield／title／horde／contract／color／donate，退回與清光拿回從它的用途扣：贊助 horde、合約 contract）
          contractsBy = { ["<tpl>:open"|"<tpl>:won"|"<tpl>:lost"] = n },   -- 小隊合約每種的發起、達成、沒達成；管理面板報表列成功率＝won ÷ (won + lost)
          dRate,                              -- dDone ÷ (dGiven − swaps)，分母 0 時 nil
          wRate },                            -- 只算已結束的週（7 天窗 1 週、30 天窗 3 週）的 wDone ÷ wGiven
  snap = { active, none, tierSum, streak7, exPlayers,   -- 窗內有活動的人數、其中沒有任何成就的、已解鎖級數合計、連續 ≥ 7 天、窗內兌換過的人
           unspent, holders, top10 },         -- 全部帳號：餘額合計、餘額 > 0 的人數、前 10 %（無條件進位）持有的比例
  achv = { { id, hidden, c = { n1, n2, … } } } }        -- 每個有效成就；c[k]＝窗內到第 k 級以上的人數；最高級人數多的在前
```

- `report.export` 在 §3.5 的私有目錄寫 `report-YYYY-MM-DD.json`（一天一個檔，同一天再匯出就覆寫），只有總數，沒有玩家名稱或帳號：

```lua
{ at, day, days = 30,
  daily = { { day, active, fresh, dGiven, dDone, dPlayers, wGiven, wDone, coins, tiers, swaps = { tid = n }, pts = { kind = n }, spent = { what = n } } },
  sum = { … 同 report.get },
  players = { active7, active30, noAchv, tierSum, streak7, exchanged },
  achv = { [achId] = { n1, n2, … } },
  points = { unspent, holders, top10share },
  quests = { [tid] = { given, done, swaps, rate } } }   -- Balance.report 的窗（每日 7 天、每週上一個已結束的週）
```

## 7. 客戶端

- 接 UI 框架：`require "MinidoracatUI/V1"`，`MIN_REV = 22`，逐項探 `CAPABILITIES`（`window`、`controls`、`navList`、`scrollPanel`、`table`、`virtualList`、`tileGrid`、`toast`、`dock`、`dialog`、`dropdown`、`textWrap`）。缺框架或版本不足時只用 `HaloTextHelper` 顯示通知、視窗不開，不 error。
- Dock：`{ id = "quest", order = 70, icon = "media/ui/MinidoracatQuest/dock_trophy.png", iconKey = …, bind = "MinidoracatQuest_Toggle", getBadge = unseen }`。
- 更新概要（UI 框架 rev 24 `WhatsNew`）：`Entry.lua` 檔案載入時探測 `API_MAJOR == 1`、`API_REVISION >= 24`、`CAPABILITIES.whatsNew` 後呼叫 `WhatsNew.register({ modId, since, name = "IGUI_MQ_Name", text = "IGUI_MQ_WhatsNew" })`，四欄字面值、一欄一行（`release_train.py ready` 用 regex 讀）；有新概要的版本才改 `since`。
- 視窗（玩家端改版 2026-12-12，設計 `temp/uiux-1212/`）：左欄最上方是積分餘額鈕 `Window.balBtn`（左邊「積分餘額」、右邊金色的數字；框架 Button 只能置中一個標題，所以它不給標題、由 `Window.balRender` 自己畫兩段，標籤放不下時截標籤不截數字；按下 `Window.select("exchange")`；積分頁沒列出時隱藏，`nav` 往上補位）；下面 NavList `Window.nav` 分兩組（spec 的 `group`）：「任務」（每日任務、每週任務、屍潮任務（`PageHordes.shown()`）、小隊合約）、「成果」（成就、排行榜、我的紀錄、積分（頁 id 仍是 `exchange`；任何一項積分用途開著、能兌換、或有兌換／花費紀錄時，spec 的 `shown`））。設定（group `tail`）與管理（group `admin`，只有 `state.admin`）是另一個 NavList `Window.navAdmin`，貼在左欄底部（`Window.placeNav`：y＝max(`nav` 底＋`ADMIN_GAP` 12 px, 視窗高－自身高－6)，視窗版面或列出的頁面一變就重放；UI 框架的 NavList 沒有置底，所以分成兩個），因為有設定所以永遠顯示。兩個清單只有一個有選取：`Window.select` 把頁面 id 設給擁有它的清單、另一個清掉（`setSelected(nil, true)`），兩個清單的 onSelect 都走 `Window.select`。`Window.select(id, anchor)`：第二個參數是頁內錨點（頁面排版時 `Draw.mark(page, name, y)` 記下，`Window.layoutPage` 每次清掉），換頁排版後 `Draw.jump` 先 `setScrollHeight(canvas 高)` 再 `setYScroll(-(y - PAD))`；找不到錨點就只換頁。鍵盤／手把操作時（`Focus.isKeyboardFocused`），焦點框交給錨點處最上面的控制項（`Draw.mark(page, name, y, x)` 的 x 給並排的卡，只找它右邊的），否則 Focus 引擎把焦點放到新頁同序號的控制項並捲過去，跳轉就白做。凍結的錨點：每日 `quests`、`shield`；屍潮 `fund`、`donate`；設定 `prefs`；積分頁 `uses`、`titles`、`log`（也是它的分頁 id）。右側內容；不透明視窗。列出的頁面一變（`Window.syncNav` 比對列出的頁面 id）就重建兩個 NavList，目前那頁不再列出時回到每日任務。預設大小＝內容寬（螢幕寬一半，夾在 640～1000 px）＋NavList 寬、高為螢幕高 82 %（460～1000 px），預設高與最小高度都不低於左欄需要的高度（餘額鈕、兩組導覽、設定與管理；`Window.placeNav` 設 `minHeight`，視窗比它矮就撐高），都不超過螢幕減 40 px（`Window.defaultSize`）；玩家拖過的大小由 ISLayoutManager 記住，大小和預設不同時標題列出現「重設大小」，按下回到預設大小並置中。
- 積分的用途（設計稿 `temp/plan-points-sinks-1112`，頁面 2026-12-12 改版）：價格與開關讀 `Client.defs().cfg.shop`、`state.hordes.paid`、`state.donate`（`Client.uses`；贊助與捐獻都要 `on`，即開著而且有地點）。每個花積分的動作先開確認框（扣多少、餘額前後）並送出畫面上的價格；積分不夠時不放按鈕，寫「還差 N 積分」；送出後沒有回覆（`NO_REPLY`）時通知寫「伺服器沒有回應，這次的結果還不確定」：伺服器可能已經做了，先看這一頁（積分餘額和紀錄、任務或稱號顏色），都沒變再操作；不自動重送（`Draw.spendFail`；免費換任務、改回金色不扣分，所以不只看餘額）。每日任務卡：免費次數用完後按鈕寫價格。連續天數區塊：「保護 1 天」晶片、`shield` 那天用 `lock` 圖示、「連續保護」卡（`PageDaily.shieldCard`，要不要畫看 `PageDaily.shieldShown`）。「積分」頁（`PageExchange.lua`）：餘額卡，下面三個分頁（`Draw.tabs`，UI 框架 `Tabs`，放不下時退成 chip 列；`page.tab`）：「用途」分兩組，「在這裡直接用」（連續保護卡、兌換倖存幣）與「到玩法頁用」（換任務 → `daily#quests`、贊助屍潮 → `hordes#fund`、全服捐獻 → `hordes#donate`、小隊合約、稱號與顏色 → 切到 `titles` 分頁），開著的才列；「稱號與顏色」（有稱號可買、顏色可租或租的顏色還沒到期時才有這個分頁）：積分稱號表（`spend_1`～`spend_4` 與本季的 `s<no>_patron`；按鈕「換這個稱號（N 積分）...」，已有的可按「使用」）與稱號顏色（規則、單人說明、預覽卡、顏色｜費用｜動作表）；「積分紀錄」（`state.exchange.hist` 與 `state.spent` 照時間合併，最多 10 筆）。屍潮任務頁的「贊助屍潮」卡照 `state.hordes.fund`／`paid` 畫狀態，金額在對話框填。
- 團體玩法（契約 `temp/plan-group-play-1114/spec.md` A 線）：贊助對話框（`PledgeDialog`）兩級以上時先選難度（每級一個 chip，寫價格，最後一級另有「有專屬成就」），加入已開的募集只寫那一級；`Client.pledgeQuote(s, text, tier)`。屍潮任務頁的贊助卡多級時寫價格範圍、募集中寫難度；規則三條（沒湊滿全額退回、湊滿開打後本金不退、清光全部波次拿回 `fund.backPct`（募集開始時的快照，舊資料用 `paid.backPct`）%，0 時不寫）；每日頁的贊助場橫幅兩級以上時多一行難度（`Draw.paidTierOf`）。「全服捐獻」卡 2026-12-12 從每週頁搬到屍潮任務頁，和贊助卡並排（寬 600 以上，否則上下疊）：沒排場時寫目標、耐打倍數、進度、我捐了多少、「捐了不退；沒湊滿的會留到下週」；已排場時先寫那一場的時間，再寫「下一輪」的進度與「捐給下一輪...」（捐獻關了而排定的場次還沒打時只寫那一場）。按鈕開 `DonateDialog`（`Client.donateQuote`；已排場時標題與說明改講下一輪）。屍潮任務頁在屍潮開著、或捐獻開著（或已排場還沒打）時出現。只有一級時這些地方都和 0.7.0 一樣。
- 導覽的鍵盤與手把：NavList 到邊時 `onFocusKey` 回 false，Focus 引擎對鍵盤就停在原地，所以 `Window.lua` 在這三個元件上包 `onFocusKey`（`hopAtEdge`）：餘額鈕按下 → `nav` 第一列，`nav` 第一列按上 → 餘額鈕；`nav` 最後一列按下 → `Focus.focusControl(navAdmin)` 並停在它的第一列，`navAdmin` 第一列按上 → 回到 `nav` 最後一列；手把方向也先問同一個 `onFocusKey`（`Focus.onJoypadDir`）。餘額鈕隱藏時 `nav` 第一列照原本行為。
- 玩家頁改版（2026-12-12，設計 `temp/uiux-1212/`，裁定在知識庫 `decisions-ui.md`；和本節其他條目不同時以這條為準）：狀態一律是純文字（`Draw` 的 `B:tag`、`B:header` 右側用 ` · ` 串起），視窗裡的徽章（活動倍率、成就等級、贊助、精英難度）是填色膠囊，可按的是框架按鈕；不填色的 `B:chip` 有外框，只給追蹤面板的分類標籤。跳轉（`W.select(id, anchor)`）時這頁還在等 `records`（`Draw.recordsWait` 畫「讀取中」並設 `page.recordsLoading`）：頁面較短、捲動被夾住，紀錄到了重排後再跳一次，玩家在這之間自己捲過就不跳（`page.jumpLater`）；切分頁（`Draw.pickTab`）捲回頂端。每日頁順序：屍潮橫幅（進行中多一條進度條，收起鈕「收起並靜音本場公告」，提示寫明全服公告也不再跳出）→ 今日卡（「今天完成 N／M」、再完成幾個連續天數變成幾天或已經算進、本週七個點）→ 沒選偏好時的提示與「選主題...」（→ `settings#prefs`，抽幾個看 `Contract.LIMIT.PREF_SLOTS`）→ 活動（一個一行）→ 新手卡 → 「今天的任務」（`quests`；任務卡兩列：主題與名稱、積分或「已入帳 +N」，下一列進度、追蹤、換任務）→ 全服任務 → 連續天數（`shield`；寬 560 以上連續保護與里程碑並排）。每週頁沒有捐獻卡。小隊合約頁：規則句照實際規則（全隊達標退回 `returnPct`%，自己到門檻 `need` 才有獎勵）；招人中的隊伍每列寫隊長、招人剩多久、滿 `maxSize` 立即開始、時間到不滿 `minSize` 解散全退，下一行限時、每人目標、`need`，按鈕「押 N 加入...」；開新合約是表格（合約｜限時｜每人目標｜押金｜發起）；進行中的卡寫全隊進度與自己到門檻沒有、成員表；「最近的合約」分「全隊」與「你」兩欄，讀 `records.contracts` 的 `need`／`full`／`stake`（沒有 `need` 的舊紀錄照舊寫法），讀取失敗顯示錯誤與「重新整理」（`Draw.recordsWait`，成就頁、屍潮頁、我的紀錄同一個；`NO_REPLY` 寫「伺服器 5 秒內沒有回應」，伺服器回的代碼照 `Draw.codeText`；已有舊紀錄時錯誤行下面照畫舊的）。排行榜：分類下、頒獎台上一張「你（第 N 名）」卡（分數、和上一名差多少、參加獎進度；沒上榜寫沒上榜），焦點從這張卡開始；本季／總榜／賽季獎勵是分頁（`page.ptab`）。成就頁：分類下多一排篩選「全部／可升級（未滿級且不是未解鎖的隱藏成就）／追蹤中」。設定頁：偏好草稿切頁保留，和伺服器不同時「套用」旁寫「尚未套用」；套用成功時只在草稿等於送出的那份才清（送出後又改的留著）。單人遊戲（`not isClient()`）的稱號顏色只畫段落標題與「只在多人伺服器有效」的說明，不列租用表、價格與預覽，「用途」的稱號列與積分頁是否列出也不算顏色（使用者 2026-12-12：單人頭上不畫稱號，租了沒效果）。我的紀錄的積分卡說明改成「花積分只扣餘額，名次看賺到的積分」（`UI_PointsSpendNote`）。
- 頁面資料來源：每日／每週／成就／我的紀錄（積分卡）／兌換用 `state`；我的紀錄表格送 `records`；排行榜送 `board`（狀態機 loading → ready／empty／error，5 秒逾時）；設定頁送 `prefs`／`title`／`anon`。兌換頁的「兌換倖存幣...」開兌換視窗（`ExchangeDialog`），使用者 2026-10-24 要求兌換與兌換紀錄從我的紀錄分出來。屍潮任務頁（`PageHordes.lua`，設計稿 r12）：上方是每日頁同一個屍潮橫幅（沒有進行中的場次時一行說明），接著四格累計（`horde.joined`／`wins`／`kills`／`mvp`，讀 `records` 的統計），再來是 `records.hordes` 的清單框（時間、地點、結果、我的擊殺、得分）；打開時送 `records`，開著時 `state.hordes.last` 換成比清單新的場次就再送一次。清單裡 `joined > 0` 的列有「查看結算」，送 `hordeResult { id }`，回覆立刻打開結算視窗；結束時伺服器推的那份（`push = true`，只給在場的人）等周圍安全才打開（使用者 2026-10-29 裁定）。成就頁的「屍潮」類跟這一頁同一個條件（`PageHordes.shown()`，即 `state.hordes.on`）：沒開過屍潮的伺服器拿不到，卡片、分類按鈕與「已解鎖／總數」都不算它（`PageAchievements.visible`；使用者 2026-10-26 照建議）；統計做不到的成就也一樣（`Catalog.statOn`：多人伺服器 `SleepAllowed` 關閉時的「一夜好眠」與「露宿者」，客戶端讀連線時拿到的伺服器選項；服主 2026-10-29），但玩家已經解鎖的照列（`visible(defs, state.achv)`：伺服器後來才關掉睡覺時，卡片不見會被當成進度被收回）；catalog 不動，通知與管理頁照樣找得到。新手卡也只列 `Catalog.statOn` 為真的步驟，計數寫「完成／列出的步驟數」。「收屍人」的說明在多人 `NoFire` 時改用 `IGUI_MQ_AchDesc_corpses_bury`（`Draw.achDesc`；服主 2026-10-29）。
- 設定頁最後一段「各主題的任務」（預設收起）：`Client.questList()` 從 shared Catalog＋`catalog` 推送算出啟用的每日與每週樣板、乘過難度的目標範圍（和 `Quests` 的 `rollTarget` 同一捨入）與積分，不另送資料：預設值本來就在每個客戶端，`catalog.overrides` 也送給所有玩家，伺服器擋了也藏不住。`state.admin` 或 `quests.playerList` 為 true 才列出；設定關著時管理員看到的那段附註「只有管理員看得到」。套用設定後伺服器重送 `catalog`，清單跟著更新。
- 開視窗送 `watch {on=true}`，關視窗送 `{on=false}`；打開每日頁或成就頁時送 `seen`。
- 追蹤面板（`Hud.lua`）：`ISPanel` 衍生、放在最底層（`backMost`：每次 UI 更新引擎都把它移到最底，`UIManager.java:562-568`），所以每個視窗都蓋在它上面，包括比它早建立的物品欄與上次沒關的角色視窗，拖曳時 `ISPanel` 的 `bringToTop` 也一樣；用頁面同一套 canvas 指令繪製（`Draw.renderOps`），資料一變才重排，`render` 只走指令列。預設在原版左側欄右邊（`getPlayerData(0).equipped` 的右緣＋12），會碰到原版物品欄的標題列時（物品欄看得到、左右重疊、物品欄的 y 在面板標題列底線之上）改放在物品欄標題列下面 6 px；拖過的位置與收合狀態用 `ISLayoutManager` 記在 `layout.ini`（拖完或收合就寫）。顯示條件：MOD 選項開、有追蹤項目、角色活著、沒按 V（`ISUIHandler.allUIVisible`）、Esc 選單沒開；任務視窗開著也照樣顯示（使用者 2026-10-24：按「追蹤」要馬上看到），視窗蓋在它上面。每 500 ms 與資料變動時檢查，介面被藏起來時不自己出現。`hello` 時面板開著就送 `track {on=true}`，選項切換時送 on／off。卡片上的「追蹤」chip 送 `pin`；滿 5 個時其他 chip 停用並以 tooltip 說明。
- 稱號（`Titles.lua`）：`titles` 推送存成 `byUser`。聊天：檔案載入時包住 `ISChat.addLineInChat`（原版在 `OnGameStart` 才把它掛到 `OnAddMessage`，`ISChat.lua:1176`），作者戴著稱號時把訊息換成代理，`getTextWithPrefix()` 在 `[作者]` 後面插入 ` <SPACE> <PUSHRGB:…> 「稱號」 <POPRGB> `（稱號裡的 `<`、`>` 先轉成 `&lt;`、`&gt;`），其他方法轉給原訊息。頭上：每 500 ms 從 `getOnlinePlayers()` 挑 40 格內、有稱號、活著、不在車上的玩家；`OnPreUIDraw` 每幀照原版規則（`IsoGameCharacter.renderlast`／`updateUserName`）檢查後在名字上方一行畫字（黑色陰影＋金色）。兩者都只在多人、伺服器開關 `titles.head`／`titles.chat` 與玩家 MOD 選項都開時生效。
- 稱號清單（設計稿 r13，2026-10-27）：`Draw.titleSources(achs, cfg, no)` 列出每個稱號與條件（成就各級、屍潮單場稱號（`horde` 組）、連續里程碑、新手、本季名次與各榜第一；各榜第一照 `Seasons` 結算，排除 `@points` 榜與沒有賽季期的榜），每列 `{ id, name, group, cond, ach?, tier?, hidden?, hint?, off?, custom?, alt? }`：`custom` 是管理員換掉預設文字、`alt` 是被換掉的預設 id（沒有 `titleSrc` 的舊稱號靠它查條件）。條件文字由 `Draw.achTitleCond(a, tier)`、`streakTitleCond(days, cfg)`、`newbieTitleCond(cfg)`、`hordeTitleCond(id)` 組。`Draw.seasonTitle(id, cfg)` 解析 `s<季數>_<kind>`，榜單已不存在（拿掉的 MOD）時回 nil。成就的稱號照原始覆寫整份取代預設（`Client.defs` 讀 `catalog.overrides.achievements`，不經 `C.merge` 逐鍵合併；和伺服器 `Config.SCHEMA` 一致）。管理「稱號」分頁（`AdminTitles.lua`，排在「成就」後面，只能看）傳管理員的草稿視圖（`AdminModel.achievements`，含停用、自訂與還沒套用的修改，門檻乘上草稿的 `difficulty.mult`；其他 MOD 的成就來自 `Client.defs()`，乘的是已套用的倍率），依分類分組，停用的變灰加「（停用）」，隱藏成就多一行玩家看到的提示，已結算的前幾季只寫一行（審核期間 `season.reviewNo` 那季還沒發，不算）。玩家「我的紀錄」在稱號選單下面列「我的稱號」：只列已取得的（服主 2026-10-27 選），條件先看 `state.titleSrc`（`a:<achId>:<tier>` 找 `Client.defs().allAch` 的那一級、`streak:<days>`、`newbie`、`horde:<top|hold>:<場次 id>`；管理員改名幾次都查得到，服主 2026-10-27），沒有紀錄時用 `titleSources`：同一個 id 有幾個來源時（管理員可以填重複的文字）先用玩家已達成的（`state.achv[ach] >= tier`），其次是其他非隱藏的來源，沒解鎖的隱藏成就不提供條件；都找不到時寫「來源已移除」。`state.titleAt` 新的在前，沒有時間的寫「早期取得」排最後（目錄順序）。
- 屍潮（伺服器見 §5.10）：管理「屍潮」分頁（`AdminHordes.lua`，排在「城鎮」後面）的狀態來自 `horde.status`，切進分頁、每次操作後與按「重新整理」時讀；設定全走變更草稿與底部「套用」。段落順序（方案制設計稿 `temp/plan-presets-1028/`）：開頭一段說明（`HordeNote`，沒有頁標題）；目前狀態（狀態列、開一場列、最近結果）；地點；屍潮的屍體（計畫 `quest-horde-restart-corpses-1101`，key `hc`：說明只清本 MOD 為屍潮生成的殭屍屍體、玩家與一般殭屍的屍體不動、物品一起清掉，下面「最多留幾具（0＝不清）」`hordes.corpses.max` 與「打完後多久清掉其餘的（分鐘）」`hordes.corpses.afterMin`）；時段；屍潮方案；波次 · <方案名>；種類 · <方案名>；獎勵 · <方案名>。狀態列寫第 W／N 波、已清、方案名稱（`HordeCurPlan` 的「方案「%6」」）、休息時「M:SS 後下一波」（`nextAt − Client.serverNow()`，用伺服器時鐘，倒數以這次排版為準）；最近結果（清光 C／N 波、發出的分數，達上限另外標）載入完才畫標題，讀取中是清單框的「讀取中」占位；「中止／取消這一場」固定在那一列的列尾。地點列有「地圖」鈕（`Draw.showOnMap`，`Draw.mapAllowed()` 為假時不顯示）；移除地點先 `A.ask({ danger = true })`（「移除後，要回到現場才能再加回來。」）；「用我現在的位置新增」是一般按鈕，地點名稱欄和其他欄位同寬。時段是清單框，每段一筆三行：開始～結束（HH:MM）與每小時機率；「方案」下拉（key `w:p<i>`，只列草稿裡看得到的方案）、「預告」（`hordes.windows.<i>.leadMin`）與「等人到場」（`.waitMin`）分鐘；星期一～日 7 顆切換鈕與移除。`hordes.windows` 整組寫進草稿（欄位是 `.N.from／.to／.chance／.leadMin／.waitMin`，方案下拉與星期鈕直接改 `.N.preset`、`.N.days`）；至少 1 段（只剩 1 段時移除停用）、最多 8 段（`AM.MAX_WINDOWS`，新增照 `Catalog.DEFAULTS.hordes.windows[1]`）；某段沒選星期時那段標錯，頁面的 `check` 擋住「套用」。時段下面的全域表單是「每天最多幾場（所有時段合計）」與「伺服器開機後等待（分鐘）」（`hordes.resumeMin`，下面一段說明 `HordeResumeNote`：重開或當機後屍潮從上次存檔接著打，這一場在等待期間不開波）。屍潮方案段：說明「每個方案是一組波次、種類與獎勵…」，一列「編輯方案」下拉（`pre:pick`）、「複製成新方案」（`pre:copy`）、「刪除方案」（`pre:del`），「方案名稱」欄（`hordes.presets.<id>.name`，最多 32 字，`AM.MAX_NAME`；Kahlua 的 `#` 以 UTF-16 字元計），再一行「用到這個方案：<時段>」或「沒有時段用這個方案」。目前編輯的方案存在 `P.pages.hordes.preset`（頁面狀態，不是設定；預設 `"default"`），下面三段的路徑都是 `hordes.presets.<這個 id>.…`。複製：新 id 取 `p2`～`p8` 最小的空號（符合 §3.4 的方案 id 規則），名稱「<原名> 2」、撞名往上加，複製來源合併後的全部欄位，切到新方案並進草稿；滿 8 個（`Contract.LIMIT.MAX_PRESETS`）時按鈕停用、旁邊用警示色寫「最多 8 個方案」。刪除：「預設」的按鈕停用；其他先 `A.ask({ danger = true })`，標題「刪除方案「<名>」」，內文列出會改用「預設」的時段與「按下方「套用」後才生效。」，按鈕「刪除方案」／「保留」；確定後那些時段的 `preset` 改 `"default"`（windows 整組進草稿）、方案本身 `del`，只在草稿裡的方案直接從草稿拿掉，頁面切回「預設」；草稿裡刪掉的方案，名稱退回已套用的值，所以時段預覽的「之前」欄寫名稱、不寫 id。頁面 `check` 另擋：非預設方案名稱空白、所有方案的顯示名稱重複（`name` 為 `""` 的預設方案顯示翻譯的「預設」），訊息寫怎麼改；伺服器的 `validateAll` 也擋（`presetName`／`presetSame`，§3.4），頁面這一層是立即提示。名稱改好後錯誤記號會消失（`A.textField` 重新填值、`A.collect` 收值時都清掉記號）。波次也是清單框：基本隻數、每多 1 人 %、1 人與 4 人的預估（`Catalog.hordeWaveSize`），`.waves` 整組；至少 1 波、最多 10 波（`AM.MAX_WAVES`），新增一波複製最後一列，說明放在「新增一波」那一列下面。新增、移除、方案下拉與星期鈕先把這頁打的值收進草稿（有欄位不合法就不動），清單改完若和套用中的相同就從草稿拿掉。下面是 `.restSec`、`.limitMin`、`.maxAlive`，「場上同時最多」下面列 `horde.status.cull`（伺服器讀到的沙盒 `ZombiesCountBeforeDelete`，讀不到就不列）。時段、波次、方案加滿時「最多 N …」用警示色。種類是清單框：權重大於 0 的種類一列（名稱、權重、占比、每隻積分、耐打（倍）、移除；占比＝權重 ÷ 已登記且權重大於 0 的種類權重總和；耐打是 `.hp.<kind>`，範圍鍵 `hordeHp = { 0.1, 10 }`、可小數，沒設時顯示 1；`AM.check` 對非整數、上限小於 1000 的範圍（`hordeHp`、成長倍率、活動倍率等）把「,」當小數點，`0,5`＝0.5，整數欄位的「,」照舊當千分位刪掉；移除內建種類（`base().kinds` 有的）在任何方案都寫 0、積分不動，其他種類的鍵都刪、送 `del`，只在草稿裡的（剛加入、還沒套用）從草稿拿掉，不送空變更；預設以外的方案一定完整，沒有可以退回的預設值），其餘已登記的種類在框下的下拉選單（選了草稿寫權重 10；沒有自己的積分時寫入一般殭屍那一列目前顯示的積分：欄位上打的值合法就用它，否則草稿的），套用的設定裡有、`horde.status` 沒列出的鍵標「未安裝」、可移除（`del`）；權重寫在 `.kinds.<id>`、積分寫在 `.points.<id>`，維持預設值的欄位不寫成變更。說明多一句「內建的一般殭屍與奔跑者生成時血量固定是 1，不受伺服器沙盒的殭屍韌性影響；耐打 2 倍要打兩倍的傷害才會倒。」（審查 r1 A-7：原句說 1 倍照沙盒韌性，實測不成立，見 §5.10「耐打」；「韌性」是原版沙盒選項 `Sandbox_ZToughness` 的繁中名）。獎勵段是「單場積分上限（分）」（`.cap`）、說明與估算框：框內第一行是「「%1」方案估算（每一波都清光）」，下面 1／4／8 人、每一波都清光時發多少（`Catalog.hordeWaveSize`＋`Catalog.hordeMix`＋每隻積分，超過上限的寫上限並標出）。波次預估、占比與估算照欄位上打的值算（`live(pg, key, fallback)`：值合法、而且是這次排版排出、看得到的欄位才用打的值；上次排版沒排出而隱藏的舊欄位（例如剛移除的種類列）不算，改用草稿值），欄位一改就重排（TextField `onChange`）。沒有自己積分的種類（其他 MOD 加的），積分欄位還是繼承來的值時，估算跟著一般殭屍欄位上打的積分走（伺服器發的就是 `points[種類] or points.vanilla`）。確認畫面：時段、波次各寫成一行文字（`A.hordeValue`；時段含方案名稱、預告與等人分鐘）；方案路徑的列寫「方案「<名>」：<欄位標籤>」（`A.fLabel` 對 `hordes.presets.<id>.<欄位>` 用 `F_hordes_<欄位>` 的標籤），整個方案的 set／del 寫「新增方案「<名>」」「刪除方案「<名>」」；權重、積分與耐打列寫出種類名稱。伺服器回的 `why`（`preset`、`presets`、`presetName`、`presetSame`、`presetPart`）由 `A.whyText` 讀 `IGUI_MQ_Admin_Why_<why>`，字串沒有參數、說法對檔案與管理頁都通（大多來自手改 `config.json`），路徑由 `BAD_CONFIG`／`FileBad` 的 `pathLabel` 顯示。`horde.now`／`horde.stop` 先確認、按下就生效（像限時活動）。開一場那一列：「方案」下拉（`now:pre`）只列**已套用**的方案（`AM.get({ overrides, defaults }, …)` 合併，不含草稿；理由同下面的地點），預設選「預設」；「預告」（`now:lead`）與「等人到場」（`now:wait`）初值是 `Catalog.DEFAULTS.hordes.windows[1]` 的 15／60，管理員改過就保留，用 `AM.check` 的 `hordeLead`／`hordeWait` 檢查，不合法時標紅、顯示範圍、不送出；送 `horde.now { lead, wait, preset }`，確認文字寫方案名稱（例：「要用「%1」方案在隨機地點開一場屍潮嗎？玩家現在收到預告，%2 分鐘後開始。」），預告 0 時改成現在開始；套用中的設定沒有地點、地點只在草稿裡時，底列說先按「套用」、不確認也不送（伺服器只看套用的設定，會回 `NO_SPOTS`「請先新增地點」，清單卻看得到剛加的地點；2026-10-26 試玩按了三次）。點「自動屍潮」的文字也會切換開關。`delta.hordes` 走通用的整份取代。`HordeMap.lua`：裝了小地圖才作用，地點前後左右各 10 格一塊區域加一個標記，資料變了才重建、其餘時候回同一張表；檔案載入時與 `OnGameStart` 各試一次註冊。
- 積分用途的管理頁（設計稿 `temp/plan-points-sinks-1112`）：「積分」分頁（tab id 仍是 `exchange`）在兌換設定下面多一段「積分用途」（`AdminPages.layoutUses`）：換任務、連續保護、積分稱號、稱號顏色各一個開關與價格／次數欄（`shop.*`，範圍在 `AdminModel.RANGE`），稱號價格一個稱號一列（`shop.titles.list.<id>`）、本季限定 0＝不賣；「屍潮」分頁多一段「贊助屍潮」（`AdminHordes.layoutPaid`，`hordes.paid.*`；方案下拉只列已套用的方案，刪掉被它用的方案時確認框說明會改用「預設」）與目前狀態下的募集狀態行（`horde.status` 的 `fund`／`paid`：沒有募集、募集中、已湊滿各一句，都帶今天贊助場數）；「報表」多一行花掉的積分（`report.get` 的 `spent`／`spentBy`，每個用途一個數字）；「稱號」分頁多一組「積分稱號」（`Draw.titleSources` 的 `group = "shop"`，價格讀草稿：`AdminTitles` 逐鍵讀 `shop.titles.list.<id>`，改了還沒套用也看得到）。
- 小隊合約與稱號顏色（團體玩法設計稿 `temp/plan-points-play-1112`／`1113`）：玩家頁「小隊合約」（`PageContracts.lua`，導覽排在屍潮任務後面；`state.contracts.on` 或自己在合約裡時出現）照設計稿五個狀態：沒有合約（說明、擊殺規則、三種合約各一列：名稱、「N 分鐘內擊殺 M 隻 × 人數」、押金、「發起...」或「還差 N 積分」；下面「招人中的隊伍」每列「加入...」）、招人中（人數、幾分鐘後開始、隊員、現在的目標、隊長的「現在開始」或還差幾人、「退出並拿回 N 積分」）、進行中（剩餘時間、進度條、每位隊員的擊殺）；結果是通知，「最近的合約」讀 `records.contracts`。「發起...」「加入...」都經 `Draw.askSpend`，確認框寫押金、達標退回與獎勵、不到三成只退一半、沒達標不退、開始後不能退、擊殺規則與今天還剩幾次。追蹤面板在合約進行中多一列（`Hud.contractRow`：不佔 5 個名額、沒有取消的 ✕、倒數到秒、寬度用最長的倒數量）。「積分」頁「積分稱號」下面是「稱號顏色」：預覽（戴著的稱號，沒戴寫「先選一個稱號」）、金色與五色各一列（色塊、名稱、按鈕或「✓ 使用中」或「還差 N 積分」），每次換色都先確認；聊天的顏色標記快取鍵是「稱號 id|顏色」（`Titles.chatMark`），頭上的字用同一個顏色（`Draw.TITLE_RGB`），排行榜不變。「積分用途」多一列小隊合約。管理「積分」分頁在積分用途下面多一段「小隊合約」（`AdminPages.layoutContracts`：開關、三個比例、每天次數、招人時間、人數上下限、同時上限，三種合約各自的開關、每人目標、時限、押金；欄位標「獵殺：押金（積分）」），報表多一段每種合約的發起、達成、沒達成與成功率。
  - 審查 2026-11-14 第 1 輪：單人存檔 `state.contracts.on` 是 false，玩家頁與「積分」頁的那一列都不出現（§5.11 `Contracts.on`）。「發起...」的確認框從同一份 state 取樣板的數字與 `sig`，送 `contractStart { tpl, pay, sig, seq }`。招人中，隊長的按鈕是「解散隊伍」（pool 鍵 `disband`），隊員的是「退出並拿回 N 積分」（`leave`）；兩個都先開確認框（`PageContracts.onLeave`，不是花費，不經 `Draw.askSpend`）：隊長的是 `danger`，寫所有隊員的押金都會全額退回（每人 N 積分），隊員的寫押金會全額退回，兩個最後一行都是「這會用掉你今天的一次小隊合約，之後今天還剩 N 次。」（`IGUI_MQ_Contract_AskUsesDay`，N＝`perDay − today − 1`）。
- 團體玩法的管理頁：「贊助屍潮」段落的價格與方案換成難度表（`AdminHordes.layoutTiers`，最多 `AdminModel.MAX_PAID_TIERS` 4 級，每級名稱、方案、價格、耐打倍數、每波分鐘，可新增／移除，路徑 `hordes.paid.tiers.<i>.<欄>`，整組一個 change），多一欄「清光拿回（%）」`backPct`；後面多一段「全服捐獻」（`AdminHordes.layoutDonate`，`donate.*`），目前狀態多一行捐獻進度（`horde.status` 的 `donate`）；刪掉被難度或捐獻用的方案時確認框說明改用「預設」。
- 屍潮的玩家介面（多波改版，設計稿 `temp/plan-hordes-1027/`；結算、人數與收起 `temp/plan-horde-result-1029/`）：追蹤面板最上面一列是屍潮（預告、等人到場、進行中、波與波之間的休息），不算 5 個追蹤名額，沒有追蹤項目時有屍潮也顯示，倒數只在文字變了才重排。第一行最右邊固定一個 ✕（點擊範圍 `p.hideHit`，停在上面變 `errorText` 色並提示「收起這一場」），按下 `C.setHordeHidden(id)`：只收起這一場，只記在客戶端記憶體，重新登入或下一場（id 不同）會再出現；收起時同一場的全服屍潮通知（kind `horde`）在 `Entry.onToast` 不顯示，`ev = "remind"`、`hordePaid`、結算照常（使用者 2026-10-29）。倒數都寫出是什麼的倒數：預告「4:29 後開始」、等人「等人 52:10」（`IGUI_MQ_Horde_WaitLeft`）、進行中「剩 52:10」、休息「0:24 後下一波」；超過一波時名稱是「第 W／N 波 · 地點」（休息中「第 W／N 波清光 · 地點」），預告不加（`Draw.hordeName`）；追蹤列的地點照設計稿只寫地點名、不寫城鎮（`Draw.hordeName(h, true)`：帶城鎮時前綴與倒數把地點擠掉，`quest-hui-en-1027a`），橫幅與通知帶城鎮。第二行先寫座標（「x, y · 開始時 30 格內有人就出現」「x, y · 有人走進 30 格內就開始」），長的語言截斷時切掉的是規則、不是座標（harness 檢查 16 語都以 `%1, %2` 開頭）；進行中先排「N 人參加 · 已清 n／這一波隻數」（`IGUI_MQ_Horde_HudActive`，N＝`cur.joined`）與地圖按鈕，剩下的寬度給進度條（不足 24 px 不畫；連這段字都放不下時從左邊截字、不畫進度條）；休息時「N 後下一波」放在第二行開頭、後面寫下一波會從外圍出現（第一行留給名稱：英文第一行放不下「Wave 2/3 cleared」加地點加倒數）。預告、等人、進行中、休息時第二行右邊都有「地圖」按鈕（`Draw.HORDE_MAP`；停在上面顯示「在地圖上顯示」）：`Draw.showOnMap(0, x, y)` 開原版世界地圖、中心在地點（`ISWorldMap.ShowWorldMap(playerNum, x, y, 16)`，`ISWorldMap.lua:1500`；小地圖包住它，所以屍潮標記也看得到）；`Draw.mapAllowed()`（`ISWorldMap.IsAllowed()`，`:1491`：教學模式或沙盒關掉世界地圖時為 false）為 false 就不畫；它的點擊範圍是 `p.mapHit`，不在取消追蹤的 `p.hits` 裡。有待開的結算（`HordeResult.pending`）而且沒有屍潮列時，追蹤面板改顯示結算等待列：chip（清光用 success 色）、「已清光 · 地點」／「失敗 · 地點」、右邊「結算」按鈕（立刻打開）、第二行「周圍 20 格沒有殭屍後自動打開」。每日頁在限時活動下面放屍潮橫幅（`PageDaily.hordeBlock`／`hordeBanner`，屍潮任務頁同一個）：預告、等人到場、進行中、休息，結束後 10 分鐘內的成功／失敗／取消；這頁 30 秒才重畫，所以剩餘時間以分鐘計。預告寫可能出現的種類、座標與 30 格規則，右邊「N 後開始」（`IGUI_MQ_Horde_StartsIn`，和追蹤面板同一個鍵）；等人與進行中的標題帶波次，右邊等人「等人 N」（到 `expireAt`）、進行中「剩 N」（到 `endsAt`）；進行中寫已清、這一波隻數與我的擊殺，不寫總獎勵；休息寫下一波與地點、右邊「N 後下一波」；成功寫清光幾波、我的擊殺與得分，失敗寫哪一波、原因、清光的波次照發多少，超過一場上限時加一句「每個人照比例縮小」。預告、等人、進行中、休息時橫幅右下角有「地圖」按鈕（頁面 pool 的按鈕 `hordeMap`），另有一顆「從追蹤面板收起／在追蹤面板顯示」（pool 的按鈕 `hordeHud`，切換 `C.hordeHidden`），鍵盤與手把都按得到。小地圖標記的標籤用 `PageDaily.hordeBanner` 的標題（含狀態與波次），沒有時退回 `Draw.hordePlace(h)`。屍潮任務頁清單的結果寫波次：「清光 3／3 波」、多波失敗「失敗：第 3 波時間到（清光 2 波）」、「已取消」；結果欄放不下時換行、那一列跟著變高（ES 的多波失敗原本截掉清光波數，`quest-hui-es-1027b`）；`C.records` 是 nil（讀取中或失敗）時不畫「最近的屍潮」那段。結算視窗（`HordeResult.lua`）：`receive(s)` 收到 `push` 的（結束時推給在場的人）放進 pending，每秒 `safe(p)`（`getCell():getZombieList()` 20 格內沒有 `not isDead()` 的殭屍）連續 3 次才自動打開，超過 10 分鐘或玩家死亡就丟掉。框架 Window 顯示時會接手鍵盤焦點與手把（`Focus.onFocus`、`Focus.takeJoypad`），所以自動打開分三種：玩家在用手把（`getJoypadData(0)` 有值）就改跳一則通知（`IGUI_MQ_Horde_ResultTitle`＋結果與地點）並丟掉 pending；Quest 主視窗開著，或另一個框架視窗是作用中的焦點 root（`UI.Focus.activeRoot`）而且還在畫面上，就先不開、每秒再看（追蹤面板的「結算」照常可按，10 分鐘照常過期）；都沒有才打開（審查 2026-10-29 第 1 輪）。追蹤面板的「結算」與屍潮頁「查看結算」（沒有 `push`）是玩家自己按的，立刻打開，照框架行為接手手把、按 B 關。視窗用 `UI.Window`（照 `ExchangeDialog`，同時只開一個），Esc（視窗拿到按鍵時）、手把 B 與「關閉」關掉：`onEscape` 直接關窗並回 true（手把 B 也先問它，回 true 框架就不再關 root，`Focus.lua:1101-1108`）；Esc 實體還按著時另外 `GameKeyboard.eatKeyPress(Esc)`，引擎連放開一起吞（`GameKeyboard.java:37-41,71-77`，框架 `settle` 同一個做法），放開不會漏給遊戲開暫停選單。引擎吞掉的放開不會派給 UI，`Focus.onKeyPress` 在 `onEscape` 回 true 後記進框架帳本的 Esc（`Focus.eat`，`Focus.lua:963-965`）就沒人清；一直可見的 Dock 會拿帳本回答下一次 Esc，遊戲收不到、暫停選單開不了（E2E `quest-hres-1029c`）。所以吃掉時記旗標，下一個 tick 由 `HordeResult.settleEsc` 呼叫 `UI.Focus.release`＋`UI.Focus.consumed` 收尾（`Focus.lua:96-107`，同一次放開會做的事）。不等放開事件再關：放開由上往下問 `isKeyConsumed`，點過的 Dock 在上面會先答共用帳本把它吃掉（`UIManager.java:1468-1476`、`Dock.lua:1017-1018`）；手把 B 時 Esc 沒按著就不吞、也不收尾帳本，否則會吞掉玩家下一次的 Esc（審查第 2 輪）。死亡名單最多列 10 個名字，其餘寫「+N」；視窗寬跟字高走（`R.width()`），高度與位置夾在螢幕內，螢幕太矮時排名捲動區少顯示幾列（至少 3 列）。要框架的 `window`、`controls`、`scrollPanel`，缺就改成一則通知；查詢失敗 `NOT_FOUND` 顯示 `IGUI_MQ_Horde_ResultGone`，其他照錯誤碼文字。匿名的列顯示 `IGUI_MQ_UI_Anonymous`，管理員看到 `IGUI_MQ_UI_AnonReal`（名字（匿名））。通知：預告與開始（附波數）、開始前 2 分鐘提醒、每波出現（第 W／N 波、隻數、時限）、休息（下一波與倒數）、屍潮中死亡（2 秒內合成一則，1 人與多人不同標題，匿名的人一人寫一個「匿名倖存者」（`IGUI_MQ_UI_Anonymous`），管理員也一樣）、成功（清光幾波、隻數、人數、發出的總分）、MVP（接在成功後、金色框，同分寫「各擊殺」）、失敗（哪一波、原因、清光的波次照發多少）、取消、個人的 `hordePaid`（得分、清光的波次裡的擊殺；超過上限時加那一句）；通知內文最多 6 行（`Draw.toast`；4 行時 EN 預告最後的種類、ES 到上限那一句被截）。
- 「我的屍潮」累計數字下列出兩個單場稱號及條件，與「我的稱號」、管理面板的屍潮組共用文字。
- 開服後的屍潮（計畫 `quest-horde-restart-corpses-1101`，設計稿的追蹤面板 mock）：`waiting` 而且還沒到 `holdUntil` 時，追蹤面板的倒數是「4:12 後繼續」（`IGUI_MQ_Horde_ResumesIn`），打到一半、還有剩的那一波（`resume` 而且 `left > 0`）第二行寫「x, y · 重啟過，剩 N 隻」（`IGUI_MQ_Horde_HudResume`，N＝`left`），其餘照等人的「x, y · 有人走進 30 格內就開始」；過了 `holdUntil` 回到「等人 N」。橫幅同一段時間標題照等人，內文 `IGUI_MQ_Horde_HoldBody`（伺服器重新啟動過、倒數結束前不會開打、之後有人走進 30 格內就從外圍出現），右邊「N 後繼續」。那一波開打時（`left > 0`）的全服通知是 `resume`：標題「屍潮繼續：<名稱>」（`IGUI_MQ_Horde_Title_resume`，多波時帶「第 W／N 波」），內文「伺服器重啟前的擊殺照算。剩 N 隻，M 分鐘內清光。」（`IGUI_MQ_Horde_ResumeBody`）。
- 清單框（設計稿 r11，使用者 2026-10-26 選「原版管理員清單」樣式，之後補要「有點顏色交錯」與排行榜、兌換紀錄的表頭）：管理頁與玩家頁的清單都畫成原版管理員清單（`ISSafehousesList.lua:23-31`、`:67-82`）的樣子：直角的 `surface` 底、`border` 外框、表頭帶（`border` 透明度 × 0.3，下緣一條線）、條目之間一條線（× 0.9），每隔一筆整筆上 `hover` 底色（第 2、4、6…筆；一筆可以是好幾列，換行的說明、按鈕列都在同一條色帶裡）。管理頁用 `Flow:list`／`listHead`／`item`／`listEnd`（`AdminPanel.lua`）：框內 `F.ox`／`F.width` 換成框的，各頁的欄位算式不變，自己放位置的按鈕要加 `F.ox`；`F:item()` 記下每筆的上緣，框由頁面 ScrollPanel 的 prerender 在所有子元件底下畫（`A.paintLists`，內容座標，不配置），不是元件，不擋按鈕，ui-mp 的版面檢查也看不到；沒關的框不畫。玩家頁用 Builder 的 `b:list`／`listHead`／`listSep`／`listEnd`（`Draw.lua`）：底色與每筆的色帶先記成指令，下一個 `listSep` 或 `listEnd` 才補高度。
- 自己的屍體標記（`CorpseMark.lua`，計畫 `quest-corpse-highlight-1102`，伺服器見 §5.10）：`corpseMark` 推送放進 `CorpseMark.mark`（x、y、z 不是有限數就當沒有），送事件 `corpseMark`。每秒（`OnTick` 節流）在標記周圍 1 格找 `IsoDeadBody`：標記有 `oid` 時只認 `getObjectIDAsLong() == oid`（兩端相同，`RemoveCorpseFromMap` 也靠它；存檔保留 ObjectID，`IsoDeadBody.java:779`，0.9.3 起）；還沒有 `oid` 時認 modData 有同一個 key 的（客戶端在自己已載入的區域拿不到伺服器新建屍體的 modData，重新載入後才有，E2E `quest-hrs-1102i`）。找到就對玩家 0 設外框（金 1／0.85／0.2）與染色（淡紅 1／0.75／0.75，`setHighlighted(0, true, false)`），並 `ISInventoryPage.OnObjectHighlighted(0, 屍體, true)` 宣告優先權；每秒重設一次，因為搜刮視窗換容器（`ISInventoryPage.updateContainerHighlight`）與右鍵選單（`ISWorldObjectContextMenu`）會清掉屍體高亮。換了物件（重新載入、換屍體）或標記沒了、變成 `walker`，就把舊的那具關掉並撤回優先權。沒有設定、沒有關閉鈕（使用者裁定）。屍體高亮不受每幀清除影響（`IsoMovingObject.renderlast` 清的是殭屍外框，單機實測 `temp/corpse-hl/`）。`HordeMap.lua` 的 marker provider 多一個 `mq_corpse`（金色、`IGUI_MQ_MyCorpse`，`walker` 時 `state = "stale"`）：MiniMap 同一個 owner 再註冊會取代舊的，所以和屍潮點放同一張表；沒裝 MiniMap 就只有畫面上的標記。

## 8. facade `MinidoracatQuest.v1`（伺服器）

`{ API_MAJOR = 1, API_REVISION = 3, registerPack(spec) → pack | nil, code, registerHordeKind(spec) → true | nil, "invalid_args", built(player) → true | false, code }`，`pack.add(player, statId, n) → true | false, code`。規則照設計稿：`modId` 為 `[A-Za-z0-9_-]` 最長 64；每個 MOD 統計 ≤ 32、成就 ≤ 64；每個 modId 每 tick 50 次；`n` 是 0～1000 的有限數；錯誤碼 `invalid_args`、`rate_limited`、`not_ready`。統計與成就 id 自動加 `<modId>:`；`board = true` 的統計進「職業」榜。

`built`（rev 3，服主 2026-11-15）：別的 MOD 用自己的流程替這位玩家蓋好一件、而且扣了材料時呼叫，記 1 個 `build.count`。吃它的每分鐘上限，但超過的只丟掉、不記異常也不寫稽核（`Stats.add` 的 `opts.calm`：自由建造放得比原版建造快，上限是照原版速度定的，2026-11-15 審查）。不是玩家（nil、動物）回 `false, "invalid_args"`；存檔還沒就緒或唯讀回 `false, "not_ready"`；帳號還沒 `hello` 或超過上限回 `false`、沒有錯誤碼。只算哪些放置由呼叫的 MOD 決定：自由建造（Builder）只在付料的新建呼叫，建造作弊、材料倍率 0、原地替換不呼叫；它的配方項目走原版 `ISBuildIsoEntity`，由 `Trackers` 記。

`registerHordeKind`（rev 2）：`spec = { modId, id, nameKey, spawn }`；`modId` `^[%w_%-]+$` ≤ 64、`id` `^[%w_%-]+$` ≤ 32、`nameKey` `^[%w_]+$` ≤ 128、`spawn(x, y, z, n)` 是函式，回傳 ArrayList 或 Lua 陣列；鍵 `<modId>:<id>` 最長 64（方案的 `kinds`／`points`／`hp` 鍵的上限）；每個 modId ≤ 8 種、全部外掛 ≤ 32 種；同一個鍵再登記就取代。Quest 管時間、計數與清除；`spawn` 在 pcall 裡呼叫，只收真的 IsoZombie。登記後每個方案的 `hordes.presets.<方案>.kinds.<modId>:<id>` 預設權重 0。方案的 `hp` 倍率乘在 `spawn` 設好的血量上，最高 `Hordes.HP_MAX`（30，§5.10）。消費者用 `type(v1.registerHordeKind) == "function"` 探測。

## 9. 沙盒選項（頁 `MinidoracatQuest`）

| 選項 | 型別 | 預設 | 用途 |
|---|---|---|---|
| `TimezoneOffset` | integer -12～14 | 8 | 沒裝經濟系統時的換日與顯示時區 |
| `ResetHour` | integer 0～23 | 0 | 沒裝經濟系統時的換日時刻（當地時間） |
| `AdminRoles` | string | `admin` | 可以開管理面板的角色名，逗號分隔 |

其餘都在管理面板改（存在 `config`）。

## 10. 翻譯

- 鍵前綴 `IGUI_MQ_`；沙盒 `Sandbox_MinidoracatQuest_*`。
- 平行開發期間，各切片不直接改 `Translate/`：把自己的鍵寫在 repo 根目錄 `temp/i18n/<切片>.json`（`{ "<key>": { "EN": "…", "CH": "…" } }`），由整合者合併進 16 個資料夾。合併後 `Translate/` 是唯一真相，`temp/i18n/` 刪除。
- 繁中用台灣用語、原版譯名（技能名、職業名照原版 CH）。`%1`～`%9` 佔位、字面 `%` 寫 `%%`。

## 11. 效能預算

- 每 tick：榜單最多重排一個；`Sync.tick` 每秒最多送一次；`Exchange.tick` 每小時；輪詢每分鐘、每 tick 最多處理 8 位在線玩家。
- 客戶端每幀：追蹤面板只走排好的繪製指令；頭上的稱號只處理每 500 ms 挑出的候選人（每人幾次引擎查詢與兩次 `DrawStringCentre`）。實測（2026-10-24 E2E `title-mp --define perf=1`，畫面上 1 位戴稱號的玩家、GameProfiler 開關各 5 段 15 秒）：重畫介面的那幾幀多約 0.05 ms，攤到每幀約 0.013 ms；整幀時間的差距小於段與段之間的雜訊。
- 封包：`board` ≤ 約 4 KB；`state` ≤ 約 8 KB；`catalog` ≤ 64 KB（自訂成就多時分頁送）。所有清單都有列數上限。
- `Stats.add` 是熱路徑：不建 table、不組字串（稽核路徑除外）。報表掛點只比較快取的 dayKey 與加數字；只有開報表時才走訪帳號，一 tick 一張分表。

## 12. 測試

- 離線：`scripts/smoke_harness.lua` 照 Safehouse 形狀（`scripts/harness/env.lua`、`modules.lua`、`t_*.lua`）。每個伺服器模組至少一個情境，安全邊界要有反面斷言（不能加進度、非管理員被擋、超量被丟、身分不符被擋）。
- 實機：`pz-family-docs/e2e/MinidoracatQuestFor42/scenarios/`。至少：`quest-mp`（擊殺與製作推進每日任務、換任務、連續天數）、`achv-mp`（解鎖、通知、全服通知）、`board-mp`（兩個客戶端、名次、冷卻）、`exchange-mp`（帶 Economy、排隊與入帳）、`admin-mp`（門檻改動預覽、套用、復原、賽季改長度）、`ui-sp`（單機開視窗各頁截圖）。

## 13. 實作定案（和前文不同時以本節為準）

| 項目 | 定案 |
|---|---|
| 未知指令 | 回 `BAD_ARGS` |
| `Sync.provider(part, fn)` | `fn(acc, user, now, admin)` 依收件者自身的管理資格回傳 `state` 的該欄位；沒登記的欄位省略 |
| `catalog.overrides` | 送整份 `config.overrides`（含 `difficulty`） |
| 任務目標區間 | 一律陣列 `{ min, max }`（樣板與 `daily.pool`／`weekly.pool` 同形狀） |
| mutation 回覆 | 玩家 mutation 成功時 Server 先送 `result` 再送 `state`；query 成功不送 `result`，只送該查詢的推送 |
| Core 額外函式 | `Config.addHistory(actor, summary, changes, undoable)`、`Audit.recent(filter, max)`、`Sync.dirty(nil, part)`（所有開著視窗的人）、`Sync.broadcastToast(t, achiever)`、`Store.serverKey/path/writeLines/readLines`、`Clock.dayStartMs/shiftMs/civil` |
| `Boards.profileChanged(user)` | `anon` 或 `title` 改變後 Server 會呼叫；空操作。榜單快取只存帳號、數值與名次，`Boards.page` 送出每一列時即時讀該帳號的 `anon`／`title`，所以下一次 `board` 回覆就是新名字與稱號，不用重算。管理員隱藏仍走 `Boards.setHidden` → `dirtyAll` 重算 |
| 新手欄位 | `Store.account(user, true)` 建帳號時，`newbie.enabled` 沒關就一起建 `newbie`；`Store.account(user, true, true)`（只為發回積分而建）不建 |
| facade 分類 | pack 成就的 `life` 歸到 `job`；pack 任務主題不在 11 個主題時設 nil |
| facade 發布 | 全部伺服器模組的全域表都在才賦值 `v1` |
| `AdminRoles` | 逗號或分號分隔 |
| 賽季 `endMs` | `Store` 建表時留空，由 Seasons 計算 |
| 技能 | 42.21.0 可升級技能 35 個；技能類成就＝35 個技能＋技能總等級＋累計經驗 |
| 賽季稱號 | id `s<季數>_<kind>`（kind：`top1`、`top3`、`top10`、`first_<boardId>`），鍵 `IGUI_MQ_Title_season_<kind>`（`%1`＝季數） |
| 任務類統計 | 由 Systems 記錄，每分鐘上限 1000 |
| 玩家端改版（2026-12-12） | 導覽兩組＋餘額鈕、頁內錨點 `Window.select(id, anchor)`、捐獻卡搬到屍潮頁、積分頁三分頁；伺服器只多兩個欄位：`records.contracts` 每筆 `need`／`full`／`stake`（§5.11）、`state.hordes.fund.backPct`（§6.3）；偏好抽幾格改用 `Contract.LIMIT.PREF_SLOTS`（伺服器 `Quests.slots` 與每日頁同一個值） |
