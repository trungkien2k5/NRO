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

# Offline UI, training and visuals on top of build 17.
def block(p,start,end,new):
    s=p.read_text()
    i=s.index(start)
    j=s.index(end,i+len(start))
    p.write_text(s[:i]+new+s[j:])

for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    p=d/"OfflineEconomy.cs"
    edit(p,[
      ("public long beanReadyAt;", """public long beanReadyAt;
            public bool gotEarring, gotCapsule;
            public long trainingMs;
            public bool trainingOn;"""),
      ("            RestoreItems(wallet.box, player.arrItemBox);","""            RestoreItems(wallet.box, player.arrItemBox);
            GiveOnce(454, 514, ref wallet.gotEarring);
            GiveOnce(194, 68, ref wallet.gotCapsule);"""),
      ('if (!wide) tabs.Add(mResources.inventory);','tabs.Add(new[] {"Hành","trang"});'),
      ('if (TimedCharmTicks(offer) == 0 && display.template.type', 'if (offer.item != 521 && TimedCharmTicks(offer) == 0 && display.template.type'),
      ('else if (display.template.type > Item.TYPE_DAUTHAN', 'else if (offer.item != 521 && display.template.type > Item.TYPE_DAUTHAN'),
      ('Confirm(info, () => Buy(offer));','''bool done = false;
            GameCanvas.startYesNoDlg(info, new Command("Mua", () => {
                if (done) return;
                done = true;
                GameCanvas.endDlg();
                Buy(offer);
            }), new Command("Hủy", () => { done = true; GameCanvas.endDlg(); }));'''),
      ('if (IsCapsule(item.template.id))\n            {','''if (item.template.id == 521) { ToggleTraining(index); return; }
            if (IsCapsule(item.template.id))
            {'''),
      ('|| IsMonthlyItem(item) || IsPorata', '|| item.template.id == 521 || IsMonthlyItem(item) || IsPorata'),
      ('            wallet.bag = SaveItems(player.arrItemBag);','''            CountTraining();
            wallet.bag = SaveItems(player.arrItemBag);''')])
    insert_method(p,'        internal static bool IsCapsule(short id)', '''        private void GiveOnce(short template,int offerId,ref bool granted)
        {
            if (granted) return;
            foreach (var slots in new[] {player.arrItemBag,player.arrItemBox,player.arrItemBody})
                if (Array.Exists(slots,i=>i!=null && i.template.id==template)) { granted=true; return; }
            foreach (var slots in new[] {player.arrItemBag,player.arrItemBox})
            {
                int index=Array.FindIndex(slots,i=>i==null);
                if (index<0) continue;
                Item gift=CreateItem(offers[offerId],1);
                gift.indexUI=index;
                slots[index]=gift;
                granted=true;
                return;
            }
        }
        private long lastTrainingClock;
        internal bool Training => wallet.trainingOn && wallet.trainingMs>0;
        internal string TrainingLabel => "Tự luyện " + (Training ? "BẬT" : "TẮT") + " · " + ((wallet.trainingMs+59999)/60000) + " phút";
        internal void CountTraining()
        {
            long now=BeanClock;
            if (Training && lastTrainingClock>0)
            {
                wallet.trainingMs=System.Math.Max(0L,wallet.trainingMs-System.Math.Max(0L,now-lastTrainingClock));
                if (wallet.trainingMs==0) { wallet.trainingOn=false; Message("Đã hết thời gian tự luyện."); }
            }
            lastTrainingClock=now;
        }
        internal void ToggleTraining(int slot=-1)
        {
            CountTraining();
            if (wallet.trainingMs<=0)
            {
                if (slot<0) slot=Array.FindIndex(player.arrItemBag,it=>it!=null && it.template.id==521);
                if (slot<0) { GameCanvas.startOKDlg("Hãy nhận Tự động luyện tập ở Bunma, mục Đặc biệt."); return; }
                var card=player.arrItemBag[slot];
                var duration=Array.Find(card.itemOption,opt=>opt!=null && opt.optionTemplate.id==1);
                if (duration==null || duration.param<=0) { Message("Thẻ thiếu thời lượng."); return; }
                wallet.trainingMs=duration.param*60000L;
                RemoveOne(slot);
                wallet.trainingOn=false;
            }
            wallet.trainingOn=!wallet.trainingOn;
            LocalTraining.Save();
            Message(TrainingLabel);
        }
''')
    p=d/"LocalTraining.cs"
    edit(p,[
        ('EnterMap(LocalWorldCatalog.FindMap(savedMapId) ?? LocalWorldCatalog.GetMap(0), savedX, savedY);','''EnterMap(LocalWorldCatalog.GetMap(0), StartX, StartY);
                nextTrain=nextTrainSave=0;'''),
        ('                SmallImage.InitOfflineCache();','''                SmallImage.InitOfflineCache();
                var portraits=OfflineAdventureData.Load<Portraits>("head_avatar").entries;
                Char.idHead=Array.ConvertAll(portraits,a=>(short)a.head_id);
                Char.idAvatar=Array.ConvertAll(portraits,a=>(short)a.avatar_id);'''),
        ('            TickRuntimeCombat(Char.myCharz(), now);','''            TickRuntimeCombat(Char.myCharz(), now);
            TrainTick(now);'''),
        ('            runtimeEnd = runtimeImpact + .18f;', '            runtimeEnd = runtimeImpact + (id==24 ? .47f : .24f);'),
        ('            if (!runtimeHit && now >= runtimeImpact)','''            if (!runtimeHit && runtimeTarget!=null && runtimeTarget.hp>0 && actors.Contains(runtimeTarget))
            {
                runtimeX=runtimeTarget.x;
                runtimeY=runtimeTarget.y-Mathf.Max(8,runtimeTarget.h/2);
            }
            if (!runtimeHit && now >= runtimeImpact)''')])
    insert_method(p,'        private static void TickRuntimeCombat(Char player, float now)', '''        [Serializable] private class Portrait { public int head_id,avatar_id; }
        [Serializable] private class Portraits { public Portrait[] entries; }
        internal static string TrainingLabel => economy.TrainingLabel;
        internal static void LocalTool(int row)
        {
            CloseItemPanels();
            switch (row)
            {
                case 0: economy.ToggleTraining(); break;
                case 1: OpenBag(); break;
                case 2: OpenChest(); break;
                case 3: OpenMapMenu(); break;
                case 4: campaign.Show(); break;
                case 5: dungeons.Open(); break;
                case 6: economy.ShowExtras(); break;
                case 7: OfflineGearScreen.Open(economy); break;
                case 8: QuickTravelItem(true); break;
                case 9: QuickTravelItem(false); break;
                case 10: Save(); OfflineEconomy.Message("Đã lưu nhân vật."); break;
            }
        }
        private static float nextTrain,nextTrainSave;
        private static void TrainTick(float now)
        {
            if (!economy.Training || now<nextTrain) return;
            nextTrain=now+.25f;
            economy.CountTraining();
            if (now>=nextTrainSave) { nextTrainSave=now+15; Save(); }
            var p=Char.myCharz();
            if (!economy.Training || !MenuReady() || GameCanvas.isPointerDown || WaitingForRevive ||
                Flying || pendingMap!=null || ImperialCasting || IsDodging(p) || !CanCastImperial(p)) return;
            if (p.cHP<p.cHPFull*.45 || p.cMP<p.cMPFull*.18) economy.TryUseQuickBean();
            if (runtimeSkill!=null || swordTarget!=null || p.skillPaint!=null || p.currentMovePoint!=null) return;
            Mob best=null;
            long dist=long.MaxValue;
            for (int i=0;i<GameScr.vMob.size();i++)
            {
                if (!(GameScr.vMob.elementAt(i) is Mob m) || m.hp<=0 || !actors.Contains(m)) continue;
                long dx=m.x-p.cx, dy=m.y-p.cy;
                long range=dx*dx+dy*dy;
                if (range<dist) { best=m;dist=range; }
            }
            if (best==null) return;
            long ms=mSystem.currentTimeMillis();
            int x=Mathf.Abs(p.cx-best.x),y=Mathf.Abs(p.cy-best.y);
            Skill choice=null;
            foreach (Skill sk in GameScr.onScreenSkill)
            {
                if (sk?.template==null || ms-sk.lastTimeUseThisSkill<sk.coolDown) continue;
                int id=sk.template.id;
                if ((id==19 && HasShield(p)) || (id==27 && now<transformedUntil)) continue;
                if (id!=19 && id!=27 && id!=22 && (x>sk.dx || y>sk.dy)) continue;
                long cost=sk.template.manaUseType==1 ? p.cMPFull*sk.manaUse/100 : sk.manaUse;
                if (cost>p.cMP || (choice!=null && choice.coolDown>=sk.coolDown)) continue;
                choice=sk;
            }
            p.mobFocus=best;
            p.npcFocus=null;
            p.charFocus=null;
            p.itemFocus=null;
            p.cdir=best.x>=p.cx ? 1 : -1;
            if (choice==null)
            {
                if (x>32 || y>32) p.currentMovePoint=new MovePoint(best.x-p.cdir*18,best.y);
                return;
            }
            p.myskill=choice;
            GameScr.gI().doFire(true,true);
        }
''')
    p=d/"Panel.cs"
    def hook(signature, lines):
        a=signature+"\n        {"
        edit(p,[(a,a+"\n"+lines)])
    insert_method(p,"        private void paintInventory(mGraphics g)",'''        private bool LocalBag => LocalTraining.IsPlaying && ((type==0 && currentTabIndex==1)
            || (type==7 && GameCanvas.panel.type==1) || (type==1 && currentTabIndex==currentTabName.Length-1));
        private bool LocalRows => LocalBag || (LocalTraining.IsPlaying && (type==1 || (type==0 && currentTabIndex==4)));
        private Item[] visibleBag=Array.Empty<Item>();
        private void RefreshBag()
        {
            var player=Char.myCharz();
            var rows=new List<Item>();
            foreach (var i in player.arrItemBody) if(i!=null) rows.Add(i);
            foreach (var i in player.arrItemBag) if(i!=null) rows.Add(i);
            visibleBag=rows.ToArray();
            currentListLength=visibleBag.Length;
            ITEM_HEIGHT=27;
            cmyLim=Mathf.Max(0,currentListLength*ITEM_HEIGHT-hScroll);
            cmtoY=Mathf.Clamp(cmtoY,0,cmyLim);
        }
        private string FitLine(string text,int width)
        {
            if (string.IsNullOrEmpty(text)) return "";
            if (mFont.tahoma_7.getWidth(text)<=width) return text;
            while (text.Length>0 && mFont.tahoma_7.getWidth(text+"…")>width) text=text.Substring(0,text.Length-1);
            return text+"…";
        }
        private void PaintLocalRows(mGraphics g,bool shop)
        {
            Item[] rows;
            if (shop) rows=Char.myCharz().arrItemShop[currentTabIndex];
            else { RefreshBag(); rows=visibleBag; }
            g.setClip(xScroll,yScroll,wScroll,hScroll);
            for(int i=Mathf.Max(0,cmy/ITEM_HEIGHT);i<rows.Length;i++)
            {
                int y=yScroll+i*ITEM_HEIGHT-cmy;
                if(y>=yScroll+hScroll) break;
                Item obj=rows[i];
                if(obj==null) continue;
                bool worn=!shop && Array.IndexOf(Char.myCharz().arrItemBody,obj)>=0;
                g.setColor(selected==i ? 0xFFE19B : worn ? 0xE2EED8 : 0xF3EBDD);
                g.fillRect(xScroll,y,wScroll-1,ITEM_HEIGHT-1);
                g.setColor(0xDDCEB7);
                g.fillRect(xScroll,y,27,ITEM_HEIGHT-1);
                SmallImage.drawSmallImage(g,obj.template.iconID,xScroll+13,y+ITEM_HEIGHT/2,0,3);
                string suffix=shop ? obj.buyGold+" ngọc" : worn ? "Đang mặc" : "×"+obj.quantity;
                int space=mFont.tahoma_7.getWidth(suffix)+5;
                mFont.tahoma_7_green.drawString(g,FitLine(obj.template.name,wScroll-31-space),xScroll+30,y,0);
                mFont.tahoma_7b_dark.drawString(g,suffix,xScroll+wScroll-3,y,mFont.RIGHT);
                string sub=obj.itemOption!=null && obj.itemOption.Length>0 ? obj.itemOption[0].getOptionString() : obj.template.description;
                mFont.tahoma_7_blue.drawString(g,FitLine(sub,wScroll-33),xScroll+30,y+11,0);
            }
            paintScrollArrow(g);
        }
        private void InspectBag()
        {
            if(selected<0 || selected>=visibleBag.Length) return;
            Item obj=visibleBag[selected];
            var player=Char.myCharz();
            bool worn=Array.IndexOf(player.arrItemBody,obj)>=0;
            if (!worn && Array.IndexOf(player.arrItemBag,obj)<0) return;
            currItem=obj;
            var menu=new MyVector();
            string label=worn ? "Tháo" : OfflineEconomy.IsPorata(obj.template.id)
                ? (LocalTraining.DiscipleFused ? "Tách" : "Hợp thể") : OfflineEconomy.IsCapsule(obj.template.id) ? "Bay" : "Sử dụng";
            menu.addElement(new Command(label,this,worn ? 2002 : 2001,obj));
            menu.addElement(new Command("Chi tiết",()=>ShowDetails(obj,0)));
            if(!worn && GameCanvas.panel.type==1) menu.addElement(new Command("Bán",this,3002,obj));
            if(!worn) menu.addElement(new Command("Bỏ",this,2003,obj));
            menu.addElement(new Command("Hủy",()=> { cp=null; GameCanvas.menu.showMenu=false; }));
            GameCanvas.menu.startAt(menu,0);
            addItemDetail(obj);
        }
        private void ShowDetails(Item obj,int page)
        {
            var info=new List<string>();
            info.Add(obj.template.name+" ×"+obj.quantity);
            info.Add("Sức mạnh yêu cầu: "+obj.powerRequire);
            if(!string.IsNullOrEmpty(obj.template.description)) info.Add(obj.template.description);
            if(!string.IsNullOrEmpty(obj.info) && obj.info!=obj.template.description) info.Add(obj.info);
            if(obj.itemOption!=null) foreach(var opt in obj.itemOption)
                if(opt!=null && opt.optionTemplate!=null) info.Add(opt.getOptionString());
            var lines=new List<string>();
            foreach(var line in info) lines.AddRange(mFont.tahoma_7.splitFontArray(line,155));
            int n=Mathf.Min(5,lines.Count-page);
            string body=string.Join("\\n",lines.GetRange(page,n).ToArray());
            if(page+n<lines.Count) GameCanvas.startYesNoDlg(body,new Command("Tiếp",()=>{ GameCanvas.endDlg(); ShowDetails(obj,page+n); }),
                new Command("Đóng",()=>GameCanvas.endDlg()));
            else GameCanvas.startOKDlg(body);
        }
        private static readonly string[] localTools = { "Tự luyện", "Hành trang", "Rương đồ", "Bản đồ", "Nhiệm vụ",
            "Phó bản", "Bùa và phụ kiện", "Cải trang và cường hóa", "Capsule", "Bông tai", "Lưu nhân vật", "Đệ tử", "Cài đặt" };
''')
    hook('private void paintInventory(mGraphics g)','            if (LocalBag) { PaintLocalRows(g,false); return; }')
    hook('public void setTabInventory(bool resetSelect)','            if (LocalBag) { selected=-1; cmy=cmtoY=0; RefreshBag(); return; }')
    hook('private void doFireInventory()','            if (LocalBag) { InspectBag(); return; }')
    hook('private void paintShop(mGraphics g)','            if (LocalTraining.IsPlaying && type==1) { PaintLocalRows(g,!LocalBag); return; }')
    hook('public void setTabShop()','            if (LocalBag) { setTabInventory(true); return; }')
    hook('private void updateKeyInventory()','            if (LocalBag) { updateKeyScrollView(); return; }')
    hook('private void updateKeyScrollView()','            if (LocalRows) { if(currentListLength>0) updateKeyScrollView222222(); return; }')
    hook('private void paintToolInfo(mGraphics g)','            if (LocalTraining.IsPlaying) { paintMyInfo(g); return; }')
    hook('private void paintMyInfo(mGraphics g)','''            if (LocalTraining.IsPlaying)
            {
                var p=Char.myCharz();
                mFont.tahoma_7b_white.drawString(g,p.cName,X+52,2,0);
                mFont.tahoma_7_yellow.drawString(g,"Sức mạnh: "+p.cPower,X+52,14,0);
                mFont.tahoma_7_yellow.drawString(g,"Tiềm năng: "+p.cTiemNang,X+52,26,0);
                mFont.tahoma_7_white.drawString(g,LocalTraining.TrainingLabel,X+52,38,0);
                return;
            }''')
    hook('private void doFireTool()','''            if(LocalTraining.IsPlaying && type==0)
            {
                if(selected==11) doFirePet();
                else if(selected==12) setTypeOption();
                else if(selected>=0 && selected<=10) LocalTraining.LocalTool(selected);
                return;
            }''')
    edit(p,[
        ('            SoundMn.gI().getSoundOption();\n            currentListLength = strTool.Length;', '''            if (LocalTraining.IsPlaying)
            {
                strTool=(string[])localTools.Clone();
                strTool[0]=LocalTraining.TrainingLabel;
            }
            else SoundMn.gI().getSoundOption();
            currentListLength = strTool.Length;'''),
        ('if ((isTabInven() || type == 13) && GameCanvas.py < yScroll + 21)', 'if (!LocalBag && (isTabInven() || type == 13) && GameCanvas.py < yScroll + 21)'),
        ('            startTabPos = xScroll + wScroll / 2 - currentTabName.Length * TAB_W / 2;\n            lastSelect', '''            if (LocalTraining.IsPlaying && type==1) TAB_W=wScroll/currentTabName.Length;
            startTabPos = xScroll + wScroll / 2 - currentTabName.Length * TAB_W / 2;
            lastSelect'''),
        ('SmallImage.drawSmallImage(g, Char.myCharz().npcFocus.avatar, X + 25, 50, 0, 33);','SmallImage.drawSmallImage(g, Char.myCharz().npcFocus?.avatar ?? Char.myCharz().avatarz(), X + 25, 50, 0, 33);'),
        ('            g.fillRect(X, Y, W - 2, 50);\n            switch (type)', '''            g.fillRect(X, Y, W - 2, 50);
            if (LocalBag)
            {
                SmallImage.drawSmallImage(g,Char.myCharz().avatarz(),X+24,49,0,33);
                paintItemBodyBagInfo(g);
                return;
            }
            switch (type)''')])
    block(p,'                Item choice = rows[selected];','            currItem = null;', '''                Item choice=rows[selected];
                cp=null;
                LocalTraining.BuyLocalShopItem(choice);
                return;
            }
            if (LocalBag) { InspectBag(); return; }
''')
    p=d/'Char.cs'
    hookChar='public int avatarz()\n\t\t{'
    edit(p,[(hookChar,hookChar+'''
            if (LocalTraining.IsPlaying)
            {
                int portrait = getAvatar(head);
                return portrait>=0 ? portrait : 516;
            }''')])
    p=d/'LocalTraining.cs'
    block(p,'            float progress = Mathf.Clamp01((now - runtimeStarted)', '        private static void OpenInventoryPanel()', '''            Vector2 shift = new Vector2(g.getTranslateX(),g.getTranslateY());
            SwordVolleyEffect.PaintWave(new Vector2(player.cx+runtimeDirection*13,player.cy-19)+shift,
                new Vector2(runtimeX,runtimeY)+shift,runtimeSkill.template.id==24,
                now-runtimeStarted,runtimeImpact-runtimeStarted,runtimeEnd-runtimeStarted,
                GameCanvas.w,GameCanvas.h,mGraphics.zoomLevel);
        }

''')
p=scripts/'SwordVolleyEffect.cs'
edit(p,[('        Draw(bladeTexture,tip,size*.92f,size*.34f,aim,new Color(1,.91f,.54f,rise),Vector2.zero,z);','''        if (regalia==null) Forge();
        float royal=unit*4.75f*rise;
        Draw(halo,tip,royal*1.24f,royal*.43f,aim,new Color(.18f,.88f,1f,.72f*rise),Vector2.zero,z);
        Draw(regalia,tip,royal,royal*.375f,aim,new Color(1,1,1,rise),Vector2.zero,z);
        Vector2 shaft=new Vector2(Mathf.Cos(aim*Mathf.Deg2Rad),Mathf.Sin(aim*Mathf.Deg2Rad));
        Vector2 gleam=tip+shaft*royal*(Mathf.Repeat(age*.83f,1f)*.64f-.19f);
        Draw(sparkTexture,gleam,royal*.24f,royal*.19f,age*95f,new Color(1f,1f,.95f,rise),Vector2.zero,z);''')])
