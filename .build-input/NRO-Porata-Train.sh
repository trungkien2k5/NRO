#!/usr/bin/env bash
set -euo pipefail
root="${1:-$HOME/Downloads/NRO-codex-ios-offline-515mb/unity}"
cd "$root"
test -f Assets/Scenes/NROL.unity || { echo 'Khong tim thay Game1'; exit 1; }
test ! -f Temp/UnityLockfile || { echo 'Hay dong Unity Editor truoc.'; exit 1; }
if grep -q 'private static void CheckTrainPosition' Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs && grep -q 'RetiredBooks' Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs; then
 echo "Ban va nay da duoc cai."; exit 0
fi
backup="$(cd .. && pwd)/NRO-train-backup-$(date +%Y%m%d-%H%M%S)-$$"
mkdir "$backup"
echo "Backup: $backup"
files=(
Assets/Resources/BundledGameData/offline_shops.json
Assets/Scripts/Assembly-CSharp/Game1/Char.cs
Assets/Scripts/Assembly-CSharp/Game1/LocalDisciple.cs
Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineDodge.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
Assets/Scripts/Assembly-CSharp/Game1/Panel.cs

)
for f in "${files[@]}"; do
  mkdir -p "$backup/old/$(dirname "$f")" "$backup/new/$(dirname "$f")"
  cp "$f" "$backup/old/$f"
  sed 's/\r$//' "$f" > "$backup/new/$f"
done
(
cd "$backup/new"
git apply --whitespace=nowarn - <<'PATCH'
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/Char.cs b/Assets/Scripts/Assembly-CSharp/Game1/Char.cs
index 7bf55fa..7ad7215 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Char.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Char.cs
@@ -5699,5 +5699,9 @@ namespace Game1
 		{
             if (me && isPaintBag && statusMe != 14) LocalTraining.DodgePose(ref cf, ref cdir);
-            if (me && isPaintBag && statusMe != 14) LocalTraining.PaintBack(g, cx, cy, cdir);
+            if (me && isPaintBag && statusMe != 14)
+            {
+                LocalTraining.PaintPorataAura(g, cx, cy);
+                LocalTraining.PaintBack(g, cx, cy, cdir);
+            }
             else if (!me && isPet && isPaintBag && statusMe != 14) LocalTraining.PaintDiscipleBack(this, g, cx, cy, cdir);
             bool silver = me && isPaintBag && statusMe != 14 && LocalTraining.SilverForm &&
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/LocalDisciple.cs b/Assets/Scripts/Assembly-CSharp/Game1/LocalDisciple.cs
index c3f11e6..f31754c 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/LocalDisciple.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/LocalDisciple.cs
@@ -277,5 +277,5 @@ namespace Game1
                 if (owner.cPower < earring.powerRequire)
                 {
-                    OfflineEconomy.Message("Cần " + Res.formatNumber(earring.powerRequire) + " sức mạnh để dùng bông tai.");
+                    OfflineEconomy.Message("Cần " + NinjaUtil.getMoneys(earring.powerRequire) + " sức mạnh để dùng bông tai.");
                     return;
                 }
@@ -329,4 +329,5 @@ namespace Game1
         }
 
+        internal bool PorataAwake => IsFused && porata != null && porata.template.id == OfflineEconomy.PorataTwo;
         internal bool IsFused => fusionUntil != 0f;
 
@@ -346,7 +347,7 @@ namespace Game1
                     if (option.optionTemplate.id == 50) attackBonus += option.param;
                 owner.cDamFull = (long)global::System.Math.Min(long.MaxValue, owner.cDamFull + decimal.Floor((decimal)owner.cDamFull * attackBonus / 100));
-                owner.head = 1437;
-                owner.body = 1438;
-                owner.leg = 1439;
+                owner.head = 906;
+                owner.body = 880;
+                owner.leg = 881;
             }
             else
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
index a7408d7..601b582 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
@@ -111,4 +111,30 @@ namespace Game1
         }
 
