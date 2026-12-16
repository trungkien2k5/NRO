#!/usr/bin/env python3
"""Repair offline dispatch and UI bindings in the existing Unity source."""
from pathlib import Path
import sys

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
scripts = root / "Assets/Scripts"
def edit(path, changes):
    text = path.read_text(encoding="utf-8-sig")
    for old,new in changes:
        count = text.count(old)
        if count != 1:
            raise ValueError(f"{path}: expected one match, got {count}: {old[:110]!r}")
        text = text.replace(old,new,1)
    path.write_text(text,encoding="utf-8")
def insert_method(path, anchor, data):
    edit(path,[(anchor,data+"\n"+anchor)])

for client in ("Game1","Game2"):
    d = scripts / "Assembly-CSharp" / client
    edit(d/"OfflineDodge.cs",[
        ("GameCanvas.w - ButtonWidth - 7, GameCanvas.h - 91", "GameCanvas.w - ButtonWidth - 7, GameScr.OfflineDodgeTop(ButtonHeight)")])
    edit(d/"GameScr.cs",[
        ("private static int yTG;", "private static int yTG;\n\n\t\tinternal static int OfflineDodgeTop(int height) => Mathf.Max(5, Mathf.Min(GameCanvas.h - 125, yTG - height - 8));"),
    ])
    # Intercept the existing local ability entry points before network-only paths.
    p=d/"GameScr.cs"
    t=p.read_text()
    old="LocalTraining.TryCastSleepSkill(Char.myCharz(), skill))"
    assert t.count(old)==3,(client, t.count(old))
    t=t.replace(old,"LocalTraining.TryCastSleepSkill(Char.myCharz(), skill)\n                || LocalTraining.TryCastRuntimeSkill(Char.myCharz(), skill))")
    old="LocalTraining.TryCastSleepSkill(Char.myCharz(), Char.myCharz().myskill)) return;"
    assert t.count(old)==1
    t=t.replace(old,"LocalTraining.TryCastSleepSkill(Char.myCharz(), Char.myCharz().myskill)\n                    || LocalTraining.TryCastShield(Char.myCharz(), Char.myCharz().myskill)\n                    || LocalTraining.TryCastRuntimeSkill(Char.myCharz(), Char.myCharz().myskill))) return;")
    old="if (LocalTraining.TryCastImperialSword(Char.myCharz(), Char.myCharz().myskill)"
    assert t.count(old)==1
    t=t.replace(old,"if (Char.myCharz().npcFocus == null && Char.myCharz().itemFocus == null && (LocalTraining.TryCastImperialSword(Char.myCharz(), Char.myCharz().myskill)",1)
    old="if (Char.myCharz().taskMaint != null && Char.myCharz().taskMaint.taskId == 0)"
    assert t.count(old)==1
    t=t.replace(old,"if (!LocalTraining.IsPlaying && Char.myCharz().taskMaint != null && Char.myCharz().taskMaint.taskId == 0)",1)
    p.write_text(t)
    p=d/"Char.cs"
    t=p.read_text()
    edits=[
        ("myskill.lastTimeUseThisSkill = num;", "myskill.lastTimeUseThisSkill = num;\n                LocalTraining.MarkMeleeAura(this, myskill);"),
        ("LocalTraining.TryCastSleepSkill(this, myskill) || stone", "LocalTraining.TryCastSleepSkill(this, myskill) || LocalTraining.TryCastRuntimeSkill(this, myskill) || stone"),
        ("if (LocalTraining.TryCastImperialSword(this, myskill)) return;", "if (LocalTraining.TryCastImperialSword(this, myskill) || LocalTraining.TryCastRuntimeSkill(this, myskill)) return;"),
        ("LocalTraining.TryCastSleepSkill(this, myskill))) return;", "LocalTraining.TryCastSleepSkill(this, myskill) || LocalTraining.TryCastRuntimeSkill(this, myskill))) return;"),
        ("if (me && isPaintBag && statusMe != 14) LocalTraining.DodgePose(ref cf, ref cdir);", "if (me && isPaintBag && statusMe != 14) { LocalTraining.DodgePose(ref cf, ref cdir); LocalTraining.RuntimePose(ref cf, ref cdir); }"),
    ]
    for old,new in edits:
        assert t.count(old)==1,(client,old,t.count(old))
        t=t.replace(old,new,1)
    p.write_text(t)
    p=d/"LocalTraining.cs"
    edit(p,[
        ("economy?.Inventory(sale);","if (!playing || economy == null) return;\n            if (sale) economy.Inventory(true);\n            else OpenInventoryPanel();"),
        ("if (HasDisciple) disciple.TogglePorata(earring);","if (HasDisciple) disciple.TogglePorata(earring);\n            else OfflineEconomy.Message(\"Chưa có đệ tử để sử dụng vật phẩm này.\");"),
        ("if (location == 0 && (operation == 0 || operation == 1)) economy?.Unequip(index);","if (location == 0 && operation == 0) economy?.Unequip(index);\n            if (operation == 1) economy?.Discard(location, index);"),
        ("dodge.Reset(newGame: true);","dodge.Reset(newGame: true);\n                ResetRuntimeCombat(true);"),
        ("dodge.Reset(newGame: false);","dodge.Reset(newGame: false);\n            ResetRuntimeCombat(false);"),
        ("groups.addElement(new Command(\"Hành trang offline\", () => OpenBag()));","groups.addElement(new Command(\"Hành trang\", () => OpenBag()));\n            groups.addElement(new Command(\"Rương đồ\", OpenChest));"),
        ("if (npcId >= 10 && npcId <= 12)", "if (npcId == 3) { OpenChest(); return; }\n            if (npcId >= 10 && npcId <= 12)"),
        ("TickImperial(Char.myCharz(), now);","TickRuntimeCombat(Char.myCharz(), now);\n            TickImperial(Char.myCharz(), now);"),
        ("if (WaitingForRevive)\n            {\n                UpdatePlayer(now);","if (WaitingForRevive)\n            {\n                ResetRuntimeCombat(true);\n                UpdatePlayer(now);"),
        ("PaintImperialCombat(graphics);","PaintImperialCombat(graphics);\n            PaintRuntimeCombat(graphics);"),
        ("long damage = imperialHit ?? CalculateLocalDamage(attacker, skill);","MarkMeleeAura(attacker, skill);\n            long damage = imperialHit ?? CalculateLocalDamage(attacker, skill);"),
        ("Skill skill = player.myskill;\n            if (skill == null || Math.Abs", "Skill skill = player.myskill;\n            if (skill != null && IsRuntimeAttack(skill.template.id)) { TryCastRuntimeSkill(player, skill); return; }\n            if (skill == null || Math.Abs"),
        ("decimal hit = Math.Max(1m, (decimal)attacker.cDamFull * skill.damage / 100);","decimal hit = Math.Max(1m, (decimal)attacker.cDamFull * skill.damage / 100);\n            if (attacker.me && Focus.Clock < transformedUntil) hit = decimal.Floor(hit * (100m + transformedBonus) / 100m);"),
    ])
    insert_method(p,"        internal static void Save()",'''        // Local actions use one authoritative timer and one damage application per cast.
        private static Skill runtimeSkill;
        private static Mob runtimeTarget;
        private static float runtimeStarted, runtimeImpact, runtimeEnd, transformedUntil, meleeAuraUntil;
        private static int runtimeDirection, runtimeMap, runtimeX, runtimeY, transformedBonus;
        private static bool runtimeHit;
        private static bool IsRuntimeAttack(int id) => id == 1 || id == 24;
        internal static void MarkMeleeAura(Char player, Skill skill)
        {
            if (playing && player.me && skill?.template.id == 9)
                meleeAuraUntil = Focus.Clock + .45f;
        }
        private static void ResetRuntimeCombat(bool resetForm)
        {
            runtimeSkill = null;
            runtimeTarget = null;
            runtimeHit = false;
            meleeAuraUntil = 0f;
            if (resetForm) transformedUntil = 0f;
        }

        internal static bool TryCastRuntimeSkill(Char player, Skill skill)
        {
            if (!playing || !player.me || skill?.template == null) return false;
            int id = skill.template.id;
            if (!IsRuntimeAttack(id) && id != 27 && id != 10) return false;
            player.myskill = skill;
            if (pendingMap != null || !CanCastImperial(player) || IsDodging(player) || ImperialCasting) return true;
            if (runtimeSkill != null && Focus.Clock < runtimeEnd) return true;
            if (id != 27 && player.cHP == 1 && HasCharm(OfflineEconomy.Immortality))
            { OfflineEconomy.Message("Hồi máu để tiếp tục đánh."); return true; }
            if (id == 10)
            {
                if (player.mobFocus == null || player.mobFocus.hp <= 0 ||
                    global::System.Math.Abs(player.mobFocus.x - player.cx) > skill.dx + 16 ||
                    global::System.Math.Abs(player.mobFocus.y - player.cy) > skill.dy + 12)
                { OfflineEconomy.Message("Chọn mục tiêu trong tầm đánh."); return true; }
                long swordCost = (long)((decimal)player.cMPFull * skill.manaUse / 100m);
                if (player.cMP < swordCost) { OfflineEconomy.Message(mResources.NOT_ENOUGH_MP); return true; }
                if (mSystem.currentTimeMillis() - skill.lastTimeUseThisSkill < skill.coolDown)
                { skill.paintCanNotUseSkill = true; return true; }
                TryCastSwords(player); return true;
            }
            long now = mSystem.currentTimeMillis();
            if (now - skill.lastTimeUseThisSkill < skill.coolDown)
            {
                skill.paintCanNotUseSkill = true;
                return true;
            }
            long mana = skill.template.manaUseType == 1
                ? (long)((decimal)player.cMPFull * skill.manaUse / 100m)
                : skill.template.manaUseType == 2 ? global::System.Math.Max(0L, player.cMP - 1L) : skill.manaUse;
            if (player.cMP < mana) { OfflineEconomy.Message(mResources.NOT_ENOUGH_MP); return true; }
            Mob target = null;
            if (id != 27)
            {
                bool InRange(Mob m) => m != null && m.hp > 0 && actors.Contains(m)
                    && global::System.Math.Abs(m.x - player.cx) <= skill.dx + 16
                    && global::System.Math.Abs(m.y - player.cy) <= skill.dy + 12;
                if (InRange(player.mobFocus)) target = player.mobFocus;
                if (target == null)
                {
                    long nearest = long.MaxValue;
                    for (int i = 0; i < GameScr.vMob.size(); i++)
                    {
                        if (!(GameScr.vMob.elementAt(i) is Mob m) || !InRange(m)) continue;
                        long dx = m.x - player.cx, dy = m.y - player.cy, distance = dx * dx + dy * dy;
                        if (distance < nearest) { target = m; nearest = distance; }
                    }
                }
                if (target == null) { OfflineEconomy.Message("Chọn mục tiêu trong tầm đánh."); return true; }
            }
            player.cMP -= mana;
            if (!HasCharm(OfflineEconomy.Stamina)) player.cStamina = global::System.Math.Max(0, player.cStamina - 1);
            GameScr.gI().isInjureMp = true;
            GameScr.gI().twMp = 0;
            skill.lastTimeUseThisSkill = now;
            skill.paintCanNotUseSkill = false;
            if (id == 27)
            {
                // Original, data-driven timed energy form. No dependency on a server response.
                transformedUntil = Focus.Clock + Mathf.Clamp(skill.damage, 5, 120);
                transformedBonus = Mathf.Clamp(skill.damage, 0, 1000);
                OfflineEconomy.Message("Biến hình: tăng " + transformedBonus + "% sát thương trong " + Mathf.CeilToInt(transformedUntil - Focus.Clock) + " giây.");
                return true;
            }
            player.skillPaint = null;
            player.currentMovePoint = null;
            player.endMovePointCommand = null;
            player.vMovePoints.removeAllElements();
            player.cvx = player.cvy = 0;
            player.mobFocus = target;
            player.charFocus = null;
            runtimeDirection = target.x >= player.cx ? 1 : -1;
            player.cdir = runtimeDirection;
            runtimeSkill = skill;
            runtimeTarget = target;
            runtimeStarted = Focus.Clock;
            runtimeImpact = runtimeStarted + (id == 1 ? .32f : .55f);
            runtimeEnd = runtimeImpact + .18f;
            runtimeMap = TileMap.mapID;
            runtimeX = target.x;
            runtimeY = target.y - Mathf.Max(8, target.h / 2);
            runtimeHit = false;
            return true;
        }

        private static void TickRuntimeCombat(Char player, float now)
        {
            if (runtimeSkill == null) return;
            if (TileMap.mapID != runtimeMap || !CanCastImperial(player))
            { ResetRuntimeCombat(false); return; }
            if (!runtimeHit && now >= runtimeImpact)
            {
                runtimeHit = true;
                if (runtimeTarget != null && runtimeTarget.hp > 0 && actors.Contains(runtimeTarget))
                    ApplyLocalHit(runtimeTarget, runtimeSkill, player);
            }
            if (now >= runtimeEnd) ResetRuntimeCombat(false);
        }

        internal static void RuntimePose(ref int frame, ref int facing)
        {
            if (!playing || runtimeSkill == null || Focus.Clock >= runtimeEnd) return;
            facing = runtimeDirection;
            frame = 12;
        }

        private static void PaintRuntimeCombat(mGraphics g)
        {
            if (!playing) return;
            Char player = Char.myCharz();
            float now = Focus.Clock;
            bool melee = now < meleeAuraUntil;
            bool form = now < transformedUntil;
            if (melee || form)
            {
                int foot = player.cy, mid = player.cx;
                for (int i = 0; i < 22; i++)
                {
                    float phase = Mathf.Repeat(now * (melee ? 4.8f : 2.2f) + i * .137f, 1f);
                    float angle = i * 2.399963f + now * .7f;
                    int x = mid + Mathf.RoundToInt(Mathf.Cos(angle) * (12f + phase * 13f));
                    int y = foot - Mathf.RoundToInt(5f + phase * 47f);
                    g.setColor(melee ? (i % 3 == 0 ? 0xFF4732 : 0x990012) : (i % 3 == 0 ? 0xFFFFBA : 0xB78221), 1f - phase * .65f);
                    g.fillRect(x, y, 2 + i % 3, 4 + i % 7);
                }
            }
            if (runtimeSkill == null) return;
            float progress = Mathf.Clamp01((now - runtimeStarted) / (runtimeImpact - runtimeStarted));
            int fromX = player.cx + runtimeDirection * 10, fromY = player.cy - 19;
            int toX = Mathf.RoundToInt(Mathf.Lerp(fromX, runtimeX, progress));
            int toY = Mathf.RoundToInt(Mathf.Lerp(fromY, runtimeY, progress));
            int radius = runtimeSkill.template.id == 24 ? 9 : 5;
            for (int i = 0; i < 32; i++)
            {
                float t = i / 31f;
                int x = Mathf.RoundToInt(Mathf.Lerp(fromX, toX, t));
                int y = Mathf.RoundToInt(Mathf.Lerp(fromY, toY, t));
                g.setColor(0x2979DB, .52f);
                g.fillRect(x - radius, y - radius, radius * 2, radius * 2);
                g.setColor(0xCFF8FF, .9f);
                g.fillRect(x - radius / 2, y - radius / 2, radius, radius);
            }
        }

        private static void OpenInventoryPanel()
        {
            GameCanvas.menu.showMenu = false;
            GameCanvas.panel2 = null;
            GameCanvas.panel.lastTabIndex[0] = 1;
            GameCanvas.panel.setTypeMain();
            GameCanvas.panel.show();
        }

        private static void OpenChest()
        {
            GameCanvas.menu.showMenu = false;
            GameCanvas.panel2 = null;
            GameCanvas.panel.isBoxClan = false;
            GameCanvas.panel.lastTabIndex[2] = 0;
            GameCanvas.panel.setTypeBox();
            GameCanvas.panel.show();
        }

        internal static bool HandleInventoryAction(int action, object value)
        {
            if (!playing || economy == null || !(value is Item item)) return false;
            return economy.HandlePanelItem(action, item);
        }

        internal static void MoveLocalItem(sbyte type, int index)
        {
            if (economy == null) return;
            switch (type)
            {
                case 0: economy.MoveStorage(2, 1, index); break;
                case 1: economy.MoveStorage(1, 2, index); break;
                case 3: economy.MoveStorage(0, 2, index); break;
                case 4: economy.UseBag(index); break;
                case 5: economy.Unequip(index); break;
                default: OfflineEconomy.Message("Thao tác này chưa được nối với dữ liệu offline."); break;
            }
        }
        internal static void BuyLocalShopItem(Item item) => economy?.BuyShopItem(item);
        internal static void SellLocalItem(int where, int index) => economy?.SellItem(where, index);
''')
    p=d/"Service.cs"
    edit(p,[
        ("if (type == 4) LocalTraining.UseItem(0, 1, id);\n\t\t\t\tif (type == 5) LocalTraining.UseItem(0, 0, id);","LocalTraining.MoveLocalItem(type, id);"),
        ("LocalTraining.OpenBag(true);\n\t\t\t\treturn;","LocalTraining.SellLocalItem(type, id);\n\t\t\t\treturn;"),
    ])
    p=d/"Panel.cs"
    edit(p,[
        ("public void perform(int idAction, object p)\n        {","public void perform(int idAction, object p)\n        {\n            if (LocalTraining.HandleInventoryAction(idAction, p)) return;"),
        ("private void doFireShop()\n        {\n            currItem = null;","private void doFireShop()\n        {\n            if (LocalTraining.IsPlaying && Char.myCharz().arrItemShop != null && currentTabIndex >= 0\n                && currentTabIndex < Char.myCharz().arrItemShop.Length)\n            {\n                var rows = Char.myCharz().arrItemShop[currentTabIndex];\n                if (selected < 0 || selected >= rows.Length || rows[selected] == null) return;\n                Item choice = rows[selected];\n                currItem = choice;\n                var actions = new MyVector();\n                actions.addElement(new Command(choice.buyGold == 0 ? \"Nhận\" : \"Mua · \" + choice.buyGold + \" ngọc xanh\", () => LocalTraining.BuyLocalShopItem(choice)));\n                GameCanvas.menu.startAt(actions, X, (selected + 1) * ITEM_HEIGHT - cmy + yScroll);\n                addItemDetail(choice);\n                return;\n            }\n            currItem = null;"),
    ])
    p=d/"OfflineEconomy.cs"
    edit(p,[
        ("public Owned[] body;","public Owned[] body;\n            public Owned[] box;"),
        ("RestoreItems(wallet.body, player.arrItemBody);","RestoreItems(wallet.body, player.arrItemBody);\n            RestoreItems(wallet.box, player.arrItemBox);"),
        ("wallet.body = SaveItems(player.arrItemBody);","wallet.body = SaveItems(player.arrItemBody);\n            wallet.box = SaveItems(player.arrItemBox);"),
        ("shopData.offers.Where(offer => products[offer.item].type != 13 || IsMonthly(offer)).ToArray()", "shopData.offers.ToArray()"),
        ("            var products = shopData.items.ToDictionary(item => item.id);\n",""),
        ("if (IsMonthly(offer))\n                info += \"\\nCó hiệu lực ngay trong 30 ngày. Mua thêm sẽ nối hạn.\";","if (TimedCharmTicks(offer) > 0)\n                info += \"\\nCó hiệu lực ngay trong \" + offer.category + \". Mua thêm sẽ nối hạn.\";"),
        ("if (IsMonthly(offer))\n            {\n                wallet.gems -= offer.price;\n                ActivateCharm(offer.item);","if (TimedCharmTicks(offer) > 0)\n            {\n                wallet.gems -= offer.price;\n                ActivateCharm(offer.item, TimedCharmTicks(offer));"),
        ("ActivateCharm(item.template.id);","ActivateCharm(item.template.id, TimedCharmTicks(offers[item.itemId]));"),
        ("if (item == null || !offers.TryGetValue(item.itemId, out OfflineAdventureData.Offer offer))\n            {\n                return;\n            }","if (item == null || IsUnlimitedBean(item) || !offers.TryGetValue(item.itemId, out OfflineAdventureData.Offer offer))\n            {\n                Message(\"Không thể bán vật phẩm này.\");\n                return;\n            }"),
        ("EquipmentSlot(display) < 0 && !IsPorata(display.template.id))","EquipmentSlot(display) < 0 && !IsPorata(display.template.id) && !IsCrystal(display.template.id))"),
        ("Item display = CreateItem(offer, 1);", "Item display = CreateItem(offer, 1);\n            if (TimedCharmTicks(offer) == 0 && display.template.type != Item.TYPE_DAUTHAN\n                && EquipmentSlot(display) < 0 && !IsPorata(display.template.id) && !IsCrystal(display.template.id))\n            { GameCanvas.startOKDlg(\"Vật phẩm này hiện chưa có chức năng offline. Chưa trừ ngọc xanh.\"); return; }"),
    ])
    # Retain category choices only for shops with too many categories, use scrollable item rows.
    a="        internal void Shop(int npc, int tab = -1, int offset = 0)"
    b="        private static string PriceLabel"
    t=p.read_text(); start=t.index(a); stop=t.index(b,start)
    t=t[:start]+'''        internal void Shop(int npc, int tabId)
        {
            foreach (var offer in orderedOffers)
            {
                if (offer.npc != npc || offer.tab != tabId) continue;
                Shop(npc, offer.category);
                return;
            }
            GameCanvas.startOKDlg("Không tìm thấy danh mục cửa hàng.");
        }

        internal void Shop(int npc, string tab = null)
        {
            var groups = orderedOffers.Where(o => o.npc == npc && (tab == null || string.Equals(o.category, tab, StringComparison.OrdinalIgnoreCase)))
                .GroupBy(o => o.category, StringComparer.OrdinalIgnoreCase).ToArray();
            if (groups.Length == 0) { GameCanvas.startOKDlg("Cửa hàng chưa có hàng."); return; }
            if (tab == null && groups.Length > 4)
            {
                var choices = new MyVector();
                foreach (var group in groups)
                {
                    string groupId = group.Key;
                    choices.addElement(new Command(group.First().category, () => Shop(npc, groupId)));
                }
                choices.addElement(new Command("Bán đồ", () => Inventory(true)));
                GameCanvas.menu.startAt(choices, 0);
                return;
            }
            bool wide = GameCanvas.w > 2 * Panel.WIDTH_PANEL;
            player.arrItemShop = groups.Select(group => group.Select(o => CreateItem(o, 1)).ToArray()).ToArray();
            var tabs = groups.Select(group => new[] { group.First().category, string.Empty }).ToList();
            if (!wide) tabs.Add(mResources.inventory);
            GameCanvas.menu.showMenu = false;
            GameCanvas.panel2 = null;
            if (wide)
            {
                GameCanvas.panel2 = new Panel();
                GameCanvas.panel2.tabName[7] = new[] { new[] { string.Empty } };
                GameCanvas.panel2.setTypeBodyOnly();
                GameCanvas.panel2.show();
            }
            GameCanvas.panel.shopTabName = tabs.ToArray();
            GameCanvas.panel.tabName[1] = GameCanvas.panel.shopTabName;
            GameCanvas.panel.lastTabIndex[1] = 0;
            Panel.strWantToBuy = "Chọn vật phẩm để xem giá và thông tin";
            GameCanvas.panel.setTypeShop(0);
            GameCanvas.panel.show();
        }

        internal void BuyShopItem(Item item)
        {
            if (item == null || !offers.TryGetValue(item.itemId, out OfflineAdventureData.Offer offer)) return;
            ConfirmBuy(offer);
        }

'''+t[stop:]
    p.write_text(t)
    insert_method(p,"        private void RemoveOne(int index)",'''        private Item[] Storage(int where) => where == 0 ? player.arrItemBody
            : where == 1 ? player.arrItemBag : where == 2 ? player.arrItemBox : null;

        internal void MoveStorage(int from, int to, int index)
        {
            Item[] src = Storage(from), dst = Storage(to);
            if (src == null || dst == null || index < 0 || index >= src.Length || src[index] == null) return;
            Item item = src[index];
            if (IsUnlimitedBean(item)) { Message("Không thể chuyển vật phẩm cố định."); return; }
            if (from == 0 && LocalTraining.DiscipleFused) { Message("Hãy tách hợp thể trước."); return; }
            int target = Array.FindIndex(dst, entry => entry == null);
            if (item.template.isUpToUp && item.quantity <= 999)
            {
                int stack = Array.FindIndex(dst, entry => entry != null && entry.itemId == item.itemId
                    && (long)entry.quantity + item.quantity <= 999);
                if (stack >= 0)
                {
                    dst[stack].quantity += item.quantity;
                    src[index] = null;
                    LocalTraining.OnDiscipleItemRemoved(item);
                    progress.Remove(item);
                    if (from == 0) ApplyEquipment();
                    LocalTraining.Save();
                    return;
                }
            }
            if (target < 0) { Message(to == 2 ? "Rương đã đầy." : "Hành trang đã đầy."); return; }
            src[index] = null;
            dst[target] = item;
            item.indexUI = target;
            if (from == 1 && to != 1) LocalTraining.OnDiscipleItemRemoved(item);
            if (from == 0) ApplyEquipment();
            LocalTraining.Save();
        }

        internal void Discard(int where, int index)
        {
            Item[] slots = Storage(where);
            if (slots == null || index < 0 || index >= slots.Length || slots[index] == null) return;
            Item item = slots[index];
            if (IsUnlimitedBean(item) || (where == 0 && LocalTraining.DiscipleFused)) { Message("Không thể bỏ vật phẩm này lúc này."); return; }
            Confirm("Bỏ " + item.template.name + "?", () =>
            {
                if (slots[index] != item) return;
                if (where == 1) RemoveOne(index);
                else
                {
                    if (--item.quantity <= 0)
                    { slots[index] = null; progress.Remove(item); LocalTraining.OnDiscipleItemRemoved(item); }
                    if (where == 0) ApplyEquipment();
                }
                LocalTraining.Save();
            });
        }

        internal void SellItem(int where, int index)
        {
            if (where != 1) { Message("Đưa món đồ vào hành trang trước khi bán."); return; }
            if (index >= 0 && index < player.arrItemBag.Length) ConfirmSale(index);
        }

        internal bool HandlePanelItem(int action, Item item)
        {
            int bag = Array.IndexOf(player.arrItemBag, item);
            int body = Array.IndexOf(player.arrItemBody, item);
            int box = Array.IndexOf(player.arrItemBox, item);
            switch (action)
            {
                case 1000: if (box >= 0) MoveStorage(2, 1, box); return true;
                case 1001: if (bag >= 0) MoveStorage(1, 2, bag); return true;
                case 1002: if (body >= 0) MoveStorage(0, 2, body); return true;
                case 2000: case 2001:
                    if (bag >= 0) UseBag(bag); else if (body >= 0) Unequip(body);
                    player.setPartOld();
                    return true;
                case 2002: if (body >= 0) Unequip(body); return true;
                case 2003:
                    if (bag >= 0) Discard(1, bag); else if (body >= 0) Discard(0, body);
                    return true;
                case 3002: if (bag >= 0) ConfirmSale(bag); else Message("Đưa đồ vào hành trang trước khi bán."); return true;
                case 3000: case 3001: case 3004: BuyShopItem(item); return true;
                default: return false;
            }
        }
''')
    edit(d/"LocalImperialSword.cs", [("attack = player.cDamFull, oldPose", "attack = Focus.Clock < transformedUntil ? (long)global::System.Math.Min(long.MaxValue, (decimal)player.cDamFull * (100m + transformedBonus) / 100m) : player.cDamFull, oldPose")])
    p=d/"OfflineAccessories.cs"
    edit(p,[
        ("private static bool IsMonthly(OfflineAdventureData.Offer offer) => offer.category == \"Bùa 1 tháng\";","""private static long TimedCharmTicks(OfflineAdventureData.Offer offer)
        {
            if (offer.item != Wisdom && offer.item != Strength && offer.item != Toughness && offer.item != Prestige
                && offer.item != Immortality && offer.item != Stamina && offer.item != Magnet && offer.item != DiscipleCharm
                && offer.item != WisdomTriple && offer.item != WisdomQuadruple) return 0;
            switch (offer.category)
            {
                case "Bùa 1 giờ": return TimeSpan.FromHours(1).Ticks;
                case "Bùa 8 giờ": return TimeSpan.FromHours(8).Ticks;
                case "Bùa 1 tháng": return CharmDuration;
                default: return 0;
            }
        }"""),
        ("&& IsMonthly(offer);","&& TimedCharmTicks(offer) > 0;"),
        ("private void ActivateCharm(int item)","private void ActivateCharm(int item, long duration)"),
        ("Math.Min(CharmDuration, DateTime.MaxValue.Ticks - start)","Math.Min(duration, DateTime.MaxValue.Ticks - start)"),
    ])