insert_method(p,'    private static void EnsureTextures()', '''    private static Texture2D regalia,halo,wave;
    private static void Forge()
    {
        const int w=384,h=144;
        var rgba=new Color[w*h];
        Color trim=new Color(.99f,.79f,.38f);
        Color bronze=new Color(.46f,.22f,.08f);
        Color ink=new Color(.035f,.105f,.18f);
        for(int y=0;y<h;y++) for(int x=0;x<w;x++)
        {
            float u=x/(float)w, v=(y-h*.5f)/w, a=Mathf.Abs(v);
            Color c=Color.clear;
            float edge=(.024f+.007f*Mathf.Exp(-90f*(u-.32f)*(u-.32f)))*Mathf.Clamp01((.987f-u)/.159f);
            if(u>.254f && u<.987f && a<edge)
            {
                float q=a/edge;
                c=v>0 ? Color.Lerp(new Color(.32f,.53f,.67f),Color.white,q)
                    : Color.Lerp(ink,new Color(.41f,.77f,.86f),q);
                if(q>.86f) c=Color.white;
                if(q<.18f && u<.86f) c=q<.08f ? Jade : ink;
                if(a<.012f && u>.34f && u<.61f && Mathf.Abs(Mathf.Repeat(u*22f,.99f)-.49f)+a*44f<.32f) c=trim;
            }
            if(u>.04f && u<.25f && a<.014f)
                c=Mathf.Repeat(32f*u+v*18f,1f)<.17f ? trim : ink;
            float crest=Mathf.Abs(u-.219f-.105f*Mathf.Pow(a/.135f,1.7f));
            float wing=.023f*Mathf.Clamp01(1f-a/.14f);
            if(a<.14f && crest<wing) c=Color.Lerp(bronze,trim,crest/wing);
            float jewel=Mathf.Abs(u-.244f)+a*.82f;
            if(jewel<.054f) c=jewel>.041f ? trim : jewel>.026f ? ink : Color.Lerp(Color.white,Jade,jewel/.026f);
            float pommel=Mathf.Abs(u-.046f)+a;
            if(pommel<.033f) c=pommel>.017f ? trim : Jade;
            rgba[y*w+x]=c;
        }
        regalia=MakeTexture(w,h,rgba);
        MakeWave();
    }
    private static void MakeWave()
    {
        if(halo!=null) return;
        const int n=128;
        var radial=new Color[n*n];
        var ribbon=new Color[n*n];
        for(int y=0;y<n;y++) for(int x=0;x<n;x++)
        {
            float v=(y-63.5f)/64f,u=(x-63.5f)/64f;
            float r=Mathf.Sqrt(u*u+v*v);
            radial[y*n+x]=new Color(1,1,1,Mathf.Pow(Mathf.Clamp01(1f-r*r),2.8f));
            float d=Mathf.Abs(v);
            Color c=Color.Lerp(Color.white,new Color(.17f,.93f,1f),Mathf.SmoothStep(0,1,(d-.31f)*6f));
            c=Color.Lerp(c,new Color(.045f,.29f,1f),Mathf.SmoothStep(0,1,(d-.51f)*3.7f));
            c.a=1f-Mathf.SmoothStep(0,1,(d-.52f)*2.1f);
            ribbon[y*n+x]=c;
        }
        halo=MakeTexture(n,n,radial);
        wave=MakeTexture(n,n,ribbon);
    }
    internal static void PaintWave(Vector2 from,Vector2 target,bool super,float age,float hit,float end,int w,int h,int z)
    {
        if(age<0 || age>=end || Event.current==null || Event.current.type!=EventType.Repaint) return;
        EnsureTextures(); MakeWave();
        var matrix=GUI.matrix;
        var color=GUI.color;
        try
        {
            float wind=hit*(super ? .54f : .29f);
            float charge=Mathf.Clamp01(age/wind);
            float travel=Mathf.Clamp01((age-wind)/(hit-wind));
            float fade=1f-Mathf.SmoothStep(0,1,(age-hit)/(end-hit));
            float energy=charge*fade;
            float size=(super?Mathf.Clamp(h*.19f,36f,56f):19f)*(1f+.044f*Mathf.Sin(age*57f));
            Vector2 axis=(target-from).normalized;
            if(axis.sqrMagnitude<.1f) axis=Vector2.right;
            Vector2 cross=new Vector2(-axis.y,axis.x);
            float angle=SwordAngle(from,from+axis);
            float distance=Vector2.Distance(from,target);
            float length=travel*distance;
            if(super)
            {
                GUI.color=new Color(.008f,.035f,.14f,.29f*energy);
                GUI.DrawTexture(new Rect(0,0,w*z,h*z),Texture2D.whiteTexture);
                length+=Mathf.Clamp01((age-hit)/.115f)*w;
            }
            Vector2 front=from+axis*length;
            Color blue=new Color(.07f,.48f,1f,.88f*energy);
            Color cyan=new Color(.18f,.96f,1f,.95f*energy);
            Color white=new Color(1,1,1,energy);
            float orb=size*(.25f+.75f*charge);
            Draw(halo,from,orb*3.6f,orb*3.6f,0,blue,Vector2.zero,z);
            Draw(halo,from,orb*2.3f,orb*2.3f,0,cyan,Vector2.zero,z);
            Draw(halo,from,orb*1.5f,orb*1.5f,0,white,Vector2.zero,z);
            for(int i=0;i<(super?20:10);i++)
            {
                float a=i*2.39996f+age*2.1f;
                Vector2 dir=new Vector2(Mathf.Cos(a),Mathf.Sin(a));
                float r=Mathf.Repeat(i*.618f-age*3.8f,1f);
                Stroke(from+dir*orb*(.32f+r),from+dir*orb*(.47f+r*1.46f),i%3==0?1.7f:.85f,
                    i%2==0?cyan:white,Vector2.zero,z);
            }
            if(length>0)
            {
                float thick=size*(super?1.65f:1.2f)*(.45f+.55f*fade);
                Draw(wave,(from+front)*.5f,length,thick,angle,white,Vector2.zero,z);
                for(int i=0;i<(super?22:9);i++)
                {
                    float t=Mathf.Repeat(age*3.4f+i*.38197f,1f);
                    float side=i%2==0 ? 1f:-1f;
                    Vector2 a=from+axis*t*length+cross*thick*side*(.22f+.08f*Mathf.Sin(i*17f+age*48f));
                    Stroke(a,a+axis*Mathf.Min(length*(1f-t),size*(.4f+i%4*.3f)),1.3f,
                        i%3==0?cyan:white,Vector2.zero,z);
                }
                if(super) for(int j=0;j<2;j++)
                {
                    Vector2 prev=from;
                    for(int i=1;i<=16;i++)
                    {
                        float t=i/16f;
                        Vector2 next=from+axis*length*t+cross*(j==0?1f:-1f)*thick*(.32f+.09f*Mathf.Sin(age*72f+i*9f+j));
                        Stroke(prev,next,1.35f,white,Vector2.zero,z);
                        prev=next;
                    }
                }
                Draw(halo,front,size*2.5f,size*2.5f,angle,cyan,Vector2.zero,z);
                Draw(halo,front,size*1.75f,size*1.75f,angle,white,Vector2.zero,z);
                Draw(sparkTexture,front,size*2.8f,size*2.8f,angle+age*135f,white,Vector2.zero,z);
            }
            if(age>=hit)
            {
                float radius=size*(.48f+1.42f*(1f-fade));
                Draw(halo,target,radius*2,radius*2,0,cyan,Vector2.zero,z);
                for(int i=0;i<(super?22:12);i++)
                {
                    float a=i*2.39996f;
                    Vector2 dir=new Vector2(Mathf.Cos(a),Mathf.Sin(a));
                    Stroke(target+dir*radius*.48f,target+dir*radius*(1f+.15f*(i%3)),1.6f,white,Vector2.zero,z);
                }
            }
        }
        finally { GUI.color=color; GUI.matrix=matrix; }
    }
''')

