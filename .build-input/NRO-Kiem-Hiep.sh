#!/usr/bin/env bash
set -euo pipefail
root="${1:-$HOME/Downloads/NRO-codex-ios-offline-515mb/unity}"
cd "$root"
test -f Assets/Scenes/NROL.unity || { echo 'Khong tim thay Game1'; exit 1; }
test ! -f Temp/UnityLockfile || { echo 'Hay dong Unity Editor truoc.'; exit 1; }
if grep -q 'static void FlyingBlade' Assets/Scripts/ImperialSwordVisual.cs && grep -q 'GearDrain' Assets/Scripts/Assembly-CSharp/Game1/Panel.cs; then
 echo "Da cai ban nay"; exit 0
fi
if ! grep -q 'PaintPorataAura' Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs; then
 echo "Can cai NRO-Porata-Train.sh truoc."; exit 1
fi
backup="$(cd .. && pwd)/NRO-fx-backup-$(date +%Y%m%d-%H%M%S)-$$"
mkdir "$backup"
echo "Backup: $backup"
files=(
Assets/Scripts/Assembly-CSharp/Game1/Char.cs
Assets/Scripts/Assembly-CSharp/Game1/LocalDisciple.cs
Assets/Scripts/Assembly-CSharp/Game1/LocalImperialSword.cs
Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineDodge.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
Assets/Scripts/Assembly-CSharp/Game1/PlayerDart.cs
Assets/Scripts/ImperialSwordVisual.cs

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
index 7ad7215..088d5f7 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Char.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Char.cs
@@ -4082,7 +4082,13 @@ namespace Game1
 						g.drawRegion(imgEventMountWing, 0, FrameMount[frameMount] * 60, 60, 60, transMount, xMount + dxMount, yMount + dyMount + fy, 0);
 					}
