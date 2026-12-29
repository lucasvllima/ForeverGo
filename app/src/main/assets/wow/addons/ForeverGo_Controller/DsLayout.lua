local ns = ForeverGoUI
if not (ns and ns.app) then return end

-- ForeverGo Nintendo 3DS Dual-Screen Layout & Bottom-Screen Dock Engine.
--
-- Hardened via dual Claude + Codex pre-device audit for WoW 1.60 Retail ARM64:
--   1. TOP SCREEN (0..W, 0..topH ~48%):
--        - 100% pure 3D WorldFrame — NEVER obstructed by Chat, Quests, Bags, Map, or menus!
--        - Compact top-right MinimapCluster & discreet party frames.
--   2. BOTTOM LEFT & RIGHT WINGS (0..wingW, W-wingW..W):
--        - Clear #000000 OLED area for Android's VirtualGamepadDeckView controls.
--   3. BOTTOM CENTER "3DS TOUCH SCREEN" (wingW..W-wingW, topH..H):
--        Independent, unprotected sibling roots parented directly to UIParent (NEVER parent/anchor
--        protected Blizzard frames to Cover or TabBar so nothing inherits implicit protection):
--          a) ForeverGoDsCover  (HIGH level 20, opaque #0B0D12, EnableMouse=true): visually covers
--             GamepadMainActionBarFrame underneath WITHOUT calling Hide() on protected combat frames!
--          b) Phase 2 Pages / Auto-docked Blizzard panels (HIGH level 30..34, below DIALOG so
--             GameMenuFrame & StaticPopup1..4 are NEVER obstructed by our 3DS chrome!).
--          c) ForeverGoDsTabBar (HIGH level 40): 3DS bezel tab strip (Acoes | Mapa | Bolsas | Missoes | Chat)
--             with live badges, 3DS hinge bevel, sound feedback, and [Topo/DS] + [X] controls.
--          d) Dual-screen Vendor mode: when MerchantFrame opens, Merchant auto-fits in Top Half while
--             3DS Bags opens automatically in the Bottom-Center screen for effortless tap-to-sell!
--          e) Combat-safe PLAYER_REGEN_DISABLED: clears stale panels & returns cleanly to Acoes so
--             your Crossbar is NEVER buried when combat starts.

local DsLayout = {}
ns.DsLayout = DsLayout

local PAD = 6
local TAB_H = 38
local SCAN_POLL_S = 0.10 -- 10 Hz panel discovery (cuts OnUpdate CPU/GC by ~85% vs 60 Hz)
local HUD_POLL_S = 0.50
local DRAG_SLOP = 8

local appValues = type(ns.app.appValues) == "table" and ns.app.appValues or {}
local dsTop = tonumber(appValues.dsTop) or 0.48
local dsCenter = tonumber(appValues.dsCenter) or 0.56
-- Start inactive until Android confirms full-screen 3DS via DS_ON so login/split transitions NEVER double-split!
local dsActive = false
if dsTop < 0.35 or dsTop > 0.65 then dsTop = 0.48 end
if dsCenter < 0.40 or dsCenter > 0.72 then dsCenter = 0.56 end

-- Shared safe utilities for DsBags.lua, DsQuests.lua, DsChat.lua ---------------------------
local U = {}
ns.DsUtil = U