for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    p=d/"OfflineEconomy.cs"
    edit(p,[
      ("public bool gotEarring, gotCapsule;", """public bool gotEarring, gotCapsule, grantedTest, gotTrainer;
            public int clothMask;"""),
      ("public int[] crystals;","public int[] crystals;\n            public bool starter;"),
      ("            GiveOnce(194, 68, ref wallet.gotCapsule);","""            GiveOnce(194, 68, ref wallet.gotCapsule);
            GrantTestKit();
            GiveOnce(521,72,ref wallet.gotTrainer);"""),
      ("                    owned.level = state.level;","                    owned.starter = state.starter;\n                    owned.level = state.level;"),
      ("            redCount = 0;","            redCount = starterCount = 0;"),
      ("                foreach (short crystal in state.crystals)", "                if (state.starter) starterCount+=System.Math.Min(3,state.crystals.Length);\n                foreach (short crystal in state.crystals)"),
      ("if (item.template.id == 521) { ToggleTraining(index); return; }","if (item.template.id == 521) { LocalTraining.CloseItemPanels(); ToggleTraining(index); return; }")])
    insert_method(p,'        private void GiveOnce(short template,int offerId,ref bool granted)', '''        private int starterCount;
        private void GrantTestKit()
        {
            if (!wallet.grantedTest)
            {
                player.cPower=System.Math.Max(player.cPower,1500000L);
                player.cTiemNang=System.Math.Max(player.cTiemNang,1500000L);
                wallet.gems=System.Math.Max(wallet.gems,1000000);
                wallet.grantedTest=true;
            }
            int[] ids={145,157,169,181,49};
            for(int slot=0;slot<ids.Length;slot++)
            {
                if((wallet.clothMask & (1<<slot))!=0) continue;
                Item[] dst=player.arrItemBody;
                int index=slot;
                if(dst[slot]!=null)
                {
                    dst=player.arrItemBag;
                    index=Array.IndexOf(dst,null);
                    if(index<0) { dst=player.arrItemBox; index=Array.IndexOf(dst,null); }
                    if(index<0) continue;
                }
                Item gift=CreateItem(offers[ids[slot]],1);
                gift.indexUI=index;
                var state=ProgressOf(gift);
                state.starter=true;
                state.sockets=3;
                state.crystals=new short[] {RedCrystal,RedCrystal,RedCrystal};
                AdaptStarter(gift);
                dst[index]=gift;
                wallet.clothMask|=1<<slot;
            }
        }
        private static void AdaptStarter(Item item)
        {
            var t=item.template;
            item.template=new ItemTemplate(t.id,t.type,3,t.name,t.description,t.level,t.strRequire,t.iconID,t.part,false);
            item.info="★★★ · 3 sao pha lê. Mỗi viên hút 5% HP và KI, tăng 10% TN và SM. Tổng món: hút 15% HP/KI, tăng 30% TN/SM.";
        }
''')
    block(p,'        private long lastTrainingClock;', '        internal static bool IsCapsule', '''        private long lastTrainingClock;
        private Item trainingCard;
        internal bool Training => wallet.trainingOn && wallet.trainingMs>0;
        internal string TrainingLabel => "Tự luyện " + (Training ? "BẬT" : "TẮT") + " · " + ((wallet.trainingMs+59999)/60000) + " phút";
        internal void CountTraining()
        {
            long now=BeanClock;
            if (Training && lastTrainingClock>0)
            {
                wallet.trainingMs=System.Math.Max(0L,wallet.trainingMs-System.Math.Max(0L,now-lastTrainingClock));
                if(wallet.trainingMs==0 || !Carries(trainingCard))
                {
                    wallet.trainingOn=false;
                    if(wallet.trainingMs==0 && Carries(trainingCard))
                    {
                        RemoveOne(Array.IndexOf(player.arrItemBag,trainingCard));
                        Message("Đã hết thời gian tự luyện.");
                    }
                    trainingCard=null;
                }
            }
            lastTrainingClock=now;
        }
        internal void PauseTraining()
        {
            CountTraining();
            wallet.trainingOn=false;
            LocalTraining.Save();
        }
        internal void ToggleTraining(int slot=-1)
        {
            CountTraining();
            if (Training) { PauseTraining(); Message(TrainingLabel); return; }
            if (slot<0) slot=Array.FindIndex(player.arrItemBag,it=>it!=null && it.template.id==521);
            if (slot<0) { GameCanvas.startOKDlg("Hãy nhận Tự động luyện tập ở Bunma, mục Đặc biệt."); return; }
            var card=player.arrItemBag[slot];
            if (wallet.trainingMs<=0)
            {
                var duration=Array.Find(card.itemOption,opt=>opt!=null && opt.optionTemplate.id==1);
                if (duration==null || duration.param<=0) { Message("Thẻ thiếu thời lượng."); return; }
                wallet.trainingMs=duration.param*60000L;
            }
            trainingCard=card;
            wallet.trainingOn=true;
            LocalTraining.Save();
            Message(TrainingLabel);
        }

''')
    edit(p,[('            wallet.gems = Math.Max(0, wallet.gems);','            wallet.gems = Math.Max(0, wallet.gems);\n            wallet.trainingOn=false;')])
    p=d/'OfflineGear.cs'
    edit(p,[('            public int sockets;', '            public int sockets;\n            public bool starter;'),
        ('            state.level = Math.Max(0, Math.Min(owned.level, MaxGearLevel));','''            state.starter=owned.starter;
            if (owned.starter) AdaptStarter(item);
            state.level = Math.Max(0, Math.Min(owned.level, MaxGearLevel));'''),
        ('AddPercent(value, redCount * 20)', 'AddPercent(value, redCount * 20 - starterCount * 10)')])
    p=d/'Panel.cs'
    edit(p,[('string label=worn ? "Tháo" : OfflineEconomy.IsPorata', '''string label=obj.template.id==521 ? (LocalTraining.TrainingActive ? "Tắt tự luyện" : "Bật tự luyện") :
                worn ? "Tháo" : OfflineEconomy.IsPorata'''),
        ('                mFont.tahoma_7_blue.drawString(g,FitLine(sub,wScroll-33)', '''                if(!shop && obj.template.id==521) sub=LocalTraining.TrainingLabel;
                if(!shop && obj.info!=null && obj.info.StartsWith("★★★")) sub="3 sao · Hút 15% · TN/SM 30%";
                mFont.tahoma_7_blue.drawString(g,FitLine(sub,wScroll-33)''')])
    p=d/"OfflineDodge.cs"
    insert_method(p,'        internal bool Deflected', '''        private bool trainBlink;
        internal void BlinkToMob(Char player,Mob mob)
        {
            int side=player.cx<=mob.x ? 1 : -1;
            int x=Mathf.Clamp(mob.x-side*21,24,TileMap.pxw-24);
            int y=Mathf.Clamp(mob.y,24,TileMap.pxh-24);
            if (TileMap.tileTypeAt(x,y-8,2)) x=Mathf.Clamp(mob.x,24,TileMap.pxw-24);
            Halt(player);
            blinkFrom=new Vector2(player.cx,player.cy-15);
            blinkTo=new Vector2(x,y-15);
            trainBlink=true;
            blinkAt=LocalTraining.Focus.Clock;
            player.cx=player.cxSend=player.xSd=player.cxFocus=x;
            player.cy=player.cySend=player.ySd=player.cyFocus=y;
            player.cdir=side;
        }
''')
    edit(p,[('            perfect = true;', '            trainBlink=false;\n            perfect = true;'),
        ('if (!LocalTraining.FocusActive) mFont.', 'if (!trainBlink && !LocalTraining.FocusActive) mFont.')])
    p=d/"LocalTraining.cs"
    block(p,'            if (hitsTaken == 0 && !empowered) return;', '        internal static void PaintCombatWarnings', '''            if (actors!=null && MenuReady()) actors.PaintDrill(g);
            if (empowered) mFont.tahoma_7b_white.drawString(g,"Phản công x2",middle,GameCanvas.h-60,mFont.CENTER,mFont.tahoma_7b_dark);
        }

''')
    block(p,'                damage = ScaleIncoming(damage);','            else if (disciple?.IsDisciple', '''                damage = System.Math.Min(System.Math.Max(1L,damage/3),System.Math.Max(1L,target.cHPFull/8));
                if (HasCharm(OfflineEconomy.Immortality)) damage = Math.Min(damage, target.cHP - 1);
            }
''')
    block(p,'        private static long ScaleIncoming(', '        private static int savedMapId;', '')
    edit(p,[
      ('hitsTaken = counter / 2;', 'hitsTaken = 0;'),
      ('private static void CloseItemPanels()', 'internal static void CloseItemPanels()'),
      ('internal static string TrainingLabel => economy.TrainingLabel;', 'internal static bool TrainingActive => playing && economy.Training;\n        internal static string TrainingLabel => economy.TrainingLabel;'),
      ('            if (!economy.Training || now<nextTrain) return;', '            if (!economy.Training || actors.Practicing || now<nextTrain) return;'),
      ('            int x=Mathf.Abs(p.cx-best.x),y=Mathf.Abs(p.cy-best.y);','''            if (Mathf.Abs(p.cx-best.x)>31 || Mathf.Abs(p.cy-best.y)>30)
            {
                dodge.BlinkToMob(p,best);
                p.mobFocus=best;
                return;
            }
            int x=Mathf.Abs(p.cx-best.x),y=Mathf.Abs(p.cy-best.y);'''),
      ('                if (x>32 || y>32) p.currentMovePoint=new MovePoint(best.x-p.cdir*18,best.y);','                // Wait for the next ready skill.'),
      ('            if (ReviveButton(0).Contains(point))', '            if (ReviveButton(0).Contains(point))'),
      ('            if (!new Rect(0, 49, 34, 32).Contains(point)) return false;', '''            if (actors!=null && actors.ReadDrill(point))
            {
                GameCanvas.clearAllPointerEvent();
                if (actors.Practicing && economy.Training) economy.PauseTraining();
                return true;
            }
            if (!new Rect(0, 49, 34, 32).Contains(point)) return false;'''),
      ('            actors.RegisterHit(target, attacker, target.hp == 0);','''            if (actors.RecordDrill(target,attacker,damageDealt)) return;
            actors.RegisterHit(target, attacker, target.hp == 0);'''),
      ('meleeAuraUntil = Focus.Clock + .45f;', 'meleeAuraUntil = Focus.Clock + .72f;'),
      ('            if (melee || form)','''            if (melee) SwordVolleyEffect.PaintRedAura(new Vector2(player.cx+g.getTranslateX(),player.cy+g.getTranslateY()),
                now,meleeAuraUntil-now,mGraphics.zoomLevel);
            if (melee || form)''')])
    p=d/"LocalWorldActors.cs"
    edit(p,[
      ('            int bossPosition = 0;', '''            if(map.id==42)
            {
                int iCoach=Array.FindIndex(Definitions.bosses,b=>b.key=="GOKU_TANG5");
                if (iCoach>=0)
                {
                    var model=Definitions.bosses[iCoach];
                    var coach=new LocalWorldCatalog.BossDefinition {
                        key="ARU_TRAINER",name=model.name,head=model.head,body=model.body,leg=model.leg,
                        hp=1000000000L,damage=0,respawn=0,attacks=Array.Empty<LocalWorldCatalog.BossAttack>() };
                    drill=CreateBoss(coach,iCoach,actors.Count,LocalTraining.FindGround(300,0));
                    drill.mob.hp=drill.mob.maxHp=1000000000L;
                    drill.mob.updateHp_bar();
                    Add(drill);
                }
            }
            int bossPosition = 0;'''),
      ('if ((actor.damage > 0 || actor.mob.isBoss)', 'if (actor!=drill && (actor.damage > 0 || actor.mob.isBoss)'),
      ('            int pattern = SpecialPattern(key, seed);','            int pattern = key=="ARU_TRAINER" ? actor.attackIndex++%3 : SpecialPattern(key, seed);'),
      ('            if (dodged && actor.plasma && LocalTraining.Deflected) return;', '''            if (actor.boss?.key=="ARU_TRAINER")
            {
                actor.blastTime=now;
                actor.nextSpecial=now+1.8f;
                bool missed=!area.Contains(new Vector2Int(player.cx,player.cy));
                bool evaded=dodged || missed || LocalTraining.IsDodging(player);
                OfflineEconomy.Message(dodged ? "Né hoàn hảo!" : evaded ? "Né thành công" : "Trúng đòn · thử lại");
                return;
            }
            if (dodged && actor.plasma && LocalTraining.Deflected) return;'''),
      ('                if (actor.respawnAt != 0f && now >= actor.respawnAt)', '''                if(actor==drill)
                {
                    if(!Practicing) continue;
                    var trainee=Char.myCharz();
                    if(trainee.cHP<=0 || Mathf.Abs(mob.x-trainee.cx)>180) { actor.warningUntil=0; continue; }
                    actor.target=trainee;
                    if(actor.warningUntil>0) ResolveWarning(actor,now);
                    else if(now>=actor.nextSpecial && now>=actor.sleepUntil)
                    {
                        BeginWarning(actor,trainee,now);
                        if(!actor.warningArea.Contains(new Vector2Int(trainee.cx,trainee.cy)))
                            actor.warningArea=new RectInt(trainee.cx-39,trainee.cy-45,79,58);
                    }
                    continue;
                }
                if (actor.respawnAt != 0f && now >= actor.respawnAt)''')])
    insert_method(p,'        internal void PaintWarnings(mGraphics graphics)', '''        private Actor drill;
        internal bool Practicing { get; private set; }
        private long dealt,lastHit;
        private float firstAt,lastAt;
        private Rect DrillButton(int i) => new Rect(GameCanvas.w/2-80+i*81,34,79,22);
        private void ResetDrill()
        {
            dealt=lastHit=0;
            drill.mob.hp=drill.mob.maxHp;
            drill.mob.updateHp_bar();
            drill.warningUntil=drill.sleepUntil=0;
            drill.blastTime=float.NegativeInfinity;
            drill.nextSpecial=LocalTraining.Focus.Clock+1f;
            drill.attackIndex=0;
            drill.mob.removeBlindEff();
        }
        internal bool ReadDrill(Vector2 tap)
        {
            if(drill==null) return false;
            if (DrillButton(1).Contains(tap)) ResetDrill();
            else if (DrillButton(0).Contains(tap))
            {
                Practicing=!Practicing;
                ResetDrill();
                OfflineEconomy.Message(Practicing ? "Đến gần trong 180 bước để tập né." : "Đo DPS cá nhân");
            }
            else return false;
            Char.myCharz().mobFocus=drill.mob;
            return true;
        }
        internal bool RecordDrill(Mob mob,Char source,long amount)
        {
            if (drill==null || drill.mob!=mob) return false;
            if (source.me && !Practicing && amount>0)
            {
                float t=Time.realtimeSinceStartup;
                if(dealt==0 || t-lastAt>5f) { firstAt=t; dealt=0; }
                lastAt=t;
                lastHit=amount;
                dealt+=amount;
            }
            if(mob.hp<=0 || Practicing) { mob.hp=mob.maxHp; mob.updateHp_bar(); }
            return true;
        }
        internal void PaintDrill(mGraphics g)
        {
            if(drill==null) return;
            int cx=GameCanvas.w/2;
            g.setColor(0x102437,.87f);
            g.fillRect(cx-80,4,160,29);
            float t=Time.realtimeSinceStartup;
            float span=Mathf.Max(1f,(t-lastAt>5f ? lastAt : t)-firstAt);
            long dps=(long)(dealt/(double)span);
            mFont.tahoma_7b_white.drawString(g,Practicing ? "Tập né · Không mất HP" : "DPS: "+dps,cx,5,mFont.CENTER);
            mFont.tahoma_7_yellow.drawString(g,Practicing ? "Chờ vùng đỏ rồi lướt" : "Đòn: "+lastHit+" · Tổng: "+dealt,cx,18,mFont.CENTER);
            for(int i=0;i<2;i++)
            {
                Rect r=DrillButton(i);
                g.setColor(i==0 ? 0x146850 : 0x804720);
                g.fillRect((int)r.x,(int)r.y,79,22);
                mFont.tahoma_7b_white.drawString(g,i==1 ? "Đặt lại" : Practicing ? "Đo DPS" : "Tập né",
                    (int)r.x+39,39,mFont.CENTER);
            }
        }
''')
p=scripts/"SwordVolleyEffect.cs"
insert_method(p,'    private static void EnsureTextures()', '''    private static Texture2D crimson;
    private static void MakeCrimson()
    {
        const int n=192;
        var pixels=new Color[n*n];
        for(int y=0;y<n;y++) for(int x=0;x<n;x++)
        {
            float u=(x-95.5f)/96f,t=y/191f;
            float v=Mathf.Abs(u);
            float ridge=.69f*Mathf.Sin(t*3.14f)+.06f+.055f*Mathf.Sin(t*19f+u*9f);
            float arc=Mathf.Abs(v-ridge);
            float strands=.5f+.5f*Mathf.Sin(u*91f+Mathf.Sin(t*5f+u*4f)*5f);
            float edge=Mathf.Exp(-arc*27f);
            float fire=Mathf.Clamp01(1f-v/(ridge+.17f));
            float alpha=Mathf.Clamp01((.45f+strands*.55f)*fire+edge*.92f);
            alpha*=Mathf.Clamp01((1f-t)*8f)*Mathf.Clamp01(t*10f);
            alpha*=1f-.95f*Mathf.Clamp01(1f-v*3f)*Mathf.Clamp01((.68f-t)*6f);
            pixels[y*n+x]=new Color(1f,.01f+.45f*edge,.085f+.39f*edge,alpha);
        }
        crimson=MakeTexture(n,n,pixels);
    }
    internal static void PaintRedAura(Vector2 foot,float now,float left,int z)
    {
        if(Event.current==null || Event.current.type!=EventType.Repaint) return;
        EnsureTextures(); MakeWave();
        if(crimson==null) MakeCrimson();
        var prev=GUI.color; var matrix=GUI.matrix;
        try
        {
            float power=Mathf.Clamp01(left*5f);
            Vector2 mid=foot-new Vector2(0,22);
            float pulse=Mathf.Sin(now*35f);
            Draw(halo,mid,120,125,0,new Color(.87f,.01f,.06f,.42f*power),Vector2.zero,z);
            Draw(crimson,foot-new Vector2(0,35),92+pulse*5,95+pulse*6,3*pulse,new Color(1,1,1,power),Vector2.zero,z);
            Draw(crimson,foot-new Vector2(0,29),71-pulse*4,81-pulse*5,-4*pulse,new Color(1,.62f,.75f,power*.84f),Vector2.zero,z);
            for(int i=0;i<15;i++)
            {
                float phase=Mathf.Repeat(i*.618f+now*2.4f,1f);
                float side=i%2==0 ? -1:1;
                Vector2 root=foot+new Vector2(side*(13+19*phase),-phase*54);
                Draw(halo,root,3+i%5,16+i%7,side*(19-phase*42),new Color(1,.08f,.13f,power*(1-phase)),Vector2.zero,z);
            }
            for(int k=0;k<3;k++)
            {
                float seed=Mathf.Floor(now*14f)*.73f+k*13;
                Vector2 last=mid;
                for(int i=0;i<=10;i++)
                {
                    float a=seed+i*.125f;
                    float radius=23+5*Mathf.Sin(i*9f+seed*7);
                    Vector2 next=mid+new Vector2(radius*Mathf.Cos(a),radius*1.17f*Mathf.Sin(a));
                    if(i>0)
                    {
                        Stroke(last,next,2.6f,new Color(1f,.35f,.47f,.65f*power),Vector2.zero,z);
                        Stroke(last,next,1f,new Color(.93f,.98f,1f,power),Vector2.zero,z);
                    }
                    last=next;
                }
            }
            Draw(halo,foot,101,14,0,new Color(1,.055f,.08f,.83f*power),Vector2.zero,z);
            Draw(sparkTexture,foot,77,10,0,new Color(1,.84f,.85f,power),Vector2.zero,z);
        }
        finally { GUI.color=prev; GUI.matrix=matrix; }
    }
''')