# Original darkening/particle treatment using only procedurally painted shapes.
p=scripts/"ImperialSwordVisual.cs"
edit(p,[
    ("new Color(0.25f, 0.015f, 0.047f, cover * 0.48f)","new Color(0.018f, 0.008f, 0.018f, cover * 0.82f)"),
    ("new Color(0.83f, 0.11f, 0.21f, cover * 0.95f)","new Color(0.26f, 0.015f, 0.035f, cover * 0.48f)"),
    ("new Color(0.36f, 0.015f, 0.08f, cover * 0.69f)","new Color(0.10f, 0.007f, 0.02f, cover * 0.55f)"),
    ("""GUI.color = new Color(1f, 0.48f, 0.52f, rain * 0.65f);
                GUI.DrawTextureWithTexCoords(new Rect(0, 0, width * zoom, height * zoom), drops,
                    new Rect(age * 0.19f, age * 2.1f, width / 105f, height / 96f));""",
    """// Independent drops across the whole visible map, falling from top to bottom.
                int count = Mathf.Clamp(width / 4, 48, 120);
                for (int i = 0; i < count; i++)
                {
                    float speed = 150f + (i % 9) * 23f;
                    float y = Mathf.Repeat(age * speed + i * 43f, height + 32f) - 18f;
                    float x = Mathf.Repeat(i * 79.37f + y * .14f, width + 10f) - 5f;
                    float length = 10f + (i % 8) * 2f;
                    GUI.color = new Color(i % 3 == 0 ? .85f : .48f, .012f, .035f, rain * .88f);
                    GUI.DrawTexture(new Rect(x * zoom, y * zoom, (1 + i % 2) * zoom, length * zoom), Texture2D.whiteTexture);
                }"""),
    ("""            TeleportStreaks(origin, sky, age - 0.06f, zoom);
            Flash(origin, age - 0.03f, 30, new Color(0.58f, 0.88f, 1f), zoom);
            Flash(sky, age - Ascent + 0.025f, 36, new Color(0.56f, 0.88f, 1f), zoom);
            TeleportStreaks(sky, strike, age - Dive, zoom);
            Flash(sky, age - Dive, 39, new Color(0.50f, 0.86f, 1f), zoom);
            Flash(strike, age - Impact + 0.027f, 56, new Color(1f, 0.69f, 0.24f), zoom);""",
    """            Flash(origin, age - 0.03f, 22, new Color(0.6f, 0.04f, 0.07f), zoom);
            Flash(strike, age - Impact + 0.027f, 38, new Color(0.85f, 0.04f, 0.08f), zoom);"""),
])
print("Offline runtime maintenance applied to both clients.")