+        internal static void PaintPorataAura(mGraphics g, int x, int y)
+        {
+            if (!playing || disciple == null || !disciple.PorataAwake || SilverForm) return;
+            float tick = Focus.Clock;
+            for (int side = -1; side <= 1; side += 2)
+            {
+                for (int i = 0; i < 6; i++)
+                {
+                    float phase = Mathf.Repeat(tick * 1.25f + i * .167f + side * .08f, 1f);
+                    int px = x + side * (10 + Mathf.RoundToInt(7f * Mathf.Sin(phase * Mathf.PI)));
+                    int py = y - 3 - (int)(phase * 41);
+                    int len = 2 + (int)(6f * Mathf.Sin(phase * Mathf.PI));
+                    g.setColor(i % 2 == 0 ? 0x633ADE : 0x127AA9);
+                    g.fillRect(px - 1, py, 3, len);
+                    g.setColor(i % 2 == 0 ? 0xD1B5FF : 0x75FAFF);
+                    g.fillRect(px, py - 1, 1, len);
+                    if (i % 3 == 0)
+                    {
+                        g.setColor(0xFFF1A4);
+                        g.fillRect(px - 2, py, 5, 1);
+                        g.fillRect(px, py - 2, 1, 5);
+                    }
+                }
+            }
+        }
+
         internal static void PaintBack(mGraphics g, int x, int y, int direction)
         {
@@ -516,4 +542,6 @@ namespace Game1
             Char player = Char.myCharz();
             Vector2Int point = SafeLanding(map, x, y);
+            lastTrainGround = point;
+            lastTrainMap = map.id;
             player.currentMovePoint = null;
             player.isLockMove = player.isFlyUp = false;
@@ -1419,4 +1447,5 @@ namespace Game1
 
             TickRuntimeCombat(Char.myCharz());
+            CheckTrainPosition(Char.myCharz());
             TrainTick(now);
             TickImperial(Char.myCharz(), now);
@@ -1575,4 +1604,65 @@ namespace Game1
             }
         }
+        private static int lastTrainMap = -1;
+        private static Vector2Int lastTrainGround;
+        private static void CheckTrainPosition(Char p)
+        {
+            if (!TrainingActive || currentMap == null || lastTrainMap != TileMap.mapID ||
+                currentMap.id != TileMap.mapID || Flying || pendingMap != null || ImperialCasting ||
+                p.isTeleport || IsDodging(p) || WaitingForRevive || p.isDie) return;
+            if (p.cx >= 32 && p.cx <= TileMap.pxw - 32 && p.cy >= 48 && p.cy % 24 == 0 &&
+                Walkable(p.cx, p.cy / 24))
+            {
+                foreach (var gate in currentMap.portals)
+                    if (gate.Contains(p.cx, p.cy, 26)) return;
+                lastTrainGround = new Vector2Int(p.cx, p.cy);
+                return;
+            }
+            if (p.cy >= 0 && p.cy < TileMap.pxh && p.cx >= 0 && p.cx < TileMap.pxw &&
+                !(p.cy <= 24 && (p.cx <= 24 || p.cx >= TileMap.pxw - 24))) return;
+            if (!Walkable(lastTrainGround.x, lastTrainGround.y / 24)) return;
+            p.currentMovePoint = null;
+            p.endMovePointCommand = null;
+            p.vMovePoints.removeAllElements();
+            p.cvx = p.cvy = p.fy = 0;
+            p.cx = p.cxSend = p.cxFocus = p.xSd = lastTrainGround.x;
+            p.cy = p.cySend = p.cyFocus = p.ySd = lastTrainGround.y;
+            p.isFlyUp = p.isMount = p.isStartMount = p.isEndMount = false;
+            p.mobFocus = null;
+            p.statusMe = 1;
+        }
+
+        private static bool TrainTarget(Mob m)
+        {
+            return m != null && m.hp > 0 && !m.isDie && m.status != 0 && actors.Contains(m) && MayAssist(m)
+                && m.x >= 24 && m.x <= TileMap.pxw - 24 && m.y >= 36 && m.y <= TileMap.pxh - 24;
+        }
+
+        private static bool TrainLanding(Mob m, int from, out Vector2Int point)
+        {
+            point = Vector2Int.zero;
+            int side = from <= m.x ? -1 : 1;
+            int bestScore = int.MaxValue;
+            for (int j = 0; j < 3; j++)
+            {
+                int x = m.x + (j == 0 ? side * 21 : j == 1 ? -side * 21 : 0);
+                if (x < 32 || x > TileMap.pxw - 32) continue;
+                for (int row = m.y / 24 - 1; row <= m.y / 24 + 4; row++)
+                {
+                    int y = row * 24;
+                    if (y < 48 || Mathf.Abs(y - m.y) > 96 || !Walkable(x, row)) continue;
+                    int score = Mathf.Abs(y - m.y) + j * 3;
+                    if (score >= bestScore) continue;
+                    bool gate = false;
+                    foreach (var portal in currentMap.portals)
+                        if (portal.Contains(x, y, 26)) { gate = true; break; }
+                    if (gate) continue;
+                    bestScore = score;
+                    point = new Vector2Int(x, y);
+                }
+            }
+            return bestScore < int.MaxValue;
+        }
+
         private static float nextTrain,nextTrainSave;
         private static void TrainTick(float now)
