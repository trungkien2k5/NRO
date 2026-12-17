#!/usr/bin/env bash
set -euo pipefail
root="${1:-$HOME/Downloads/NRO-codex-ios-offline-515mb/unity}"
cd "$root"
test -f Assets/Scenes/NROL.unity || { echo 'Khong tim thay Game1'; exit 1; }
test ! -f Temp/UnityLockfile || { echo 'Hay dong Unity Editor truoc.'; exit 1; }
backup="$(cd .. && pwd)/NRO-gear-backup-$(date +%Y%m%d-%H%M%S)-$$"
mkdir "$backup"
echo "Backup: $backup"
files=(
Assets/Scripts/Assembly-CSharp/Game1/Char.cs
Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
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
index a5bf135..7bf55fa 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Char.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Char.cs
@@ -3892,5 +3892,6 @@ namespace Game1
 			idcharMount = cid;
 			transMount = ctrans;
-			genderMount = cgender;
+			genderMount = me && LocalTraining.IsPlaying && arrItemBody != null && arrItemBody.Length > 6 &&
+                OfflineEconomy.IsBoard(arrItemBody[6]) ? 2 : cgender;
 			speedMount = 30;
 			if (transMount < 0)
@@ -4330,5 +4331,5 @@ namespace Game1
 			isEventMount = false;
 			idMount = -1;
-			if (num - 349 > 2)
+			if (num < 349 || num > 351)
 			{
 				switch (num)
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
index e333e5c..a7408d7 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
@@ -1548,4 +1548,10 @@ namespace Game1
         [Serializable] private class Portrait { public int head_id,avatar_id; }
         [Serializable] private class Portraits { public Portrait[] entries; }
+        internal static int FilledStars(Item item, out int sockets)
+        {
+            sockets = 0;
+            return playing && economy != null ? economy.FilledStars(item, out sockets) : 0;
+        }
+
         internal static string CardTime(Item item) => economy.CardTime(item);
         internal static bool TrainingActive => playing && economy.Training;
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
index 388866e..0445815 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
@@ -101,4 +101,5 @@ namespace Game1
         private int EquipmentSlot(Item item)
         {
+            if (IsBoard(item)) return 6;
             int type = item.template.type;
             if (type >= 0 && type <= 5) return type;
@@ -148,11 +149,27 @@ namespace Game1
         }
 
+        private static void DrawPinnedBack(mGraphics graphics, Accessory look, int x, int y, int direction)
+        {
+            if (look.back == null || look.back.Length == 0) return;
+            int frame = (GameCanvas.gameTick / 5) % look.back.Length;
+            int dx = 0, dy = 0;
+            // Align visible art, not the transparent margins. Staff frames 20511/12 are empty.
+            switch (look.item)
+            {
+                case 2110: frame = 8; dx = -34; dy = 0; break;
+                case 2102: dx = 21; dy = 17; break;
+                case 2103: dx = 17; dy = 20; break;
+                case 2104: dx = 12; dy = 20; break;
+                case 2132: if (frame == 2 || frame == 3) dy = -1; break;
+            }
+            SmallImage.drawSmallImage(graphics, look.back[frame], x + direction * (dx - 7), y - 17 + dy,
+                direction == 1 ? 0 : 2, mGraphics.HCENTER | mGraphics.VCENTER);
+        }
+
         internal void PaintBack(mGraphics graphics, int x, int y, int direction)
         {
             Item item = player.arrItemBody[BackSlot];
             if (item == null || !accessories.TryGetValue(item.template.id, out Accessory look)) return;
-            int frame = GameCanvas.gameTick / 4 % look.back.Length;
-            SmallImage.drawSmallImage(graphics, look.back[frame], x - direction * 5, y - 14, direction == 1 ? 0 : 2,
-                mGraphics.HCENTER | mGraphics.VCENTER);
+            DrawPinnedBack(graphics, look, x, y, direction);
         }
 
@@ -302,7 +319,5 @@ namespace Game1
             Item item = discipleGear == null ? null : discipleGear[BackSlot];
             if (item == null || !accessories.TryGetValue(item.template.id, out Accessory look)) return;
-            int frame = GameCanvas.gameTick / 4 % look.back.Length;
-            SmallImage.drawSmallImage(graphics, look.back[frame], x - direction * 5, y - 14, direction == 1 ? 0 : 2,
-                mGraphics.HCENTER | mGraphics.VCENTER);
+            DrawPinnedBack(graphics, look, x, y, direction);
         }
 
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
index 1f4a80f..f837e4f 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
@@ -23,4 +23,5 @@ namespace Game1
             public int clothMask;
             public int kitVersion;
+            public bool boardGiven;
             public Owned[] petBody;
             public long trainingMs;
@@ -155,38 +156,80 @@ namespace Game1
             }
             int[] ids={145,157,169,181,49};