-- Strings. The client reports one of these 10 locales (enGB uses enUS, esMX esES); same pattern as ForeverGo_Touch/Spellbook.lua.
local STRINGS = {
	enUS = {
		tabActions = "Actions", tabMap = "Map", tabBags = "Bags", tabQuests = "Quests", tabChat = "Chat", tabMenu = "Menu", top = "Top",
		quest = "Quest", waypoint = "Waypoint", poi = "Point of Interest", zone = "Zone", radar = "Radar", world = "World",
		dirN = "N", dirS = "S", dirW = "W", dirE = "E",
		tapSell = "Tap an item to sell", tapDetails = "Tap an item for details", useJunkTip = "Or use Junk in the header",
		dragScrollTip = "Drag to scroll | Tap Use to equip", bagPrefix = "Bag ", bagsCount = "Bags %d/%d", junkCount = "Junk (%d)",
		sort = "Sort", junk = "Junk", sell = "Sell", pick = "Pick", use = "Use",
		tapQuest = "Tap a quest for details", pinned = "Pinned", pin = "Pin", confirm = "Confirm?", abandon = "Abandon",
		readyCount = " ready", tracked = "Tracked", all = "All", readyTag = "READY",
		say = "Say", party = "Party", guild = "Guild", general = "General", type = "Type", endBtn = "End", chatHint = "Tap here to type in chat...",
		character = "Character", characterSub = "Gear and stats", talents = "Talents", talentsSub = "Tree and spec",
		spellbook = "Spellbook", spellbookSub = "Spells and abilities", professions = "Professions", professionsSub = "Crafts and recipes",
		achievements = "Achievements", achievementsSub = "Progress and titles", dungeons = "Dungeons", dungeonsSub = "Group finder",
		social = "Social", socialSub = "Friends and guild", menuOptions = "Menu / Options", menuOptionsSub = "ESC menu and settings",
		menuTitle = "3DS Menu", hintsOff = "Hints: Off", hintsOn = "Hints: On", inCombat = "In combat",
	},
	deDE = {
		tabActions = "Aktionen", tabMap = "Karte", tabBags = "Taschen", tabQuests = "Quests", tabChat = "Chat", tabMenu = "Menü", top = "Oben",
		quest = "Quest", waypoint = "Wegpunkt", poi = "Sehenswürdigkeit", zone = "Zone", radar = "Radar", world = "Welt",
		dirN = "N", dirS = "S", dirW = "W", dirE = "O",
		tapSell = "Item zum Verkaufen antippen", tapDetails = "Item für Details antippen", useJunkTip = "Oder nutze Müll oben",
		dragScrollTip = "Ziehen: scrollen | Nutzen: anlegen", bagPrefix = "Tasche ", bagsCount = "Taschen %d/%d", junkCount = "Müll (%d)",
		sort = "Sort.", junk = "Müll", sell = "Verk.", pick = "Nehm.", use = "Nutz.",
		tapQuest = "Quest für Details antippen", pinned = "Fixiert", pin = "Fixier.", confirm = "Sicher?", abandon = "Abbrech.",
		readyCount = " fertig", tracked = "Verfolgt", all = "Alle", readyTag = "FERTIG",
		say = "Sagen", party = "Gruppe", guild = "Gilde", general = "Allg.", type = "Tippen", endBtn = "Ende", chatHint = "Hier tippen für den Chat...",
		character = "Charakter", characterSub = "Ausrüstung & Werte", talents = "Talente", talentsSub = "Baum & Spezial.",
		spellbook = "Zauberbuch", spellbookSub = "Zauber & Fähigkeiten", professions = "Berufe", professionsSub = "Handwerk & Rezepte",
		achievements = "Erfolge", achievementsSub = "Fortschritt & Titel", dungeons = "Dungeons", dungeonsSub = "Gruppensuche",
		social = "Soziales", socialSub = "Freunde & Gilde", menuOptions = "Menü / Optionen", menuOptionsSub = "ESC-Menü & Einstell.",
		menuTitle = "3DS-Menü", hintsOff = "Tipps: Aus", hintsOn = "Tipps: An", inCombat = "Im Kampf",
	},
	frFR = {
		tabActions = "Actions", tabMap = "Carte", tabBags = "Sacs", tabQuests = "Quêtes", tabChat = "Chat", tabMenu = "Menu", top = "Haut",
		quest = "Quête", waypoint = "Repère", poi = "Point d'intérêt", zone = "Zone", radar = "Radar", world = "Monde",
		dirN = "N", dirS = "S", dirW = "O", dirE = "E",
		tapSell = "Touchez un objet pour vendre", tapDetails = "Touchez un objet pour les détails", useJunkTip = "Ou utilisez Gris en haut",
		dragScrollTip = "Glisser: défiler | Utiliser: équiper", bagPrefix = "Sac ", bagsCount = "Sacs %d/%d", junkCount = "Gris (%d)",
		sort = "Trier", junk = "Gris", sell = "Vendre", pick = "Prend.", use = "Util.",
		tapQuest = "Touchez une quête pour les détails", pinned = "Suivie", pin = "Suivre", confirm = "Confirmer ?", abandon = "Aband.",
		readyCount = " prête(s)", tracked = "Suivies", all = "Toutes", readyTag = "PRÊTE",
		say = "Dire", party = "Groupe", guild = "Guilde", general = "Général", type = "Écrire", endBtn = "Fin", chatHint = "Touchez ici pour écrire...",
		character = "Personnage", characterSub = "Équipement et stats", talents = "Talents", talentsSub = "Arbre et spé",
		spellbook = "Grimoire", spellbookSub = "Sorts et techniques", professions = "Métiers", professionsSub = "Artisanat et recettes",
		achievements = "Hauts faits", achievementsSub = "Progrès et titres", dungeons = "Donjons", dungeonsSub = "Recherche de groupe",
		social = "Social", socialSub = "Amis et guilde", menuOptions = "Menu / Options", menuOptionsSub = "Menu Échap et réglages",
		menuTitle = "Menu 3DS", hintsOff = "Aide: Off", hintsOn = "Aide: On", inCombat = "En combat",
	},
	esES = {
		tabActions = "Acciones", tabMap = "Mapa", tabBags = "Bolsas", tabQuests = "Misiones", tabChat = "Chat", tabMenu = "Menú", top = "Arriba",
		quest = "Misión", waypoint = "Marcador", poi = "Punto de interés", zone = "Zona", radar = "Radar", world = "Mundo",
		dirN = "N", dirS = "S", dirW = "O", dirE = "E",
		tapSell = "Toca un objeto para vender", tapDetails = "Toca un objeto para ver detalles", useJunkTip = "O usa Basura arriba",
		dragScrollTip = "Arrastra: desplaz. | Usar: equipar", bagPrefix = "Bolsa ", bagsCount = "Bolsas %d/%d", junkCount = "Basura (%d)",
		sort = "Ord.", junk = "Basura", sell = "Vender", pick = "Coger", use = "Usar",
		tapQuest = "Toca una misión para ver detalles", pinned = "Fijada", pin = "Fijar", confirm = "¿Confirmar?", abandon = "Abandonar",
		readyCount = " lista(s)", tracked = "Fijadas", all = "Todas", readyTag = "LISTA",
		say = "Decir", party = "Grupo", guild = "Herm.", general = "General", type = "Escribir", endBtn = "Fin", chatHint = "Toca aquí para escribir...",
		character = "Personaje", characterSub = "Equipo y atributos", talents = "Talentos", talentsSub = "Árbol y espec.",
		spellbook = "Libro hechizos", spellbookSub = "Hechizos y facultades", professions = "Profesiones", professionsSub = "Oficios y recetas",
		achievements = "Logros", achievementsSub = "Progreso y títulos", dungeons = "Mazmorras", dungeonsSub = "Buscador de grupos",
		social = "Social", socialSub = "Amigos y hermandad", menuOptions = "Menú / Opciones", menuOptionsSub = "Menú ESC y ajustes",
		menuTitle = "Menú 3DS", hintsOff = "Guías: Off", hintsOn = "Guías: On", inCombat = "En combate",
	},
	itIT = {
		tabActions = "Azioni", tabMap = "Mappa", tabBags = "Borse", tabQuests = "Missioni", tabChat = "Chat", tabMenu = "Menu", top = "Alto",
		quest = "Missione", waypoint = "Segnalino", poi = "Punto di interesse", zone = "Zona", radar = "Radar", world = "Mondo",
		dirN = "N", dirS = "S", dirW = "O", dirE = "E",
		tapSell = "Tocca un oggetto per vendere", tapDetails = "Tocca un oggetto per i dettagli", useJunkTip = "Oppure usa Scarti in alto",
		dragScrollTip = "Trascina: scorri | Usa: equipaggia", bagPrefix = "Borsa ", bagsCount = "Borse %d/%d", junkCount = "Scarti (%d)",
		sort = "Ord.", junk = "Scarti", sell = "Vendi", pick = "Prendi", use = "Usa",
		tapQuest = "Tocca una missione per i dettagli", pinned = "Fissata", pin = "Fissa", confirm = "Confermi?", abandon = "Abband.",
		readyCount = " pronte", tracked = "Seguite", all = "Tutte", readyTag = "PRONTA",
		say = "Parla", party = "Gruppo", guild = "Gilda", general = "Gen.", type = "Scrivi", endBtn = "Fine", chatHint = "Tocca qui per scrivere in chat...",
		character = "Personaggio", characterSub = "Equip. e statistiche", talents = "Talenti", talentsSub = "Albero e spec.",
		spellbook = "Grimorio", spellbookSub = "Incantesimi e abilità", professions = "Professioni", professionsSub = "Artigianato e ricette",
		achievements = "Imprese", achievementsSub = "Progressi e titoli", dungeons = "Spedizioni", dungeonsSub = "Ricerca gruppi",
		social = "Sociale", socialSub = "Amici e gilda", menuOptions = "Menu / Opzioni", menuOptionsSub = "Menu ESC e impost.",
		menuTitle = "Menu 3DS", hintsOff = "Aiuti: Off", hintsOn = "Aiuti: On", inCombat = "In combatt.",
	},
	ptBR = {
		tabActions = "Ações", tabMap = "Mapa", tabBags = "Bolsas", tabQuests = "Missões", tabChat = "Chat", tabMenu = "Menu", top = "Topo",
		quest = "Missão", waypoint = "Marcador", poi = "Ponto de Interesse", zone = "Zona", radar = "Radar", world = "Mundi",
		dirN = "N", dirS = "S", dirW = "O", dirE = "L",
		tapSell = "Toque em um item para vender", tapDetails = "Toque em um item para ver detalhes", useJunkTip = "Ou use Vender Lixo no topo",
		dragScrollTip = "Arraste para rolar | Toque em Usar para equipar", bagPrefix = "Bolsa ", bagsCount = "Bolsas %d/%d", junkCount = "Lixo (%d)",
		sort = "Org", junk = "Lixo", sell = "Vender", pick = "Pegar", use = "Usar",
		tapQuest = "Toque em uma missão para detalhes", pinned = "Fixada", pin = "Fixar", confirm = "Confirmar?", abandon = "Abandonar",
		readyCount = " pronta(s)", tracked = "Fixadas", all = "Todas", readyTag = "PRONTA",
		say = "Falar", party = "Grupo", guild = "Guilda", general = "Geral", type = "Digitar", endBtn = "Fim", chatHint = "Toque aqui para digitar no chat...",
		character = "Personagem", characterSub = "Equipamento e atributos", talents = "Talentos", talentsSub = "Árvore e especialização",
		spellbook = "Grimório", spellbookSub = "Magias e habilidades", professions = "Profissões", professionsSub = "Ofícios e receitas",
		achievements = "Conquistas", achievementsSub = "Progresso e títulos", dungeons = "Masmorras", dungeonsSub = "Localizador de grupos",
		social = "Social", socialSub = "Amigos e guilda", menuOptions = "Menu / Opções", menuOptionsSub = "Menu ESC e configurações",
		menuTitle = "Menu 3DS", hintsOff = "Dicas: Off", hintsOn = "Dicas: On", inCombat = "Em combate",
	},
	ruRU = {
		tabActions = "Действ.", tabMap = "Карта", tabBags = "Сумки", tabQuests = "Задания", tabChat = "Чат", tabMenu = "Меню", top = "Верх",
		quest = "Задание", waypoint = "Метка", poi = "Ориентир", zone = "Зона", radar = "Радар", world = "Мир",
		dirN = "С", dirS = "Ю", dirW = "З", dirE = "В",
		tapSell = "Нажмите на предмет для продажи", tapDetails = "Нажмите на предмет для описания", useJunkTip = "Или нажмите Хлам вверху",
		dragScrollTip = "Тяните: прокрутка | Исп.: надеть", bagPrefix = "Сумка ", bagsCount = "Сумки %d/%d", junkCount = "Хлам (%d)",
		sort = "Сорт.", junk = "Хлам", sell = "Прод.", pick = "Взять", use = "Исп.",
		tapQuest = "Нажмите на задание для описания", pinned = "Отсл.", pin = "Отсл.", confirm = "Точно?", abandon = "Отмен.",
		readyCount = " готово", tracked = "Отслеж.", all = "Все", readyTag = "ГОТОВО",
		say = "Сказать", party = "Группа", guild = "Гильдия", general = "Общий", type = "Ввод", endBtn = "Вниз", chatHint = "Нажмите, чтобы написать в чат...",
		character = "Персонаж", characterSub = "Снаряжение и статы", talents = "Таланты", talentsSub = "Древо и спец.",
		spellbook = "Заклинания", spellbookSub = "Заклинания и умения", professions = "Профессии", professionsSub = "Ремесла и рецепты",
		achievements = "Достижения", achievementsSub = "Прогресс и звания", dungeons = "Подземелья", dungeonsSub = "Поиск группы",
		social = "Общение", socialSub = "Друзья и гильдия", menuOptions = "Меню / Опции", menuOptionsSub = "Меню ESC и настройки",
		menuTitle = "Меню 3DS", hintsOff = "Подск.: Выкл", hintsOn = "Подск.: Вкл", inCombat = "В бою",
	},
	koKR = {
		tabActions = "행동", tabMap = "지도", tabBags = "가방", tabQuests = "퀘스트", tabChat = "대화", tabMenu = "메뉴", top = "상단",
		quest = "퀘스트", waypoint = "경유지", poi = "주요 지점", zone = "지역", radar = "레이더", world = "세계",
		dirN = "북", dirS = "남", dirW = "서", dirE = "동",
		tapSell = "판매할 아이템을 누르세요", tapDetails = "자세히 보려면 아이템을 누르세요", useJunkTip = "또는 상단의 잡템 버튼을 누르세요",
		dragScrollTip = "드래그: 스크롤 | 사용: 장착", bagPrefix = "가방 ", bagsCount = "가방 %d/%d", junkCount = "잡템 (%d)",
		sort = "정렬", junk = "잡템", sell = "판매", pick = "집기", use = "사용",
		tapQuest = "자세히 보려면 퀘스트를 누르세요", pinned = "추적 중", pin = "추적", confirm = "확인?", abandon = "포기",
		readyCount = " 완료", tracked = "추적 중", all = "전체", readyTag = "완료",
		say = "일반", party = "파티", guild = "길드", general = "공개", type = "입력", endBtn = "끝", chatHint = "여기를 눌러 대화 입력...",
		character = "캐릭터", characterSub = "장비 및 능력치", talents = "특성", talentsSub = "트리 및 전문화",
		spellbook = "마법책", spellbookSub = "주문 및 기술", professions = "전문 기술", professionsSub = "제작 및 도안",
		achievements = "업적", achievementsSub = "진행도 및 칭호", dungeons = "던전", dungeonsSub = "파티 찾기",
		social = "커뮤니티", socialSub = "친구 및 길드", menuOptions = "메뉴 / 설정", menuOptionsSub = "ESC 메뉴 및 설정",
		menuTitle = "3DS 메뉴", hintsOff = "도움말: 끔", hintsOn = "도움말: 켬", inCombat = "전투 중",
	},
	zhCN = {
		tabActions = "动作", tabMap = "地图", tabBags = "背包", tabQuests = "任务", tabChat = "聊天", tabMenu = "菜单", top = "上屏",
		quest = "任务", waypoint = "路径点", poi = "兴趣点", zone = "区域", radar = "雷达", world = "世界",
		dirN = "北", dirS = "南", dirW = "西", dirE = "东",
		tapSell = "点击物品出售", tapDetails = "点击物品查看详情", useJunkTip = "或点击顶部出售垃圾",
		dragScrollTip = "拖动滚动 | 点击使用装备", bagPrefix = "背包 ", bagsCount = "背包 %d/%d", junkCount = "垃圾 (%d)",
		sort = "整理", junk = "垃圾", sell = "出售", pick = "拾取", use = "使用",
		tapQuest = "点击任务查看详情", pinned = "已追踪", pin = "追踪", confirm = "确认?", abandon = "放弃",
		readyCount = " 已完成", tracked = "已追踪", all = "全部", readyTag = "完成",
		say = "说", party = "队伍", guild = "公会", general = "综合", type = "输入", endBtn = "底部", chatHint = "点击此处输入聊天内容...",
		character = "角色", characterSub = "装备与属性", talents = "天赋", talentsSub = "天赋树与专精",
		spellbook = "法术书", spellbookSub = "法术与技能", professions = "专业技能", professionsSub = "制造与配方",
		achievements = "成就", achievementsSub = "进度与头衔", dungeons = "地下城", dungeonsSub = "地下城查找器",
		social = "社交", socialSub = "好友与公会", menuOptions = "菜单 / 选项", menuOptionsSub = "ESC 菜单与设置",
		menuTitle = "3DS 菜单", hintsOff = "提示: 关", hintsOn = "提示: 开", inCombat = "战斗中",
	},
	zhTW = {
		tabActions = "動作", tabMap = "地圖", tabBags = "背包", tabQuests = "任務", tabChat = "聊天", tabMenu = "選單", top = "上螢幕",
		quest = "任務", waypoint = "路徑點", poi = "興趣點", zone = "區域", radar = "雷達", world = "世界",
		dirN = "北", dirS = "南", dirW = "西", dirE = "東",
		tapSell = "點擊物品出售", tapDetails = "點擊物品檢視詳情", useJunkTip = "或點擊頂部出售垃圾",
		dragScrollTip = "拖動捲動 | 點擊使用裝備", bagPrefix = "背包 ", bagsCount = "背包 %d/%d", junkCount = "垃圾 (%d)",
		sort = "整理", junk = "垃圾", sell = "出售", pick = "拿起", use = "使用",
		tapQuest = "點擊任務檢視詳情", pinned = "已追蹤", pin = "追蹤", confirm = "確認?", abandon = "放棄",
		readyCount = " 已完成", tracked = "已追蹤", all = "全部", readyTag = "完成",
		say = "說", party = "隊伍", guild = "公會", general = "綜合", type = "輸入", endBtn = "底部", chatHint = "點擊此處輸入聊天內容...",
		character = "角色", characterSub = "裝備與屬性", talents = "天賦", talentsSub = "天賦樹與專精",
		spellbook = "法術書", spellbookSub = "法術與技能", professions = "專業技能", professionsSub = "製造與配方",
		achievements = "成就", achievementsSub = "進度與頭銜", dungeons = "地城", dungeonsSub = "地城搜尋器",
		social = "社交", socialSub = "好友與公會", menuOptions = "選單 / 選項", menuOptionsSub = "ESC 選單與設定",
		menuTitle = "3DS 選單", hintsOff = "提示: 關", hintsOn = "提示: 開", inCombat = "戰鬥中",
	},
}
local LOCALE_ALIASES = { enGB = "enUS", esMX = "esES" }

U.STRINGS = STRINGS
function U.Strings(locale)
	local code = locale or (GetLocale and GetLocale()) or "enUS"
	return STRINGS[LOCALE_ALIASES[code] or code] or STRINGS.enUS
end
local LOC = U.Strings()
function U.L(key) return LOC[key] or STRINGS.enUS[key] or key end

function U.safeNum(v)
	if issecretvalue and issecretvalue(v) then return nil end
	if v == nil then return nil end
	return tonumber(v)
end

function U.safeStr(v)
	if issecretvalue and issecretvalue(v) then return nil end
	if type(v) == "string" then return v end
	return nil
end

function U.isForbidden(frame)
	if not frame then return true end
	if type(frame.IsForbidden) == "function" then
		local ok, res = pcall(frame.IsForbidden, frame)
		if not ok or res then return true end
	end
	return false
end

function U.isShown(frame)
	if U.isForbidden(frame) or type(frame.IsShown) ~= "function" then return false end
	local ok, res = pcall(frame.IsShown, frame)
	return ok and res == true
end