-					else if (genderMount == 2)
-					{
-						if (!isMountVip)
+                    else if (genderMount == 2)
+                    {
+                        if (me && LocalTraining.IsPlaying && arrItemBody != null && arrItemBody.Length>6 && OfflineEconomy.IsBoard(arrItemBody[6]))
+                        {
+                            ImperialSwordVisual.FlyingBlade(new Vector2(xMount+g.getTranslateX(),yMount+fy+g.getTranslateY()+2),
+                                transMount==2 ? 1 : -1, LocalTraining.Focus.Clock, mGraphics.zoomLevel);
+                            return;
+                        }
+                        if (!isMountVip)
 						{
 							g.drawRegion(imgMount_XD, 0, FrameMount[frameMount] * 40, 50, 40, transMount, xMount + dxMount, yMount + dyMount + fy, 0);
@@ -5696,6 +5702,19 @@ namespace Game1
 		}
 
-		public void paintCharBody(mGraphics g, int cx, int cy, int cdir, int cf, bool isPaintBag)
-		{
+        public void paintCharBody(mGraphics g, int cx, int cy, int cdir, int cf, bool isPaintBag)
+        {
+            bool enlarge = me && isPaintBag && statusMe != 14 && LocalTraining.PorataActive;
+            if (!enlarge) { PaintBodyCore(g,cx,cy,cdir,cf,isPaintBag); return; }
+            Matrix4x4 saved = GUI.matrix;
+            try
+            {
+                GUIUtility.ScaleAroundPivot(Vector2.one * 1.16f, new Vector2(cx+g.getTranslateX(),cy+g.getTranslateY())*mGraphics.zoomLevel);
+                PaintBodyCore(g,cx,cy,cdir,cf,isPaintBag);
+            }
+            finally { GUI.matrix=saved; }
+        }
+
+        private void PaintBodyCore(mGraphics g, int cx, int cy, int cdir, int cf, bool isPaintBag)
+        {
             if (me && isPaintBag && statusMe != 14) LocalTraining.DodgePose(ref cf, ref cdir);
             if (me && isPaintBag && statusMe != 14)
@@ -5709,4 +5728,5 @@ namespace Game1
             if (me && isPaintBag && (statusMe == 1 || statusMe == 6) && skillPaint == null)
                 LocalTraining.InstinctPose(ref cf);
+            if (LocalTraining.IsImperialMoving(this)) cf = 0;
             // Render the existing Ultra set without changing inventory or equipped IDs.
             Part ph = GameScr.parts[silver ? 2409 : head];
@@ -5805,5 +5825,6 @@ namespace Game1
 			ty = 0;
 			SkillInfoPaint[] array = skillInfoPaint();
-			cf = array[indexSkill].status;
+            bool oneBeam = LocalTraining.IsPlaying && myskill?.template?.id == 1;
+            cf = array[indexSkill].status;
 			paintCharWithoutSkill(g);
 			if (cdir == 1)
@@ -5837,5 +5858,5 @@ namespace Game1
 						dy1 = array[indexSkill].e1dy;
 					}
-					SmallImage.drawSmallImage(g, eff1.arrEfInfo[i1].idImg, cx + dx1 + eff1.arrEfInfo[i1].dx, cy + dy1 + eff1.arrEfInfo[i1].dy, 0, mGraphics.VCENTER | mGraphics.HCENTER);
+					if (!oneBeam) SmallImage.drawSmallImage(g, eff1.arrEfInfo[i1].idImg, cx + dx1 + eff1.arrEfInfo[i1].dx, cy + dy1 + eff1.arrEfInfo[i1].dy, 0, mGraphics.VCENTER | mGraphics.HCENTER);
 					i1++;
 					if (i1 >= eff1.arrEfInfo.Length)
@@ -5855,5 +5876,5 @@ namespace Game1
 						dy2 = array[indexSkill].e2dy;
 					}
-					SmallImage.drawSmallImage(g, eff2.arrEfInfo[i2].idImg, cx + dx2 + eff2.arrEfInfo[i2].dx, cy + dy2 + eff2.arrEfInfo[i2].dy, 0, mGraphics.VCENTER | mGraphics.HCENTER);
+					if (!oneBeam) SmallImage.drawSmallImage(g, eff2.arrEfInfo[i2].idImg, cx + dx2 + eff2.arrEfInfo[i2].dx, cy + dy2 + eff2.arrEfInfo[i2].dy, 0, mGraphics.VCENTER | mGraphics.HCENTER);
 					i2++;
 					if (i2 >= eff2.arrEfInfo.Length)
@@ -5896,5 +5917,5 @@ namespace Game1
 						dy1 = array[indexSkill].e1dy;
 					}
-					SmallImage.drawSmallImage(g, eff1.arrEfInfo[i1].idImg, cx - dx1 - eff1.arrEfInfo[i1].dx, cy + dy1 + eff1.arrEfInfo[i1].dy, 2, mGraphics.VCENTER | mGraphics.HCENTER);
+					if (!oneBeam) SmallImage.drawSmallImage(g, eff1.arrEfInfo[i1].idImg, cx - dx1 - eff1.arrEfInfo[i1].dx, cy + dy1 + eff1.arrEfInfo[i1].dy, 2, mGraphics.VCENTER | mGraphics.HCENTER);
 					i1++;
 					if (i1 >= eff1.arrEfInfo.Length)
@@ -5916,5 +5937,5 @@ namespace Game1
 						dy2 = array[indexSkill].e2dy;
 					}
-					SmallImage.drawSmallImage(g, eff2.arrEfInfo[i2].idImg, cx - dx2 - eff2.arrEfInfo[i2].dx, cy + dy2 + eff2.arrEfInfo[i2].dy, 2, mGraphics.VCENTER | mGraphics.HCENTER);
+					if (!oneBeam) SmallImage.drawSmallImage(g, eff2.arrEfInfo[i2].idImg, cx - dx2 - eff2.arrEfInfo[i2].dx, cy + dy2 + eff2.arrEfInfo[i2].dy, 2, mGraphics.VCENTER | mGraphics.HCENTER);
 					i2++;
 					if (i2 >= eff2.arrEfInfo.Length)
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/LocalImperialSword.cs b/Assets/Scripts/Assembly-CSharp/Game1/LocalImperialSword.cs
index 788d15d..3df9886 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/LocalImperialSword.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/LocalImperialSword.cs
@@ -145,9 +145,19 @@ namespace Game1
             }
             float age = now - cast.started;