-            // Bản cũ có thể đã đánh dấu "đã tặng" mà đồ không còn. Lần đầu lên bản này, kiểm tra lại từng món.
-            bool recheck=wallet.kitVersion<1;
-            for(int slot=0;slot<ids.Length;slot++)
-            {
-                if(HasStarterPiece(ids[slot])) { wallet.clothMask|=1<<slot; continue; }
-                if(!recheck && (wallet.clothMask & (1<<slot))!=0) continue;
-                Item[] dst=player.arrItemBody;
-                int index=slot;
-                if(dst[slot]!=null)
+            if (wallet.kitVersion < 2)
+            {
+                bool complete = true;
+                for (int slot = 0; slot < ids.Length; slot++)
                 {
-                    dst=player.arrItemBag;
-                    index=Array.IndexOf(dst,null);
-                    if(index<0) { dst=player.arrItemBox; index=Array.IndexOf(dst,null); }
-                    if(index<0) continue;
+                    int offer = ids[slot];
+                    Item[] source = null;
+                    int index = -1;
+                    foreach (Item[] items in new[] {player.arrItemBody, player.arrItemBag, player.arrItemBox})
+                    {
+                        index = Array.FindIndex(items, it => it != null && it.itemId == offer &&
+                            progress.TryGetValue(it, out GearProgress stats) && stats.starter);
+                        if (index >= 0) { source = items; break; }
+                    }
+                    // A piece already given to the disciple stays there.
+                    if (source == null && wallet.petBody != null &&
+                        wallet.petBody.Any(it => it != null && it.qty > 0 && it.offer == offer && it.starter))
+                        continue;
+                    Item old = player.arrItemBody[slot];
+                    Item gift = source == null ? CreateItem(offers[offer], 1) : source[index];
+                    if (old != null && old != gift && source == null && !FindRoom(out source, out index))
+                    {
+                        complete = false;
+                        continue;
+                    }
+                    if (source != null && old != gift)
+                    {
+                        source[index] = old;
+                        if (old != null) old.indexUI = index;
+                    }
+                    var state = ProgressOf(gift);
+                    state.starter = true;
+                    state.sockets = global::System.Math.Max(3, state.sockets);
+                    if (state.crystals.Length < 3)
+                        state.crystals = state.crystals.Concat(Enumerable.Repeat(RedCrystal, 3 - state.crystals.Length)).ToArray();
+                    AdaptStarter(gift);
+                    gift.indexUI = slot;
+                    player.arrItemBody[slot] = gift;
+                    wallet.clothMask |= 1 << slot;
+                }
+                if (complete) wallet.kitVersion = 2;
+            }
+            if (!wallet.boardGiven)
+            {
+                wallet.boardGiven = new[] {player.arrItemBody, player.arrItemBag, player.arrItemBox}
+                    .Any(items => Array.Exists(items, IsBoard));
+                if (!wallet.boardGiven && FindRoom(out Item[] dest, out int pos))
+                {
+                    dest[pos] = CreateItem(offers[507], 1);
+                    dest[pos].indexUI = pos;
+                    wallet.boardGiven = true;
                 }
-                Item gift=CreateItem(offers[ids[slot]],1);
-                gift.indexUI=index;
-                var state=ProgressOf(gift);
-                state.starter=true;
-                state.sockets=3;
-                state.crystals=new short[] {RedCrystal,RedCrystal,RedCrystal};
-                AdaptStarter(gift);
-                dst[index]=gift;
-                wallet.clothMask|=1<<slot;
             }
-            wallet.kitVersion=1;
         }
-        private bool HasStarterPiece(int offerId)
+
+        private bool FindRoom(out Item[] slots, out int index)
+        {
+            slots = player.arrItemBag;
+            index = Array.IndexOf(slots, null);
+            if (index >= 0) return true;
+            slots = player.arrItemBox;
+            index = Array.IndexOf(slots, null);
+            return index >= 0;
+        }
+
+        internal static bool IsBoard(Item item) => item != null && item.template != null &&
+            (item.template.id == 348 || item.template.id == 351);
+
+        internal int FilledStars(Item item, out int sockets)
         {
-            foreach (var slots in new[] {player.arrItemBody,player.arrItemBag,player.arrItemBox})
-                foreach (Item item in slots)
-                    if (item!=null && item.itemId==offerId && progress.TryGetValue(item,out GearProgress st) && st.starter) return true;
-            return false;
+            sockets = 0;
+            if (item == null || !progress.TryGetValue(item, out GearProgress state)) return 0;
+            sockets = state.sockets;
+            return state.crystals.Length;
         }