@@ -1588,19 +1678,32 @@ namespace Game1
             if (p.cHP<p.cHPFull*.45 || p.cMP<p.cMPFull*.18) economy.TryUseQuickBean();
             if (runtimeSkill!=null || swordTarget!=null || p.skillPaint!=null || p.currentMovePoint!=null) return;
+            if (currentMap == null || currentMap.id != TileMap.mapID || now < canTravelAt || p.isTeleport) return;
+            if (p.mobFocus != null && !TrainTarget(p.mobFocus)) p.mobFocus = null;
             Mob best=null;
+            Vector2Int landing = Vector2Int.zero;
             long dist=long.MaxValue;
             for (int i=0;i<GameScr.vMob.size();i++)
             {
-                if (!(GameScr.vMob.elementAt(i) is Mob m) || m.hp<=0 || !actors.Contains(m) || !MayAssist(m)) continue;
+                if (!(GameScr.vMob.elementAt(i) is Mob m) || !TrainTarget(m)) continue;
                 long dx=m.x-p.cx, dy=m.y-p.cy;
                 long range=dx*dx+dy*dy;
-                if (range<dist) { best=m;dist=range; }
+                if (range >= dist) continue;
+                Vector2Int next = new Vector2Int(p.cx, p.cy);
+                if ((Mathf.Abs(m.x-p.cx)>31 || Mathf.Abs(m.y-p.cy)>30) && !TrainLanding(m,p.cx,out next))
+                {
+                    if (range > 180L * 180L) continue;
+                    next = new Vector2Int(p.cx,p.cy);
+                }
+                best=m; dist=range; landing=next;
             }
             if (best==null) return;
             long ms=mSystem.currentTimeMillis();
-            if (Mathf.Abs(p.cx-best.x)>31 || Mathf.Abs(p.cy-best.y)>30)
+            p.charFocus=null;
+            p.npcFocus=null;
+            p.itemFocus=null;
+            p.mobFocus=best;
+            if (Mathf.Abs(p.cx-landing.x)>3 || Mathf.Abs(p.cy-landing.y)>3)
             {
-                dodge.BlinkToMob(p,best);
-                p.mobFocus=best;
+                dodge.BlinkToMob(p,best,landing);
                 return;
             }
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineDodge.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineDodge.cs
index 4c03bb0..069a845 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineDodge.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineDodge.cs
@@ -133,11 +133,14 @@ namespace Game1
 
         private bool trainBlink;