# Keep separate balances for each training card when reordered or stored.
for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    p=d/'OfflineEconomy.cs'
    edit(p,[
        ('            public bool starter;', '            public bool starter;\n            public long cardMs;'),
        ('        private Item trainingCard;', '''        private Item trainingCard;
        private readonly Dictionary<Item,long> cardTime=new Dictionary<Item,long>();'''),
        ('                if(wallet.trainingMs==0 || !Carries(trainingCard))','''                if (trainingCard!=null) cardTime[trainingCard]=wallet.trainingMs;
                if(wallet.trainingMs==0 || !Carries(trainingCard))'''),
        ('            if (wallet.trainingMs<=0)\n            {\n                var duration=', '''            if (!cardTime.TryGetValue(card,out wallet.trainingMs) || wallet.trainingMs<=0)
            {
                var duration='''),
        ('            trainingCard=card;', '            cardTime[card]=wallet.trainingMs;\n            trainingCard=card;'),
        ('                RestoreGear(item, owned);','''                if(item.template.id==521 && owned.cardMs>0)
                {
                    cardTime[item]=owned.cardMs;
                    item.info="Còn "+((owned.cardMs+59999)/60000)+" phút tự luyện.";
                }
                RestoreGear(item, owned);'''),
        ('                var owned = new Owned { offer = item.itemId, qty = item.quantity };','''                var owned = new Owned { offer = item.itemId, qty = item.quantity };
                if(item.template.id==521 && cardTime.TryGetValue(item,out long ms)) owned.cardMs=ms;''')])
    edit(d/'LocalTraining.cs',[
        ('        internal static bool IsDodging(Char player)', '        internal static bool DrillInvulnerable => dodge.Invulnerable;\n        internal static bool IsDodging(Char player)'),
        ('            if (!economy.Training || actors.Practicing || now<nextTrain) return;', '''            if (actors.Practicing && economy.Training) { economy.PauseTraining(); return; }
            if (!economy.Training || now<nextTrain) return;'''),
        ('            if (!playing || damage <= 0) return damage;', '''            if (!playing || damage <= 0) return damage;
            if (target.me && actors!=null && actors.Practicing) return 0;''')])
    edit(d/'LocalWorldActors.cs',[
        ('bool evaded=dodged || missed || LocalTraining.IsDodging(player);','bool evaded=dodged || missed || LocalTraining.DrillInvulnerable;'),
        ('            if (key == "DR_LYCHEE") return 0;', '            if (key == "DR_LYCHEE") return 0;')])