+            if (!cast.landed)
+            {
+                player.cf = 0;
+                player.fy = 0;
+                if (age < ImperialSwordVisual.Ascent)
+                {
+                    float u = Mathf.SmoothStep(0f,1f,age / ImperialSwordVisual.Ascent);
+                    SetImperialPosition(player,Vector2Int.RoundToInt(Vector2.Lerp(cast.origin,cast.sky,u)));
+                }
+            }
             if (age >= ImperialSwordVisual.Ascent && !cast.ascended)
             {
                 cast.ascended = true;
                 SetImperialPosition(player, cast.sky);
-                player.cf = 10;
+                player.cf = 0;
             }
             while (cast.pulses < RainPulses && age >= ImperialSwordVisual.RainStart + cast.pulses * RainInterval)
@@ -165,4 +175,9 @@ namespace Game1
                 cast.landing = new Vector2Int(x, cast.impact.y);
             }
+            if (cast.aimed && !cast.landed && age < ImperialSwordVisual.Impact)
+            {
+                float u = Mathf.InverseLerp(ImperialSwordVisual.Dive, ImperialSwordVisual.Impact, age);
+                SetImperialPosition(player,Vector2Int.RoundToInt(Vector2.Lerp(cast.sky,cast.landing,u*u)));
+            }
             if (age >= ImperialSwordVisual.Impact && !cast.landed)
             {
@@ -266,4 +281,9 @@ namespace Game1
                 Vector2 sky = (Vector2)cast.sky + offset - new Vector2(0, 18);
                 Vector2 foe = (Vector2)cast.impact + offset - new Vector2(0, 15);
+                if (!cast.landed)
+                {
+                    Char caster = Char.myCharz();
+                    ImperialSwordVisual.Ascend(new Vector2(caster.cx,caster.cy)+offset,now-cast.started,zoom);
+                }
                 ImperialSwordVisual.PaintForeground(now - cast.started, origin, sky, foe,
                     cast.direction, GameCanvas.w, GameCanvas.h, zoom);
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
index 601b582..ae6cd93 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
@@ -111,28 +111,9 @@ namespace Game1
         }
 
+        internal static bool PorataActive => playing && disciple != null && disciple.PorataAwake;
         internal static void PaintPorataAura(mGraphics g, int x, int y)
         {
-            if (!playing || disciple == null || !disciple.PorataAwake || SilverForm) return;
-            float tick = Focus.Clock;
-            for (int side = -1; side <= 1; side += 2)
-            {
-                for (int i = 0; i < 6; i++)
-                {
-                    float phase = Mathf.Repeat(tick * 1.25f + i * .167f + side * .08f, 1f);
-                    int px = x + side * (10 + Mathf.RoundToInt(7f * Mathf.Sin(phase * Mathf.PI)));
-                    int py = y - 3 - (int)(phase * 41);
-                    int len = 2 + (int)(6f * Mathf.Sin(phase * Mathf.PI));
-                    g.setColor(i % 2 == 0 ? 0x633ADE : 0x127AA9);
-                    g.fillRect(px - 1, py, 3, len);
-                    g.setColor(i % 2 == 0 ? 0xD1B5FF : 0x75FAFF);
-                    g.fillRect(px, py - 1, 1, len);
-                    if (i % 3 == 0)
-                    {
-                        g.setColor(0xFFF1A4);
-                        g.fillRect(px - 2, py, 5, 1);
-                        g.fillRect(px, py - 2, 1, 5);
-                    }
-                }
-            }
+            if (!PorataActive || SilverForm) return;
+            ImperialSwordVisual.Regal(new Vector2(x+g.getTranslateX(),y+g.getTranslateY()), Focus.Clock, mGraphics.zoomLevel);
         }
 
@@ -1482,5 +1463,5 @@ namespace Game1
             runtimeTarget = null;
             runtimeHit = false;
-            meleeAuraUntil = 0f;
+            if (resetForm) meleeAuraUntil = 0f;
             if (resetForm) transformedUntil = 0f;
         }
@@ -1577,4 +1558,8 @@ namespace Game1
         [Serializable] private class Portrait { public int head_id,avatar_id; }
         [Serializable] private class Portraits { public Portrait[] entries; }