for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    p=d/"OfflineEconomy.cs"
    t=p.read_text()
    a=t.index("        internal void PayRevive()")
    b=t.index("        internal void Credit(",a)
    t=t[:a]+'''        internal void StartFreeWait()
        {
            if (Waiting) wallet.reviveDue = BeanClock + 10000L;
        }
        internal bool CompleteRevive(bool paid)
        {
            if (!Waiting || (paid && wallet.gems <= 0)) return false;
            wallet.reviveDue = 0;
            if (paid) wallet.gems--;
            UpdateBalance();
            return true;
        }
        private static string[] ShopLabel(string title)
        {
            switch (title)
            {
                case "Shop Biến hình": return new[] {"Biến", "hình"};
                case "Shop đeo lưng": return new[] {"Đeo", "lưng"};
                case "Shop linh thú": return new[] {"Linh", "thú"};
                case "Shop đặt biệt": case "Sách Đặc biệt": return new[] {"Đặc", "biệt"};
                case "Cửa hàng Whis": return new[] {"Cửa hàng", "Whis"};
                case "Bùa 1 tháng": return new[] {"Bùa", "30 ngày"};
                case "Bùa 1 giờ": return new[] {"Bùa", "1 giờ"};
                case "Bùa 8 giờ": return new[] {"Bùa", "8 giờ"};
            }
            int space = title.IndexOf(' ');
            return space < 0 ? new[] {title, ""} : new[] {title.Substring(0, space), title.Substring(space + 1)};
        }
''' +t[b:]
    p.write_text(t)
    edit(p,[("Math.Min(15L, (wallet.reviveDue","Math.Min(10L, (wallet.reviveDue"),
        ("wallet.reviveDue = BeanClock + 15000L;","wallet.reviveDue = BeanClock + 10000L;"),
        ("if (tab == null && groups.Length > 4)", "if (tab == null && groups.Length > (GameCanvas.w > 2 * Panel.WIDTH_PANEL ? 5 : 4))"),
        ("new[] { group.First().category, string.Empty }","ShopLabel(group.First().category)"),
        ("GameCanvas.panel2.tabName[7] = new[] { new[] { string.Empty } };","GameCanvas.panel2.tabName[7] = new[] { new[] { mResources.trangbi, string.Empty } };")])
    edit(d/'Panel.cs',[
        ("public void setTypeMain()\n        {",'''public void setTypeMain()
        {
            if (LocalTraining.IsPlaying) tabName[0] = mainTabName = mResources.mainTab2;'''),
        ("if (currentTabIndex == 3 && mainTabName.Length != 4)", "if (type == 0 && currentTabIndex == 3 && mainTabName.Length != 4)"),
        ("clanReport = mResources.findingClan;\n                Service.gI().searchClan(string.Empty);",'''clanReport = LocalTraining.IsPlaying ? "Bang hội cần kết nối máy chủ" : mResources.findingClan;
                if (!LocalTraining.IsPlaying) Service.gI().searchClan(string.Empty);''')])
    edit(d/"GameScr.cs",[("if (LocalTraining.WaitingForRevive) return;", "if (LocalTraining.ReadPanelInput()) return;")])
    p=d/"LocalTraining.cs"
    t=p.read_text()
    a=t.index("                int y = GameCanvas.h / 2;", t.index("internal static void PaintDodgeButton"))
    b=t.index("            dodge.PaintButton(g);",a)
    t=t[:a]+'''                PaintRevive(g);
                return;
            }
            if (MenuReady())
            {
                if (GameScr.imgMenu != null) g.drawImage(GameScr.imgMenu, 17, 65, 3);
                else for (int i = 0; i < 10; i++)
                {
                    g.setColor(0xF99C28);
                    g.fillRect(9 + i, 56 + i, 1, 19 - 2 * i);
                }
            }
'''+t[b:]
    a=t.index("                if (economy.ReviveSeconds > 0) return;")
    b=t.index("                return;",a)
    t=t[:a]+'''                if (waitChosen && economy.ReviveSeconds == 0) Revive(false, false);
'''+t[b:]
    p.write_text(t)
    edit(p,[("                    economy.BeginRevive();",'''                    waitChosen = false;
                    GameCanvas.menu.showMenu = false;
                    GameCanvas.panel.isShow = false;
                    GameCanvas.panel2 = null;
                    GameCanvas.clearAllPointerEvent();
                    economy.BeginRevive();'''),
        ("                playing = true;\n                recoverAt",'''                GameCanvas.panel.tabName[0] = GameCanvas.panel.mainTabName = mResources.mainTab2;
                waitChosen = false;
                playing = true;
                recoverAt''')])
    insert_method(p,"        private static void UpdatePlayer(float now)",'''        private static bool waitChosen;
        private static bool MenuReady() => GameCanvas.currentDialog == null && !GameCanvas.menu.showMenu
            && !GameCanvas.panel.isShow && !ChatTextField.gI().isShow && ChatPopup.currChatPopup == null
            && ChatPopup.serverChatPopUp == null;
        private static Rect ReviveButton(int i) => new Rect(GameCanvas.w / 2 - 89, GameCanvas.h / 2 - 43 + 32*i, 178, 29);
        private static void PaintRevive(mGraphics g)
        {
            int seconds = waitChosen && economy.Waiting ? economy.ReviveSeconds : 10;
            int mid = GameCanvas.w / 2;
            g.setColor(0x10162D, .7f);
            g.fillRect(0, 0, GameCanvas.w, GameCanvas.h);
            for (int i = 0; i < 3; i++)
            {
                Rect r = ReviveButton(i);
                g.setColor(i == 0 && Gems <= 0 ? 0x515766 : i == 1 && waitChosen ? 0x287344 : 0x8C4920);
                g.fillRect((int)r.x, (int)r.y, 178, 29);
                string label = i == 0 ? (Gems > 0 ? "Hồi sinh tại chỗ · 1 ngọc" : "Tại chỗ · thiếu 1 ngọc")
                    : i == 1 ? (waitChosen ? "Đang chờ · " : "Hồi sinh sau ") + seconds + "s · miễn phí" : "Về nhà ngay";
                mFont.tahoma_7b_white.drawString(g, label, mid, (int)r.y + 8, mFont.CENTER);
            }
        }
        internal static bool ReadPanelInput()
        {
            if (!playing) return false;
            if (!GameCanvas.isPointerJustRelease || !MenuReady()) return WaitingForRevive;
            var point = new Vector2(GameCanvas.px, GameCanvas.py);
            if (WaitingForRevive)
            {
                GameCanvas.clearAllPointerEvent();
                if (ReviveButton(0).Contains(point)) Revive(true, false);
                else if (ReviveButton(1).Contains(point))
                {
                    if (!waitChosen) economy.StartFreeWait();
                    waitChosen = true;
                }
                else if (ReviveButton(2).Contains(point)) Revive(false, true);
                return true;
            }
            if (!new Rect(0, 49, 34, 32).Contains(point)) return false;
            GameCanvas.clearAllPointerEvent();
            GameCanvas.panel2 = null;
            GameCanvas.panel.lastTabIndex[0] = 0;
            GameScr.gI().actMenu();
            return true;
        }
        private static void Revive(bool paid, bool home)
        {
            if (!economy.CompleteRevive(paid)) return;
            var player = Char.myCharz();
            player.isDie = player.isLockMove = false;
            player.statusMe = 1;
            player.cHP = player.cHPNew = player.cHPFull;
            player.cMP = player.cMPFull;
            player.cvx = player.cvy = 0;
            player.mobFocus = null;
            player.charFocus = null;
            player.endMovePointCommand = null;
            Char.isLockKey = false;
            GameCanvas.clearAllPointerEvent();
            GameCanvas.clearKeyHold();
            if (home) EnterMap(LocalWorldCatalog.GetMap(21), 180, 336);
            Save();
        }
''')