function U.safeName(frame)
	if U.isForbidden(frame) or type(frame.GetName) ~= "function" then return "" end
	local ok, name = pcall(frame.GetName, frame)
	return (ok and type(name) == "string") and name or ""
end

function U.canTouch(frame)
	if U.isForbidden(frame) then return false end
	if InCombatLockdown and InCombatLockdown() and type(frame.IsProtected) == "function" then
		local ok, prot = pcall(frame.IsProtected, frame)
		if not ok or prot then return false end
	end
	return true
end

function U.raw(frame, method, ...)
	if not frame then return end
	local fn = frame[method .. "Base"] or frame[method]
	if type(fn) == "function" then return fn(frame, ...) end
end

function U.call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c, d, e, f = pcall(fn, ...)
	if ok then return a, b, c, d, e, f end
end

function U.playClick()
	if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
		pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
end

-- Unified warm WoW obsidian-bronze palette shared across every 3DS page (replaces cold flat navy boxes).
U.THEME = {
	bg      = { 0.06, 0.055, 0.05, 0.99 },   -- Deep warm obsidian
	card    = { 0.11, 0.095, 0.08, 0.98 },   -- Leather-obsidian card
	bar     = { 0.08, 0.07,  0.06, 0.99 },   -- Header / footer / tab bar
	pill    = { 0.15, 0.13,  0.10, 0.98 },   -- Idle tactile button
	pillOn  = { 0.28, 0.21,  0.10, 0.99 },   -- Active / selected pill
	border  = { 0.36, 0.29,  0.19, 0.88 },   -- Warm bronze hairline
	gold    = { 0.98, 0.83,  0.34, 1.00 },   -- Active gold text/accent
	sub     = { 0.72, 0.67,  0.58, 1.00 },   -- Warm parchment secondary text
}

-- Create a warm WoW obsidian-bronze box with 1px bronze hairline border and subtle top highlight.
function U.styleBox(frame, bgR, bgG, bgB, bgA, bdR, bdG, bdB, bdA)
	local T = U.THEME
	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(bgR or T.bg[1], bgG or T.bg[2], bgB or T.bg[3], bgA or T.bg[4])
	frame._dsBg = bg
	if bdA and bdA > 0 then
		local r, g, b, a = bdR or T.border[1], bdG or T.border[2], bdB or T.border[3], bdA
		local top = frame:CreateTexture(nil, "BORDER")
		top:SetColorTexture(r, g, b, a)
		top:SetPoint("TOPLEFT", 0, 0)
		top:SetPoint("TOPRIGHT", 0, 0)
		top:SetHeight(1)
		local sheen = frame:CreateTexture(nil, "ARTWORK")
		sheen:SetColorTexture(1.0, 0.92, 0.72, 0.05)
		sheen:SetPoint("TOPLEFT", 1, -1)
		sheen:SetPoint("TOPRIGHT", -1, -1)
		sheen:SetHeight(1)
		local bot = frame:CreateTexture(nil, "BORDER")
		bot:SetColorTexture(r, g, b, a)
		bot:SetPoint("BOTTOMLEFT", 0, 0)
		bot:SetPoint("BOTTOMRIGHT", 0, 0)
		bot:SetHeight(1)
		local lft = frame:CreateTexture(nil, "BORDER")
		lft:SetColorTexture(r, g, b, a)
		lft:SetPoint("TOPLEFT", 0, 0)
		lft:SetPoint("BOTTOMLEFT", 0, 0)
		lft:SetWidth(1)
		local rgt = frame:CreateTexture(nil, "BORDER")
		rgt:SetColorTexture(r, g, b, a)
		rgt:SetPoint("TOPRIGHT", 0, 0)
		rgt:SetPoint("BOTTOMRIGHT", 0, 0)
		rgt:SetWidth(1)
	end
	return bg
end

function U.makePill(parent, text, w, h, onClick)
	local T = U.THEME
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	local bg = U.styleBox(b, T.pill[1], T.pill[2], T.pill[3], T.pill[4], T.border[1], T.border[2], T.border[3], 0.72)
	b._bg = bg
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1.0, 0.88, 0.48, 0.14)
	local font = (h and h >= 28) and "GameFontNormalSmall" or "GameFontHighlightSmall"
	local fs = b:CreateFontString(nil, "OVERLAY", font)
	fs:SetPoint("CENTER", 0, 0)
	fs:SetText(text)
	fs:SetTextColor(0.94, 0.90, 0.82)
	b._label = fs
	if onClick then b:SetScript("OnClick", onClick) end
	return b
end

-- Create a sleek thin scrollbar indicator on the right edge of a ScrollFrame.
function U.addScrollIndicator(scrollFrame)
	local track = scrollFrame:CreateTexture(nil, "OVERLAY")
	track:SetWidth(3)
	track:SetPoint("TOPRIGHT", scrollFrame, "TOPRIGHT", 0, -2)
	track:SetPoint("BOTTOMRIGHT", scrollFrame, "BOTTOMRIGHT", 0, 2)
	track:SetColorTexture(1, 1, 1, 0.08)

	local thumb = scrollFrame:CreateTexture(nil, "OVERLAY")
	thumb:SetWidth(3)
	thumb:SetColorTexture(0.95, 0.78, 0.26, 0.72)

	local function updateThumb()
		local maxS = U.safeNum(scrollFrame:GetVerticalScrollRange()) or 0
		local viewH = U.safeNum(scrollFrame:GetHeight()) or 100
		if maxS <= 2 or viewH <= 10 then
			track:Hide()
			thumb:Hide()
			return
		end
		track:Show()
		thumb:Show()
		local cur = U.safeNum(scrollFrame:GetVerticalScroll()) or 0
		local trackH = math.max(16, viewH - 4)
		local thumbH = math.max(18, math.min(trackH, trackH * (viewH / (viewH + maxS))))
		local frac = math.max(0, math.min(1, cur / maxS))
		local offset = frac * (trackH - thumbH)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOPRIGHT", scrollFrame, "TOPRIGHT", 0, -(2 + offset))
		thumb:SetHeight(thumbH)
	end

	scrollFrame._dsUpdateThumb = updateThumb
	return updateThumb
end