+        internal static string CrystalText(Item item) => playing && economy != null ? economy.CrystalText(item) : "";
+        internal static int GearDrain => playing && economy != null ? economy.DrainBonus : 0;
+        internal static int GearGrowth => playing && economy != null ? economy.GrowthBonus : 0;
+        internal static int GearAttack => playing && economy != null ? economy.AttackBonus : 0;
         internal static int FilledStars(Item item, out int sockets)
         {
@@ -1781,8 +1766,9 @@ namespace Game1
             Char player = Char.myCharz();
             float now = Focus.Clock;
-            bool melee = now < meleeAuraUntil && !InstinctVisible;
+            bool melee = now < meleeAuraUntil && player.cHP > 0 && !Flying;
+            PaintInstinctLayer(g,true);
             if (melee) SwordVolleyEffect.PaintRedAura(new Vector2(player.cx+g.getTranslateX(),player.cy+g.getTranslateY()),
                 now,meleeAuraUntil-now,mGraphics.zoomLevel);
-            PaintInstinctLayer(g,true);
+
             if (melee)
             {
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
index 2543949..7409e4e 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
@@ -425,5 +425,5 @@ namespace Game1
         {
             player.luong = wallet.gems;
-            player.luongStr = wallet.gems.ToString();
+            player.luongStr = NinjaUtil.getMoneys(wallet.gems);
             player.luongKhoa = 0;
             player.luongKhoaStr = "0";
@@ -794,5 +794,5 @@ namespace Game1
                 }
                 GearProgress state = ProgressOf(item);
-                if (state.starter) starterCount+=System.Math.Min(3,state.crystals.Length);
+                if (state.starter) starterCount+=System.Math.Min(3,state.crystals.Count(crystalId => crystalId == RedCrystal));
                 foreach (short crystal in state.crystals)
                 {
@@ -825,5 +825,5 @@ namespace Game1
                 player.xdis = 0;
             }
-            player.cDamFull = AddPercent(player.cDamFull, attackCount * 3);
+            player.cDamFull = AddPercent(player.cDamFull, AttackBonus);
             SyncPet();
             LocalTraining.ApplyDiscipleFusion();
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
index 695b1a3..5a4b39d 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
@@ -239,10 +239,28 @@ namespace Game1
         }
 
-        internal long BoostGain(long value) => AddPercent(value, redCount * 20 - starterCount * 10);
+        internal int DrainBonus => redCount * 5;
+        internal int GrowthBonus => redCount * 20 - starterCount * 10;
+        internal int AttackBonus => attackCount * 3;
+        internal long BoostGain(long value) => AddPercent(value, GrowthBonus);
+
+        internal string CrystalText(Item item)
+        {
+            if (item == null || !progress.TryGetValue(item, out GearProgress state) || state.crystals.Length == 0) return "";
+            int red = 0, power = 0;
+            foreach (short id in state.crystals)
+            {
+                if (id == RedCrystal) red++;
+                if (id == AttackCrystal) power++;
+            }
+            int gain = red * 20 - (state.starter ? global::System.Math.Min(3,red) * 10 : 0);
+            string line = red > 0 ? "Hút HP " + red*5 + "%, hút KI " + red*5 + "%, TN/SM +" + gain + "%" : "";
+            if (power > 0) line += (line.Length > 0 ? ", " : "") + "SĐ +" + power*3 + "%";
+            return line;
+        }
 
         internal void RestoreFromHit(long damage)
         {
             if (redCount == 0 || damage <= 0 || player.cHP <= 0) return;
-            long restore = (long)global::System.Math.Min(long.MaxValue, decimal.Floor((decimal)damage * redCount * 5 / 100));
+            long restore = (long)global::System.Math.Min(long.MaxValue, decimal.Floor((decimal)damage * DrainBonus / 100));
             player.cHP += global::System.Math.Min(restore, global::System.Math.Max(0, player.cHPFull - player.cHP));
             player.cMP += global::System.Math.Min(restore, global::System.Math.Max(0, player.cMPFull - player.cMP));
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
index b250e8a..0e99388 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
@@ -103,5 +103,5 @@ namespace Game1
             Button(g, x, 5, 36, 22, "Về", Paper, Close);
             Card(g, x + 41, 5, content - 41, 22, Mint);
-            Label(g, mFont.tahoma_7b_dark, economy.Gems + " Ngọc Xanh", x + 47, 11, content - 54);
+            Label(g, mFont.tahoma_7b_dark, NinjaUtil.getMoneys(economy.Gems) + " Ngọc Xanh", x + 47, 11, content - 54);
             int tabWidth = (content - 5) / 2;
             Button(g, x, 31, tabWidth, 22, "Cải trang", wardrobe ? Rose : Blush, () => SetTab(true));
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
index 3331091..ace75ef 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
@@ -1837,7 +1837,9 @@ namespace Game1
                     cp.starSlot = (sbyte)filled;
                     cp.maxStarSlot = (sbyte)sockets;
-                    text += "\n|2|Sao pha lê: " + filled + "/" + sockets;
-                    if (item.info != null && item.info.StartsWith("3 sao"))
-                        text += "\n|1|Mỗi sao đỏ: hút 5% HP/KI, +10% TN/SM";
+                    if (filled > 0)
+                    {
+                        string crystalTotal = LocalTraining.CrystalText(item);
+                        text += "\n|2|" + crystalTotal.Replace(", TN/SM", "\n|2|TN/SM").Replace(", SĐ", "\n|2|SĐ");
+                    }
                 }
                 if (cp.maxStarSlot > 0)
@@ -6685,5 +6687,5 @@ else
                 string sub=obj.itemOption!=null && obj.itemOption.Length>0 ? obj.itemOption[0].getOptionString() : obj.template.description;
                 if(!shop && obj.template.id==521) sub=LocalTraining.CardTime(obj);
-                if(!shop && obj.info!=null && obj.info.StartsWith("3 sao")) sub="3 sao - Hút 15% - TN/SM 30%";
+                if (!shop && LocalTraining.CrystalText(obj).Length > 0) sub = LocalTraining.CrystalText(obj);
                 mFont.tahoma_7_blue.drawString(g,FitLine(sub,wScroll-33),xScroll+30,y+11,0);
             }