# Vạn Kiếm Quy Tông: two wings, a spinning seal and a single synchronized impact.
p=scripts/"SwordVolleyEffect.cs"
t=p.read_text()
a=t.index("    private void PaintHover(")
b=t.index("    private static float SwordAngle",a)
t=t[:a]+'''    internal void Track(float x, float y) { impact = new Vector2(x, y); }
    private static Texture2D seal;
    private static void BuildSeal()
    {
        const int n = 256;
        var pixels = new Color[n*n];
        for (int y=0; y<n; y++)
        for (int x=0; x<n; x++)
        {
            float dx=(x-127.5f)/128f, dy=(y-127.5f)/128f;
            float r=Mathf.Sqrt(dx*dx+dy*dy), a=Mathf.Atan2(dy,dx);
            float petal=.58f+.17f*Mathf.Cos(8f*a);
            float d=Mathf.Min(Mathf.Abs(r-.93f), Mathf.Abs(r-.79f));
            d=Mathf.Min(d, Mathf.Abs(r-petal));
            d=Mathf.Min(d, Mathf.Abs(r-1.16f+petal));
            if (r>.81f && r<.91f && Mathf.Cos(a*48f)>.83f) d=0f;
            float light=Mathf.Clamp01(1f-d*62f);
            Color c=Color.Lerp(new Color(.015f,.08f,.19f), r>.78f ? Gold : Jade, light);
            c.a=Mathf.Max(light, .76f*Mathf.Clamp01((1f-r)*6f));
            pixels[y*n+x]=c;
        }
        seal=MakeTexture(n,n,pixels);
    }

    private void PaintHover(float age, Vector2 offset, int width, int height, int zoom)
    {
        Formation(age,offset,width,height,zoom);
    }
    private void PaintFlight(float age, Vector2 offset, int width, int height, int zoom)
    {
        Formation(age,offset,width,height,zoom);
    }
    private void Formation(float age, Vector2 offset, int w, int h, int z)
    {
        if (seal==null) BuildSeal();
        Vector2 center=new Vector2(w*.5f,h*.275f);
        Vector2 dest=impact+offset;
        float unit=Mathf.Min(w*.048f,h*.095f);
        float flight=Mathf.Clamp01((age-HoverTime)/(ImpactTime-HoverTime));
        float rise=Mathf.SmoothStep(0f,1f,age/.6f);
        float charge=Mathf.SmoothStep(0f,1f,(age-2.1f)/.9f);
        float opacity=rise*(1f-flight);
        float size=unit*(3.7f+.45f*charge)*rise;
        GUI.color=new Color(.01f,.035f,.12f,.34f*opacity);
        GUI.DrawTexture(new Rect(0,0,w*z,h*z),Texture2D.whiteTexture);
        Draw(seal,center,size,size,age*39f,new Color(1,1,1,opacity),Vector2.zero,z);
        Draw(sparkTexture,center,size*1.45f,size*1.45f,-age*54f,
            new Color(.4f,1f,.95f,opacity*(.5f+.5f*charge)),Vector2.zero,z);
        for(int i=0;i<SwordCount;i++)
        {
            int row=i/Columns, col=i%Columns;
            float side=col<10 ? -1f : 1f;
            float span=(Mathf.Abs(col-9.5f)-.5f)/9f;
            float appear=Mathf.SmoothStep(0f,1f,(age-.13f*row-.75f*span)/.46f);
            if(appear<=0f) continue;
            float delay=.08f*row+.095f*(1f-span);
            float u=Mathf.Clamp01((flight-delay)/(1f-delay));
            float tick=Mathf.Min(age,HoverTime+delay*(ImpactTime-HoverTime));
            float x=unit*2.05f+span*(w*.46f-unit*2.05f);
            float y=h*(.23f+.066f*row-.155f*span*span)+unit*.09f*Mathf.Sin(tick*3.5f+span*4f+row);
            Vector2 start=Vector2.Lerp(center,new Vector2(center.x+side*x,y),appear);
            Vector2 bend=new Vector2(side*w*.065f*(1f+row*.12f),-h*(.08f+.018f*row));
            float f=u*u, back=Mathf.Max(0f,u-.17f);
            back*=back;
            Vector2 head=Vector2.Lerp(start,dest,f)+bend*(4f*f*(1f-f));
            Vector2 tail=Vector2.Lerp(start,dest,back)+bend*(4f*back*(1f-back));
            float glow=appear*(.84f+.16f*Mathf.Cos(tick*5f-span*6f));
            Color light=row==0 || col%5==2 ? Gold : Jade;
            light.a=glow*.8f;
            if(u>.01f) Stroke(tail,head,unit*.065f,light,Vector2.zero,z);
            float angle=Mathf.LerpAngle(90f+side*(35f+45f*span),
                SwordAngle(start,dest),charge);
            if(u>.02f) angle=Mathf.LerpAngle(angle,SwordAngle(tail,head),Mathf.Min(1f,u*5f));
            float length=unit*appear*(.82f+.22f*span+.16f*charge);
            Draw(bladeTexture,head,length,length*.47f,angle,
                new Color(light.r*.48f+.52f,light.g,light.b,glow),Vector2.zero,z);
        }
        float plunge=Mathf.Clamp01((flight-.38f)/.62f);
        Vector2 tip=Vector2.Lerp(center,dest,plunge*plunge);
        float aim=Mathf.LerpAngle(90f,SwordAngle(center,dest),charge);
        if(plunge>0f) Stroke(center,tip,unit*.15f,new Color(1f,.8f,.3f,.65f),Vector2.zero,z);
        Draw(bladeTexture,tip,size*.92f,size*.34f,aim,new Color(1,.91f,.54f,rise),Vector2.zero,z);
    }

''' +t[b:]
p.write_text(t)
edit(p,[("private const float EndTime = 4.12f;", "private const float EndTime = 4.35f;"),
    ("        PaintRing(impact, radius,","""        if (seal!=null)
            Draw(seal,impact,radius*2.3f,radius*2.3f,progress*65f,new Color(1,1,1,alpha*.65f),offset,zoom);
        Draw(sparkTexture,impact,125f*alpha,46f*alpha,-18f,new Color(1f,.86f,.42f,alpha),offset,zoom);
        PaintRing(impact, radius,""")])