for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    edit(d/"LocalTraining.cs",[
       ("return playing && player.me && !HasShield(player) && dodge.TryPerfect", "return playing && player.me && (actors.Practicing || !HasShield(player)) && dodge.TryPerfect"),
       ("internal static bool TrainingActive =>", "internal static string CardTime(Item item) => economy.CardTime(item);\n        internal static bool TrainingActive =>")])
    insert_method(d/"OfflineEconomy.cs","        internal void CountTraining()",'''        internal string CardTime(Item item)
        {
            if (item==trainingCard && Training) return TrainingLabel;
            if (cardTime.TryGetValue(item,out long ms)) return "Còn "+((ms+59999)/60000)+" phút";
            var duration=Array.Find(item.itemOption,opt=>opt!=null && opt.optionTemplate.id==1);
            return duration==null ? "Tự luyện" : duration.param+" phút";
        }
''')
    edit(d/"Panel.cs",[("if(!shop && obj.template.id==521) sub=LocalTraining.TrainingLabel;", "if(!shop && obj.template.id==521) sub=LocalTraining.CardTime(obj);"),
        ('if(!string.IsNullOrEmpty(obj.info) && obj.info!=obj.template.description) info.Add(obj.info);','''if(obj.template.id==521) info.Add(LocalTraining.CardTime(obj));
            else if(!string.IsNullOrEmpty(obj.info) && obj.info!=obj.template.description) info.Add(obj.info);''')])
    for file in ("Panel.cs","OfflineEconomy.cs","LocalWorldActors.cs"):
        p=d/file
        t=p.read_text().replace("★★★","3 sao").replace(" · "," - ").replace("…","...").replace('"×"+obj.quantity','"x"+obj.quantity')
        p.write_text(t)