@@ -6715,8 +6717,10 @@ else
             var info=new List<string>();
             info.Add(obj.template.name+" ×"+obj.quantity);
-            info.Add("Sức mạnh yêu cầu: "+obj.powerRequire);
+            string bonus = LocalTraining.CrystalText(obj);
+            if (bonus.Length > 0) info.Add(bonus);
+            info.Add("Sức mạnh yêu cầu: "+NinjaUtil.getMoneys(obj.powerRequire));
             if(!string.IsNullOrEmpty(obj.template.description)) info.Add(obj.template.description);
             if(obj.template.id==521) info.Add(LocalTraining.CardTime(obj));
-            else if(!string.IsNullOrEmpty(obj.info) && obj.info!=obj.template.description) info.Add(obj.info);
+            else if(bonus.Length==0 && !string.IsNullOrEmpty(obj.info) && obj.info!=obj.template.description) info.Add(obj.info);
             if(obj.itemOption!=null) foreach(var opt in obj.itemOption)
                 if(opt!=null && opt.optionTemplate!=null) info.Add(opt.getOptionString());
@@ -6757,8 +6761,8 @@ currentListLength = arrItemBody.Length + arrItemBag.Length;
 g.setClip(xScroll, yScroll, wScroll, hScroll);
 g.translate(0, -cmy);
-Char.myCharz().paintCharBody(g, xScroll + wScroll / 2, yScroll + 70, 1, 0, true);
+Char.myCharz().paintCharBody(g, xScroll + wScroll / 2, yScroll + 58, 1, 0, true);
 int xM = (position == 0 ? 36 : 35);
 g.setColor(9993045);
-g.fillRect(xScroll + xM, yScroll + 70, 100, 50);
+g.fillRect(xScroll + xM, yScroll + 60, wScroll-2*xM, 60);
 int totalHP = 0;
 int totalMP = 0;
@@ -6815,10 +6819,25 @@ for (int i = 0; i < Char.myCharz().arrItemBody.Length; i++)
     }
 }
+totalHutHP += LocalTraining.GearDrain;
+totalHutMP += LocalTraining.GearDrain;
+totalDame += LocalTraining.GearAttack;
+int infoWidth = wScroll - 2*xM;
 mFont fontInfo = mFont.tahoma_7_yellow;