-        internal void BlinkToMob(Char player,Mob mob)
+        internal void BlinkToMob(Char player,Mob mob,Vector2Int point)
         {
-            int side=player.cx<=mob.x ? 1 : -1;
-            int x=Mathf.Clamp(mob.x-side*21,24,TileMap.pxw-24);
-            int y=Mathf.Clamp(mob.y,24,TileMap.pxh-24);
-            if (TileMap.tileTypeAt(x,y-8,2)) x=Mathf.Clamp(mob.x,24,TileMap.pxw-24);
+            int x=point.x, y=point.y;
+            if (mob == null || mob.hp <= 0 || mob.isDie || !LocalTraining.Walkable(x,y/24)) return;
+            int side=mob.x>=x ? 1 : -1;
             Halt(player);
+            player.isFlyUp = player.isStartMount = player.isMount = player.isEndMount = false;
+            player.xdis = 0;
+            player.statusMe = 1;
+            player.fy = 0;
             blinkFrom=new Vector2(player.cx,player.cy-15);
             blinkTo=new Vector2(x,y-15);
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
index f837e4f..2543949 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
@@ -344,4 +344,8 @@ namespace Game1
         internal int GreenDrops => wallet.greenDrops;
 
+        // Removed book offers from older saves must not invalidate the whole inventory.
+        private static readonly int[] RetiredBooks = { 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248, 249, 250, 251, 252, 253, 254, 255, 256, 257, 258, 259, 260, 261, 262, 263, 264, 265, 266, 267, 268, 269, 270, 271, 272, 273, 274, 275, 276, 277, 278, 279, 280, 281, 282, 283, 284, 285, 286, 287, 288, 289, 290, 291, 292, 293, 294, 295, 296, 297, 298, 299, 300, 301, 302, 303, 304, 305, 306, 307, 308, 309, 310, 311, 312, 313, 314, 315, 316, 317, 318, 319, 320, 321, 322, 323, 324, 325, 326, 327, 328, 329, 330, 331, 332, 333, 334, 335, 336, 337, 338, 339, 340, 341, 342, 343, 344, 345, 346, 347, 348, 349, 350, 351, 352, 353, 354, 355, 356, 357, 358, 359, 360, 361, 362, 363, 364, 365, 366, 367, 368, 369, 370, 1313, 1314, 1315, 1316, 1317, 1318, 1319, 1320, 1321, 1322, 1323, 1324, 1325, 1326, 1327, 1347, 1349, 1351 };
+        private static bool Collectible(int id) => id == 933 || id == 935 || id == 536;
+
         private void RestoreItems(Owned[] saved, Item[] destination)
         {
@@ -356,4 +360,5 @@ namespace Game1
                 Owned owned = saved[index];
                 if (owned == null || owned.qty <= 0) continue;
+                if (Array.BinarySearch(RetiredBooks, owned.offer) >= 0) continue;
                 if (offers.TryGetValue(owned.offer, out OfflineAdventureData.Offer offer))
                     destination[index] = CreateItem(offer, owned.qty);
@@ -532,10 +537,10 @@ namespace Game1
         }
 
-        private static string PriceLabel(int price) => price == 0 ? "Miễn phí" : price + " Ngọc Xanh";
+        private static string PriceLabel(int price) => price == 0 ? "Miễn phí" : NinjaUtil.getMoneys(price) + " Ngọc Xanh";
 
         private void ConfirmBuy(OfflineAdventureData.Offer offer)
         {
             Item display = CreateItem(offer, 1);
-            if (offer.item != 521 && TimedCharmTicks(offer) == 0 && display.template.type != Item.TYPE_DAUTHAN
+            if (!Collectible(offer.item) && offer.item != 521 && TimedCharmTicks(offer) == 0 && display.template.type != Item.TYPE_DAUTHAN
                 && EquipmentSlot(display) < 0 && !IsCapsule(display.template.id) && !IsPorata(display.template.id) && !IsCrystal(display.template.id))
             { GameCanvas.startOKDlg("Vật phẩm này hiện chưa có chức năng offline. Chưa trừ ngọc xanh."); return; }
@@ -543,4 +548,6 @@ namespace Game1
             if (TimedCharmTicks(offer) > 0)
                 info += "\nCó hiệu lực ngay trong " + offer.category + ". Mua thêm sẽ nối hạn.";
+            else if (Collectible(offer.item))
+                info += "\n" + (offer.item == 536 ? "Chưa có hiệu ứng giáp tập luyện offline." : "Nguyên liệu Porata. Chưa có chức năng ghép offline.");
             else if (offer.item != 521 && display.template.type > Item.TYPE_DAUTHAN && EquipmentSlot(display) < 0 && !IsCapsule(display.template.id) && !IsPorata(display.template.id) && !IsCrystal(display.template.id))
             {
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
index a74c952..3331091 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
@@ -1805,10 +1805,10 @@ namespace Game1
                 if (currItem.template.strRequire > 1)
                 {
-                    string text3 = mResources.pow_request + ": " + currItem.template.strRequire;
+                    string text3 = mResources.pow_request + ": " + NinjaUtil.getMoneys(currItem.template.strRequire);
                     if (currItem.template.strRequire > Char.myCharz().cPower)
                     {
                         text = text + "\n|3|1|" + text3;
                         string text4 = text;
-                        text = text4 + "\n|3|1|" + mResources.your_pow + ": " + Char.myCharz().cPower;
+                        text = text4 + "\n|3|1|" + mResources.your_pow + ": " + NinjaUtil.getMoneys(Char.myCharz().cPower);
                     }
                     else
@@ -6679,5 +6679,5 @@ else
                 g.fillRect(xScroll,y,27,ITEM_HEIGHT-1);
                 SmallImage.drawSmallImage(g,obj.template.iconID,xScroll+13,y+ITEM_HEIGHT/2,0,3);
-                string suffix=shop ? obj.buyGold+" ngọc" : worn ? "Đang mặc" : "x"+obj.quantity;
+                string suffix=shop ? NinjaUtil.getMoneys(obj.buyGold)+" ngọc" : worn ? "Đang mặc" : "x"+obj.quantity;
                 int space=mFont.tahoma_7.getWidth(suffix)+5;
                 mFont.tahoma_7_green.drawString(g,FitLine(obj.template.name,wScroll-31-space),xScroll+30,y,0);
@@ -7190,6 +7190,6 @@ paintScrollArrow(g);
                 var p=Char.myCharz();
                 mFont.tahoma_7b_white.drawString(g,p.cName,X+52,2,0);
-                mFont.tahoma_7_yellow.drawString(g,"Sức mạnh: "+p.cPower,X+52,14,0);
-                mFont.tahoma_7_yellow.drawString(g,"Tiềm năng: "+p.cTiemNang,X+52,26,0);
+                mFont.tahoma_7_yellow.drawString(g,"Sức mạnh: "+NinjaUtil.getMoneys(p.cPower),X+52,14,0);
+                mFont.tahoma_7_yellow.drawString(g,"Tiềm năng: "+NinjaUtil.getMoneys(p.cTiemNang),X+52,26,0);
                 mFont.tahoma_7_white.drawString(g,LocalTraining.TrainingLabel,X+52,38,0);
                 return;
@@ -7388,5 +7388,5 @@ paintScrollArrow(g);
                     }
                     mFont.tahoma_7b_white.drawString(g, item.template.name, X + 55, 24, 0);
-                    string st = mResources.pow_request + " " + Res.formatNumber(item.template.strRequire);
+                    string st = mResources.pow_request + " " + NinjaUtil.getMoneys(item.template.strRequire);
                     if (item.template.strRequire > Char.myCharz().cPower)
                     {
@@ -8473,5 +8473,5 @@ else
                 if (cTiemNang < cHPGoc + num)
                 {
-                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + cTiemNang + mResources.not_enough_potential_point2 + (cHPGoc + num), isError: false);
+                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + NinjaUtil.getMoneys(cTiemNang) + mResources.not_enough_potential_point2 + (cHPGoc + num), isError: false);
                     return;
                 }
@@ -8501,5 +8501,5 @@ else
                 if (cTiemNang < cMPGoc + num)
                 {
-                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + cTiemNang + mResources.not_enough_potential_point2 + (cMPGoc + num), isError: false);
+                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + NinjaUtil.getMoneys(cTiemNang) + mResources.not_enough_potential_point2 + (cMPGoc + num), isError: false);
                     return;
                 }
@@ -8529,5 +8529,5 @@ else
                 if (cTiemNang < cDamGoc * Char.myCharz().expForOneAdd)
                 {
-                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + cTiemNang + mResources.not_enough_potential_point2 + cDamGoc * 100, isError: false);
+                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + NinjaUtil.getMoneys(cTiemNang) + mResources.not_enough_potential_point2 + cDamGoc * 100, isError: false);
                     return;
                 }
