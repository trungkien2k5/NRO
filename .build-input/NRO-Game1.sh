#!/usr/bin/env bash
set -euo pipefail
root="${1:-$HOME/Downloads/NRO-codex-ios-offline-515mb/unity}"
cd "$root"
test -f Assets/Scenes/NROL.unity || { echo 'Khong tim thay Game1'; exit 1; }
test ! -f Temp/UnityLockfile || { echo 'Hay dong Unity Editor truoc.'; exit 1; }
d=Assets/Scripts/Assembly-CSharp
test -d "$d/Game2" || { echo 'Game2 khong con trong project. Dung lai.'; exit 1; }
backup="$(cd .. && pwd)/NRO-backup-$(date +%Y%m%d-%H%M%S)-$$"
mkdir "$backup"
echo "Backup: $backup"
files=(
Assets/Scripts/Assembly-CSharp/Game1/GameCanvas.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
Assets/Scripts/Assembly-CSharp/Game1/Sound.cs
Assets/Scripts/Assembly-CSharp/Management.cs
Assets/Scripts/Assembly-CSharp/TabType.cs
ProjectSettings/EditorBuildSettings.asset
)
for f in "${files[@]}"; do
  mkdir -p "$backup/old/$(dirname "$f")" "$backup/new/$(dirname "$f")"
  cp "$f" "$backup/old/$f"
  sed 's/\r$//' "$f" > "$backup/new/$f"
done
(
cd "$backup/new"
git apply --whitespace=nowarn - <<'PATCH'
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/GameCanvas.cs b/Assets/Scripts/Assembly-CSharp/Game1/GameCanvas.cs
index c741d51..3bd5242 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/GameCanvas.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/GameCanvas.cs
@@ -2410,21 +2410,4 @@ namespace Game1
 					g.setClip(0, 0, w, h);
 				}
-                if (!panel.isShow)
-                {
-                    g.drawImage(mScreen.keyTouch != 10000 ? GameScr.imgNut : GameScr.imgNutF,GameScr.xC - 20, GameScr.yC + 17 + mGraphics.addYWhenOpenKeyBoard, mGraphics.HCENTER | mGraphics.VCENTER);
-                    mFont.tahoma_7b_white.drawString(g, "Đổi\nTab 2", GameScr.xC - 19, GameScr.yC + 5 + mGraphics.addYWhenOpenKeyBoard, mGraphics.HCENTER | mGraphics.VCENTER);
-                    if (isPointerHoldIn(GameScr.xC - 35, GameScr.yC + 1 + mGraphics.addYWhenOpenKeyBoard, GameScr.imgNut.getWidth(), GameScr.imgNut.getHeight()))
-                    {
-                        mScreen.keyTouch = 10000;
-                        isPointerJustDown = false;
-                        isPointerJustDown = false;
-                        GameScr.gI().isPointerDowning = false;
-                        if (isPointerClick && isPointerJustRelease)
-                        {
-							Management.ChangeTab(1);
-                            isPointerClick = (isPointerJustDown = (isPointerJustRelease = false));
-                        }
-                    }
-                }
             }
 			catch (Exception)
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
index fdfb51a..388866e 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
@@ -173,5 +173,6 @@ namespace Game1
         {
             int slot = EquipmentSlot(item);
-            return slot == 5 || slot == BackSlot || slot == PetSlot ? slot : -1;
+            if (discipleGear == null || slot < 0 || slot >= discipleGear.Length) return -1;
+            return slot <= 5 || slot == BackSlot || slot == PetSlot ? slot : -1;
         }
 
@@ -188,7 +189,12 @@ namespace Game1
             if (slot < 0) { Message("Món này không mặc cho đệ tử được."); return; }
             Char pet = Char.myPetz();
-            if (pet.cPower < item.powerRequire || (item.template.gender != 3 && item.template.gender != pet.cgender))
+            if (pet.cPower < item.powerRequire)
             {
-                Message("Đệ tử chưa đủ điều kiện trang bị.");
+                Message("Đệ tử cần " + NinjaUtil.getMoneys(item.powerRequire) + " sức mạnh.");
+                return;
+            }
+            if (item.template.gender != 3 && item.template.gender != pet.cgender)
+            {
+                Message("Trang bị không đúng hệ của đệ tử.");
                 return;
             }