-fontInfo.drawString(g, "HP: " + totalHP + "%" + ", " + "KI: " + totalMP + "%", xScroll + xM + 3, yScroll + 70, 0);
-fontInfo.drawString(g, "SĐ: " + totalDame + "%" + ", " + "SĐCM: " + totalDameCM + "%", xScroll + xM + 3, yScroll + 80, 0);
-fontInfo.drawString(g, "Hút HP: " + totalHutHP + "%" + ", " + "Hút KI: " + totalHutMP + "%", xScroll + xM + 3, yScroll + 90, 0);
-fontInfo.drawString(g, "Kháng choáng: " + (khangtdhs ? "Có" : "Không"), xScroll + xM + 3, yScroll + 100, 0);
-fontInfo.drawString(g, "Chống lạnh: " + (chonglanh ? "Có" : "Không"), xScroll + xM + 3, yScroll + 110, 0);
+Char equippedPlayer = Char.myCharz();
+string[] summary = {
+    "HP +" + totalHP + "%  KI +" + totalMP + "%",
+    "SĐ +" + totalDame + "%  CM " + equippedPlayer.cCriticalFull + "%",
+    "ST chí mạng " + (200 + totalDameCM) + "%",
+    "Hút HP " + totalHutHP + "%  KI " + totalHutMP + "%",
+    "TN/SM +" + LocalTraining.GearGrowth + "%",
+    "K.choáng " + (khangtdhs ? "Có" : "-") + "  Lạnh " + (chonglanh ? "Có" : "-")
+};
+for (int line=0;line<summary.Length;line++)
+{
+    string label=summary[line];
+    if (fontInfo.getWidth(label)>infoWidth-2) label=label.Replace("  "," ").Replace(" +","+").Replace("Hút HP ","HM ").Replace(" KI "," HK ");
+    if (fontInfo.getWidth(label)>infoWidth-2) label=label.Replace("K.choáng","KC").Replace("ST chí mạng","STCM").Replace(" ","");
+    fontInfo.drawString(g,label,xScroll+wScroll/2,yScroll+60+10*line,mFont.CENTER);
+}
 int bodyCols = 2;
 int bodyRows = 5;