# Separate boss damage chains from ordinary enemies. Only the free training card is timeless.
for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    edit(d/'Char.cs',[
        ('bool isMob, bool allowPerfect = true)', 'bool isMob, bool allowPerfect = true, Mob bossSource = null)'),
        ('LocalTraining.MobInjury(this, HPShow)', 'LocalTraining.MobInjury(this, HPShow, bossSource)')])
    edit(d/'LocalWorldActors.cs',[
        ('target.doInjure(damage, 0, false, true, allowPerfect: false);','target.doInjure(damage, 0, false, true, allowPerfect: false, bossSource: actor.mob);'),
        ('target.doInjure(mob.dame, 0, false, true);','target.doInjure(mob.dame, 0, false, true, bossSource: mob);')])
    edit(d/'LocalTraining.cs',[
        ('internal static long MobInjury(Char target, long damage)', 'internal static long MobInjury(Char target, long damage, Mob bossSource = null)'),
        ('                damage = System.Math.Min(System.Math.Max(1L,damage/3),System.Math.Max(1L,target.cHPFull/8));','''                bool bossHit=bossSource!=null && bossSource.isBoss;
                if (bossHit)
                {
                    if (chainBoss!=bossSource) { chainBoss=bossSource; hitsTaken=0; }
                    damage=hitsTaken>=63 || damage>(long.MaxValue>>hitsTaken) ? long.MaxValue : damage<<hitsTaken;
                }
                else damage = System.Math.Min(System.Math.Max(1L,damage/3),System.Math.Max(1L,target.cHPFull/8));'''),
        ('                if (HasCharm(OfflineEconomy.Immortality)) damage = Math.Min(damage, target.cHP - 1);','''                if (HasCharm(OfflineEconomy.Immortality)) damage = Math.Min(damage, target.cHP - 1);
                if (bossHit && damage>0) hitsTaken=System.Math.Min(63,hitsTaken+1);'''),
        ('        private static int hitsTaken;', '''        private static int hitsTaken;
        private static Mob chainBoss;
        private static void ResetBossChain() { chainBoss=null; hitsTaken=0; }'''),
        ('            currentMap = map;', '            ResetBossChain();\n            currentMap = map;'),
        ('            if (!economy.CompleteRevive(paid)) return;', '            if (!economy.CompleteRevive(paid)) return;\n            ResetBossChain();'),
        ('            hitsTaken = 0;\n            empowered = true;', '            ResetBossChain();\n            empowered = true;'),
        ('            target.startDie();', '            if (target==chainBoss) ResetBossChain();\n            target.startDie();'),
        ('            if (empowered) mFont.tahoma_7b_white.drawString(g,"Phản công x2"', '''            if (chainBoss!=null && chainBoss.hp<=0) ResetBossChain();
            if (hitsTaken>0 && MenuReady())
                mFont.tahoma_7b_white.drawString(g,"Đòn boss kế: x"+(hitsTaken<20 ? (1L<<hitsTaken).ToString() : "2^"+hitsTaken),middle,GameCanvas.h-75,mFont.CENTER,mFont.tahoma_7b_dark);
            if (empowered) mFont.tahoma_7b_white.drawString(g,"Phản công x2"''')])
    edit(d/'OfflineEconomy.cs',[
        ('            public long cardMs;', '            public long cardMs;\n            public bool endless;'),
        ('            GiveOnce(521,72,ref wallet.gotTrainer);','''            if (!wallet.gotTrainer && perpetualCard==null)
            {
                foreach (var slots in new[] {player.arrItemBag,player.arrItemBox})
                {
                    int index=Array.IndexOf(slots,null);
                    if (index<0) continue;
                    var gift=CreateItem(offers[72],1);
                    gift.indexUI=index;
                    slots[index]=gift;
                    SetPerpetual(gift);
                    break;
                }
            }'''),
        ('        private Item trainingCard;', '''        private Item trainingCard, perpetualCard;
        private const long TwentyMinutes=1200000L;
        private void SetPerpetual(Item card)
        {
            perpetualCard=card;
            wallet.gotTrainer=true;
            card.info="Thẻ tặng 20 phút vĩnh viễn. Bấm dùng để bật hoặc tắt.";
            cardTime[card]=TwentyMinutes;
        }'''),
        ('            if (item==trainingCard && Training) return TrainingLabel;', '''            if (item==perpetualCard && item!=null) return Training && item==trainingCard ? "BẬT - 20 phút vĩnh viễn" : "20 phút vĩnh viễn";
            if (item==trainingCard && Training) return TrainingLabel;'''),
        ('                wallet.trainingMs=System.Math.Max(0L,wallet.trainingMs-System.Math.Max(0L,now-lastTrainingClock));','''                wallet.trainingMs=trainingCard!=null && trainingCard==perpetualCard ? TwentyMinutes
                    : System.Math.Max(0L,wallet.trainingMs-System.Math.Max(0L,now-lastTrainingClock));'''),
        ('            if (slot<0) slot=Array.FindIndex(player.arrItemBag,it=>it!=null && it.template.id==521);','''            if (slot<0 && Carries(perpetualCard)) slot=Array.IndexOf(player.arrItemBag,perpetualCard);
            if (slot<0) slot=Array.FindIndex(player.arrItemBag,it=>it!=null && it.template.id==521);'''),
        ('                if(item.template.id==521 && owned.cardMs>0)', '''                if(item.template.id==521 && owned.endless) SetPerpetual(item);
                else if(item.template.id==521 && owned.cardMs>0)'''),
        ('                if(item.template.id==521 && cardTime.TryGetValue(item,out long ms)) owned.cardMs=ms;', '''                owned.endless=item==perpetualCard;
                if(item.template.id==521 && cardTime.TryGetValue(item,out long ms)) owned.cardMs=ms;'''),
        ('if (item == null || IsUnlimitedBean(item) || !offers.TryGetValue(item.itemId,', 'if (item == null || item==perpetualCard || IsUnlimitedBean(item) || !offers.TryGetValue(item.itemId,'),
        ('if (IsUnlimitedBean(item) || (where == 0 && LocalTraining.DiscipleFused))', 'if (item==perpetualCard || IsUnlimitedBean(item) || (where == 0 && LocalTraining.DiscipleFused))')])