@@ -225,5 +231,10 @@ namespace Game1
             {
                 Item item = discipleGear[slot];
-                if (item == null || item.itemOption == null) continue;
+                if (item == null) continue;
+                GearProgress state = slot <= 5 ? ProgressOf(item) : null;
+                if (state != null && state.crystals != null)
+                    foreach (short crystal in state.crystals)
+                        if (crystal == AttackCrystal) attack += 3;
+                if (item.itemOption == null) continue;
                 foreach (ItemOption option in item.itemOption)
                 {
@@ -239,7 +250,9 @@ namespace Game1
                         }
                     }
-                    else if (slot == 5)
+                    else if (state != null)
                     {
                         long value = id == 22 || id == 23 ? option.param * 1000L : option.param;
+                        if (value > 0 && state.level > 0 && IsEquipmentStat(id))
+                            value += (value * state.level * 5 + 99) / 100;
                         switch (id)
                         {
@@ -264,5 +277,9 @@ namespace Game1
         internal void ApplyDiscipleOutfit(Char pet)
         {
-            if (discipleGear != null) ApplyOutfit(pet, discipleGear[5]);
+            if (discipleGear == null) return;
+            Item shirt = discipleGear[0], pants = discipleGear[1];
+            if (shirt != null && shirt.template.part >= 0) pet.body = shirt.template.part;
+            if (pants != null && pants.template.part >= 0) pet.leg = pants.template.part;
+            ApplyOutfit(pet, discipleGear[5]);
         }
 
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
index 487f24e..1f4a80f 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
@@ -854,5 +854,5 @@ namespace Game1
                 case 2002: if (body >= 0) Unequip(body); return true;
                 case 2006: UnequipDisciple(item); return true;
-                case 2090:
+                case 2005: case 2090:
                     if (bag >= 0) EquipDisciple(bag); else Message("Hãy đưa món đồ vào hành trang trước.");
                     return true;
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
index 2c7066b..8176b1e 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Panel.cs
@@ -8989,5 +8989,5 @@ else
                     {
                         myVector.addElement(new Command(mResources.USE, this, 2000, currItem));
-                        if (Char.myCharz().havePet)
+                        if (!LocalTraining.IsPlaying && Char.myCharz().havePet)
                         {
                             myVector.addElement(new Command(mResources.MOVEFORPET, this, 2005, currItem));
@@ -9001,5 +9001,5 @@ else
                     {
                         myVector.addElement(new Command(mResources.USE, this, 2001, currItem));
-                        if (Char.myCharz().havePet)
+                        if (!LocalTraining.IsPlaying && Char.myCharz().havePet)
                         {
                             myVector.addElement(new Command(mResources.MOVEFORPET, this, 2005, currItem));
@@ -9028,5 +9028,5 @@ else
                         {
                             myVector.addElement(new Command(mResources.USE, this, 2000, currItem));
-                            if (Char.myCharz().havePet)
+                            if (!LocalTraining.IsPlaying && Char.myCharz().havePet)
                             {
                                 myVector.addElement(new Command(mResources.MOVEFORPET, this, 2005, currItem));
@@ -9040,5 +9040,5 @@ else
                         {
                             myVector.addElement(new Command(mResources.USE, this, 2001, currItem));
-                            if (Char.myCharz().havePet)
+                            if (!LocalTraining.IsPlaying && Char.myCharz().havePet)
                             {
                                 myVector.addElement(new Command(mResources.MOVEFORPET, this, 2005, currItem));
@@ -9062,4 +9062,7 @@ else
                 if (currItem != null)
                 {
+                    if (LocalTraining.CanDiscipleWear(currItem) && GameCanvas.panel.type != 12 && GameCanvas.panel.type != 13
+                        && Array.IndexOf(Char.myCharz().arrItemBag, currItem) >= 0)
+                        myVector.addElement(new Command("Mặc cho đệ", this, 2090, currItem));
                     if (LocalTraining.IsPlaying && GameCanvas.panel.type != 12 && GameCanvas.panel.type != 13
                         && Array.IndexOf(Char.myCharz().arrItemBag,currItem)>=0 &&
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/Sound.cs b/Assets/Scripts/Assembly-CSharp/Game1/Sound.cs
index 451cfce..7f73f2d 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/Sound.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/Sound.cs
@@ -1,3 +1,2 @@
-using Game2;
 using System.Threading;
 using UnityEngine;
diff --git a/Assets/Scripts/Assembly-CSharp/Management.cs b/Assets/Scripts/Assembly-CSharp/Management.cs
index 16c33aa..7cbb796 100644
--- a/Assets/Scripts/Assembly-CSharp/Management.cs
+++ b/Assets/Scripts/Assembly-CSharp/Management.cs
@@ -1,4 +1,2 @@
-﻿using UnityEngine.SceneManagement;
-
 public class Management
 {
@@ -9,37 +7,4 @@ public class Management
     public static string LinkWeb = "@godmobi";
 
-    private static TabType[] tabTypes = new TabType[]
-    {
-        TabType.Tab1,
-        TabType.Tab2
-    };
-
-    private static string[] SceneNames = new string[]
-    {
-         "NROL",
-         "NROL1"
-    };
-    public static TabType tab;
-
-    private static bool SceneLoad(string sceneName)
-    {
-        for (int i = 0; i < SceneManager.sceneCount; i++)
-        {
-            if (SceneManager.GetSceneAt(i).name == sceneName)
-            {
-                return true;
-            }
-        }
-        return false;
-    }
-
-    public static void ChangeTab(int index)
-    {
-        tab = tabTypes[index];
-        if (!SceneLoad(SceneNames[index]))
-        {
-            SceneManager.LoadScene(SceneNames[index], LoadSceneMode.Additive);
-        }
-    }
+    public static TabType tab = TabType.Tab1;
 }
-
diff --git a/Assets/Scripts/Assembly-CSharp/TabType.cs b/Assets/Scripts/Assembly-CSharp/TabType.cs
index c4f1ffd..f1f3762 100644
--- a/Assets/Scripts/Assembly-CSharp/TabType.cs
+++ b/Assets/Scripts/Assembly-CSharp/TabType.cs
@@ -1,5 +1,4 @@
-﻿public enum TabType
+public enum TabType
 {
-    Tab1,
-    Tab2
-}
\ No newline at end of file
+    Tab1 = 0
+}
diff --git a/ProjectSettings/EditorBuildSettings.asset b/ProjectSettings/EditorBuildSettings.asset
index 811bc74..d57d09f 100644
--- a/ProjectSettings/EditorBuildSettings.asset
+++ b/ProjectSettings/EditorBuildSettings.asset
@@ -9,6 +9,3 @@ EditorBuildSettings:
     path: Assets/Scenes/NROL.unity
     guid: 49fd341ce20015241a99ee4d8be2b71d
-  - enabled: 1
-    path: Assets/Scenes/NROL1.unity
-    guid: 2d7fe190cfdaed243bcdf0cbebed76f3
   m_configObjects: {}
PATCH
)
removed=("$d/Game2" "$d/Game2.meta" Assets/Scenes/NROL1.unity Assets/Scenes/NROL1.unity.meta)
mkdir -p "$backup/old/$d" "$backup/old/Assets/Scenes"
rollback() {
  for f in "${files[@]}"; do cp "$backup/old/$f" "$f"; done
  for f in "${removed[@]}"; do
    if [[ -e "$backup/old/$f" && ! -e "$f" ]]; then mv "$backup/old/$f" "$f"; fi
  done
}
trap rollback EXIT
for f in "${removed[@]}"; do
  if [[ -e "$f" ]]; then mv "$f" "$backup/old/$f"; fi
done
for f in "${files[@]}"; do cp "$backup/new/$f" "$f"; done
if grep -rEn 'using Game2;|Game2\.|Management\.ChangeTab\(|TabType\.Tab2|NROL1\.unity' Assets/Scripts --include='*.cs' || grep -q NROL1 ProjectSettings/EditorBuildSettings.asset; then
 echo "Con tham chieu Game2. Khoi phuc ban cu."; exit 1
fi
trap - EXIT
echo "HOAN THANH - Game1 - Mo Assets/Scenes/NROL.unity"