-- Shared one-finger drag-anywhere scrolling for both ScrollFrame AND its child item/quest buttons.
-- Distinguishes a clean tap (movement <= DRAG_SLOP) from a scroll drag (> DRAG_SLOP) and cancels cleanly on hide.
function U.attachDragScroll(widget, scrollFrame, onTap)
	if not (widget and scrollFrame) then return end
	local dragging, moved, startY, startScroll = false, false, 0, 0

	local function stopDrag()
		if not dragging then return end
		dragging = false
		widget:SetScript("OnUpdate", nil)
	end

	widget:SetScript("OnMouseDown", function()
		if not GetCursorPosition then return end
		local _, cy = GetCursorPosition()
		startY = U.safeNum(cy) or 0
		startScroll = U.safeNum(scrollFrame:GetVerticalScroll()) or 0
		dragging = true
		moved = false
		widget:SetScript("OnUpdate", function()
			if not dragging then return end
			local _, ny = GetCursorPosition()
			ny = U.safeNum(ny) or startY
			local sc = U.safeNum(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
			if sc <= 0 then sc = 1 end
			local dy = (ny - startY) / sc
			if not moved and math.abs(dy) >= DRAG_SLOP then moved = true end
			if moved then
				local maxS = U.safeNum(scrollFrame:GetVerticalScrollRange()) or 0
				scrollFrame:SetVerticalScroll(math.max(0, math.min(maxS, startScroll + dy)))
				if scrollFrame._dsUpdateThumb then scrollFrame._dsUpdateThumb() end
			end
		end)
	end)

	widget:SetScript("OnMouseUp", function(self, btn)
		local wasDrag = moved
		stopDrag()
		if not wasDrag and onTap then onTap(self, btn) end
	end)

	widget:SetScript("OnHide", stopDrag)
end

-- Arm a SecureActionButtonTemplate to fire on release even when ActionButtonUseKeyDown=1 (Slotless.Release pattern).
function U.armSecureButton(btn)
	if not btn then return end
	if btn.RegisterForClicks then pcall(btn.RegisterForClicks, btn, "LeftButtonUp") end
	if btn.SetAttribute then pcall(btn.SetAttribute, btn, "useOnKeyDown", false) end
end

-- Helper: bind a SecureActionButtonTemplate to click Blizzard's own micro/close button (zero taint!).
function U.bindSecureClick(btn, names, fallbackMacro)
	if not btn or (InCombatLockdown and InCombatLockdown()) then return end
	for i = 1, #names do
		local target = _G[names[i]]
		if target and not U.isForbidden(target) then
			pcall(function()
				btn:SetAttribute("type", "click")
				btn:SetAttribute("clickbutton", target)
				btn:SetAttribute("macrotext", nil)
			end)
			return true
		end
	end
	if fallbackMacro then
		pcall(function()
			btn:SetAttribute("type", "macro")
			btn:SetAttribute("clickbutton", nil)
			btn:SetAttribute("macrotext", fallbackMacro)
		end)
		return true
	end
	return false
end

-- Find a Blizzard panel's own close button (read-only, never writes onto the Blizzard frame).
function U.closeButtonOf(frame)
	if not frame or U.isForbidden(frame) then return nil end
	local name = U.safeName(frame)
	local ok, btn = pcall(function()
		return frame.CloseButton
			or frame.ClosePanelButton
			or (frame.BorderFrame and frame.BorderFrame.CloseButton)
			or (name ~= "" and _G[name .. "CloseButton"])
			or nil
	end)
	if ok and btn and not U.isForbidden(btn) then return btn end
	return nil
end

-- State -----------------------------------------------------------------------------------
local saved = setmetatable({}, { __mode = "k" })
local fittedOverlays = setmetatable({}, { __mode = "k" })
local expandedPanels = setmetatable({}, { __mode = "k" }) -- frame -> true when viewed in Top Half
local panelKeys = setmetatable({}, { __mode = "k" })      -- NEVER write fields onto Blizzard frames!
local applying = false
local editPaused = false
local activeTab = "actions" -- "actions" | "map" | "bags" | "quests" | "chat" | "menu"
local lastZones = nil
local pages = {} -- id -> { getFrame, layout, show, hide, restore, onDsApply }
local tabButtons = {}
local tabBadges = {}
local dockBar, hingeBevel, coverFrame, actionsBackdrop, expandBtn, closePanelHolder, activeBlizzPanel, activeExpandTarget
local secureCloseBtn, mapHelperBtn
local parkedTracker
local crossbarFitted = false
local vendorAutoOpenedBags = false
local actionsHudHidden = false
local gameMenuYielding = false
local hideGamepadHints = true
local cachedHintFrame = nil
local savedHintAlpha = nil
local layoutDockFrames -- forward declaration (used by expandBtn click handler)

local function editModeOpen()
	return U.isShown(_G.EditModeManagerFrame)
end

local function capture(frame)
	if not frame or saved[frame] or U.isForbidden(frame) then return end
	local points = {}
	local nPts = U.safeNum(frame.GetNumPoints and U.call(frame.GetNumPoints, frame)) or 0
	for i = 1, math.max(1, nPts) do
		local ok, p, rel, rp, x, y = pcall(frame.GetPoint, frame, i)
		if ok and p then
			points[#points + 1] = { p, rel, rp, U.safeNum(x) or 0, U.safeNum(y) or 0 }
		end
	end
	local scale = U.safeNum(frame.GetScale and frame:GetScale()) or 1
	local w = U.safeNum(frame.GetWidth and frame:GetWidth())
	local h = U.safeNum(frame.GetHeight and frame:GetHeight())
	local strataOk, strata = pcall(frame.GetFrameStrata, frame)
	local lvlOk, level = pcall(frame.GetFrameLevel, frame)
	local parOk, par = pcall(frame.GetParent, frame)
	local alphaOk, alpha = pcall(frame.GetAlpha, frame)
	local upOk, userPlaced = pcall(function() return frame.IsUserPlaced and frame:IsUserPlaced() end)
	saved[frame] = {
		parent = parOk and par or nil,
		strata = strataOk and strata or nil,
		level = lvlOk and U.safeNum(level) or nil,
		alpha = alphaOk and U.safeNum(alpha) or 1,
		userPlaced = upOk and userPlaced == true or false,
		scale = scale,
		w = w,
		h = h,
		points = points,
	}
end
U.capture = capture

local function restoreFrame(frame)
	local s = frame and saved[frame]
	if not s or not U.canTouch(frame) then return end
	pcall(function()
		if s.parent and frame.GetParent and frame:GetParent() ~= s.parent then
			frame:SetParent(s.parent)
		end
		if s.strata and frame.SetFrameStrata then
			U.raw(frame, "SetFrameStrata", s.strata)
		end
		if s.level and frame.SetFrameLevel then
			frame:SetFrameLevel(s.level)
		end
		if s.scale and s.scale > 0 then U.raw(frame, "SetScale", s.scale) end
		if s.points and #s.points > 0 then
			U.raw(frame, "ClearAllPoints")
			for i = 1, #s.points do
				local pt = s.points[i]
				U.raw(frame, "SetPoint", pt[1], pt[2], pt[3], pt[4], pt[5])
			end
		end
		if frame.SetAlpha and s.alpha then frame:SetAlpha(s.alpha) end
		if frame == _G.ChatFrame1 then
			if frame.SetUserPlaced then frame:SetUserPlaced(s.userPlaced) end
			if s.w and s.h and s.w > 0 and s.h > 0 then frame:SetSize(s.w, s.h) end
		end
	end)
	saved[frame] = nil
	expandedPanels[frame] = nil
	panelKeys[frame] = nil
end
U.restoreFrame = restoreFrame

-- Place a Blizzard frame at UIParent coordinates (x, y from `point`) with scale `scale`, using *Base C methods.
local function placeBlizz(frame, point, x, y, scale)
	if not U.canTouch(frame) then return false end
	capture(frame)
	local s = (scale and scale > 0.2) and scale or U.safeNum(frame.GetScale and frame:GetScale()) or 1
	pcall(function()
		if scale and scale > 0.2 then U.raw(frame, "SetScale", s) end
		U.raw(frame, "ClearAllPoints")
		U.raw(frame, "SetPoint", point, UIParent, point, x / s, y / s)
	end)
	return true
end

-- Real visual bounding box of `root` (and shown descendants unless `rootOnly` is true) in UIParent units.
local function visualBounds(root, maxDepth, rootOnly)
	if not U.isShown(root) then return nil end
	local uiScale = U.safeNum(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
	if uiScale <= 0 then uiScale = 1 end
	local uiW, uiH = ns.Screen()
	if not (uiW and uiH and uiW > 0 and uiH > 0) then return nil end

	if rootOnly then
		local ok, l, b, w, h = pcall(root.GetRect, root)
		l, b, w, h = U.safeNum(l), U.safeNum(b), U.safeNum(w), U.safeNum(h)
		if ok and l and b and w and h and w > 20 and h > 20 then
			local es = (U.safeNum(root.GetEffectiveScale and root:GetEffectiveScale()) or uiScale) / uiScale
			return l * es, b * es, (l + w) * es, (b + h) * es
		end
		return nil
	end

	local minL, minB, maxR, maxT
	local function visit(f, depth)
		if not f or depth > maxDepth then return end
		if not U.isShown(f) then return end
		local ok, l, b, w, h = pcall(f.GetRect, f)
		l, b, w, h = U.safeNum(l), U.safeNum(b), U.safeNum(w), U.safeNum(h)
		if ok and l and b and w and h and w > 4 and h > 4 then
			local es = (U.safeNum(f.GetEffectiveScale and f:GetEffectiveScale()) or uiScale) / uiScale
			local fl, fb, fr, ft = l * es, b * es, (l + w) * es, (b + h) * es
			if (fr - fl) < uiW * 0.94 and (ft - fb) < uiH * 0.88 then
				if not minL or fl < minL then minL = fl end
				if not minB or fb < minB then minB = fb end
				if not maxR or fr > maxR then maxR = fr end
				if not maxT or ft > maxT then maxT = ft end
			end
		end
		if depth < maxDepth and f.GetChildren then
			local cok, children = pcall(function() return { f:GetChildren() } end)
			if cok and children then
				for i = 1, #children do visit(children[i], depth + 1) end
			end
		end
	end
	visit(root, 0)
	if not minL then return nil end
	return minL, minB, maxR, maxT
end

-- Pure geometry math for 3DS dual-screen zones (in UIParent units W x H).
function DsLayout.ComputeZones(W, H, topFrac, centerFrac)
	local topH = H * topFrac
	local botH = H - topH
	local centerW = W * centerFrac
	local wingW = (W - centerW) * 0.5
	local tabH = TAB_H
	local contentTop = topH + tabH + 3 -- 3px dark 3DS hinge bevel above tab bar
	local contentBot = 4
	local contentH = math.max(100, H - contentTop - contentBot)
	local contentL = wingW + PAD
	local contentR = W - wingW - PAD
	local contentW = math.max(120, contentR - contentL)
	return {
		W = W, H = H,
		topH = topH, botH = botH,
		wingW = wingW,
		centerL = wingW,
		centerR = W - wingW,
		centerW = centerW,
		tabH = tabH,
		innerL = contentL,
		innerR = contentR,
		innerW = contentW,
		innerH = contentH,
		contentTop = contentTop,
		contentBot = contentBot,
		contentL = contentL,
		contentR = contentR,
		contentW = contentW,
		contentH = contentH,
	}
end

function DsLayout.IsActive() return dsActive end
function DsLayout.ActiveTab() return activeTab end
function DsLayout.Zones() return lastZones end

function DsLayout.RegisterPage(id, page)
	pages[id] = page
end

function DsLayout.SetBadge(id, text, r, g, b)
	local badge = tabBadges[id]
	if not badge then return end
	if text and text ~= "" then
		badge._fs:SetText(text)
		if r and g and b and (r > 0.4 or g > 0.4 or b > 0.4) then
			badge._bg:SetColorTexture(r, g, b, 0.95)
		else
			badge._bg:SetColorTexture(0.95, 0.78, 0.26, 0.95)
		end
		badge._fs:SetTextColor(0.08, 0.06, 0.03)
		local w = math.max(15, (#tostring(text) * 6) + 7)
		badge:SetWidth(w)
		badge:Show()
	else
		badge._fs:SetText("")
		badge:Hide()
	end
end

-- Detect Blizzard's bulky top-left Gamepad Hint / Help box once (zero taint, alpha-only toggle!).
local function findGamepadHintFrame(z)
	if cachedHintFrame and not U.isForbidden(cachedHintFrame) then return cachedHintFrame end
	if not (UIParent and UIParent.GetChildren) then return nil end
	local ok, children = pcall(function() return { UIParent:GetChildren() } end)
	if not (ok and children) then return nil end
	local uiScale = U.safeNum(UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
	if uiScale <= 0 then uiScale = 1 end
	for i = 1, #children do
		local f = children[i]
		if U.isShown(f) and not U.isForbidden(f) then
			local nm = U.safeName(f)
			if nm ~= "GamepadMainActionBarFrame" and not nm:find("^ForeverGo") and not nm:find("^ForeverywhereTouch") then
				local matched = (nm:find("Gamepad") and (nm:find("Hint") or nm:find("Help") or nm:find("Guide") or nm:find("Legend") or nm:find("Tutorial")))
				if not matched and f.GetRect then
					local rok, l, b, w, h = pcall(f.GetRect, f)
					l, b, w, h = U.safeNum(l), U.safeNum(b), U.safeNum(w), U.safeNum(h)
					if rok and l and b and w and h then
						local es = (U.safeNum(f.GetEffectiveScale and f:GetEffectiveScale()) or uiScale) / uiScale
						local fl, ft, fw, fh = l * es, (b + h) * es, w * es, h * es
						if fl < z.W * 0.12 and ft > z.botH + z.topH * 0.55 and fw >= 140 and fw <= z.W * 0.50 and fh >= 48 and fh <= z.topH * 0.55 then
							local regOk, regions = pcall(function() return { f:GetRegions() } end)
							if regOk and regions then
								for j = 1, #regions do
									local rg = regions[j]
									if rg and rg.GetObjectType and U.call(rg.GetObjectType, rg) == "FontString" then
										local txt = U.safeStr(U.call(rg.GetText, rg)) or ""
										if txt:find("Focar/Desfocar") or txt:find("alvo aliado") or txt:find("alvo inimigo")
											or txt:find("Corrida autom") or txt:find("Quadro anterior")
											or txt:find("Target Ally") or txt:find("Focus/Unfocus") or txt:find("Auto Run") then
											matched = true
											break
										end
									end
								end
							end
						end
					end
				end
				if matched then
					cachedHintFrame = f
					return f
				end
			end
		end
	end
	return nil
end

local function applyGamepadHintVisibility(z)
	local f = findGamepadHintFrame(z)
	if not (f and not U.isForbidden(f) and f.SetAlpha) then return end
	if hideGamepadHints then
		if savedHintAlpha == nil then
			local cur = U.safeNum(U.call(f.GetAlpha, f))
			savedHintAlpha = (cur and cur > 0.05) and cur or 1
		end
		pcall(f.SetAlpha, f, 0)
	else
		pcall(f.SetAlpha, f, savedHintAlpha or 1)
	end
end

function DsLayout.AreHintsHidden()
	return hideGamepadHints
end

function DsLayout.SetHintsHidden(hidden)
	hideGamepadHints = hidden and true or false
	if lastZones then applyGamepadHintVisibility(lastZones) end
end

-- Confine 3D WorldFrame strictly to the TOP SCREEN (0..topH).
local function applyWorldFrame(topFrac)
	if not WorldFrame then return end
	pcall(function()
		WorldFrame:ClearAllPoints()
		WorldFrame:SetAllPoints()
		local fullH = U.safeNum(WorldFrame:GetHeight())
		if not fullH or fullH <= 0 then fullH = U.safeNum(GetScreenHeight and GetScreenHeight()) or select(2, ns.Screen()) end
		if not fullH or fullH <= 0 then return end
		WorldFrame:ClearAllPoints()
		WorldFrame:SetPoint("TOPLEFT", nil, "TOPLEFT", 0, 0)
		WorldFrame:SetPoint("BOTTOMRIGHT", nil, "TOPRIGHT", 0, -(fullH * topFrac))
	end)
end

-- Keep top-right MinimapCluster compact and clean in the top 3D screen (unless 3DS Map Radar owns it).
local function applyTopMinimap(z)
	if pages["map"] and pages["map"].isRadar and pages["map"].isRadar() then return end
	local mm = _G.MinimapCluster
	if not (U.isShown(mm) and U.canTouch(mm)) then return end
	capture(mm)
	local mmH = U.safeNum(mm.GetHeight and mm:GetHeight()) or 200
	if mmH < 60 then mmH = 200 end
	local targetScale = math.max(0.55, math.min((z.topH * 0.40) / mmH, 0.76))
	placeBlizz(mm, "TOPRIGHT", -4, -4, targetScale)
end

-- Hide Blizzard's ObjectiveTrackerFrame cleanly via SetAlpha(0) — NEVER SetParent (avoids EditMode taint!).
local function parkBlizzardTracker()
	local frame = _G.ObjectiveTrackerFrame
	if not (frame and not U.isForbidden(frame)) then return end
	capture(frame)
	if frame.SetAlpha then pcall(frame.SetAlpha, frame, 0) end
end

-- Keep non-EditMode transient WoW banners strictly inside TOP SCREEN (leave EditMode-managed frames untouched to avoid taint!).
local function applyTopHud(z)
	local items = {
		{ name = "UIErrorsFrame",    point = "TOP", x = 0, y = -(z.topH * 0.12), scale = 0.85 },
		{ name = "ZoneTextFrame",    point = "TOP", x = 0, y = -(z.topH * 0.22), scale = 0.82 },
		{ name = "SubZoneTextFrame", point = "TOP", x = 0, y = -(z.topH * 0.30), scale = 0.82 },
		{ name = "RaidWarningFrame", point = "TOP", x = 0, y = -(z.topH * 0.34), scale = 0.80 },
	}
	for i = 1, #items do
		local it = items[i]
		local f = _G[it.name]
		if f and U.canTouch(f) then
			placeBlizz(f, it.point, it.x, it.y, it.scale)
		end
	end
end

-- Keep Party/Raid frames discreet in top-left of TOP SCREEN so healers can see group HP.
local function applyPartyFrames(z)
	local pf = _G.PartyFrame or _G.CompactPartyFrame
	if U.isShown(pf) and U.canTouch(pf) then
		local ph = U.safeNum(pf.GetHeight and pf:GetHeight()) or 160
		local maxH = math.max(80, z.topH * 0.46)
		local scale = math.max(0.52, math.min(maxH / math.max(ph, 80), 0.76))
		placeBlizz(pf, "TOPLEFT", 6, -44, scale)
	end
end

-- Actions tab HUD inside Bottom-Center content rect (below the 3DS Tab Bar): ---------------

local function applyXpBar(z)
	local xp = _G.MainStatusTrackingBarContainer
	if not (U.isShown(xp) and U.canTouch(xp)) then return 6 end
	capture(xp)
	local natW = U.safeNum(xp.GetWidth and xp:GetWidth()) or 570
	local natH = U.safeNum(xp.GetHeight and xp:GetHeight()) or 17
	if natW <= 10 then natW = 570 end
	if natH <= 2 then natH = 17 end
	local scale = math.min(z.contentW / natW, 0.96)
	placeBlizz(xp, "BOTTOM", 0, z.contentBot, scale)
	return natH * scale + z.contentBot + 4
end

local function applyUnitFrames(z)
	-- Bottom-screen Actions top band: dedicated generous space for PlayerFrame (+ Pet) — ~36-40% width!
	local bandH = math.min(z.contentH * 0.26, 86)
	local unitTop = z.contentTop + 4

	local pf = _G.PlayerFrame
	if pf and U.canTouch(pf) then
		local pw = U.safeNum(pf.GetWidth and pf:GetWidth()) or 232
		local ph = U.safeNum(pf.GetHeight and pf:GetHeight()) or 100
		if pw < 50 then pw = 232 end
		if ph < 20 then ph = 100 end
		local pScale = math.max(0.56, math.min((z.contentW * 0.44) / pw, (bandH * 0.88) / ph, 0.94))
		placeBlizz(pf, "TOPLEFT", z.contentL + 4, -unitTop, pScale)
	end

	-- TargetFrame lives in the lower-right of the TOP 3D SCREEN right above the hinge so your eyes never leave combat,
	-- and it stays visible even while checking Mapa, Bolsas, or Chat!
	local tf = _G.TargetFrame
	if tf and U.canTouch(tf) then
		local tw = U.safeNum(tf.GetWidth and tf:GetWidth()) or 232
		local th = U.safeNum(tf.GetHeight and tf:GetHeight()) or 100
		if tw < 50 then tw = 232 end
		if th < 20 then th = 100 end
		local tScale = math.max(0.62, math.min((z.W * 0.24) / tw, (z.topH * 0.24) / th, 0.88))
		placeBlizz(tf, "BOTTOMRIGHT", -math.max(10, z.wingW * 0.14), z.botH + 8, tScale)
	end

	return bandH
end

local function applyCrossbar(z, unitBandH, xpUsedH)
	local bar = _G.GamepadMainActionBarFrame
	if not (U.isShown(bar) and U.canTouch(bar)) then
		crossbarFitted = false
		return
	end
	capture(bar)

	local availW = z.contentW - 4
	local availH = math.max(88, z.contentH - unitBandH - xpUsedH - 4)

	local curScale = U.safeNum(bar.GetScale and bar:GetScale()) or 1
	if curScale <= 0 then curScale = 1 end
	local l, b, r, t = visualBounds(bar, 5, false)
	local visW, visH
	if l and r and b and t and (r - l) > 40 and (t - b) > 30 then
		visW = (r - l) / curScale
		visH = (t - b) / curScale
	else
		visW = U.safeNum(bar.GetWidth and bar:GetWidth()) or 580
		visH = U.safeNum(bar.GetHeight and bar:GetHeight()) or 220
		if visW < 100 then visW = 580 end
		if visH < 60 then visH = 220 end
	end

	local fitScale = math.max(0.45, math.min(availW / visW, availH / visH, 1.32))

	pcall(function()
		U.raw(bar, "SetScale", fitScale)
		U.raw(bar, "ClearAllPoints")
		local targetBottom = xpUsedH + math.max(0, (availH - visH * fitScale) * 0.5)
		U.raw(bar, "SetPoint", "BOTTOM", UIParent, "BOTTOM", 0, targetBottom / fitScale)

		local vl, vb, vr, vt = visualBounds(bar, 5, false)
		if vl and vr and vb and vt then
			local dx = (z.W * 0.5) - (vl + vr) * 0.5
			local dy = targetBottom - vb
			if math.abs(dx) > 2 or math.abs(dy) > 2 then
				U.raw(bar, "ClearAllPoints")
				U.raw(bar, "SetPoint", "BOTTOM", UIParent, "BOTTOM", dx / fitScale, (targetBottom + dy) / fitScale)
			end
		end
		crossbarFitted = true
	end)

	-- PlayerCastingBarFrame stays right at lower-center of the TOP 3D SCREEN above the hinge!
	local cast = _G.PlayerCastingBarFrame
	if cast and not cast.attachedToPlayerFrame and U.canTouch(cast) then
		local cw = U.safeNum(cast.GetWidth and cast:GetWidth()) or 208
		if cw < 40 then cw = 208 end
		local cScale = math.max(0.62, math.min((z.W * 0.30) / cw, 0.92))
		placeBlizz(cast, "BOTTOM", 0, z.botH + 10, cScale)
	end
end

-- 3DS Bottom-Screen Dock & Cover (independent sibling roots on UIParent) ------------------

local TABS = {
	{ id = "actions", label = U.L("tabActions") },
	{ id = "map",     label = U.L("tabMap") },
	{ id = "bags",    label = U.L("tabBags") },
	{ id = "quests",  label = U.L("tabQuests") },
	{ id = "chat",    label = U.L("tabChat") },
	{ id = "menu",    label = U.L("tabMenu") },
}

local function updateTabVisuals()
	local inCombat = InCombatLockdown and InCombatLockdown()
	local T = U.THEME
	for i = 1, #TABS do
		local id = TABS[i].id
		local btn = tabButtons[id]
		if btn then
			local isActive = (activeTab == id) and (not activeBlizzPanel or expandedPanels[activeBlizzPanel])
			if isActive then
				btn._bg:SetColorTexture(T.pillOn[1], T.pillOn[2], T.pillOn[3], 1)
				btn._bar:Show()
				btn._label:SetTextColor(T.gold[1], T.gold[2], T.gold[3])
			else
				btn._bg:SetColorTexture(T.bar[1], T.bar[2], T.bar[3], 0.98)
				btn._bar:Hide()
				if inCombat and id == "map" then
					btn._label:SetTextColor(0.38, 0.35, 0.31)
				else
					btn._label:SetTextColor(0.78, 0.73, 0.65)
				end
			end
		end
	end
end

local ACTIONS_HUD_FRAMES = {
	"GamepadMainActionBarFrame",
	"PlayerFrame",
	"MainStatusTrackingBarContainer",
	"SecondaryStatusTrackingBarContainer",
}

-- Combat-legal, zero-taint visual fade of the bottom Actions HUD when a Blizzard panel or 3DS page is open.
local function setActionsHudVisible(visible)
	local hidden = not visible
	if hidden == actionsHudHidden then return end
	actionsHudHidden = hidden
	local alpha = visible and 1 or 0
	for i = 1, #ACTIONS_HUD_FRAMES do
		local f = _G[ACTIONS_HUD_FRAMES[i]]
		if f and not U.isForbidden(f) and f.SetAlpha then
			pcall(U.raw, f, "SetAlpha", alpha)
		end
	end
	if actionsBackdrop then actionsBackdrop:SetShown(visible) end
end

-- Show Cover BEHIND Blizzard panels (LOW strata), CLEAR (transparent black void for Minimap/BattlefieldMap),
-- or ABOVE Crossbar for Phase 2 pages (HIGH strata) — NEVER calling SetFrameStrata/SetFrameLevel on Blizzard frames!
local function setCoverMode(mode)
	if not coverFrame then return end
	if mode == "off" then
		coverFrame:Hide()
		setActionsHudVisible(true)
	elseif mode == "clear" then
		-- Pure OLED black void behind low-strata Blizzard maps/minimap while keeping Actions HUD hidden via alpha=0.
		coverFrame:Hide()
		setActionsHudVisible(false)
	elseif mode == "blizz" then
		coverFrame:SetFrameStrata("LOW")
		coverFrame:SetFrameLevel(1)
		coverFrame:Show()
		setActionsHudVisible(false)
	else -- "page" (Phase 2 native 3DS pages at HIGH level 30)
		coverFrame:SetFrameStrata("HIGH")
		coverFrame:SetFrameLevel(20)
		coverFrame:Show()
		setActionsHudVisible(false)
	end
end

-- Sync our UIParent-hosted secure [X] close button out of combat — zero taint!
local function syncDockSecureButtons()
	if InCombatLockdown and InCombatLockdown() then return end
	local barShown = dockBar and dockBar:IsShown()

	if secureCloseBtn then
		local f = activeBlizzPanel
		local closeTarget = f and U.isShown(f) and ((f == _G.WorldMapFrame and _G.ForeverGoDsSecureWorldMap) or U.closeButtonOf(f)) or nil
		if barShown and closePanelHolder and closePanelHolder:IsShown() and closeTarget then
			pcall(function()
				secureCloseBtn:SetAttribute("type", "click")
				secureCloseBtn:SetAttribute("clickbutton", closeTarget)
				secureCloseBtn:SetAttribute("macrotext", nil)
				secureCloseBtn:ClearAllPoints()
				secureCloseBtn:SetAllPoints(closePanelHolder)
				secureCloseBtn:Show()
			end)
		else
			pcall(secureCloseBtn.Hide, secureCloseBtn)
		end
	end
end

-- Never call HideUIPanel or CloseButton:Click() from insecure Lua (taints Blizzard's UIPanel delegate!).
-- Closing Blizzard UIPanels is done strictly by our SecureActionButton [X] or controller B button.
function DsLayout.SelectTab(id, silent)
	if not dsActive then return end

	-- Tapping an already-active non-actions tab toggles back to Actions (classic 3DS feel).
	if id ~= "actions" and activeTab == id and (not activeBlizzPanel or expandedPanels[activeBlizzPanel]) then
		id = "actions"
	end

	if not silent then U.playClick() end

	activeTab = id
	local z = lastZones
	if not z then
		local W, H = ns.Screen()
		if W and H and W > 0 and H > 0 then z = DsLayout.ComputeZones(W, H, dsTop, dsCenter); lastZones = z end
	end

	for pid, page in pairs(pages) do
		if pid ~= id and page.hide then pcall(page.hide) end
	end

	if id == "actions" then
		if not activeBlizzPanel or expandedPanels[activeBlizzPanel] then setCoverMode("off") end
	else
		local page = pages[id]
		setCoverMode((page and page.coverMode) or "page")
		if page and page.show and z then pcall(page.show, z) end
	end
	updateTabVisuals()
end

local function ensureDockFrames()
	if dockBar or not CreateFrame then return end

	local T = U.THEME

	-- 0. Subtle 3px non-interactive 3DS warm-bronze hinge bezel right along the fold line
	hingeBevel = CreateFrame("Frame", "ForeverGoDsHingeBevel", UIParent)
	hingeBevel:SetFrameStrata("HIGH")
	hingeBevel:SetFrameLevel(39)
	local hbg = hingeBevel:CreateTexture(nil, "BACKGROUND")
	hbg:SetAllPoints()
	hbg:SetColorTexture(0.02, 0.02, 0.02, 1.0)
	local hline = hingeBevel:CreateTexture(nil, "OVERLAY")
	hline:SetColorTexture(0.55, 0.44, 0.26, 0.65)
	hline:SetPoint("BOTTOMLEFT", 0, 0)
	hline:SetPoint("BOTTOMRIGHT", 0, 0)
	hline:SetHeight(1)
	hingeBevel:Hide()

	-- 0b. Non-interactive warm obsidian-bronze tactical backdrop behind the Actions Crossbar (NEVER parents Blizzard frames!)
	actionsBackdrop = CreateFrame("Frame", "ForeverGoDsActionsBackdrop", UIParent)
	actionsBackdrop:SetFrameStrata("BACKGROUND")
	actionsBackdrop:SetFrameLevel(1)
	actionsBackdrop:EnableMouse(false)
	U.styleBox(actionsBackdrop, 0.05, 0.045, 0.04, 0.96, T.border[1], T.border[2], T.border[3], 0.52)
	actionsBackdrop:Hide()

	-- 1. Opaque 3DS bottom-screen Cover (warm obsidian-bronze)
	coverFrame = CreateFrame("Frame", "ForeverGoDsCover", UIParent)
	coverFrame:SetFrameStrata("HIGH")
	coverFrame:SetFrameLevel(20)
	coverFrame:EnableMouse(true)
	U.styleBox(coverFrame, T.bg[1], T.bg[2], T.bg[3], 1.0, T.border[1], T.border[2], T.border[3], 0.85)
	coverFrame:Hide()

	-- 2. Static 3DS Tab Bar (HIGH level 40 — ABOVE Cover/Pages, BELOW DIALOG so GameMenuFrame & StaticPopups are NEVER blocked!)
	dockBar = CreateFrame("Frame", "ForeverGoDsTabBar", UIParent)
	dockBar:SetFrameStrata("HIGH")
	dockBar:SetFrameLevel(40)
	dockBar:EnableMouse(true)
	U.styleBox(dockBar, T.bar[1], T.bar[2], T.bar[3], 0.99, T.border[1], T.border[2], T.border[3], 0.92)

	for i = 1, #TABS do
		local def = TABS[i]
		local b = CreateFrame("Button", nil, dockBar)
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(T.bar[1], T.bar[2], T.bar[3], 0.98)
		b._bg = bg

		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1.0, 0.88, 0.48, 0.10)

		local bar = b:CreateTexture(nil, "OVERLAY")
		bar:SetColorTexture(0.98, 0.80, 0.28, 1)
		bar:SetPoint("BOTTOMLEFT", 3, 0)
		bar:SetPoint("BOTTOMRIGHT", -3, 0)
		bar:SetHeight(3)
		bar:Hide()
		b._bar = bar

		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		fs:SetPoint("CENTER", 0, 1)
		fs:SetText(def.label)
		b._label = fs

		-- Compact filled gold pill badge in top-right corner of the tab
		local badge = CreateFrame("Frame", nil, b)
		badge:SetSize(16, 13)
		badge:SetPoint("TOPRIGHT", -2, -2)
		local bbg = badge:CreateTexture(nil, "BACKGROUND")
		bbg:SetAllPoints()
		bbg:SetColorTexture(0.95, 0.78, 0.26, 0.95)
		badge._bg = bbg
		local bfs = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bfs:SetPoint("CENTER", 0, 0)
		bfs:SetText("")
		badge._fs = bfs
		badge:Hide()
		tabBadges[def.id] = badge

		b:SetScript("OnClick", function() DsLayout.SelectTab(def.id) end)
		tabButtons[def.id] = b
	end

	-- Generous thumb-friendly Expand-to-Top / Return-to-DS and [X] close controls with 8u separation
	expandBtn = U.makePill(dockBar, U.L("top"), 50, TAB_H - 8, function()
		local target = activeExpandTarget or activeBlizzPanel
		if not target then return end
		U.playClick()
		expandedPanels[target] = not expandedPanels[target]
		panelKeys[target] = nil
		if lastZones and layoutDockFrames then layoutDockFrames(lastZones) end
	end)
	expandBtn._bg:SetColorTexture(0.20, 0.16, 0.11, 0.98)
	expandBtn:Hide()

	closePanelHolder = U.makePill(dockBar, "X", 36, TAB_H - 8, nil)
	closePanelHolder._bg:SetColorTexture(0.42, 0.14, 0.12, 0.98)
	closePanelHolder:Hide()

	-- Restricted SecureHandlerClickTemplate for WorldMapFrame (zero taint — NEVER call insecure ToggleWorldMap() from addon Lua!).
	if not _G.ForeverGoDsSecureWorldMap and not (InCombatLockdown and InCombatLockdown()) then
		mapHelperBtn = CreateFrame("Button", "ForeverGoDsSecureWorldMap", UIParent, "SecureHandlerClickTemplate")
		U.armSecureButton(mapHelperBtn)
		if _G.WorldMapFrame and mapHelperBtn.SetFrameRef then
			pcall(mapHelperBtn.SetFrameRef, mapHelperBtn, "worldmap", _G.WorldMapFrame)
		end
		pcall(mapHelperBtn.SetAttribute, mapHelperBtn, "_onclick", [[
			local m = self:GetFrameRef("worldmap")
			if m and not PlayerInCombat() then
				if m:IsShown() then m:Hide() else m:Show(true) end
			end
		]])
	end

	-- UIParent-hosted SecureActionButton overlay for [X] close panel (taint-free!)
	if not (InCombatLockdown and InCombatLockdown()) then
		secureCloseBtn = CreateFrame("Button", "ForeverGoDsClosePanelBtn", UIParent, "SecureActionButtonTemplate")
		secureCloseBtn:SetFrameStrata("HIGH")
		secureCloseBtn:SetFrameLevel(44)
		U.armSecureButton(secureCloseBtn)
		local chl = secureCloseBtn:CreateTexture(nil, "HIGHLIGHT")
		chl:SetAllPoints()
		chl:SetColorTexture(1, 1, 1, 0.14)
		secureCloseBtn:SetScript("PostClick", function() U.playClick() end)
		secureCloseBtn:Hide()
	end

	dockBar:Hide()
end

layoutDockFrames = function(z)
	ensureDockFrames()
	if not (dockBar and coverFrame) then return end

	-- Yield completely while Blizzard's GameMenuFrame (ESC) is visible so Logout/Quit/Options sit over a clean backdrop
	-- with ZERO Menu 3DS cards or TabBar bleeding underneath!
	if U.isShown(_G.GameMenuFrame) then
		gameMenuYielding = true
		dockBar:Hide()
		if hingeBevel then hingeBevel:Hide() end
		for _, page in pairs(pages) do if page.hide then pcall(page.hide) end end
		setCoverMode("page")
		syncDockSecureButtons()
		return
	end
	if gameMenuYielding then
		gameMenuYielding = false
		if activeTab == "actions" then
			if not activeBlizzPanel or expandedPanels[activeBlizzPanel] then setCoverMode("off") end
		else
			local page = pages[activeTab]
			setCoverMode((page and page.coverMode) or "page")
			if page and page.show then pcall(page.show, z) end
		end
	end

	if hingeBevel then
		hingeBevel:ClearAllPoints()
		hingeBevel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.centerL + 2, -z.topH)
		hingeBevel:SetSize(math.max(120, z.centerW - 4), 2)
		hingeBevel:Show()
	end

	if actionsBackdrop then
		actionsBackdrop:ClearAllPoints()
		actionsBackdrop:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.centerL + 2, -(z.contentTop - 1))
		actionsBackdrop:SetSize(math.max(120, z.centerW - 4), z.contentH + 2)
		actionsBackdrop:SetShown(not actionsHudHidden)
	end

	dockBar:ClearAllPoints()
	dockBar:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.centerL + 2, -(z.topH + 2))
	dockBar:SetSize(math.max(120, z.centerW - 4), z.tabH)
	dockBar:Show()

	local hasBlizz = activeBlizzPanel ~= nil and U.isShown(activeBlizzPanel)
	local hasExpand = activeExpandTarget ~= nil and U.isShown(activeExpandTarget)
	local rightReserved = hasBlizz and 100 or (hasExpand and 58 or 4)
	local availTabW = math.max(100, (z.centerW - 4) - rightReserved - 4)
	local eachW = availTabW / #TABS
	for i = 1, #TABS do
		local b = tabButtons[TABS[i].id]
		if b then
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", dockBar, "TOPLEFT", 2 + (i - 1) * eachW, -2)
			b:SetSize(math.max(28, eachW - 2), z.tabH - 4)
		end
	end

	if hasBlizz then
		closePanelHolder:ClearAllPoints()
		closePanelHolder:SetPoint("RIGHT", dockBar, "RIGHT", -4, 0)
		closePanelHolder:Show()
		expandBtn:ClearAllPoints()
		expandBtn:SetPoint("RIGHT", closePanelHolder, "LEFT", -8, 0)
		expandBtn._label:SetText(expandedPanels[activeExpandTarget] and "DS" or U.L("top"))
		expandBtn:Show()
	elseif hasExpand then
		closePanelHolder:Hide()
		expandBtn:ClearAllPoints()
		expandBtn:SetPoint("RIGHT", dockBar, "RIGHT", -4, 0)
		expandBtn._label:SetText(expandedPanels[activeExpandTarget] and "DS" or U.L("top"))
		expandBtn:Show()
	else
		expandBtn:Hide()
		closePanelHolder:Hide()
	end

	coverFrame:ClearAllPoints()
	coverFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", z.centerL + 2, -(z.contentTop - 1))
	coverFrame:SetSize(math.max(120, z.centerW - 4), z.contentH + 2)

	for _, page in pairs(pages) do
		if page.layout then pcall(page.layout, z) end
	end

	updateTabVisuals()
	syncDockSecureButtons()
end

-- Auto-docking Blizzard windows into the 3DS Bottom-Center Screen (or Top Half) -----------

local EXTRA_PANELS = {
	"WorldMapFrame",
	"SettingsPanel", "AddonList", "HelpFrame", "ChatConfigFrame", "KeyBindingFrame",
	"ContainerFrameCombinedBags", "ContainerFrame1", "ContainerFrame2", "ContainerFrame3",
	"ContainerFrame4", "ContainerFrame5", "ContainerFrame6",
	"StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
	"ProfessionsBookFrame", "ProfessionsFrame", "TradeSkillFrame",
	"QuestLogFrame", "QuestLogPopupDetailFrame",
	"CharacterFrame", "InspectFrame", "DressUpFrame",
	"SpellBookFrame", "PlayerSpellsFrame", "ClassTalentFrame", "PlayerTalentFrame", "TalentFrame",
	"ClassTrainerFrame", "MacroFrame", "CollectionsJournal", "EncounterJournal", "AchievementFrame", "CalendarFrame",
	"PVEFrame", "LFGParentFrame", "PVPUIFrame", "PVPFrame",
	"FriendsFrame", "RaidParentFrame", "CommunitiesFrame", "GuildFrame", "ChannelFrame",
	"MerchantFrame", "GossipFrame", "QuestFrame", "ItemTextFrame", "TaxiFrame", "FlightMapFrame",
	"MailFrame", "OpenMailFrame", "TradeFrame", "LootFrame", "StableFrame",
	"BankFrame", "GuildBankFrame", "AuctionHouseFrame", "AuctionFrame", "BlackMarketFrame",
}

local SKIP_OVERLAYS = {
	GamepadMainActionBarFrame = true,
	GameMenuFrame = true, -- Logout/Quit are protected; never touch.
	EditModeManagerFrame = true,
	WorldFrame = true,
	UIParent = true,
	MinimapCluster = true,
	ObjectiveTrackerFrame = true,
	ForeverGoDsTrackerClip = true,
	ForeverGoDsParkedTracker = true,
	ForeverGoDsCover = true,
	ForeverGoDsActionsBackdrop = true,
	ForeverGoDsTabBar = true,
	ForeverGoDsHingeBevel = true,
	BattlefieldMapFrame = true,
	ChatFrame1 = true,
	ChatFrame1EditBox = true,
	PlayerFrame = true,
	PetFrame = true,
	TargetFrame = true,
	FocusFrame = true,
	PartyFrame = true,
	CompactPartyFrame = true,
	CompactRaidFrameContainer = true,
	PlayerCastingBarFrame = true,
	MainStatusTrackingBarContainer = true,
	SecondaryStatusTrackingBarContainer = true,
	BuffFrame = true,
	DebuffFrame = true,
	GameTooltip = true,
	CinematicFrame = true,
	BarberShopFrame = true,
	PerksProgramFrame = true,
	PVPMatchScoreboard = true,
	PVPMatchResults = true,
}

-- Panels that use root bounds directly (avoids zoom/scroll child jitter on WorldMapFrame).
local ROOT_BOUNDS_ONLY = {
	WorldMapFrame = true,
}

-- Fit a Blizzard frame cleanly inside target rect using ONLY SetScale + ClearAllPoints + SetPoint (BlizzMove / Windows.lua rule:
-- NEVER touch SetFrameStrata/SetFrameLevel or write custom fields onto Blizzard frames!).
local function fitFrameInBox(frame, targetL, targetBot, targetW, targetH, maxScale)
	if not (U.isShown(frame) and U.canTouch(frame)) then return end
	capture(frame)
	fittedOverlays[frame] = true

	local name = U.safeName(frame)
	local rootOnly = ROOT_BOUNDS_ONLY[name] == true
	local curScale = U.safeNum(frame.GetScale and frame:GetScale()) or 1
	if curScale <= 0 then curScale = 1 end

	local visW, visH
	if rootOnly then
		visW = U.safeNum(frame.GetWidth and frame:GetWidth()) or 700
		visH = U.safeNum(frame.GetHeight and frame:GetHeight()) or 500
	else
		local l, b, r, t = visualBounds(frame, 4, false)
		if l and r and b and t and (r - l) > 50 and (t - b) > 40 then
			visW = (r - l) / curScale
			visH = (t - b) / curScale
		else
			visW = U.safeNum(frame.GetWidth and frame:GetWidth()) or 400
			visH = U.safeNum(frame.GetHeight and frame:GetHeight()) or 360
		end
	end
	if visW < 50 or visH < 40 then return end

	local fitS = math.max(0.32, math.min((targetW - 8) / visW, (targetH - 8) / visH, maxScale or 0.96))
	local cx = targetL + targetW * 0.5
	local cy = targetBot + targetH * 0.5

	pcall(function()
		U.raw(frame, "SetScale", fitS)
		U.raw(frame, "ClearAllPoints")
		U.raw(frame, "SetPoint", "CENTER", UIParent, "BOTTOMLEFT", cx / fitS, cy / fitS)
		if not rootOnly then
			local vl, vb, vr, vt = visualBounds(frame, 4, false)
			if vl and vr and vb and vt then
				local dx = cx - (vl + vr) * 0.5
				local dy = cy - (vb + vt) * 0.5
				if math.abs(dx) > 2.5 or math.abs(dy) > 2.5 then
					U.raw(frame, "ClearAllPoints")
					U.raw(frame, "SetPoint", "CENTER", UIParent, "BOTTOMLEFT", (cx + dx) / fitS, (cy + dy) / fitS)
				end
			end
		end
	end)
end

-- Positive-name-only detection for Blizzard's Gamepad Radial Menu (zero false positives on unrelated frames).
local function isGamepadRadialOrMenu(frame)
	if not U.isShown(frame) then return false end
	local name = U.safeName(frame)
	if name == "" or SKIP_OVERLAYS[name] or name:find("^ForeverGo") or name:find("^ForeverywhereTouch") then return false end
	if name:find("Gamepad") and (name:find("Menu") or name:find("Wheel") or name:find("Radial") or name:find("Ring") or name:find("Quick") or name:find("Shortcut")) then
		return true
	end
	if name:find("Radial") then return true end
	return false
end

-- Keep GameTooltip AND any open Blizzard dropdown/context menu strictly clear of the Left & Right OLED wings!
local function fitTooltip(z)
	local tip = _G.GameTooltip
	if U.isShown(tip) and U.canTouch(tip) then
		local ok, l, b, w, h = pcall(tip.GetRect, tip)
		l, b, w, h = U.safeNum(l), U.safeNum(b), U.safeNum(w), U.safeNum(h)
		if ok and l and b and w and h and w > 10 and h > 10 then
			local uiScale = U.safeNum(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
			local es = (U.safeNum(tip.GetEffectiveScale and tip:GetEffectiveScale()) or uiScale) / uiScale
			local fl, fb, fr = l * es, b * es, (l + w) * es
			if fb < z.botH + 4 and (fr > z.centerR - 4 or fl < z.centerL + 4) then
				pcall(function()
					tip:ClearAllPoints()
					tip:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -10, z.botH + 8)
				end)
			end
		end
	end

	-- Clamp classic DropDownList1/2, LibUIDropDownMenu, modern Menu popups, and Gamepad tracking/hint popups
	-- inside [z.contentL, z.contentR] x [z.contentBot, z.topH - z.tabH] whenever they open below the fold.
	local menus = { _G.DropDownList1, _G.DropDownList2, _G.L_DropDownList1, _G.L_DropDownList2 }
	local seenMenu = {}
	for i = 1, #menus do
		if menus[i] then seenMenu[menus[i]] = true end
	end
	if Menu and Menu.GetManager then
		local mgr = U.call(Menu.GetManager)
		local openMenu = mgr and mgr.GetOpenMenu and U.call(mgr.GetOpenMenu, mgr)
		if openMenu and not seenMenu[openMenu] then
			seenMenu[openMenu] = true
			menus[#menus + 1] = openMenu
		end
	end
	if UIParent and UIParent.GetChildren then
		local ok, children = pcall(function() return { UIParent:GetChildren() } end)
		if ok and children then
			for i = 1, #children do
				local ch = children[i]
				if ch and not seenMenu[ch] and not fittedOverlays[ch] and U.isShown(ch) and U.canTouch(ch) then
					local nm = U.safeName(ch)
					if not SKIP_OVERLAYS[nm] and not nm:find("^ForeverGo") and not nm:find("^ForeverywhereTouch") and not nm:find("^StaticPopup") and not nm:find("Cursor") then
						local looksLikePopup = nm:find("DropDown") or nm:find("Tracking")
						if not looksLikePopup and nm == "" then
							local sOk, st = pcall(ch.GetFrameStrata, ch)
							if sOk and (st == "DIALOG" or st == "FULLSCREEN_DIALOG" or st == "TOOLTIP") then
								looksLikePopup = true
							end
						end
						if looksLikePopup then
							seenMenu[ch] = true
							menus[#menus + 1] = ch
						end
					end
				end
			end
		end
	end
	local contentR = z.contentL + z.contentW
	local contentTopY = z.botH - z.tabH - 4
	for i = 1, #menus do
		local m = menus[i]
		if U.isShown(m) and U.canTouch(m) then
			local ok, l, b, w, h = pcall(m.GetRect, m)
			l, b, w, h = U.safeNum(l), U.safeNum(b), U.safeNum(w), U.safeNum(h)
			if ok and l and b and w and h and w > 20 and h > 16 then
				local uiScale = U.safeNum(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
				local es = (U.safeNum(m.GetEffectiveScale and m:GetEffectiveScale()) or uiScale) / uiScale
				local fl, fb, fr, ft = l * es, b * es, (l + w) * es, (b + h) * es
				if fb < z.botH + 4 and (fl < z.contentL - 2 or fr > contentR + 2 or fb < z.contentBot - 2 or ft > contentTopY + 2) then
					local mw, mh = fr - fl, ft - fb
					local maxW = math.max(80, z.contentW - 10)
					local maxH = math.max(60, z.contentH - 10)
					local curS = U.safeNum(m.GetScale and m:GetScale()) or 1
					if curS <= 0 then curS = 1 end
					local fitS = math.min(curS, maxW / math.max(mw / curS, 1), maxH / math.max(mh / curS, 1))
					local newW = (mw / curS) * fitS
					local newH = (mh / curS) * fitS
					local cx = (fl + fr) * 0.5
					local cy = (fb + ft) * 0.5
					cx = math.max(z.contentL + newW * 0.5 + 4, math.min(contentR - newW * 0.5 - 4, cx))
					cy = math.max(z.contentBot + newH * 0.5 + 4, math.min(contentTopY - newH * 0.5 - 4, cy))
					pcall(function()
						U.raw(m, "SetScale", fitS)
						U.raw(m, "ClearAllPoints")
						U.raw(m, "SetPoint", "CENTER", UIParent, "BOTTOMLEFT", cx / fitS, cy / fitS)
					end)
				end
			end
		end
	end
end

local function updateMapHeader()
	if not (mapHeader and mapHeader:IsShown()) then return end
	local zone = U.call(GetRealZoneText) or U.call(GetZoneText) or ""
	local sub = U.call(GetSubZoneText) or ""
	local label = (sub ~= "" and sub ~= zone) and (zone .. " - " .. sub) or zone
	if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
		local mapID = U.call(C_Map.GetBestMapForUnit, "player")
		local pos = mapID and U.call(C_Map.GetPlayerMapPosition, mapID, "player")
		if pos and pos.GetXY then
			local x, y = U.call(pos.GetXY, pos)
			x, y = U.safeNum(x), U.safeNum(y)
			if x and y and (x > 0 or y > 0) then
				label = ("%s  (%.1f, %.1f)"):format(label, x * 100, y * 100)
			end
		end
	end
	mapHeader._text:SetText(label)
end

local function dockBlizzPanel(f, z)
	if not (U.isShown(f) and U.canTouch(f)) then return end
	local name = U.safeName(f)
	local isPopup = name:find("^StaticPopup") ~= nil
	local isExpanded = expandedPanels[f] == true
	local tl, tb, tw, th
	if isExpanded or isPopup then
		tl, tb, tw, th = 10, z.botH + 6, z.W - 20, z.topH - 12
	else
		local extraBot = (f == _G.WorldMapFrame) and 20 or 2
		tl, tb, tw, th = z.contentL, z.contentBot + extraBot, z.contentW, z.contentH - extraBot
	end

	local rootOnly = ROOT_BOUNDS_ONLY[name] == true
	local l, b, r, t = visualBounds(f, 3, rootOnly)
	local outOfBox = (not l) or (l < tl - 4) or (r > tl + tw + 4) or (b < tb - 4) or (t > tb + th + 4)
	local modeKey = (isExpanded and "T" or "B") .. ":" .. math.floor(tw) .. "x" .. math.floor(th)
	if outOfBox or panelKeys[f] ~= modeKey then
		fitFrameInBox(f, tl, tb, tw, th, isExpanded and 0.94 or 0.96)
		panelKeys[f] = modeKey
	end
end

local function scanAndDockPanels(z)
	if InCombatLockdown and InCombatLockdown() then return end

	-- Dual-screen Vendor magic: MerchantFrame on Top Half + 3DS Bags on Bottom Screen!
	local merch = _G.MerchantFrame
	if U.isShown(merch) then
		if not vendorAutoOpenedBags then
			vendorAutoOpenedBags = true
			expandedPanels[merch] = true
			panelKeys[merch] = nil
			DsLayout.SelectTab("bags", true)
		end
	elseif vendorAutoOpenedBags then
		vendorAutoOpenedBags = false
		if merch then expandedPanels[merch] = nil; panelKeys[merch] = nil end
		if activeTab == "bags" then DsLayout.SelectTab("actions", true) end
	end

	local foundBottomPanel = nil
	local foundExpandable = nil
	local seen = {}

	local function consider(f)
		if not f or seen[f] then return end
		seen[f] = true
		if not U.isShown(f) then return end
		local name = U.safeName(f)
		if SKIP_OVERLAYS[name] or name:find("^ForeverGo") or name:find("^ForeverywhereTouch") then return end
		if vendorAutoOpenedBags and name:find("^ContainerFrame") then return end
		dockBlizzPanel(f, z)
		if not name:find("^StaticPopup") then
			if not foundExpandable then foundExpandable = f end
			if not expandedPanels[f] and f ~= _G.WorldMapFrame and not foundBottomPanel then
				foundBottomPanel = f
			end
		end
	end

	-- 1. All open UIPanelWindows frames (dialogs take priority over map!)
	if type(UIPanelWindows) == "table" then
		for name in pairs(UIPanelWindows) do
			if not SKIP_OVERLAYS[name] and name ~= "WorldMapFrame" then
				local f = _G[name]
				if U.isShown(f) then consider(f) end
			end
		end
	end

	-- 2. Extra dialogs, Settings, StaticPopups, LootFrame, Vendor, QuestFrame
	for i = 1, #EXTRA_PANELS do
		local name = EXTRA_PANELS[i]
		if name ~= "WorldMapFrame" then
			local f = _G[name]
			if U.isShown(f) then consider(f) end
		end
	end

	-- 3. WorldMapFrame docks cleanly whenever opened (via Mapa-Mundi or keybind), yielding DsMap temporarily.
	local map = _G.WorldMapFrame
	if U.isShown(map) then
		consider(map)
		if not foundBottomPanel and not expandedPanels[map] then foundBottomPanel = map end
	else
		if map and panelKeys[map] then
			panelKeys[map] = nil
			expandedPanels[map] = nil
		end
	end

	-- 4. Blizzard's Gamepad Radial Menu (positive name match only)
	if UIParent and UIParent.GetChildren then
		local ok, children = pcall(function() return { UIParent:GetChildren() } end)
		if ok and children then
			for i = 1, #children do
				local child = children[i]
				if not seen[child] and isGamepadRadialOrMenu(child) then
					consider(child)
				end
			end
		end
	end

	-- Clear stale expansion/cache entries for panels that were closed by the player
	for f in pairs(fittedOverlays) do
		if not U.isShown(f) then
			panelKeys[f] = nil
			expandedPanels[f] = nil
		end
	end

	local blizzPrimary = foundBottomPanel or foundExpandable
	local expandTarget = foundExpandable
	local changedActive = (blizzPrimary ~= activeBlizzPanel) or (expandTarget ~= activeExpandTarget)
	activeBlizzPanel = blizzPrimary
	activeExpandTarget = expandTarget

	if foundBottomPanel then
		for _, page in pairs(pages) do if page.hide then pcall(page.hide) end end
		setCoverMode("blizz")
	else
		if activeTab == "actions" then
			setCoverMode("off")
		else
			local page = pages[activeTab]
			setCoverMode((page and page.coverMode) or "page")
			local pf = page and page.getFrame and page.getFrame()
			if page and (not pf or not U.isShown(pf)) and page.show then
				pcall(page.show, z)
			end
		end
	end

	if changedActive then layoutDockFrames(z) end
	fitTooltip(z)
end

local function restoreAll()
	if InCombatLockdown and InCombatLockdown() then
		return ns.AfterCombat("ds-restore", restoreAll)
	end
	for _, page in pairs(pages) do
		if page.hide then pcall(page.hide) end
		if page.restore then pcall(page.restore) end
	end
	if dockBar then dockBar:Hide() end
	if hingeBevel then hingeBevel:Hide() end
	if actionsBackdrop then actionsBackdrop:Hide() end
	if cachedHintFrame and not U.isForbidden(cachedHintFrame) and cachedHintFrame.SetAlpha then
		pcall(cachedHintFrame.SetAlpha, cachedHintFrame, savedHintAlpha or 1)
	end
	setCoverMode("off")
	syncDockSecureButtons()
	if WorldFrame then
		pcall(function()
			WorldFrame:ClearAllPoints()
			WorldFrame:SetAllPoints()
		end)
	end
	local frames = {
		_G.MinimapCluster,
		_G.ObjectiveTrackerFrame,
		_G.ChatFrame1,
		_G.ChatFrame1EditBox,
		_G.PartyFrame,
		_G.CompactPartyFrame,
		_G.GamepadMainActionBarFrame,
		_G.PlayerFrame,
		_G.TargetFrame,
		_G.PlayerCastingBarFrame,
		_G.MainStatusTrackingBarContainer,
		_G.UIErrorsFrame,
		_G.ZoneTextFrame,
		_G.SubZoneTextFrame,
		_G.RaidWarningFrame,
		_G.BuffFrame,
		_G.TalkingHeadFrame,
		_G.AlertFrame,
		_G.GroupLootContainer,
	}
	for i = 1, #frames do restoreFrame(frames[i]) end
	for f in pairs(fittedOverlays) do restoreFrame(f) end
	fittedOverlays = setmetatable({}, { __mode = "k" })
	expandedPanels = setmetatable({}, { __mode = "k" })
	panelKeys = setmetatable({}, { __mode = "k" })
	activeBlizzPanel = nil
	activeExpandTarget = nil
	crossbarFitted = false
	vendorAutoOpenedBags = false
end

local function suspendForMovie()
	if not dsActive then return end
	if dockBar then dockBar:Hide() end
	if hingeBevel then hingeBevel:Hide() end
	if actionsBackdrop then actionsBackdrop:Hide() end
	setCoverMode("off")
	syncDockSecureButtons()
	for _, page in pairs(pages) do if page.hide then pcall(page.hide) end end
	if WorldFrame then
		pcall(function()
			WorldFrame:ClearAllPoints()
			WorldFrame:SetAllPoints()
		end)
	end
end

local function applyAll()
	if applying then return end
	local inCombat = InCombatLockdown and InCombatLockdown()
	if not dsActive or editModeOpen() then
		if inCombat then return ns.AfterCombat("ds-restore", restoreAll) end
		restoreAll()
		return
	end
	local W, H = ns.Screen()
	if not W or not H or W <= 0 or H <= 0 then return end

	applying = true
	pcall(function()
		local z = DsLayout.ComputeZones(W, H, dsTop, dsCenter)
		lastZones = z

		-- Unprotected 3DS chrome & WorldFrame can update immediately even on mid-combat folds!
		applyWorldFrame(dsTop)
		layoutDockFrames(z)

		if inCombat then
			ns.AfterCombat("ds-layout", applyAll)
			return
		end

		-- Never call SetCVar/SetTempCVar from addon Lua (Feel.lua rule: any CVar write from Lua taints Blizzard's reads
		-- and triggers ADDON_ACTION_FORBIDDEN on SetPreferredGamepadInteractTarget!).
		applyTopMinimap(z)
		applyTopHud(z)
		applyGamepadHintVisibility(z)
		parkBlizzardTracker()
		applyPartyFrames(z)

		local xpUsedH = applyXpBar(z)
		local unitBandH = applyUnitFrames(z)
		applyCrossbar(z, unitBandH, xpUsedH)

		for _, page in pairs(pages) do
			if page.onDsApply then pcall(page.onDsApply, z) end
		end
		if activeTab ~= "actions" and pages[activeTab] and pages[activeTab].show then
			setCoverMode(pages[activeTab].coverMode or "page")
			pcall(pages[activeTab].show, z)
		end

		scanAndDockPanels(z)
	end)
	applying = false
end

function ns.SetDsViewport(on, liveTop, liveCenter)
	local nextOn = on and true or false
	local geomChanged = false
	if type(liveTop) == "number" and liveTop >= 0.34 and liveTop <= 0.66 then
		if math.abs(liveTop - dsTop) > 0.005 then dsTop = liveTop; geomChanged = true end
	end
	if type(liveCenter) == "number" and liveCenter >= 0.40 and liveCenter <= 0.72 then
		if math.abs(liveCenter - dsCenter) > 0.005 then dsCenter = liveCenter; geomChanged = true end
	end
	local changed = (nextOn ~= dsActive) or geomChanged
	dsActive = nextOn
	if not changed and not dsActive then return end
	-- Invalidate cached panel geometry so open Blizzard panels refit smoothly to new top/center bounds.
	if geomChanged then
		for f in pairs(fittedOverlays) do panelKeys[f] = nil end
	end
	applyAll()
	if dsActive and C_Timer and C_Timer.After then
		C_Timer.After(0.5, function() if dsActive then applyAll() end end)
		C_Timer.After(1.5, function() if dsActive then applyAll() end end)
	end
end

local function scheduleReapply()
	if not dsActive then return end
	applyAll()
	if C_Timer and C_Timer.After then
		C_Timer.After(0.5, function() if dsActive then applyAll() end end)
		C_Timer.After(1.8, function() if dsActive then applyAll() end end)
	end
end

ns.Listen("PLAYER_ENTERING_WORLD", scheduleReapply)
ns.Listen("FWT_SCREEN", scheduleReapply)
ns.Listen("GROUP_ROSTER_UPDATE", function() if dsActive then applyAll() end end)
ns.Listen("PLAY_MOVIE", suspendForMovie)
ns.Listen("CINEMATIC_START", suspendForMovie)
ns.Listen("CINEMATIC_STOP", scheduleReapply)
ns.Listen("STOP_MOVIE", scheduleReapply)

-- Combat start: hide our Cover & Phase 2 pages and return cleanly to Actions (never call insecure Hide on UIPanels!).
ns.Listen("PLAYER_REGEN_DISABLED", function()
	if not dsActive then return end
	if secureCloseBtn then pcall(secureCloseBtn.Hide, secureCloseBtn) end
	activeBlizzPanel = nil
	activeExpandTarget = nil
	if activeTab ~= "actions" then
		DsLayout.SelectTab("actions", true)
	else
		setCoverMode("off")
		updateTabVisuals()
	end
	if lastZones then layoutDockFrames(lastZones) end
end)

-- Record exact blocked/forbidden function silently in SavedVariables for diagnostics (no chat spam in play).
local function onBlockedEvent(kind, addon, func)
	if addon == "ForeverGo_Controller" and ns.db then
		ns.db._dsLastBlocked = kind .. ":" .. tostring(func)
	end
end
ns.Listen("ADDON_ACTION_BLOCKED", function(addon, func) onBlockedEvent("blocked", addon, func) end)
ns.Listen("ADDON_ACTION_FORBIDDEN", function(addon, func) onBlockedEvent("forbidden", addon, func) end)

ns.Listen("PLAYER_REGEN_ENABLED", function()
	if not dsActive then return end
	updateTabVisuals()
	syncDockSecureButtons()
	if lastZones then pcall(scanAndDockPanels, lastZones) end
end)

-- Throttled 10 Hz panel docker + 0.5s HUD integrity check (also catches ESC in combat & late Crossbar).
if CreateFrame then
	local watcher = CreateFrame("Frame")
	local scanAcc, hudAcc = 0, 0
	watcher:SetScript("OnUpdate", function(_, elapsed)
		if not dsActive then return end

		-- Always yield TabBar + active page for ESC GameMenuFrame — even during combat!
		if dockBar then
			local gmOpen = U.isShown(_G.GameMenuFrame)
			if gmOpen and not gameMenuYielding then
				if lastZones then layoutDockFrames(lastZones) end
			elseif not gmOpen and gameMenuYielding and not editModeOpen() and lastZones then
				layoutDockFrames(lastZones)
			end
		end

		if InCombatLockdown and InCombatLockdown() then return end

		local dt = elapsed or 0
		scanAcc = scanAcc + dt
		if scanAcc >= SCAN_POLL_S then
			scanAcc = 0
			local em = editModeOpen()
			if em ~= editPaused then
				editPaused = em
				applyAll()
				return
			end
			if em then return end

			local W, H = ns.Screen()
			if W and H and W > 0 and H > 0 then
				local z = DsLayout.ComputeZones(W, H, dsTop, dsCenter)
				lastZones = z
				pcall(scanAndDockPanels, z)
			end
		end

		hudAcc = hudAcc + dt
		if hudAcc < HUD_POLL_S then return end
		hudAcc = 0
		if editModeOpen() then return end
		local tracker = _G.ObjectiveTrackerFrame
		local needReapply = false
		if tracker and not U.isForbidden(tracker) and tracker.GetAlpha then
			local ok, a = pcall(tracker.GetAlpha, tracker)
			if ok and (U.safeNum(a) or 0) > 0.05 then needReapply = true end
		end
		if not crossbarFitted and U.isShown(_G.GamepadMainActionBarFrame) then
			needReapply = true
		end
		if lastZones then applyGamepadHintVisibility(lastZones) end
		if needReapply then applyAll() end
	end)
end

if dsActive then scheduleReapply() end