# Imperial Sword: pool rain along terrain, under actors and controls.
for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    edit(d/"GameScr.cs",[("            LocalTraining.PaintImperialSky();","            LocalTraining.PaintImperialSky();\n            LocalTraining.PaintImperialSea(g);")])
    insert_method(d/"LocalImperialSword.cs","        internal static void PaintImperialSky()",'''        internal static void PaintImperialSea(mGraphics g)
        {
            if (!ImperialCasting || Event.current==null || Event.current.type!=EventType.Repaint) return;
            float age=Focus.Clock-imperial.started;
            if(age<ImperialSwordVisual.RainStart || age>=ImperialSwordVisual.End) return;
            int ts=TileMap.size, tx=g.getTranslateX(), ty=g.getTranslateY();
            if(ts<=0 || TileMap.tmw<=0 || TileMap.tmh<=0) return;
            int w=GameCanvas.w,h=GameCanvas.h;
            int first=Mathf.Max(0,Mathf.FloorToInt(-tx/(float)ts));
            int last=Mathf.Min(TileMap.tmw-1,Mathf.FloorToInt((w-1-tx)/(float)ts));
            int low=Mathf.Max(0,Mathf.FloorToInt(-ty/(float)ts));
            int high=Mathf.Min(TileMap.tmh-1,Mathf.CeilToInt((h+16-ty)/(float)ts));
            int start=first, line=-1;
            for(int col=first;col<=last+1;col++)
            {
                int best=-1, gap=int.MaxValue;
                if(col<=last) for(int row=low;row<=high;row++)
                {
                    if((TileMap.tileTypeAt(col,row)&2)==0) continue;
                    int delta=Mathf.Abs(row*ts-imperial.impact.y);
                    if(delta<gap) { gap=delta; best=row; }
                }
                if(best==line) continue;
                if(line>=0)
                    ImperialSwordVisual.BloodShore(age,start*ts,col*ts,line*ts+ty,tx,
                        imperial.impact.x,w,h,mGraphics.zoomLevel);
                start=col;
                line=best;
            }
        }
''')
p=scripts/"ImperialSwordVisual.cs"
insert_method(p,'    internal static void PaintSky(float age, int width, int height, int zoom)', '''    private static Texture2D bloodSurface;
    internal static void BloodShore(float age,int left,int right,int ground,int tx,int hit,int w,int h,int z)
    {
        if(!CanPaint(age)) return;
        float rise=Smooth(RainStart,RainStart+.78f,age);
        float drain=1f-Smooth(Impact+.32f,End,age);
        float strength=rise*drain;
        float x0=Mathf.Max(0,left+tx), x1=Mathf.Min(w,right+tx);
        if(strength<=0f || x1<=x0 || ground>h+16) return;
        EnsureTextures();
        if(bloodSurface==null) bloodSurface=Texture(TextureWrapMode.Repeat,(u,v)=>{
            float a=u*6.2831853f;
            float ripple=.036f*Mathf.Sin(3*a)+.018f*Mathf.Sin(7*a+.7f)+.009f*Mathf.Cos(13*a);
            float depth=.89f+ripple-v;
            if(depth<0) return Color.clear;
            float glint=Mathf.Pow(Mathf.Max(0,Mathf.Cos(depth*79f+1.4f*Mathf.Sin(5*a)+.7f*Mathf.Cos(11*a))),9f);
            float shine=glint*(.5f+.5f*Mathf.Sin(7*a+depth*14f))*Mathf.Clamp01(1-depth*1.4f);
            float rim=Mathf.Clamp01(1f-depth*44f);
            Color c=Color.Lerp(new Color(.81f,.008f,.059f),new Color(.115f,.002f,.022f),Smooth(0,.76f,depth));
            c.r+=shine*.38f+rim*.25f;
            c.g+=shine*.073f+rim*.17f;
            c.b+=shine*.086f+rim*.15f;
            return c;
        });
        Color saved=GUI.color;
        try
        {
            float top=ground-5f-9f*strength;
            float span=x1-x0;
            GUI.color=new Color(.115f,.002f,.022f,.98f*strength);
            if(top+43<h) GUI.DrawTexture(new Rect(x0*z,(top+43)*z,span*z,(h-top-43)*z),Texture2D.whiteTexture);
            GUI.color=new Color(1,1,1,.98f*strength);
            GUI.DrawTextureWithTexCoords(new Rect(x0*z,top*z,span*z,44*z),bloodSurface,
                new Rect((x0-tx)/134f-age*.18f,.01f,span/134f,.98f));
            for(int i=Mathf.FloorToInt((x0-tx)/33f);i<=Mathf.CeilToInt((x1-tx)/33f);i++)
            {
                float phase=Mathf.Repeat(age*2.6f+i*.618f,1f);
                float x=i*33f+tx+16f+7f*Mathf.Sin(i*17f);
                if(x<x0 || x>=x1) continue;
                Halo(new Vector2(x,top+10+Mathf.Abs(i%4)*4),2+phase*13,1+phase*2.2f,
                    new Color(1f,.22f,.22f,(1-phase)*strength*.68f),z);
            }
            float t=age-Impact;
            if(t>=0 && t<.55f)
            {
                float k=t/.55f;
                for(int side=-1;side<=1;side+=2)
                {
                    float x=hit+tx+side*k*w*.76f;
                    if(x<x0 || x>=x1) continue;
                    Vector2 crest=new Vector2(x,top+6f);
                    Halo(crest,38,6,new Color(1,.14f,.21f,1-k),z);
                    for(int j=0;j<9;j++)
                    {
                        float p=Mathf.Repeat(k*2.2f+j*.381f,1f);
                        Vector2 drop=crest+new Vector2(side*(j*3-14),-4*p*(1-p)*(10+4*j));
                        Stroke(drop,drop+new Vector2(side*2f,3f+4f*p),1.8f,
                            new Color(1f,.035f,.087f,1-k),z);
                    }
                }
            }
        }
        finally { GUI.color=saved; }
    }
''')
edit(p,[('new Color(1f, 0.63f, 0.28f, burst)','new Color(1f, 0.085f, 0.16f, burst)'),
        ('new Color(1f, 0.44f, 0.19f, burst * 0.8f)','new Color(1f, 0.105f, 0.18f, burst * 0.8f)')])

# Gold dash control, with the same circular hit test for primary and secondary fingers.
for client in ("Game1","Game2"):
    d=scripts/"Assembly-CSharp"/client
    p=d/"OfflineDodge.cs"
    edit(p,[
      ("private const int ButtonWidth = 38, ButtonHeight = 26;", "private const int ButtonWidth = 46, ButtonHeight = ButtonWidth;"),
      ("ButtonBounds().Contains(pos)", "ButtonHit(pos)"),
      ("ButtonBounds().Contains(new Vector2(GameCanvas.px, GameCanvas.py))", "ButtonHit(new Vector2(GameCanvas.px, GameCanvas.py))")])
    block(p,"        internal void PaintButton(mGraphics g)", "        internal void PaintTrail(mGraphics g, Char player)",'''        private static bool ButtonHit(Vector2 point)
        {
            Vector2 delta=point-ButtonBounds().center;
            return delta.sqrMagnitude<=ButtonWidth*ButtonWidth*.25f;
        }
        internal void PaintButton(mGraphics g)
        {
            if (!ButtonAvailable() || LocalTraining.Flying) return;
            Rect bounds=ButtonBounds();
            float remaining=Mathf.Clamp(readyAt-Time.realtimeSinceStartup,0f,Cooldown);
            GoldDashArt.Paint(bounds,mGraphics.zoomLevel,remaining/Cooldown);
            if (remaining>0f)
            {
                string seconds=(Mathf.Ceil(remaining*10f)*.1f).ToString("0.0",System.Globalization.CultureInfo.InvariantCulture);
                mFont.tahoma_7b_white.drawString(g,seconds,(int)bounds.center.x,(int)bounds.center.y-6,mFont.CENTER,mFont.tahoma_7b_dark);
            }
        }

''')
p=scripts/"SwordVolleyEffect.cs"
p.write_text(p.read_text()+'''
internal static class GoldDashArt
{
    private static Texture2D face;
    private static readonly Texture2D[] masks=new Texture2D[31];
    private static readonly float[] bolt={.18f,.61f,.53f,.61f,.105f,.115f,.412f,.115f,-.39f,-.65f,-.119f,-.075f,-.382f,-.075f};
    private static readonly float[] wing={-.62f,.37f,.025f,.37f,-.097f,.215f,-.44f,.215f};
    private static readonly float[] feather={-.72f,.153f,-.175f,.153f,-.284f,.021f,-.54f,.021f};
    private static bool Inside(float x,float y,float[] polygon)
    {
        bool on=false;
        for(int i=0,j=polygon.Length-2;i<polygon.Length;j=i,i+=2)
        {
            float a=polygon[i+1],b=polygon[j+1];
            if ((a>y)!=(b>y) && x<polygon[i]+(polygon[j]-polygon[i])*(y-a)/(b-a)) on=!on;
        }
        return on;
    }
    private static bool Mark(float x,float y)
    {
        return Inside(x,y,bolt) || Inside(x,y,wing) || Inside(x,y,feather);
    }
    private static Color Pixel(float x,float y,int step)
    {
        float r=Mathf.Sqrt(x*x+y*y);
        if (r>=1) return Color.clear;
        if (step>0)
        {
            if (r>.937f) return Color.clear;
            float fraction=Mathf.Repeat(Mathf.Atan2(x,y)/(2f*Mathf.PI),1f);
            if (r<.785f) return new Color(.105f,.047f,.025f,.74f);
            return fraction<1f-step/30f ? new Color(1f,.95f,.46f,.98f) : new Color(.15f,.075f,.018f,.91f);
        }
        if(r>.948f) return new Color(.205f,.089f,.016f,Mathf.Clamp01((1-r)*58));
        float light=.5f+.5f*Mathf.Cos(Mathf.Atan2(y,x)*2f+1.35f);
        if(r>.83f)
        {
            float bevel=Mathf.Clamp01(1-Mathf.Abs(r-.903f)*16);
            return Color.Lerp(new Color(.77f,.35f,.015f),new Color(1f,1f,.79f),light*.67f+bevel*.43f);
        }
        if(r>.79f) return new Color(.36f,.145f,.005f);
        if(r>.757f) return new Color(1f,.835f,.235f);
        if(Mark(x,y)) return Color.Lerp(new Color(1f,.85f,.32f),Color.white,Mathf.Clamp01(.83f+y*.64f));
        if(Mark(x-.035f,y+.075f) || Mark(x+.033f,y+.04f)) return new Color(.47f,.165f,.006f);
        float shine=Mathf.Clamp01(1.1f-r*1.25f+.42f*y);
        Color c=Color.Lerp(new Color(.84f,.335f,.003f),new Color(1f,.796f,.046f),shine);
        float ray=Mathf.Abs(y-.56f*x+.17f);
        if(ray<.13f) c=Color.Lerp(c,new Color(1f,.95f,.28f),.5f*(1-ray/.13f));
        if(y>.38f && r>.655f) c=Color.Lerp(c,Color.white,.38f);
        if(Mathf.Abs(x-.51f)+Mathf.Abs(y+.29f)<.08f) c=Color.white;
        return c;
    }
    private static Texture2D Bake(int step)
    {
        int n=step==0 ? 160 : 64;
        var pixels=new Color32[n*n];
        for(int y=0;y<n;y++) for(int x=0;x<n;x++)
            pixels[y*n+x]=Pixel((2f*x+1)/n-1f,(2f*y+1)/n-1f,step);
        var tex=new Texture2D(n,n,TextureFormat.RGBA32,false);
        tex.filterMode=FilterMode.Bilinear;
        tex.wrapMode=TextureWrapMode.Clamp;
        tex.SetPixels32(pixels);
        tex.Apply(false,true);
        return tex;
    }
    internal static void Paint(Rect bounds,int zoom,float remaining)
    {
        if(Event.current==null || Event.current.type!=EventType.Repaint) return;
        if(face==null) face=Bake(0);
        Rect r=new Rect(bounds.x*zoom,bounds.y*zoom,bounds.width*zoom,bounds.height*zoom);
        Color old=GUI.color;
        try
        {
            GUI.color=Color.white;
            GUI.DrawTexture(r,face);
            int step=Mathf.Clamp(Mathf.CeilToInt(remaining*30),0,30);
            if(step>0)
            {
                if(masks[step]==null) masks[step]=Bake(step);
                GUI.DrawTexture(r,masks[step]);
            }
        }
        finally { GUI.color=old; }
    }
}
''')