for client in ("Game1","Game2"):
    p=scripts/"Assembly-CSharp"/client/"LocalTraining.cs"
    insert_method(p,"            if (swordTarget != null && (now >= swordHitAt || TileMap.mapID != swordMap))",'''            if (swordTarget != null && TileMap.mapID == swordMap)
            {
                if (swordTarget.hp <= 0 || GameScr.findMobInMap(swordTarget.mobId) != swordTarget)
                {
                    swordVolley.Stop();
                    swordTarget = null;
                    swordSkill = null;
                }
                else swordVolley.Track(swordTarget.x, swordTarget.y - Mathf.Max(12f, swordTarget.h * .5f));
            }''')

for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    p=d/"OfflineEconomy.cs"
    edit(p,[
        ("offers = shopData.offers.ToDictionary(offer => offer.id);",'''if (!shopData.offers.Any(o => o.item == 193))
            {
                var pack = new OfflineAdventureData.Offer { id=200193, item=193, npc=7, tab=3,
                    category="Đặc biệt", price=0, options=new OfflineAdventureData.Option[0] };
                shopData.offers = shopData.offers.Concat(new[] { pack }).ToArray();
            }
            offers = shopData.offers.ToDictionary(offer => offer.id);'''),
        ("bag[slot] = CreateItem(offer, 1);","bag[slot] = CreateItem(offer, offer.item == 193 ? 10 : 1);"),
        ("|| IsMonthlyItem(item) || IsPorata(item.template.id)", "|| IsMonthlyItem(item) || IsPorata(item.template.id) || IsCapsule(item.template.id)"),
        ("if (IsPorata(item.template.id))\n            {\n                LocalTraining.UsePorata(item);",'''if (IsCapsule(item.template.id))
            {
                LocalTraining.OpenCapsule(item);
                return;
            }
            if (IsPorata(item.template.id))
            {
                LocalTraining.UsePorata(item);''')])
    t=p.read_text()
    assert t.count("!IsPorata(display.template.id)")==2
    p.write_text(t.replace("!IsPorata(display.template.id)", "!IsCapsule(display.template.id) && !IsPorata(display.template.id)"))
    insert_method(p,"        internal static bool IsPorata(short item)",'''        internal static bool IsCapsule(short id) => id == 193 || id == 194;
        internal bool Carries(Item item) => item != null && item.quantity > 0 && Array.IndexOf(player.arrItemBag,item) >= 0;
        internal void FinishTrip(Item ticket)
        {
            if (ticket.template.id != 193 || !Carries(ticket)) return;
            int slot=Array.IndexOf(player.arrItemBag,ticket);
            RemoveOne(slot);
        }
''')
    p=d/"LocalTraining.cs"
    edit(p,[('if (HasDisciple) disciple.TogglePorata(earring);','''if (HasDisciple)
            {
                if (WaitingForRevive || Flying || !economy.Carries(earring)) return;
                CloseItemPanels();
                bool before = disciple.IsFused;
                disciple.TogglePorata(earring);
                if (before != disciple.IsFused)
                {
                    Char owner = Char.myCharz();
                    owner.setPartOld();
                    owner.cHPNew = owner.cHP;
                    GameScr.gI().dHP = owner.cHP;
                    GameScr.gI().dMP = owner.cMP;
                    if (before) OfflineEconomy.Message("Đã tách khỏi đệ tử.");
                }
            }'''),
        ("                disciple = null;", "                CancelFlight();\n                disciple = null;"),
        ("            if (map == null) return false;\n            if (InDungeon", "            if (map == null || Flying) return false;\n            if (InDungeon"),
        ("            if (pendingMap != null)\n            {\n                LocalWorldCatalog.Map next",'''            if (Flying) { AdvanceFlight(); return; }
            if (pendingMap != null)
            {
                LocalWorldCatalog.Map next'''),
        ("                ResetRuntimeCombat(true);\n                UpdatePlayer(now);","                CancelFlight();\n                ResetRuntimeCombat(true);\n                UpdatePlayer(now);"),
        ("            if (playing && actors != null) actors.PaintSleep(graphics);","            if (Flying) PaintFlightShip(graphics);\n            if (playing && actors != null) actors.PaintSleep(graphics);")])
    insert_method(p,"        internal static bool Travel(int mapId)",'''        private static Item flightTicket;
        private static LocalWorldCatalog.Map flightMap;
        private static float flightStart;
        private static bool landing;
        private static Image ship;
        internal static bool Flying => flightTicket != null;

        private static void CloseItemPanels()
        {
            if (GameCanvas.panel.isTypeShop()) Char.myCharz().resetPartTemp();
            GameCanvas.menu.showMenu=false;
            GameCanvas.panel.isShow=false;
            GameCanvas.panel2=null;
            GameCanvas.clearAllPointerEvent();
            GameScr.isPaint=true;
        }

        internal static void OpenCapsule(Item ticket)
        {
            if (!economy.Carries(ticket) || Flying || WaitingForRevive) return;
            CloseItemPanels();
            var list=new MyVector();
            list.addElement(new Command("Trái Đất", () => CapsulePage(ticket,0,0)));
            list.addElement(new Command("Namếc", () => CapsulePage(ticket,1,0)));
            list.addElement(new Command("Xayda", () => CapsulePage(ticket,2,0)));
            list.addElement(new Command("Nơi khác", () => CapsulePage(ticket,3,0)));
            list.addElement(new Command("Hủy", () => GameCanvas.menu.showMenu=false));
            GameCanvas.menu.startAt(list,0);
        }

        private static void CapsulePage(Item ticket, int group, int start)
        {
            int[] stops = group==0 ? new[] {21,0,5,6,24,42} : group==1 ? new[] {22,7,9,13,25,43}
                : group==2 ? new[] {23,14,16,19,26,44} : new[] {84};
            var maps=Array.FindAll(LocalWorldCatalog.Maps, m => m.configOk && m.width>0 && m.height>0
                && m.id!=TileMap.mapID && (Array.IndexOf(stops,m.id)>=0 ||
                    (group==3 && m.id!=84 && m.id!=21 && m.id!=22 && m.id!=23 &&
                     (m.id<24 || m.id>26) && (m.id<42 || m.id>44) &&
                     m.id!=0 && m.id!=5 && m.id!=6 && m.id!=7 && m.id!=9 && m.id!=13 &&
                     m.id!=14 && m.id!=16 && m.id!=19)));
            var list=new MyVector();
            const int page=5;
            for(int i=start;i<Mathf.Min(start+page,maps.Length);i++)
            {
                var dest=maps[i];
                list.addElement(new Command(dest.name,()=>BeginFlight(ticket,dest)));
            }
            if(start>0) list.addElement(new Command("Trước",()=>CapsulePage(ticket,group,start-page)));
            if(start+page<maps.Length) list.addElement(new Command("Tiếp",()=>CapsulePage(ticket,group,start+page)));
            list.addElement(new Command("Quay lại",()=>OpenCapsule(ticket)));
            GameCanvas.menu.startAt(list,0);
        }

        private static void BeginFlight(Item ticket, LocalWorldCatalog.Map dest)
        {
            Char p=Char.myCharz();
            if (!playing || Flying || WaitingForRevive || !economy.Carries(ticket) ||
                dest==null || !dest.configOk || dest.id==TileMap.mapID || pendingMap!=null ||
                p.isTeleport || p.isDie || ImperialCasting || IsDodging(p) || swordTarget!=null)
            { OfflineEconomy.Message("Chưa thể cất cánh lúc này."); return; }
            if (InDungeon && !dungeons.AllowsTravel(dest.id))
            { OfflineEconomy.Message("Hãy rời phó bản trước khi bay."); return; }
            if (ship==null) ship=GameCanvas.loadImage("/mainImage/myTexture2dmaybay1.png");
            if (ship==null) { OfflineEconomy.Message("Thiếu hình tàu. Chưa trừ Capsule."); return; }
            GameCanvas.menu.showMenu=false;
            GameScr.gI().auto=0;
            GameCanvas.clearKeyHold();
            GameCanvas.clearAllPointerEvent();
            p.currentMovePoint=null;
            p.endMovePointCommand=null;
            p.cvx=p.cvy=0;
            flightTicket=ticket;
            flightMap=dest;
            landing=false;
            flightStart=Time.realtimeSinceStartup;
            p.isTeleport=true;
        }
        private static void CancelFlight()
        {
            if (Flying) Char.myCharz().isTeleport=false;
            flightTicket=null;
            flightMap=null;
            landing=false;
        }
        private static void AdvanceFlight()
        {
            if (Time.realtimeSinceStartup-flightStart<.72f) return;
            if (landing || !economy.Carries(flightTicket)) { CancelFlight(); return; }
            var origin=currentMap;
            var p=Char.myCharz();
            int x=p.cx,y=p.cy;
            try
            {
                EnterMap(flightMap,flightMap.id==21 ? 180 : 120,flightMap.id==21 ? 336 : 0);
            }
            catch (Exception ex)
            {
                CancelFlight();
                UnityEngine.Debug.LogException(ex);
                EnterMap(origin,x,y);
                OfflineEconomy.Message("Không thể đến đây. Chưa trừ Capsule.");
                return;
            }
            landing=true;
            flightStart=Time.realtimeSinceStartup;
            p.isTeleport=true;
            economy.FinishTrip(flightTicket);
            Save();
        }
        private static void PaintFlightShip(mGraphics g)
        {
            Char p=Char.myCharz();
            float t=Mathf.Clamp01((Time.realtimeSinceStartup-flightStart)/.72f);
            float u=landing ? 1f-t : t;
            int y=p.cy-Mathf.RoundToInt((GameCanvas.h+80)*u*u);
            g.drawImage(ship,p.cx,y,StaticObj.BOTTOM_HCENTER);
        }
''')
    edit(d/"GameScr.cs",[
        ("if (LocalTraining.ReadPanelInput()) return;", "if (LocalTraining.Flying || LocalTraining.ReadPanelInput()) return;"),
        ("if (LocalTraining.WaitingForRevive || !LocalTraining.Focus.StepAnimation()) return;", "if (LocalTraining.Flying || LocalTraining.WaitingForRevive || !LocalTraining.Focus.StepAnimation()) return;")])
    edit(d/"Panel.cs",[
        ("""                if (currItem != null)
                {
                    Char.myCharz().setPartTemp(currItem.headTemp, currItem.bodyTemp, currItem.legTemp, currItem.bagTemp);
                    if (GameCanvas.panel.type != 12 && GameCanvas.panel.type != 13)""", """                if (currItem != null)
                {
                    if (LocalTraining.IsPlaying && GameCanvas.panel.type != 12 && GameCanvas.panel.type != 13
                        && Array.IndexOf(Char.myCharz().arrItemBag,currItem)>=0 &&
                        (OfflineEconomy.IsCapsule(currItem.template.id) || OfflineEconomy.IsPorata(currItem.template.id)))
                    {
                        myVector = new MyVector();
                        string label = OfflineEconomy.IsPorata(currItem.template.id)
                            ? (LocalTraining.DiscipleFused ? "Tách hợp thể" : "Hợp thể")
                            : (currItem.template.id==193 ? "Bay · "+currItem.quantity+" lượt" : "Bay · VIP");
                        myVector.addElement(new Command(label,this,2001,currItem));
                    }
                    else Char.myCharz().setPartTemp(currItem.headTemp, currItem.bodyTemp, currItem.legTemp, currItem.bagTemp);
                    if (GameCanvas.panel.type != 12 && GameCanvas.panel.type != 13)""")])
    p=d/"ModFunc.cs"
    t=p.read_text(encoding='utf-8-sig')
    a=t.index("public void UsePorata()")
    b=t.index("public void AutoFocusBoss()",a)
    t=t[:a]+'''public void UsePorata()
        {
            if (LocalTraining.IsPlaying) { LocalTraining.QuickTravelItem(false); return; }
            var bag=Char.myCharz().arrItemBag;
            for (int i=0;i<bag.Length;i++)
            {
                if (bag[i]==null || !OfflineEconomy.IsPorata(bag[i].template.id)) continue;
                Service.gI().useItem(0,1,(sbyte)i,-1);
                return;
            }
            GameScr.info1.addInfo("Không tìm thấy bông tai trong hành trang.",0);
        }

        '''+t[b:]
    p.write_text(t)
    edit(p,[("public void UseItem(int itemId)\n\t\t{",'''public void UseItem(int itemId)
        {
            if (LocalTraining.IsPlaying && itemId==194) { LocalTraining.QuickTravelItem(true); return; }''')])
    p=d/"LocalTraining.cs"
    insert_method(p,"        internal static void OpenCapsule(Item ticket)",'''        internal static void QuickTravelItem(bool capsule)
        {
            if (!playing || Flying || WaitingForRevive) return;
            var bag=Char.myCharz().arrItemBag;
            int first=capsule ? 194 : OfflineEconomy.PorataTwo;
            int second=capsule ? 193 : OfflineEconomy.Porata;
            int slot=Array.FindIndex(bag,it=>it!=null && it.quantity>0 && it.template.id==first);
            if (slot<0) slot=Array.FindIndex(bag,it=>it!=null && it.quantity>0 && it.template.id==second);
            if (slot>=0) economy.UseBag(slot);
            else OfflineEconomy.Message(capsule ? "Chưa có Capsule trong hành trang." : "Chưa có bông tai trong hành trang.");
        }
''')
    t=p.read_text()
    a=t.index("            int[] stops = group==0")
    b=t.index("            var list=new MyVector();",a)
    t=t[:a]+'''            GameCanvas.menu.showMenu=false;
            var maps=Array.FindAll(LocalWorldCatalog.Maps, m => m.configOk && m.width>0 && m.height>0
                && m.id!=TileMap.mapID && FlightGroup(m.id)==group);
            if (group==3) Array.Sort(maps,(left,right)=>
                (left.id==84 ? -1 : left.id).CompareTo(right.id==84 ? -1 : right.id));
''' + t[b:]
    p.write_text(t)
    insert_method(p,"        private static void CapsulePage(Item ticket, int group, int start)",'''        private static int FlightGroup(int id)
        {
            switch (id)
            {
                case 21: case 0: case 5: case 6: case 24: case 42: return 0;
                case 22: case 7: case 9: case 13: case 25: case 43: return 1;
                case 23: case 14: case 16: case 19: case 26: case 44: return 2;
                default: return 3;
            }
        }
''')
    p=d/"ModFunc.cs"
    edit(p,[("|| Char.myCharz().taskMaint?.taskId == 0 ||", "|| (!LocalTraining.IsPlaying && Char.myCharz().taskMaint?.taskId == 0) ||"),
        ("private void UpdateTouch()\n\t\t{",'''private void UpdateTouch()
        {
            if (ReadOfflineItems()) return;'''),
        ("if (GameCanvas.isPointerHoldIn(num - 70 - 15, num2 + 60 - 15, 30, 30) && GameCanvas.isPointerClick && GameCanvas.isPointerJustRelease)", "if (!LocalTraining.IsPlaying && GameCanvas.isPointerHoldIn(num - 70 - 15, num2 + 60 - 15, 30, 30) && GameCanvas.isPointerClick && GameCanvas.isPointerJustRelease)")])
    insert_method(p,"\t\tprivate void UpdateTouch()",'''        internal bool ReadOfflineItems()
        {
            if (!LocalTraining.IsPlaying || LocalTraining.Flying || LocalTraining.WaitingForRevive ||
                !isShowButton || isEditButton || GameScr.isAnalog==0 || !GameCanvas.isPointerJustRelease ||
                !GameCanvas.isPointerClick || GameCanvas.currentDialog!=null || GameCanvas.menu.showMenu ||
                GameCanvas.panel.isShow || ChatPopup.currChatPopup!=null || GameScr.gI().isPaintPopup() ||
                ChatTextField.gI().isShow) return false;
            foreach (var entry in buttonPositions)
            {
                bool capsule=entry.Key=="Capsule";
                if (!capsule && entry.Key!="Fusion") continue;
                int x=modKeyPosX+entry.Value.x-(capsule ? 70 : 0);
                int y=modKeyPosY+entry.Value.y+(capsule ? 60 : 0);
                if (!GameCanvas.isPointerHoldIn(x-15,y-15,30,30)) continue;
                GameCanvas.clearAllPointerEvent();
                LocalTraining.QuickTravelItem(capsule);
                return true;
            }
            return false;
        }
''')
    edit(d/"GameScr.cs",[("if (LocalTraining.Flying || LocalTraining.ReadPanelInput()) return;", "if (LocalTraining.Flying || LocalTraining.ReadPanelInput() || (LocalTraining.IsPlaying && ModFunc.GI().ReadOfflineItems())) return;")])