@@ -9992,5 +9992,5 @@ else
                 if (cTiemNang < Char.myCharz().cHPGoc + num3)
                 {
-                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + Char.myCharz().cTiemNang + mResources.not_enough_potential_point2 + (Char.myCharz().cHPGoc + num3), isError: false);
+                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + NinjaUtil.getMoneys(Char.myCharz().cTiemNang) + mResources.not_enough_potential_point2 + (Char.myCharz().cHPGoc + num3), isError: false);
                     return;
                 }
@@ -10020,5 +10020,5 @@ else
                 if (Char.myCharz().cTiemNang < Char.myCharz().cMPGoc + num3)
                 {
-                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + Char.myCharz().cTiemNang + mResources.not_enough_potential_point2 + (Char.myCharz().cMPGoc + num3));
+                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + NinjaUtil.getMoneys(Char.myCharz().cTiemNang) + mResources.not_enough_potential_point2 + (Char.myCharz().cMPGoc + num3));
                     return;
                 }
@@ -10048,5 +10048,5 @@ else
                 if (Char.myCharz().cTiemNang < Char.myCharz().cDamGoc * Char.myCharz().expForOneAdd)
                 {
-                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + Char.myCharz().cTiemNang + mResources.not_enough_potential_point2 + cDamGoc * 100);
+                    GameCanvas.startOKDlg(mResources.not_enough_potential_point1 + NinjaUtil.getMoneys(Char.myCharz().cTiemNang) + mResources.not_enough_potential_point2 + cDamGoc * 100);
                     return;
                 }
PATCH
shop=Assets/Resources/BundledGameData/offline_shops.json
if [[ $(sha256sum "$shop" | cut -d' ' -f1) != eb7ae4d610c0b754d55b98873d2fd612e30c08ba2835d3861805c3c6338f66cb ]]; then
  echo "Du lieu shop da thay doi. Giu nguyen project."; exit 1
fi
base64 -d <<'DATA' | gzip -dc > "$shop"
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
DATA
test "$(sha256sum "$shop" | cut -d' ' -f1)" = 6a73f4c1ab908287fccf95c19301d6a872255a8e1da0772930a8f2b2626e86ab

)
rollback() {
  for f in "${files[@]}"; do cp "$backup/old/$f" "$f"; done
}
trap rollback EXIT
for f in "${files[@]}"; do cp "$backup/new/$f" "$f"; cmp "$backup/new/$f" "$f"; done
trap - EXIT
echo "HOAN THANH - Porata + Shop + Train - Mo Assets/Scenes/NROL.unity"