edit(scripts/"LocalEarthSkills.cs",[("        return catalog.templates;",'''        if (resourceName == "skill_template")
        {
            foreach (Template t in catalog.templates)
            {
                if (t.id != 27) continue;
                t.name = "Ultra Instinct";
                t.damageInfo = "Tăng sát thương #%";
                t.description = "Bộc phát hào quang bạc, tăng sát thương tạm thời.";
                foreach (Level lv in t.levels) lv.info = "Ultra Instinct · " + Mathf.Clamp(lv.damage,5,120) + " giây";
            }
        }
        return catalog.templates;''')])
for client in ("Game1","Game2"):
    p=scripts/"Assembly-CSharp"/client/"LocalTraining.cs"
    edit(p,[
        ('transformedUntil, meleeAuraUntil;', 'transformedUntil, formStarted, meleeAuraUntil;'),
        ('transformedUntil = Focus.Clock + Mathf.Clamp(skill.damage, 5, 120);','formStarted = Focus.Clock;\n                transformedUntil = formStarted + Mathf.Clamp(skill.damage, 5, 120);'),
        ('"Biến hình: tăng "', '"Ultra Instinct tăng "'),
        ('            if (melee || form)', '''            if (form) SwordVolleyEffect.PaintInstinct(new Vector2(player.cx+g.getTranslateX(),player.cy+g.getTranslateY()),
                now-formStarted,transformedUntil-now,mGraphics.zoomLevel);
            if (melee)'''),
        ('(melee ? 4.8f : 2.2f)', '4.8f'),
        ('melee ? (i % 3 == 0 ? 0xFF4732 : 0x990012) : (i % 3 == 0 ? 0xFFFFBA : 0xB78221)', 'i % 3 == 0 ? 0xFF4732 : 0x990012')])

insert_method(scripts/"SwordVolleyEffect.cs",'    private static void EnsureTextures()', '''    private static Texture2D silverVeil, dew;
    private static void MakeInstinct()
    {
        MakeWave();
        if (silverVeil != null && dew != null) return;
        const int n=128;
        var veil=new Color[n*n];
        for(int y=0;y<n;y++) for(int x=0;x<n;x++)
        {
            float u=(x+.5f)/64f-1f, v=(y+.5f)/64f-1f;
            float a=Mathf.Atan2(v,u);
            float r=Mathf.Sqrt(u*u+v*v);
            float edge=.60f+.043f*Mathf.Sin(9*a)+.025f*Mathf.Cos(17*a)
                +Mathf.Max(0,v)*.16f*Mathf.Pow(Mathf.Abs(Mathf.Sin(11*a)),4);
            float d=r-edge;
            Color c=Color.Lerp(new Color(.37f,.14f,.96f),new Color(.37f,.78f,1f),Mathf.Clamp01(1f-6f*Mathf.Abs(d)));
            c=Color.Lerp(c,Color.white,Mathf.Clamp01(1f-26f*Mathf.Abs(d)));
            c.a=Mathf.Clamp01(.48f-2.4f*Mathf.Abs(d)+.53f*Mathf.Exp(-410f*d*d));
            veil[y*n+x]=c;
        }
        silverVeil=MakeTexture(n,n,veil);
        var bead=new Color[32*32];
        for(int y=0;y<32;y++) for(int x=0;x<32;x++)
        {
            float v=(y-15.5f)/16f, u=(x-15.5f)/16f;
            float dx=u/(.81f-.23f*v), dy=(v+.06f)/.91f;
            float r=Mathf.Sqrt(dx*dx+dy*dy);
            float glint=Mathf.Exp(-38f*((u+.27f)*(u+.27f)+(v-.28f)*(v-.28f)));
            float rim=Mathf.Clamp01((r-.54f)*2.6f);
            Color c=Color.Lerp(new Color(.31f,.55f,1f),Color.white,Mathf.Clamp01(rim+.95f*glint-.51f*v));
            c.a=Mathf.Clamp01(.36f+.59f*rim+glint)*Mathf.Clamp01((1f-r)*10f);
            bead[y*32+x]=c;
        }
        dew=MakeTexture(32,32,bead);
    }

    internal static void PaintInstinct(Vector2 foot,float age,float left,int z)
    {
        if(Event.current==null || Event.current.type!=EventType.Repaint || left<=0f) return;
        MakeInstinct();
        Color saved=GUI.color;
        Matrix4x4 matrix=GUI.matrix;
        try
        {
            float fade=Mathf.Clamp01(left*3f), flash=Mathf.Clamp01(1f-age*2f);
            float pulse=Mathf.Sin(age*7f);
            Vector2 mid=foot-new Vector2(0,26);
            Draw(halo,mid,113,127,0,new Color(.49f,.27f,1f,fade*(.27f+.32f*flash)),Vector2.zero,z);
            Draw(halo,foot,91,13,0,new Color(.64f,.89f,1f,.87f*fade),Vector2.zero,z);
            if(flash>0f) Draw(silverVeil,foot,172-120*flash,30-18*flash,0,new Color(1,1,1,flash),Vector2.zero,z);
            Draw(silverVeil,mid,89+4*pulse,98+6*pulse,5*Mathf.Sin(age*5f),new Color(.79f,.61f,1f,.65f*fade),Vector2.zero,z);
            Draw(silverVeil,mid,68-3*pulse,83-4*pulse,-6*Mathf.Sin(age*6f),new Color(1,1,1,.94f*fade),Vector2.zero,z);
            for(int i=0;i<10;i++)
            {
                float side=i%2==0 ? -1f : 1f;
                float t=Mathf.Repeat(age*(.81f+.13f*(i%4))+i*.381966f,1f);
                float alpha=Mathf.Sin(t*Mathf.PI)*fade;
                Vector2 at=foot+new Vector2(side*(14+i*1.74f+4*t),-5-t*57);
                float length=32+8*(i%4)+flash*29;
                Draw(halo,at,8,length,-side*6f,new Color(.39f,.77f,1f,.62f*alpha),Vector2.zero,z);
                Draw(halo,at,2.9f,length*.86f,-side*6f,new Color(1,1,1,alpha),Vector2.zero,z);
            }
            for(int i=0;i<19;i++)
            {
                float t=Mathf.Repeat(age*(.35f+.073f*(i%5))+i*.618034f,1f);
                float side=i%2==0 ? -1f : 1f;
                float x=side*(13+(i*7)%22+4*Mathf.Sin(age*2.1f+i));
                float alpha=fade*Mathf.Clamp01(t*7f)*Mathf.Clamp01((1f-t)*4f);
                Vector2 at=foot+new Vector2(x,-2-76*t*t-10*t);
                float size=2.6f+i%4;
                Draw(dew,at,size,size*1.26f,12*Mathf.Sin(age*3+i),new Color(1,1,1,alpha),Vector2.zero,z);
            }
        }
        finally { GUI.color=saved; GUI.matrix=matrix; }
    }
''')