+
         private static void AdaptStarter(Item item)
         {
@@ -658,5 +701,5 @@ namespace Game1
             else if (EquipmentSlot(item) >= 0 && !LocalTraining.DiscipleFused)
             {
-                if (player.cPower < item.powerRequire || (item.template.gender != 3 && item.template.gender != player.cgender))
+                if (player.cPower < item.powerRequire || (!IsBoard(item) && item.template.gender != 3 && item.template.gender != player.cgender))
                 {
                     Message("Chưa đủ điều kiện trang bị.");
@@ -770,4 +813,9 @@ namespace Game1
             ApplyOutfit(player, player.arrItemBody[5]);
             ApplyAccessoryStats();
+            if (!IsBoard(player.arrItemBody[6]) && player.genderMount == 2 && player.cgender == 0)
+            {
+                player.isHaveMount = player.isStartMount = player.isMount = player.isEndMount = false;
+                player.xdis = 0;
+            }
             player.cDamFull = AddPercent(player.cDamFull, attackCount * 3);
             SyncPet();
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
index 8176b1e..a74c952 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
@@ -1832,4 +1832,13 @@ namespace Game1
                     text = text + "\n|2|" + item.reason;
                 }
+                int filled = LocalTraining.FilledStars(item, out int sockets);
+                if (sockets > 0)
+                {
+                    cp.starSlot = (sbyte)filled;
+                    cp.maxStarSlot = (sbyte)sockets;
+                    text += "\n|2|Sao pha lê: " + filled + "/" + sockets;
+                    if (item.info != null && item.info.StartsWith("3 sao"))
+                        text += "\n|1|Mỗi sao đỏ: hút 5% HP/KI, +10% TN/SM";
+                }
                 if (cp.maxStarSlot > 0)
                 {
@@ -6605,4 +6614,5 @@ else
                     }
                     SmallImage.drawSmallImage(g, item.template.iconID, num7 + num9 / 2, num8 + num10 / 2, 0, 3);
+                    DrawGearStars(g, item, num7, num8 + num10 - 4, num9);
                     if (item.itemOption != null)
                     {
@@ -6722,4 +6732,13 @@ else
             "Phó bản", "Bùa và phụ kiện", "Cải trang và cường hóa", "Capsule", "Bông tai", "Lưu nhân vật", "Đệ tử", "Cài đặt" };
 
+        private static void DrawGearStars(mGraphics g, Item item, int x, int y, int width)
+        {
+            int filled = LocalTraining.FilledStars(item, out int sockets);
+            if (sockets <= 0) return;
+            int step = Mathf.Min(8, (width - 2) / sockets);
+            for (int i = 0; i < sockets; i++)
+                g.drawImage(i < filled ? imgStar : imgMaxStar, x + width / 2 + (2*i + 1 - sockets)*step/2, y, 3);
+        }
+
         private void paintInventory(mGraphics g)
         {
@@ -6845,4 +6864,5 @@ for (int i = 0; i < arrItemBody.Length; i++)
     {
         SmallImage.drawSmallImage(g, item.template.iconID, x + bodyCellW / 2, y + bodyCellH / 2, 0, 3);
+        DrawGearStars(g, item, x, y + bodyCellH - 3, bodyCellW);
     }
 }
@@ -6869,4 +6889,5 @@ for (int i = 0; i < arrItemBag.Length; i++)
     {
         SmallImage.drawSmallImage(g, item.template.iconID, x + bagCellW / 2, y + bagCellH / 2, 0, 3);
+        DrawGearStars(g, item, x, y + bagCellH - 3, bagCellW);
         if (item.quantity > 1)
         {
PATCH
)
rollback() {
  for f in "${files[@]}"; do cp "$backup/old/$f" "$f"; done
}
trap rollback EXIT
for f in "${files[@]}"; do cp "$backup/new/$f" "$f"; cmp "$backup/new/$f" "$f"; done
trap - EXIT
echo "HOAN THANH - Trang bi Game1 - Mo Assets/Scenes/NROL.unity"