@@ -7119,5 +7138,5 @@ paintScrollArrow(g);
                 {
                     g.drawImage(imgLuong, X + 12, H - 8, 3);
-                    mFont.tahoma_7_yellow.drawString(g, "Ngọc Xanh: " + LocalTraining.Gems,
+                    mFont.tahoma_7_yellow.drawString(g, "Ngọc Xanh: " + NinjaUtil.getMoneys(LocalTraining.Gems),
                         X + 24, H - 13, mFont.LEFT, mFont.tahoma_7_grey);
                     return;
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/PlayerDart.cs b/Assets/Scripts/Assembly-CSharp/Game1/PlayerDart.cs
index 2c6e5f0..e5ee637 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/PlayerDart.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/PlayerDart.cs
@@ -33,10 +33,15 @@ namespace Game1
 		public bool isSpeedUp;
 
-		public SkillPaint skillPaint;
+        private readonly bool singleKame;
+        private readonly int launchX, launchY;
+        public SkillPaint skillPaint;
 
 		public PlayerDart(Char charBelong, int dartType, SkillPaint sp, int x, int y)
 		{
 			skillPaint = sp;
-			this.charBelong = charBelong;
+            this.charBelong = charBelong;
+            singleKame = LocalTraining.IsPlaying && charBelong.myskill?.template?.id == 1;
+            launchX = x;
+            launchY = y;
 			info = GameScr.darts[dartType];
 			va = info.va;
@@ -160,5 +165,10 @@ namespace Game1
 				return;
 			}
-			int num = MonsterDart.findDirIndexFromAngle(360 - angle);
+            if (singleKame)
+            {
+                ImperialSwordVisual.SingleRay(launchX,launchY,x,y,g.getTranslateX(),g.getTranslateY(),mGraphics.zoomLevel);
+                return;
+            }
+            int num = MonsterDart.findDirIndexFromAngle(360 - angle);
 			int num2 = MonsterDart.FRAME[num];
 			int transform = MonsterDart.TRANSFORM[num];
diff --git a/Assets/Scripts/ImperialSwordVisual.cs b/Assets/Scripts/ImperialSwordVisual.cs
index 68b9dee..c7230a1 100644
--- a/Assets/Scripts/ImperialSwordVisual.cs
+++ b/Assets/Scripts/ImperialSwordVisual.cs
@@ -123,5 +123,5 @@ internal sealed class DodgeFocus
 internal sealed class ImperialSwordVisual
 {
-    internal const float Ascent = 0.22f;
+    internal const float Ascent = 0.34f;
     internal const float RainStart = 0.38f;
     internal const float Dive = 1.46f;
@@ -529,4 +529,140 @@ internal sealed class ImperialSwordVisual
     }
 
+    private static Texture2D bloom, sword;
+    private static bool BeginArt()
+    {
+        if (Event.current == null || Event.current.type != EventType.Repaint) return false;
+        EnsureTextures();
+        if (bloom == null) bloom = Texture(TextureWrapMode.Clamp, (u,v) =>
+        {
+            float r = ((u-.5f)*(u-.5f)+(v-.5f)*(v-.5f))*4;
+            return new Color(1f,1f,1f,Mathf.Exp(-5*r)*Mathf.Clamp01((1-r)*6));
+        });
+        return true;
+    }
+
+    private static void Light(Vector2 p,float w,float h,Color tint,int z)
+    {
+        GUI.color=tint;
+        GUI.DrawTexture(new Rect((p.x-w)*z,(p.y-h)*z,w*2*z,h*2*z),bloom);
+    }
+
+    internal static void SingleRay(int ax,int ay,int bx,int by,int tx,int ty,int z)
+    {
+        if (!BeginArt()) return;
+        var prev=GUI.color;
+        try
+        {
+            Vector2 a=new Vector2(ax+tx,ay+ty), b=new Vector2(bx+tx,by+ty);
+            Vector2 dir=(b-a).normalized;
+            Vector2 pad=dir*Mathf.Min(14f,(b-a).magnitude*.16f);
+            Stroke(a-pad,b+pad,34,new Color(.04f,.42f,1,.85f),z);
+            Stroke(a-pad,b+pad,16,new Color(.15f,.94f,1),z);
+            Stroke(a-pad,b+pad,8,Color.white,z);
+            Light(b,23,23,new Color(.05f,.69f,1),z);
+            Light(b,12,12,Color.white,z);
+            Light(a,12,12,new Color(.5f,.95f,1),z);
+        }
+        finally { GUI.color=prev; }
+    }
+
+    internal static void FlyingBlade(Vector2 foot,int side,float time,int z)
+    {
+        if (!BeginArt()) return;
+        if (sword == null) sword=Texture(TextureWrapMode.Clamp,(u,v)=>
+        {
+            float h=Mathf.Abs(v-.5f);
+            Color gold=new Color(1,.76f,.25f);
+            if (u<.05f) return h<.145f ? gold : Color.clear;
+            if (u<.22f) return h>.089f ? Color.clear : Mathf.Repeat(u*39,1)<.23f ? gold : new Color(.06f,.16f,.25f);
+            if (u<.31f && h<.45f-5*Mathf.Abs(u-.261f))
+                return h<.13f && Mathf.Abs(u-.26f)<.022f ? Color.cyan : gold;
+            float radius=Mathf.Min(.194f,(1-u)*1.09f);
+            if (h>radius) return Color.clear;
+            if (h>radius-.034f) return Color.white;
+            if (h<.022f) return new Color(.02f,.43f,.59f);
+            return v>.5f ? new Color(.83f,1,1) : new Color(.16f,.83f,.91f);
+        });
+        var old=GUI.color; var matrix=GUI.matrix;
+        try
+        {
+            GUIUtility.ScaleAroundPivot(new Vector2(side,1),foot*z);
+            Light(foot,58,10,new Color(.08f,.92f,1,.6f),z);
+            for(int i=0;i<3;i++)
+            {
+                float y=2.5f*Mathf.Sin(time*8+i*2);
+                Stroke(foot+new Vector2(-80+i*11,y*2),foot+new Vector2(-12,y),4-i,new Color(.14f,1,1,.85f),z);
+            }
+            GUI.color=Color.white;
+            GUI.DrawTexture(new Rect((foot.x-39)*z,(foot.y-7)*z,72*z,14*z),sword);
+            Light(foot+new Vector2(31,0),7,7,Color.white,z);
+            Vector2 knot=foot+new Vector2(-36,0);
+            Stroke(knot+new Vector2(-18,4+yWave(time)),knot,4,new Color(1,.1f,.16f),z);
+        }
+        finally { GUI.matrix=matrix; GUI.color=old; }
+    }
+    private static float yWave(float t) => 2*Mathf.Sin(t*9);
+
+    internal static void Regal(Vector2 foot,float time,int z)
+    {
+        if (!BeginArt()) return;
+        var old=GUI.color;
+        try
+        {
+            Vector2 mid=foot-new Vector2(0,22);
+            float pulse=.5f+.5f*Mathf.Sin(4*time);
+            Light(mid,38+4*pulse,52,new Color(.32f,.12f,1,.68f),z);
+            Light(mid,24,40,new Color(.3f,.92f,1,.85f),z);
+            Halo(foot,20+3*pulse,4,new Color(.3f,.9f,1,.9f),z);
+            for(int side=-1;side<=1;side+=2)
+            {
+                for(int j=0;j<7;j++)
+                {
+                    float u=Mathf.Repeat(time*.78f+j/7f+(side+1)*.16f,1);
+                    float r=Mathf.Sin(u*Mathf.PI);
+                    Vector2 a=foot+new Vector2(side*(8+10*r),-u*42);
+                    Vector2 b=a+new Vector2(side*(5-9*u),-9-9*r);
+                    Stroke(a,b,9,new Color(.32f,.12f,1,.8f*r),z);
+                    Stroke(a,b,2.6f,new Color(.42f,.97f,1,r),z);
+                }
+                Vector2 glint=mid+new Vector2(side*17,-12+6*Mathf.Sin(time*3+side));
+                Stroke(glint-Vector2.up*6,glint+Vector2.up*6,1.8f,new Color(1,.81f,.33f),z);
+                Stroke(glint-Vector2.right*3,glint+Vector2.right*3,1.7f,Color.white,z);
+            }
+        }
+        finally { GUI.color=old; }
+    }
+
+    internal static void Ascend(Vector2 foot,float age,int z)
+    {
+        if (!BeginArt()) return;
+        var old=GUI.color;
+        try
+        {
+            float fade=1-Mathf.SmoothStep(0,1,Mathf.InverseLerp(Dive,Impact,age));
+            var red=new Color(1,.04f,.1f,fade);
+            var gold=new Color(1,.74f,.36f,fade);
+            Halo(foot,26+3*Mathf.Sin(age*9),5,gold,z);
+            Halo(foot,33,7,red,z);
+            for(int i=-3;i<=3;i++)
+            {
+                float u=Mathf.Repeat(age*1.55f+i*.371f,1);
+                Vector2 a=foot+new Vector2(i*8,27-u*58);
+                Vector2 b=a-new Vector2(0,24+9*Mathf.Cos(i));
+                Stroke(a,b,5,new Color(1,.05f,.12f,fade*(1-u)),z);
+                Stroke(a,b,1.4f,new Color(1,.8f,.5f,fade*(1-u)),z);
+            }
+            for(int i=-2;i<=2;i++)
+            {
+                Vector2 h=foot+new Vector2(17*i,-46+Mathf.Abs(i)*9+2*Mathf.Sin(age*6+i));
+                Vector2 blade=new Vector2(i*4,-21+Mathf.Abs(i)*3);
+                Stroke(h,h+blade,7,red,z);
+                Stroke(h,h+blade,2,gold,z);
+                Stroke(h+new Vector2(-4,-3),h+new Vector2(4,-3),2,gold,z);
+            }
+        }
+        finally { GUI.color=old; }
+    }
+
     private static void EnsureTextures()
     {
PATCH

)
rollback() {
  for f in "${files[@]}"; do cp "$backup/old/$f" "$f"; done
}
trap rollback EXIT
for f in "${files[@]}"; do cp "$backup/new/$f" "$f"; cmp "$backup/new/$f" "$f"; done
trap - EXIT
echo "HOAN THANH - Hanh trang va chieu thuc Game1 - Mo Assets/Scenes/NROL.unity"
