#!/usr/bin/env bash
# Apply after all legacy patches; the archive remains unchanged.
set -euo pipefail
cd "${1:?Unity project path required}"
python3 - <<'PY'
from pathlib import Path
import re

root = Path("Assets/Scripts")
game = root / "Assembly-CSharp/Game1"

def edit(path, transform):
    src = path.read_text(encoding="utf-8-sig")
    out = transform(src)
    if out == src:
        raise SystemExit("No changes: " + str(path))
    path.write_text(out, encoding="utf-8")

def once(src, old, new):
    if src.count(old) != 1:
        raise SystemExit("Expected exactly one anchor: " + old[:150])
    return src.replace(old, new, 1)

def save_copy(src):
    src = once(src, "public string slot, training, disciple, wallet, campaign, shipBossQueue, arenaBossQueue;",
        "public string slot, training, disciple, wallet, campaign, shipBossQueue, arenaBossQueue, dungeonDaily;\n        public int schemaVersion;")
    src = once(src, "shipBossQueue = PlayerPrefs.GetString(BossQueueKey(slot,114,prefix)),",
        'schemaVersion = 3,\n            dungeonDaily = PlayerPrefs.GetString(prefix+"dungeon-daily-"+slot),\n            shipBossQueue = PlayerPrefs.GetString(BossQueueKey(slot,114,prefix)),')
    src = once(src, "internal static bool Prepare(string slot)\n    {", r'''// Portable save support. Only apply a requested import before constructing the game.
    private static bool queuedThisLaunch;
    private const int MaxPortableBytes = 32 * 1024 * 1024;
    private static string TransferDir => Path.Combine(Application.persistentDataPath, "NRO-Transfer");
    private static string PendingPath => Path.Combine(TransferDir, "pending-import.json");
    internal static bool PortablePending => File.Exists(PendingPath);
    internal static string PortableIncoming => Path.Combine(TransferDir, "incoming.json");

    static string WritePortable(string kind, Record record)
    {
        Directory.CreateDirectory(TransferDir);
        string target = Path.Combine(TransferDir, kind + "-" + DateTime.UtcNow.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N") + ".json");
        string tmp = target + ".tmp";
        File.WriteAllText(tmp, JsonUtility.ToJson(record));
        File.Move(tmp, target);
        return target;
    }

    internal static string CreatePortable(string slot)
    {
        var record = Read(slot, Prefix);
        if (!Valid(record) || !HasProgress(slot, Prefix))
            throw new InvalidOperationException("Chưa có nhân vật hợp lệ để sao lưu.");
        return WritePortable("NRO-" + slot, record);
    }

    static Record ReadPortable(string path, string slot)
    {
        var info = new FileInfo(path);
        if (!info.Exists || info.Length <= 0 || info.Length > MaxPortableBytes)
            throw new InvalidOperationException("File save không hợp lệ hoặc quá 32 MB.");
        var record = JsonUtility.FromJson<Record>(File.ReadAllText(path));
        if (record == null || record.slot != slot || record.schemaVersion < 0 || record.schemaVersion > 3 || !Valid(record))
            throw new InvalidOperationException("File không phải dữ liệu nhân vật NRO tương thích.");
        return record;
    }

    internal static void QueuePortableImport(string slot)
    {
        var record = ReadPortable(PortableIncoming, slot);
        Directory.CreateDirectory(TransferDir);
        if (File.Exists(PendingPath))
            throw new InvalidOperationException("Đã có file chờ nhập. Hủy file cũ trước.");
        string tmp = PendingPath + ".tmp";
        File.WriteAllText(tmp, JsonUtility.ToJson(record));
        File.Move(tmp, PendingPath);
        queuedThisLaunch = true;
        try { File.Delete(PortableIncoming); }
        catch (IOException e) { Debug.LogWarning("NRO incoming cleanup: " + e.Message); }
    }

    internal static void CancelPortableImport()
    {
        if (File.Exists(PendingPath)) File.Delete(PendingPath);
    }

    static void SetPortableOptional(string key, string value)
    {
        if (string.IsNullOrEmpty(value)) PlayerPrefs.DeleteKey(key);
        else PlayerPrefs.SetString(key, value);
    }

    static void ApplyPortable(string slot, Record r)
    {
        string t = Prefix+"local-training-"+slot;
        SetPortableOptional(t, r.training);
        SetPortableOptional(Prefix+"local-disciple-"+slot, r.disciple);
        SetPortableOptional(Prefix+"offline-green-wallet-"+slot, r.wallet);
        SetPortableOptional(Prefix+"offline-campaign-"+slot, r.campaign);
        SetPortableOptional(BossQueueKey(slot,114), r.shipBossQueue);
        SetPortableOptional(BossQueueKey(slot,129), r.arenaBossQueue);
        SetPortableOptional(Prefix+"dungeon-daily-"+slot, r.dungeonDaily);
        PlayerPrefs.SetInt(t+"-counter", r.counter);
        PlayerPrefs.SetInt(t+"-mob-multiplier", r.multiplier);
        PlayerPrefs.SetInt(Prefix+"ready-"+slot, 1);
        PlayerPrefs.Save();
    }

    static bool ApplyPendingPortable(string slot)
    {
        if (slot != "Game1" || queuedThisLaunch || !File.Exists(PendingPath)) return true;
        try
        {
            var imported = ReadPortable(PendingPath, slot);
            var old = Read(slot, Prefix);
            // Preserve the old record even if damaged, before any preference is replaced.
            if (HasProgress(slot, Prefix)) WritePortable("before-import", old);
            // Also retain a copy of the selected save outside the pending filename.
            WritePortable("imported", imported);
            ApplyPortable(slot, imported);
            File.Delete(PendingPath);
            return true;
        }
        catch (Exception e)
        {
            Debug.LogError("NRO import failed; pending file preserved: " + e);
            return false;
        }
    }

    internal static bool Prepare(string slot)
    {
        if (!ApplyPendingPortable(slot)) return false;''')
    return src
edit(root / "NroSaveCopy.cs", save_copy)

def gear(src):
    src = once(src, "return value > 0 && level > 0 ? (value * level * 5 + 99) / 100 : 0L;",
        "return value > 0 && level > 0 ? NroSafeStats.Clamp(decimal.Ceiling((decimal)value * global::System.Math.Min(level, MaxGearLevel) * 5m / 100m)) : 0L;")
    src = once(src, "if (option.optionTemplate.id != 0) return option.getOptionString();",
        'if (option == null || option.optionTemplate == null) return "";\n            if (option.optionTemplate.id != 0) return option.getOptionString();')
    src = once(src, "NinjaUtil.getMoneys(option.param + bonus)", "NinjaUtil.getMoneys(NroSafeStats.Add((long)option.param, bonus))")
    src = once(src, "long baseDamage = 0, bonus = 0;", 'if (item == null || item.itemOption == null) return "";\n            long baseDamage = 0, bonus = 0;')
    src = once(src, "baseDamage += option.param;", "baseDamage = NroSafeStats.Add(baseDamage, option.param);")
    src = once(src, "bonus += UpgradeStatBonus(option.param, level);", "bonus = NroSafeStats.Add(bonus, UpgradeStatBonus(option.param, level));")
    return once(src, "NinjaUtil.getMoneys(baseDamage + bonus)", "NinjaUtil.getMoneys(NroSafeStats.Add(baseDamage, bonus))")
edit(game / "OfflineGear.cs", gear)

def economy(src):
    src = once(src, "if (IsEquipmentStat(id)) value += UpgradeStatBonus(value, state.level);",
        "if (IsEquipmentStat(id)) value = NroSafeStats.Add(value, UpgradeStatBonus(value, state.level));")
    # Keep formulas and item effects, replace only additions to known long combat stats.
    pattern = r"\b(player\.(?:cHPFull|cMPFull|cDamFull|cDefull))\s*\+=\s*([^;\n]+);"
    src, count = re.subn(pattern, r"\1 = NroSafeStats.Add(\1, \2);", src)
    if count == 0: raise SystemExit("No player stat additions found")
    return src
edit(game / "OfflineEconomy.cs", economy)

def disciple(src):
    src = once(src, "value += (value * state.level * 5 + 99) / 100;",
        "value = NroSafeStats.Add(value, UpgradeStatBonus(value, state.level));")
    for name in ("Health", "Mana", "Damage", "Armor"):
        src = once(src, "add"+name+" += value;", "add"+name+" = NroSafeStats.Add(add"+name+", value);")
    for stat, add in (("cHPFull","addHealth"),("cMPFull","addMana"),("cDamFull","addDamage")):
        src = once(src, "pet."+stat+" + "+add, "NroSafeStats.Add(pet."+stat+", "+add+")")
    src = once(src, "pet.cDefull += addArmor;", "pet.cDefull = NroSafeStats.Add(pet.cDefull, addArmor);")
    # Prevent duplicate offer IDs when extending the shop catalog.
    src = once(src, "var shell = new OfflineAdventureData.Offer", 
        "int shellId = 340384;\n            while (shop.offers.Any(offer => offer.id == shellId)) shellId++;\n            var shell = new OfflineAdventureData.Offer")
    return once(src, "id = 340384, item = ShopShell", "id = shellId, item = ShopShell")
edit(game / "OfflineAccessories.cs", disciple)

def training(src):
    src = once(src, "if (!playing || target.hp <= 0 || (!teleportSwordHit && TeleportSwordLocks(target)) || !actors.Contains(target)", 
        "if (!playing || target == null || attacker == null || skill == null || actors == null || economy == null || target.hp <= 0 || (!teleportSwordHit && TeleportSwordLocks(target)) || !actors.Contains(target)")
    src = once(src, "internal static bool HasCharm(int item) => playing && economy.HasCharm(item);",
        "internal static bool HasCharm(int item) => playing && economy != null && economy.HasCharm(item);")
    # Saturate each damage multiplier before the next one can overflow decimal.
    src = once(src, "decimal hit = global::System.Math.Max(1m, (decimal)attacker.cDamFull * skill.damage / 100);",
        "decimal hit = global::System.Math.Min(long.MaxValue, global::System.Math.Max(1m, (decimal)attacker.cDamFull * skill.damage / 100m));")
    src = once(src, "hit = decimal.Floor(hit * (100m + transformedBonus) / 100m);",
        "hit = NroSafeStats.ScaleDamage(hit, 100m + transformedBonus);")
    src = once(src, "hit = decimal.Floor(hit * 250 / 100);", "hit = NroSafeStats.ScaleDamage(hit, 250m);")
    src = once(src, "if (disciple?.IsDisciple(attacker) == true && HasCharm(OfflineEconomy.DiscipleCharm)) hit *= 2;",
        "if (disciple?.IsDisciple(attacker) == true && HasCharm(OfflineEconomy.DiscipleCharm)) hit = global::System.Math.Min(long.MaxValue, hit * 2m);")
    src = once(src, "hit = decimal.Floor(hit * (200 + (attacker.me ? economy.CriticalBonus : (attacker.hongDisciple ? 100 : 0))) / 100);",
        "hit = NroSafeStats.ScaleDamage(hit, 200m + (attacker.me ? economy.CriticalBonus : (attacker.hongDisciple ? 100 : 0)));")
    for stat in ("cHPGoc","cMPGoc","cDamGoc","cDefGoc"):
        src, count = re.subn(r"\bplayer\."+stat+r"\s*\+=\s*gain\b", "player."+stat+" = NroSafeStats.Add(player."+stat+", gain)", src)
        if count != 1: raise SystemExit("Unexpected stat gain anchor: "+stat)
    return src
edit(game / "LocalTraining.cs", training)

def pet_stats(src):
    src = once(src, "pet.cDamFull = pet.cDamGoc * factor;", "pet.cDamFull = NroSafeStats.Multiply(pet.cDamGoc, factor);")
    # Other base stats use the same factor when present.
    for stat in ("HP", "MP"):
        src = src.replace("pet.c"+stat+"Full = pet.c"+stat+"Goc * factor;", "pet.c"+stat+"Full = NroSafeStats.Multiply(pet.c"+stat+"Goc, factor);")
    src = once(src, "gain = global::System.Math.Min(gain, long.MaxValue / 2);\n            if (LocalTraining.HasCharm(OfflineEconomy.DiscipleCharm)) gain *= 2;",
        "if (LocalTraining.HasCharm(OfflineEconomy.DiscipleCharm)) gain = NroSafeStats.Multiply(gain, 2);")
    for stat in ("cPower","cTiemNang"):
        src = once(src, "pet."+stat+" += global::System.Math.Min(gain, long.MaxValue - pet."+stat+");",
            "pet."+stat+" = NroSafeStats.Add(pet."+stat+", gain);")
    return src
edit(game / "LocalDisciple.cs", pet_stats)

def dungeon(src):
    src = once(src, "if (Running || Char.myCharz().cHP <= 0) return;", 
        "if (dungeon == null || Running || Char.myCharz() == null || Char.myCharz().cHP <= 0) return;")
    return once(src, "daily.stages = daily.stages ?? new List<StageState>();",
        "daily.stages = daily.stages ?? new List<StageState>();\n            if (daily.stages.RemoveAll(entry => entry == null) > 0) dirty = true;\n            if (daily.finished.RemoveAll(string.IsNullOrEmpty) > 0) dirty = true;")
edit(game / "OfflineDungeons.cs", dungeon)

# These independent helpers have no scene references.
(root / "NroSafeStats.cs").write_text(r'''using System;
internal static class NroSafeStats
{
    internal static long Clamp(decimal value) => value <= 0m ? 0L : value >= long.MaxValue ? long.MaxValue : (long)value;
    internal static long Add(long a, long b) => Clamp((decimal)a + b);
    internal static decimal ScaleDamage(decimal value, decimal percent) =>
        Math.Min(long.MaxValue, Math.Max(0m, decimal.Floor(value * percent / 100m)));
    internal static int Add(int a, long b) => (int)Math.Min(int.MaxValue, Clamp((decimal)a + b));
    internal static long Multiply(long a, long b) {
        if (a <= 0 || b <= 0) return 0;
        return a > long.MaxValue / b ? long.MaxValue : a * b;
    }
    internal static int Multiply(int a, long b) => (int)Math.Min(int.MaxValue, Multiply((long)a, b));
}
''', encoding="utf-8")
PY

cat > Assets/Scripts/NroPortableSaveMenu.cs <<'CS'
using System;
using System.IO;
using System.Runtime.InteropServices;
using UnityEngine;

internal sealed class NroPortableSaveMenu : MonoBehaviour
{
    private const string Slot = "Game1";
    private const string FpsKey = "nro-ios-fps-choice";
    private bool opened, confirmImport, picking;
    private string status = "";
    private const string ObjectName = "NRO-PortableSaveMenu";
    private Vector2 scroll;
#if UNITY_IOS && !UNITY_EDITOR
    [DllImport("__Internal")] private static extern void NroPickSave(string path, int importing, string receiver);
#endif
    [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]
    private static void Install()
    {
        if (GameObject.Find(ObjectName) != null) return;
        var obj = new GameObject(ObjectName);
        DontDestroyOnLoad(obj);
        obj.AddComponent<NroPortableSaveMenu>();
    }

    private void Awake()
    {
        int fps = PlayerPrefs.GetInt(FpsKey, 0);
        if (fps == 30 || fps == 60) Application.targetFrameRate = fps;
    }

    private void SetFps(int fps)
    {
        Application.targetFrameRate = fps;
        PlayerPrefs.SetInt(FpsKey, fps);
        PlayerPrefs.Save();
        status = "Đã chọn " + fps + " FPS.";
    }

    private static void Flush()
    {
        if (Game1.LocalTraining.IsPlaying) Game1.LocalTraining.Save();
        PlayerPrefs.Save();
    }

    private void OnApplicationPause(bool paused)
    {
        if (!paused) return;
        try { Flush(); }
        catch (Exception e) { Debug.LogError("NRO pause save: " + e); }
    }

    private void OnApplicationQuit()
    {
        try { Flush(); }
        catch (Exception e) { Debug.LogError("NRO quit save: " + e); }
    }

    private void SaveFile(bool export)
    {
        try
        {
            Flush();
            string path = NroSaveCopy.CreatePortable(Slot);
            status = "Đã sao lưu: " + Path.GetFileName(path);
            if (!export) return;
#if UNITY_IOS && !UNITY_EDITOR
            picking = true;
            NroPickSave(path, 0, ObjectName);
#else
            status = "File: " + path;
#endif
        }
        catch (Exception e) { picking = false; status = e.Message; Debug.LogException(e); }
    }

    private void StartImport()
    {
        try
        {
            if (NroSaveCopy.PortablePending) { status = "Hãy hủy file đang chờ nhập trước."; return; }
            Flush();
            string path = NroSaveCopy.PortableIncoming;
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            if (File.Exists(path)) File.Delete(path);
#if UNITY_IOS && !UNITY_EDITOR
            picking = true;
            NroPickSave(path, 1, ObjectName);
#else
            status = "Chọn file bằng ứng dụng iOS.";
#endif
        }
        catch (Exception e) { picking = false; status = e.Message; Debug.LogException(e); }
    }

    // UnitySendMessage invokes these methods on the persistent menu object.
    [UnityEngine.Scripting.Preserve]
    public void OnNroPickerResult(string result)
    {
        picking = false;
        try
        {
            if (result == "import")
            {
                NroSaveCopy.QueuePortableImport(Slot);
                status = "Đã xếp file chờ nhập. Tắt hẳn game rồi mở lại. Save cũ được giữ dự phòng.";
            }
            else status = result == "export" ? "Đã xuất file vào vị trí đã chọn." :
                result == "cancel" ? "Đã hủy chọn file." : "Không thể chọn file: " + result;
        }
        catch (Exception e) { status = e.Message; Debug.LogException(e); }
    }

    private void OnGUI()
    {
        Rect safe = Screen.safeArea;
        float scale = Mathf.Clamp(safe.height / 430f, 0.8f, 3f);
        Matrix4x4 old = GUI.matrix;
        GUI.matrix = Matrix4x4.TRS(new Vector3(safe.xMin, Screen.height - safe.yMax, 0), Quaternion.identity, new Vector3(scale, scale, 1));
        float width = safe.width / scale, height = safe.height / scale;
        if (GUI.Button(new Rect(width - 94, 5, 88, 35), "SAVE / FPS")) opened = !opened;
        if (opened)
        {
            float panelWidth = Mathf.Min(width - 16, 360);
            float panelHeight = Mathf.Min(height - 48, 370);
            var rect = new Rect((width - panelWidth) / 2, 43, panelWidth, panelHeight);
            GUI.Box(rect, "");
            GUILayout.BeginArea(rect);
            GUILayout.Label("QUẢN LÝ NHÂN VẬT");
            scroll = GUILayout.BeginScrollView(scroll);
            GUI.enabled = !picking;
            if (GUILayout.Button("Lưu bản sao trong máy", GUILayout.Height(30))) SaveFile(false);
            if (GUILayout.Button("Xuất save – chọn nơi lưu", GUILayout.Height(30))) SaveFile(true);
            if (GUILayout.Button("Nhập file nhân vật", GUILayout.Height(30))) confirmImport = true;
            if (confirmImport)
            {
                GUILayout.Label("Nhập sẽ thay thế nhân vật ở lần mở game sau.");
                GUILayout.BeginHorizontal();
                if (GUILayout.Button("Chọn file")) { confirmImport = false; StartImport(); }
                if (GUILayout.Button("Hủy")) confirmImport = false;
                GUILayout.EndHorizontal();
            }
            if (NroSaveCopy.PortablePending && GUILayout.Button("Hủy file đang chờ nhập"))
            {
                try { NroSaveCopy.CancelPortableImport(); status = "Đã hủy nhập."; }
                catch (Exception e) { status = e.Message; }
            }
            GUILayout.BeginHorizontal();
            if (GUILayout.Button("30 FPS – tiết kiệm")) SetFps(30);
            if (GUILayout.Button("60 FPS – mượt")) SetFps(60);
            GUILayout.EndHorizontal();
            GUI.enabled = true;
            GUILayout.Label(status);
            if (GUILayout.Button("Đóng")) opened = false;
            GUILayout.EndScrollView();
            GUILayout.EndArea();
        }
        GUI.matrix = old;
    }
}
CS

mkdir -p Assets/Plugins/iOS
cat > Assets/Plugins/iOS/NroPortablePicker.mm <<'MM'
#import <UIKit/UIKit.h>
extern "C" UIViewController* UnityGetGLViewController(void);
extern "C" void UnitySendMessage(const char*, const char*, const char*);

@interface NroPortablePicker : NSObject <UIDocumentPickerDelegate>
@property(nonatomic, copy) NSString *receiver;
@property(nonatomic, copy) NSString *path;
@property(nonatomic) BOOL importing;
@property(nonatomic) BOOL busy;
@end

@implementation NroPortablePicker
- (void)finish:(NSString *)message {
    self.busy = NO;
    UnitySendMessage([self.receiver UTF8String], "OnNroPickerResult", [message UTF8String]);
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self finish:@"cancel"];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!self.importing) { [self finish:@"export"]; return; }
    NSURL *url = urls.firstObject;
    if (!url) { [self finish:@"cancel"]; return; }
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *error = nil;
    NSNumber *size = nil;
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:&error];
    BOOL ok = !error && size && size.unsignedLongLongValue > 0 && size.unsignedLongLongValue <= 32ULL*1024*1024;
    if (ok) {
        NSURL *dest = [NSURL fileURLWithPath:self.path];
        ok = [[NSFileManager defaultManager] copyItemAtURL:url toURL:dest error:&error];
    }
    if (scoped) [url stopAccessingSecurityScopedResource];
    [self finish:ok ? @"import" : (error.localizedDescription ?: @"File size invalid")];
}
@end

extern "C" void NroPickSave(const char* path, int importing, const char* receiver) {
    NSString *p = [NSString stringWithUTF8String:path];
    NSString *r = [NSString stringWithUTF8String:receiver];
    dispatch_async(dispatch_get_main_queue(), ^{
        static NroPortablePicker *delegate = nil;
        if (!delegate) delegate = [[NroPortablePicker alloc] init];
        if (delegate.busy) { UnitySendMessage([r UTF8String], "OnNroPickerResult", "Picker busy"); return; }
        UIViewController *root = UnityGetGLViewController();
        if (!root) { UnitySendMessage([r UTF8String], "OnNroPickerResult", "No view controller"); return; }
        while (root.presentedViewController) root = root.presentedViewController;
        delegate.path = p;
        delegate.receiver = r;
        delegate.importing = importing != 0;
        delegate.busy = YES;
        UIDocumentPickerViewController *picker;
        if (importing) picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json", @"public.data"] inMode:UIDocumentPickerModeImport];
        else picker = [[UIDocumentPickerViewController alloc] initWithURL:[NSURL fileURLWithPath:p] inMode:UIDocumentPickerModeExportToService];
        picker.delegate = delegate;
        picker.modalPresentationStyle = UIModalPresentationFormSheet;
        [root presentViewController:picker animated:YES completion:nil];
    });
}
MM

# Follow-up: retain dungeon route on in-place revival and persist unclaimed dungeon drops.
patch --batch --forward --fuzz=0 -p1 <<'NRO_AUDIT_DUNGEON_DIFF'
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
@@ -7,6 +7,11 @@
 {
     internal sealed partial class OfflineEconomy
     {
+        [Serializable]
+        private sealed class DungeonLoot
+        {
+            public int route, map, item, count, x, y;
+        }
         [Serializable]
         private sealed class Wallet
         {
@@ -17,6 +22,7 @@
             public Owned[] bag;
             public Owned[] body;
             public Owned[] box;
+            public List<DungeonLoot> pendingDungeonLoot;
             public TimedCharm[] charms;
             public long beanReadyAt;
             public bool gotEarring, gotCapsule, grantedTest, gotTrainer;
@@ -98,6 +104,10 @@
             wallet = string.IsNullOrEmpty(saved) ? new Wallet() : JsonUtility.FromJson<Wallet>(saved) ?? new Wallet();
             wallet.gems = global::System.Math.Max(0, wallet.gems);
             wallet.trainingOn=false;
+            wallet.pendingDungeonLoot = (wallet.pendingDungeonLoot ?? new List<DungeonLoot>())
+                .Where(item => item != null && item.count > 0 && (IsCrystal(item.item) || IsEquipmentDrop(item.item)))
+                .GroupBy(item => new { item.route, item.map, item.item })
+                .Select(records => records.First()).Take(512).ToList();
             wallet.charms = wallet.charms ?? Array.Empty<TimedCharm>();
             RestoreItems(wallet.bag, player.arrItemBag);
             InstallUnlimitedBeans();
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
@@ -45,6 +45,7 @@
         private int redCount;
         private int attackCount;
         private int nextDropId;
+        private readonly Dictionary<int, DungeonLoot> visibleDungeonLoot = new Dictionary<int, DungeonLoot>();
 
         private void LoadGearCatalog()
         {
@@ -329,9 +330,86 @@
                 y = floor - 1;
                 break;
             }
-            var drop = new ItemMap(player.charID, 0, type, mob.x, y, 0) { itemMapID = ++nextDropId };
+            DungeonLoot pending = null;
+            if (LocalTraining.InDungeon)
+            {
+                int route = LocalTraining.DungeonId, map = TileMap.mapID;
+                pending = wallet.pendingDungeonLoot.Find(item => item.route == route && item.map == map && item.item == type);
+                if (pending == null && wallet.pendingDungeonLoot.Count < 512)
+                {
+                    pending = new DungeonLoot { route = route, map = map, item = type };
+                    wallet.pendingDungeonLoot.Add(pending);
+                }
+                if (pending != null)
+                {
+                    if (pending.count == int.MaxValue) pending = null;
+                    else { pending.count++; pending.x = mob.x; pending.y = y; }
+                }
+            }
+            var drop = ShowLoot(type, mob.x, y, pending);
+            if (HasCharm(Magnet)) TakeLoot(drop, false);
+        }
+
+        private ItemMap ShowLoot(short type, int x, int y, DungeonLoot pending)
+        {
+            var drop = new ItemMap(player.charID, 0, type, x, y, 0) { itemMapID = ++nextDropId };
             GameScr.vItemMap.addElement(drop);
-            if (HasCharm(Magnet)) TakeLoot(drop, false);
+            if (pending != null) visibleDungeonLoot.Add(drop.itemMapID, pending);
+            return drop;
+        }
+
+        internal void RestoreDungeonLoot()
+        {
+            visibleDungeonLoot.Clear();
+            if (!LocalTraining.InDungeon) return;
+            // Only the current stage's escrow can become live ground items. Items from
+            // exited, cleared or previous-day stages remain recoverable through the menu.
+            int displayed = 0;
+            foreach (var item in wallet.pendingDungeonLoot)
+            {
+                if (item.route != LocalTraining.DungeonId || item.map != TileMap.mapID) continue;
+                int x = global::System.Math.Max(0, global::System.Math.Min(TileMap.pxw - 1, item.x));
+                int y = global::System.Math.Max(0, global::System.Math.Min(TileMap.pxh - 1, item.y));
+                for (int n = 0; n < item.count && displayed < 64; n++, displayed++)
+                    ShowLoot((short)item.item, x, y, item);
+                if (displayed >= 64) break;
+            }
+        }
+
+        private int UnattachedLootCount(DungeonLoot item)
+        {
+            int visible = 0;
+            for (int i = 0; i < GameScr.vItemMap.size(); i++)
+            {
+                if (!(GameScr.vItemMap.elementAt(i) is ItemMap drop) || drop.status == 2) continue;
+                if (visibleDungeonLoot.TryGetValue(drop.itemMapID, out var tracked) && ReferenceEquals(tracked, item)) visible++;
+            }
+            return global::System.Math.Max(0, item.count - visible);
+        }
+
+        internal bool HasRecoverableDungeonLoot =>
+            wallet.pendingDungeonLoot.Any(item => UnattachedLootCount(item) > 0);
+
+        internal void CollectDungeonLoot()
+        {
+            if (player.cHP <= 0 || player.isDie) return;
+            int collected = 0, index = 0;
+            while (index < wallet.pendingDungeonLoot.Count && collected < 64)
+            {
+                var item = wallet.pendingDungeonLoot[index];
+                int available = UnattachedLootCount(item);
+                while (available > 0 && collected < 64 && TryGrantLoot((short)item.item))
+                {
+                    item.count--;
+                    available--;
+                    collected++;
+                }
+                if (item.count <= 0) wallet.pendingDungeonLoot.RemoveAt(index);
+                else index++;
+            }
+            if (collected > 0) LocalTraining.Save();
+            Message(collected > 0 ? "Đã lấy " + collected + " món đồ phó bản."
+                : "Không có đồ chờ nhận hoặc hành trang đã đầy.");
         }
 
         private static ItemMap FindDrop(int id)
@@ -378,25 +456,35 @@
             return TakeLoot(drop, false);
         }
 
-        private bool TakeLoot(ItemMap drop, bool manual)
+        private bool TryGrantLoot(short templateId)
         {
             Item[] bag = player.arrItemBag;
-            short templateId = drop.template.id;
             bool crystal = IsCrystal(templateId);
             int slot = LootBagSlot(templateId);
-            if (slot < 0)
+            if (slot < 0) return false;
+            if (bag[slot] == null)
+            {
+                bag[slot] = crystal ? CreateCrystal(templateId, 1) : CreateItem(offers[-templateId], 1);
+                bag[slot].indexUI = slot;
+            }
+            else
+            {
+                bag[slot].quantity++;
+            }
+            return true;
+        }
+
+        private bool TakeLoot(ItemMap drop, bool manual)
+        {
+            if (!TryGrantLoot(drop.template.id))
             {
                 if (manual) Message("Hành trang đầy, chưa thể nhặt đồ.");
                 return false;
             }
-            if (bag[slot] == null)
-            {
-                bag[slot] = crystal ? CreateCrystal(templateId, 1) : CreateItem(offers[-templateId], 1);
-                bag[slot].indexUI = slot;
-            }
-            else
-            {
-                bag[slot].quantity++;
+            if (visibleDungeonLoot.TryGetValue(drop.itemMapID, out var pending))
+            {
+                visibleDungeonLoot.Remove(drop.itemMapID);
+                if (--pending.count <= 0) wallet.pendingDungeonLoot.Remove(pending);
             }
             GameScr.vItemMap.removeElement(drop);
             if (player.itemFocus == drop) player.itemFocus = null;
--- a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
@@ -576,6 +576,7 @@
             GameScr.gI().auto = 0;
             canTravelAt = LocalTraining.Focus.Clock + 0.7f;
             Controller.gI().loadCurrMap(0);
+            economy.RestoreDungeonLoot();
             campaign?.EnterMap(map.id);
         }
 
@@ -1154,7 +1155,12 @@
             Char.isLockKey = false;
             GameCanvas.clearAllPointerEvent();
             GameCanvas.clearKeyHold();
-            if (home) EnterMap(LocalWorldCatalog.GetMap(21), 180, 336);
+            if (home)
+            {
+                pendingMap = null;
+                dungeons.AbortForRescue();
+                EnterMap(LocalWorldCatalog.GetMap(21), 180, 336);
+            }
             Save();
         }
 
@@ -1177,10 +1183,9 @@
                     swordTarget = null;
                     swordVolley.Stop();
                     dodge.Reset(false);
-                    pendingMap = null;
+                    // Stay in the active route for an in-place revival. The map tick
+                    // will check its real deadline once the character can move again.
                     disciple?.Tick();
-                    dungeons.Tick(HostilesRemaining);
-                    pendingMap = null;
                     Save();
                 }
                 if (waitChosen && economy.ReviveSeconds == 0) Revive(false, false);
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineDungeons.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineDungeons.cs
@@ -177,6 +177,8 @@
         internal void Open()
         {
             var list = new MyVector();
+            if (wallet.HasRecoverableDungeonLoot)
+                list.addElement(new Command("Nhận đồ phó bản chưa nhặt", wallet.CollectDungeonLoot));
             if (!Running)
             {
                 foreach (var route in available)
@@ -195,7 +197,8 @@
                         + "\nCòn " + LocalTraining.HostilesRemaining + " địch, " + seconds + " giây");
                 }));
                 if (cleared)
-                    list.addElement(new Command("Rời phó bản", () => OfflineEconomy.Confirm("Rời sau khi đã nhặt đồ?", Exit)));
+                    list.addElement(new Command("Rời phó bản", () => OfflineEconomy.Confirm(
+                        "Rời phó bản? Đồ chưa nhặt có thể nhận lại trong mục Phó bản.", Exit)));
                 else
                 {
                     if (canAdvance) list.addElement(new Command("Qua ải", NextStage));
@@ -282,7 +285,7 @@
                 }
                 LocalTraining.Save();
                 if (GameScr.vItemMap.size() == 0) Exit();
-                else OfflineEconomy.Message("Nhặt đồ trước khi rời phó bản.");
+                else OfflineEconomy.Message("Nhặt đồ trên đất hoặc nhận lại sau ở mục Phó bản.");
             }
             else
             {
NRO_AUDIT_DUNGEON_DIFF

# Follow-up: validate, boot-stage, commit or recover portable save imports.
python3 - "." <<'PY_NRO_AUDIT_SAVE'
import re, pathlib, sys
root=pathlib.Path(sys.argv[1])/'Assets/Scripts'
p=root/'NroSaveCopy.cs'
s=p.read_text()
def once(s,a,b):
 if s.count(a)!=1: raise ValueError((a,s.count(a)))
 return s.replace(a,b)
s=once(s,'        public int schemaVersion;', '        public int schemaVersion;\n        public string importId;')
s=once(s,'        var fields = r.training.Split(\':\');','        if (r == null || string.IsNullOrEmpty(r.training)) return false;\n        var fields = r.training.Split(\':\');')
s=once(s,'    private static bool queuedThisLaunch;','''    private static bool queuedThisLaunch;
    private static Record staged;
    private static string stagedSlot;
    private static string AppliedKey => Prefix + "portable-applied-Game1";
    private static string JournalPath => Path.Combine(TransferDir, "import-journal.json");

    [Serializable] private sealed class ImportJournal
    {
        public Record previous;
        public string importId, previousApplied;
        public bool previousReady;
    }

    static string GetField(Record r, string key)
    {
        switch (key)
        {
            case "local-training": return r.training;
            case "local-disciple": return r.disciple;
            case "offline-green-wallet": return r.wallet;
            case "offline-campaign": return r.campaign;
            case "dungeon-daily": return r.dungeonDaily;
            case "overworld-boss-queue-ship": return r.shipBossQueue;
            case "overworld-boss-queue-arena": return r.arenaBossQueue;
            default: return null;
        }
    }

    static string Field(string key)
    {
        if (key == BossQueueKey("Game1", 114)) return "overworld-boss-queue-ship";
        if (key == BossQueueKey("Game1", 129)) return "overworld-boss-queue-arena";
        const string suffix = "-Game1";
        return key.StartsWith(Prefix, StringComparison.Ordinal) && key.EndsWith(suffix, StringComparison.Ordinal)
            ? key.Substring(Prefix.Length, key.Length - Prefix.Length - suffix.Length) : "";
    }

    internal static string GetGameString(string key)
    {
        if (staged == null) return PlayerPrefs.GetString(key);
        string field = Field(key);
        switch (field)
        {
            case "local-training": case "local-disciple": case "offline-green-wallet":
            case "offline-campaign": case "dungeon-daily": case "overworld-boss-queue-ship":
            case "overworld-boss-queue-arena": return GetField(staged, field) ?? "";
            default: return PlayerPrefs.GetString(key);
        }
    }

    internal static void SetGameString(string key, string value)
    {
        if (staged != null)
        {
            switch (Field(key))
            {
                case "local-training": staged.training = value; return;
                case "local-disciple": staged.disciple = value; return;
                case "offline-green-wallet": staged.wallet = value; return;
                case "offline-campaign": staged.campaign = value; return;
                case "dungeon-daily": staged.dungeonDaily = value; return;
                case "overworld-boss-queue-ship": staged.shipBossQueue = value; return;
                case "overworld-boss-queue-arena": staged.arenaBossQueue = value; return;
            }
        }
        PlayerPrefs.SetString(key, value);
    }

    internal static int GetGameInt(string key, int defaultValue)
    {
        if (staged != null)
        {
            if (key == Prefix + "local-training-Game1-counter") return staged.counter;
            if (key == Prefix + "local-training-Game1-mob-multiplier") return staged.multiplier;
        }
        return PlayerPrefs.GetInt(key, defaultValue);
    }

    internal static void SetGameInt(string key, int value)
    {
        if (staged != null)
        {
            if (key == Prefix + "local-training-Game1-counter") { staged.counter = value; return; }
            if (key == Prefix + "local-training-Game1-mob-multiplier") { staged.multiplier = value; return; }
        }
        PlayerPrefs.SetInt(key, value);
    }

    static string ImportId(Record record)
    {
        if (!string.IsNullOrEmpty(record.importId)) return record.importId;
        using (var hash = System.Security.Cryptography.SHA256.Create())
            return "legacy-" + Convert.ToBase64String(hash.ComputeHash(
                System.Text.Encoding.UTF8.GetBytes(JsonUtility.ToJson(record))));
    }''')
s=once(s,'        var record = ReadPortable(PortableIncoming, slot);','        var record = ReadPortable(PortableIncoming, slot);\n        record.importId = Guid.NewGuid().ToString("N");')
s=once(s, "        return record;\n    }", """        if (!Game1.OfflineEconomy.ValidPortableWallet(record.wallet)
            || !Game1.OfflineCampaign.ValidPortableCampaign(record.campaign)
            || !Game1.OfflineDungeons.ValidPortableDay(record.dungeonDaily)
            || !Game1.LocalWorldActors.ValidPortableBossQueue(record.shipBossQueue)
            || !Game1.LocalWorldActors.ValidPortableBossQueue(record.arenaBossQueue)
            || !ValidPortableTraining(record.training) || !ValidPortableDisciple(record.disciple))
            throw new InvalidOperationException("Dữ liệu nhân vật bị hỏng hoặc không tương thích.");
        return record;
    }

    static bool ValidPortableTraining(string training)
    {
        var fields = training.Split(':');
        for (int i = 0; i < 4; i++) if (!int.TryParse(fields[i], out _)) return false;
        for (int i = 4; i < fields.Length; i++)
            if (!long.TryParse(fields[i], out long value) || value < 0) return false;
        return true;
    }

    static bool ValidPortableDisciple(string disciple)
    {
        if (string.IsNullOrEmpty(disciple)) return true;
        var parts = disciple.Split('|');
        var fields = parts[0].Split(':');
        if (parts.Length > 2 || (fields.Length != 3 && fields.Length != 4)) return false;
        if (!long.TryParse(fields[0], out long power) || power < 0 ||
            !long.TryParse(fields[1], out long potential) || potential < 0 ||
            !sbyte.TryParse(fields[2], out _)) return false;
        if (fields.Length == 4 && (!short.TryParse(fields[3], out short item) ||
            !Game1.OfflineEconomy.IsPorata(item))) return false;
        if (parts.Length == 1) return true;
        var stats = parts[1].Split(':');
        return stats.Length == 5 && Array.TrueForAll(stats, x => long.TryParse(x, out long stat) && stat >= 0);
    }""")
s=once(s,'    static void ApplyPortable(string slot, Record r)','    static void ApplyPortable(string slot, Record r, bool ready)')
s=once(s,'        PlayerPrefs.SetInt(Prefix+"ready-"+slot, 1);\n        PlayerPrefs.Save();','        if (ready) PlayerPrefs.SetInt(Prefix+"ready-"+slot, 1);\n        else PlayerPrefs.DeleteKey(Prefix+"ready-"+slot);')
a=s.index('    static bool ApplyPendingPortable'); b=s.index('    internal static bool Prepare',a)
s=s[:a]+'''    static void BestEffortRemove(string path)
    {
        try { File.Delete(path); }
        catch (Exception e) { Debug.LogWarning("NRO import cleanup: " + e.Message); }
    }

    static void Unstage() { staged = null; stagedSlot = null; }

    static void RestoreJournal(ImportJournal journal)
    {
        ApplyPortable(journal.previous.slot, journal.previous, journal.previousReady);
        SetPortableOptional(AppliedKey, journal.previousApplied);
        PlayerPrefs.Save();
    }

    static void RecoverJournal()
    {
        if (!File.Exists(JournalPath)) return;
        var journal = JsonUtility.FromJson<ImportJournal>(File.ReadAllText(JournalPath));
        if (journal?.previous == null || journal.previous.slot != "Game1" ||
            string.IsNullOrEmpty(journal.importId))
            throw new IOException("Không xác minh được bản sao khôi phục trước khi nhập.");
        if (PlayerPrefs.GetString(AppliedKey) != journal.importId) RestoreJournal(journal);
        // Never run a second commit after an interrupted or completed commit.
        // Keep a file intentionally queued later, even if an old journal could not be cleaned up.
        if (File.Exists(PendingPath))
        {
            try
            {
                var pending = ReadPortable(PendingPath, "Game1");
                if (ImportId(pending) == journal.importId)
                {
                    BestEffortRemove(PendingPath);
                    if (File.Exists(PendingPath)) return;
                }
            }
            catch (Exception e) { Debug.LogWarning("NRO pending file retained after recovery: " + e.Message); }
        }
        BestEffortRemove(JournalPath);
    }

    static bool ApplyPendingPortable(string slot)
    {
        if (slot != "Game1" || queuedThisLaunch) return true;
        try { RecoverJournal(); }
        catch (Exception e)
        {
            Debug.LogError("NRO import journal recovery failed: " + e);
            return false;
        }
        if (File.Exists(JournalPath) || !File.Exists(PendingPath)) return true;
        try
        {
            var imported = ReadPortable(PendingPath, slot);
            imported.importId = ImportId(imported);
            if (PlayerPrefs.GetString(AppliedKey) == imported.importId)
            {
                BestEffortRemove(PendingPath);
                return true;
            }
            staged = imported;
            stagedSlot = slot;
            return true;
        }
        catch (Exception e)
        {
            queuedThisLaunch = true;
            Debug.LogError("NRO import could not stage; using existing profile: " + e);
            return true;
        }
    }

    internal static void CompletePortableBoot()
    {
        if (staged == null) return;
        Record imported = staged;
        string slot = stagedSlot;
        if (!Valid(imported)) throw new InvalidOperationException("Save nhập không qua kiểm tra trong game.");
        var journal = new ImportJournal
        {
            previous = Read(slot, Prefix), importId = imported.importId,
            previousReady = PlayerPrefs.HasKey(Prefix+"ready-"+slot),
            previousApplied = PlayerPrefs.GetString(AppliedKey)
        };
        if (HasProgress(slot, Prefix)) WritePortable("before-import", journal.previous);
        WritePortable("imported", imported);
        WriteVerified(JournalPath, JsonUtility.ToJson(journal));
        try
        {
            ApplyPortable(slot, imported, true);
            PlayerPrefs.SetString(AppliedKey, imported.importId);
            PlayerPrefs.Save();
        }
        catch
        {
            // If this throws, keep the durable recovery journal for next boot.
            RestoreJournal(journal);
            throw;
        }
        Unstage();
        BestEffortRemove(PendingPath);
        BestEffortRemove(JournalPath);
    }

    internal static bool AbortPortableBoot()
    {
        if (staged == null) return false;
        Unstage();
        // A restart can still recover the old profile using a journal if a commit began.
        queuedThisLaunch = true;
        BestEffortRemove(PendingPath);
        return true;
    }

'''+s[b:]
s=once(s,'        if (!ApplyPendingPortable(slot)) return false;','        if (!ApplyPendingPortable(slot)) return false;\n        if (staged != null) return true;')
s=once(s,'''        if (PlayerPrefs.HasKey(marker) || HasProgress(slot,Prefix))
            return Valid(Read(slot,Prefix));''','''        if (PlayerPrefs.HasKey(marker)) return Valid(Read(slot,Prefix));
        bool partial = HasProgress(slot, Prefix);
        if (partial && Valid(Read(slot, Prefix))) return true;
        if (partial && !Valid(Read(slot, ""))) return false;''')
s=once(s,'        var json = JsonUtility.ToJson(r);\n        WriteVerified','        if (partial) WritePortable("before-migration", Read(slot, Prefix));\n        var json = JsonUtility.ToJson(r);\n        WriteVerified')
s=once(s,'        PlayerPrefs.SetString(Prefix+"offline-campaign-"+slot,r.campaign);','        PlayerPrefs.SetString(Prefix+"offline-campaign-"+slot,r.campaign);\n        SetPortableOptional(Prefix+"dungeon-daily-"+slot,r.dungeonDaily);')
s=once(s,'        if (Time.realtimeSinceStartup < next) return;','        if (staged != null || Time.realtimeSinceStartup < next) return;')
p.write_text(s)
game=root/'Assembly-CSharp/Game1'
for file,key in [('LocalTraining','SaveKey|CounterKey|MobMultiplierKey'),('OfflineEconomy','saveKey'),('OfflineCampaign','saveKey'),
                 ('LocalDisciple','SaveKey'),('OfflineDungeons','DayKey'),('LocalWorldActors',r'NroSaveCopy\.BossQueueKey\(')]:
 p=game/(file+'.cs'); s=p.read_text()
 s,n=re.subn(r'PlayerPrefs\.(GetString|SetString|GetInt|SetInt)\((?='+key+r')',lambda m:'NroSaveCopy.'+m[1][0:3]+'Game'+m[1][3:]+'(',s)
 if not n: raise ValueError('missing profile callsites '+file)
 validators={
  'OfflineEconomy': ('Wallet','ValidPortableWallet','gems','part.gems >= 0',False),
  'OfflineCampaign': ('Progress','ValidPortableCampaign','quest','part.quest >= 0',False),
  'OfflineDungeons': ('DayState','ValidPortableDay','day','part.day > 0',True),
  'LocalWorldActors': ('BossQueueState','ValidPortableBossQueue','cursor',
      'part.cursor >= 0 && part.hp >= -1 && part.hp != 0 && part.coolUntil >= 0',True)
 }
 if file in validators:
  type,name,field,check,optional=validators[file]
  pattern=r'(^[ \t]*\[Serializable\](?:[ \t]*\n[ \t]*|[ \t]+)private sealed class '+type+r')'
  present='true' if optional else 'false'
  method=f'''        internal static bool {name}(string json)
        {{
            if (string.IsNullOrEmpty(json)) return {present};
            var part = new {type} {{ {field} = int.MinValue }};
            UnityEngine.JsonUtility.FromJsonOverwrite(json, part);
            return {check};
        }}

'''
  s,n=re.subn(pattern,lambda m:method+m[0],s,flags=re.M)
  if n!=1: raise ValueError('missing typed validator anchor '+file)
 if file=='LocalTraining':
  s=once(s,'''                player.cMP = player.cMPFull;
                Save();
            }
            catch (Exception error)
            {
                playing = false;''','''                player.cMP = player.cMPFull;
                Save();
                NroSaveCopy.CompletePortableBoot();
            }
            catch (Exception error)
            {
                bool rejectedImport = NroSaveCopy.AbortPortableBoot();
                playing = false;''')
  s=once(s,'GameCanvas.startOKDlg("Không mở được thế giới offline.");','GameCanvas.startOKDlg(rejectedImport ? "Không nhập được bản lưu. Bản lưu trước có thể phục hồi." : "Không mở được thế giới offline.");')
 p.write_text(s)
PY_NRO_AUDIT_SAVE

# Follow-up: shared potential quotes and overflow-safe stat math.
python3 - "." <<'PY_NRO_AUDIT_STATS'
from pathlib import Path
import sys
base=Path(sys.argv[1] if len(sys.argv)>1 else '.')/'Assets/Scripts'
g=base/'Assembly-CSharp/Game1'

def edit(path, f):
 p=base/path if isinstance(path,str) else path
 b=p.read_bytes()
 bom=b.startswith(b'\xef\xbb\xbf')
 crlf=b.count(b'\r\n')>b.count(b'\n')/2
 s=b.decode('utf-8-sig').replace('\r\n','\n')
 out=f(s)
 if out==s:raise ValueError('No changes made in '+str(p))
 p.write_bytes((b'\xef\xbb\xbf' if bom else b'')+out.replace('\n','\r\n' if crlf else '\n').encode('utf-8'))
def once(s,a,b):
 if s.count(a)!=1:raise ValueError(f'Wanted one source anchor, got {s.count(a)}: {a[:100]}')
 return s.replace(a,b,1)
def many(s,a,b,n):
 if s.count(a)!=n:raise ValueError(f'Wanted {n} source anchors, got {s.count(a)}: {a[:100]}')
 return s.replace(a,b)
def before(s,first,last,body):
 a=s.index(first)
 b=s.index(last,a+len(first))
 return s[:a]+body+s[b:]

edit('NroSafeStats.cs',lambda s:once(s,'''    internal static int Multiply(int a, long b) => (int)Math.Min(int.MaxValue, Multiply((long)a, b));''','''    internal static int Multiply(int a, long b) => (int)Math.Min(int.MaxValue, Multiply((long)a, b));

    // Restore only the available headroom; current + gain can otherwise wrap before a cap.
    internal static long Restore(long current, long maximum, long gain)
    {
        if (maximum <= 0) return 0;
        current = Math.Max(0L, Math.Min(maximum, current));
        return current + Math.Min(maximum - current, Math.Max(0L, gain));
    }

    internal static long PercentOf(long current, int percent)
    {
        if (current <= 0 || percent <= 0) return 0;
        return Clamp((decimal)current * percent / 100m);
    }

    internal static int Portion(long current, long maximum, int width)
    {
        if (current <= 0 || maximum <= 0 || width <= 0) return 0;
        if (current >= maximum) return width;
        return current <= long.MaxValue / width
            ? (int)(current * width / maximum) : (int)((decimal)current * width / maximum);
    }

    internal static bool TryPotentialQuote(long basis, long ceiling, int stat, int count,
        long[] criticalPrices, out long price, out long gain)
    {
        price = gain = 0;
        if (count < 1 || count > short.MaxValue || stat < 0 || stat > 4 || basis < 0 || basis > ceiling)
            return false;
        long units = stat < 2 ? count * 20L : count;
        if (units > ceiling - basis) return false;
        decimal n = count;
        decimal cost;
        switch (stat)
        {
            case 0:
            case 1: cost = n * (basis + 1000m + 10m * (n - 1m)); break;
            case 2: cost = n * (2m * basis + n - 1m) * 50m; break;
            case 3: cost = n * (2m * (basis + 5m) + n - 1m) * 50000m; break;
            case 4:
                if (count != 1 || criticalPrices == null || basis >= criticalPrices.Length) return false;
                cost = criticalPrices[(int)basis];
                break;
            default: return false;
        }
        if (cost < 1m || cost > long.MaxValue) return false;
        price = (long)cost;
        gain = units;
        return true;
    }'''))

def training(s):
 s=once(s,'''                player.cHP = global::System.Math.Min(player.cHPFull, player.cHP + global::System.Math.Max(1L, player.cHPFull / 50));
                player.cMP = global::System.Math.Min(player.cMPFull, player.cMP + global::System.Math.Max(1L, player.cMPFull / 12));''','''                player.cHP = NroSafeStats.Restore(player.cHP, player.cHPFull, global::System.Math.Max(1L, player.cHPFull / 50));
                player.cMP = NroSafeStats.Restore(player.cMP, player.cMPFull, global::System.Math.Max(1L, player.cMPFull / 12));''')
 s=once(s,'''        internal static void IncreasePotential(bool forPet, int stat, int count)''','''        internal static bool TryPotentialQuote(Char unit, bool forPet, int stat, int count, out long price, out long gain)
        {
            price = gain = 0;
            if (unit == null) return false;
            long basis;
            switch (stat)
            {
                case 0: basis = unit.cHPGoc; break;
                case 1: basis = unit.cMPGoc; break;
                case 2: basis = unit.cDamGoc; break;
                case 3: basis = unit.cDefGoc; break;
                case 4: basis = unit.cCriticalGoc; break;
                default: return false;
            }
            // Keep the existing main critical cap and disciple save-loader cap.
            long ceiling = stat == 4 ? (forPet ? Panel.t_tiemnang.Length : 10)
                : forPet ? LocalDisciple.MaxBaseStat : long.MaxValue;
            return NroSafeStats.TryPotentialQuote(basis, ceiling, stat, count, Panel.t_tiemnang, out price, out gain);
        }

        internal static void IncreasePotential(bool forPet, int stat, int count)''')
 s=before(s,'''            long gain = stat <= 1 ? count * 20L : count;''','''            if (price <= 0 || player.cTiemNang < price)''','''            if (!TryPotentialQuote(player, false, stat, count, out long price, out long gain))
            {
                GameScr.info1.addInfo("Không thể nâng thêm chỉ số này.", 0);
                return;
            }
''')
 s=once(s,'            if (price <= 0 || player.cTiemNang < price)','            if (player.cTiemNang < price)')
 s=once(s,'skill.manaUse * player.cMPFull / 100','NroSafeStats.PercentOf(player.cMPFull, skill.manaUse)')
 s=once(s,'? player.cMPFull * skill.manaUse / 100 : skill.manaUse;','? NroSafeStats.PercentOf(player.cMPFull, skill.manaUse) : skill.manaUse;')
 s=once(s,'long mana = player.cMPFull * skill.manaUse / 100;','long mana = NroSafeStats.PercentOf(player.cMPFull, skill.manaUse);')
 return s
edit(g/'LocalTraining.cs',training)

def disciple(s):
 s=once(s,'''        private static long ReadStat(string field, long minimum)
        {
            return long.TryParse(field, out long value) && value >= minimum && value <= 1000000000000L ? value : minimum;
        }''','''        internal const long MaxBaseStat = 1000000000000L;

        private static long ReadStat(string field, long minimum)
        {
            return long.TryParse(field, out long value) && value >= minimum && value <= MaxBaseStat ? value : minimum;
        }''')
 s=before(s,'''        internal static long Cost(Char unit, int stat, int count)''','''        internal void Upgrade(int stat, int count)''','''        internal static long Cost(Char unit, int stat, int count) =>
            LocalTraining.TryPotentialQuote(unit, true, stat, count, out long price, out _) ? price : -1L;

''')
 s=once(s,'''            long price = Cost(pet, stat, count);
            if (price <= 0) { OfflineEconomy.Message("Không thể nâng thêm."); return; }''','''            if (!LocalTraining.TryPotentialQuote(pet, true, stat, count, out long price, out long gain))
            { OfflineEconomy.Message("Không thể nâng thêm."); return; }''')
 for key,old in [('cHPGoc','20L * count'),('cMPGoc','20L * count'),('cDamGoc','count'),('cDefGoc','count')]:
  s=once(s,'pet.'+key+' += '+old+';', 'pet.'+key+' += gain;')
 s=once(s,'''            if (pet.cHP > 0) pet.cHP += pet.cHPFull - hp;
            pet.cMP += pet.cMPFull - ki;''','''            if (pet.cHP > 0) pet.cHP = NroSafeStats.Restore(pet.cHP, pet.cHPFull, global::System.Math.Max(0L, pet.cHPFull - hp));
            pet.cMP = NroSafeStats.Restore(pet.cMP, pet.cMPFull, global::System.Math.Max(0L, pet.cMPFull - ki));''')
 return once(s,'pet.cMPFull * skill.manaUse / 100','NroSafeStats.PercentOf(pet.cMPFull, skill.manaUse)')
edit(g/'LocalDisciple.cs',disciple)
edit(g/'LocalTeleportSword.cs',lambda s:once(s,'player.cMPFull * skill.manaUse / 100','NroSafeStats.PercentOf(player.cMPFull, skill.manaUse)'))

def panel(s):
 start='''        private void DoFirePetSkill()
        {
            if (LocalTraining.HasDisciple && type == 21)
            {'''
 rest='''            if (selected < 0 || (selected != 0 && selected != 1 && selected != 2 && selected != 3 && selected != 4))'''
 s=before(s,start,rest,'''        private static readonly int[] MainPotentialSteps = { 1, 10, 100 };
        private static readonly int[] PetPotentialSteps = { 1, 10, 100, 1000 };
        private static readonly string[] PotentialStatNames = { "HP", "KI", "Sức đánh", "Giáp", "Chí mạng" };

        private static string OfflinePotentialLabel(Char unit, bool forPet, int stat) =>
            LocalTraining.TryPotentialQuote(unit, forPet, stat, 1, out long price, out long gain)
                ? NinjaUtil.getMoneys(price) + " TN: +" + gain + (stat == 4 ? "%" : "")
                : "Đã đạt giới hạn.";

        private void ShowOfflinePotential(Char unit, bool forPet, int stat)
        {
            if (stat < 0 || stat > 4) return;
            if (LocalTraining.DiscipleFused) { OfflineEconomy.Message("Hãy tách hợp thể trước."); return; }
            var choices = new MyVector();
            foreach (int amount in forPet ? PetPotentialSteps : MainPotentialSteps)
            {
                if (!LocalTraining.TryPotentialQuote(unit, forPet, stat, amount, out long shownPrice, out long gain)) continue;
                string title = "+" + gain + (stat == 4 ? "% " : " ") + PotentialStatNames[stat] +
                    "\\n-" + NinjaUtil.getMoneys(shownPrice);
                choices.addElement(new Command(title, () =>
                {
                    Char current = forPet ? Char.myPetz() : Char.myCharz();
                    if (current != unit ||
                        !LocalTraining.TryPotentialQuote(current, forPet, stat, amount, out long currentPrice, out _) ||
                        currentPrice != shownPrice)
                    {
                        OfflineEconomy.Message("Giá nâng đã đổi. Mở lại bảng để xem giá mới.");
                        return;
                    }
                    Service.gI().upPotential(forPet, stat, amount);
                }));
            }
            if (choices.size() == 0) { OfflineEconomy.Message("Đã đạt giới hạn."); return; }
            // Preserve the existing custom/automatic stat-upgrade entry, whose debit uses the same quote.
            if (!forPet) choices.addElement(new Command(ModFunc.strInCrease, ModFunc.GI(), 100, stat + "-" + false));
            GameCanvas.menu.startAt(choices, 0);
        }

        private void DoFirePetSkill()
        {
            if (LocalTraining.HasDisciple && type == 21)
            {
                ShowOfflinePotential(Char.myPetz(), true, selected);
                return;
            }
''')
 sub='''        private void doFireSkill()
        {'''
 a=s.index(sub);b=s.index('''            if (selected != 0 && selected != 1 && selected != 2 && selected != 3 && selected != 4 && selected != 5)''',a)
 s=s[:b]+'''            if (LocalTraining.IsPlaying && selected <= 4)
            {
                ShowOfflinePotential(Char.myCharz(), false, selected);
                return;
            }
'''+s[b:]
 legacy=[
  ('NinjaUtil.getMoneys(Char.myCharz().cHPGoc + 1000) + " " + mResources.potential + ": " + mResources.increase + " " + Char.myCharz().hpFrom1000TiemNang',0),
  ('NinjaUtil.getMoneys(Char.myCharz().cMPGoc + 1000) + " " + mResources.potential + ": " + mResources.increase + " " + Char.myCharz().mpFrom1000TiemNang',1),
  ('NinjaUtil.getMoneys(Char.myCharz().cDamGoc * 100) + " " + mResources.potential + ": " + mResources.increase + " " + Char.myCharz().damFrom1000TiemNang',2),
  ('NinjaUtil.getMoneys(500000 + Char.myCharz().cDefGoc * 100000) + " " + mResources.potential + ": " + mResources.increase + " " + Char.myCharz().defFrom1000TiemNang',3),
  ('Res.formatNumber2(number) + " " + mResources.potential + ": " + mResources.increase + " " + Char.myCharz().criticalFrom1000Tiemnang',4),
 ]
 for k,i in legacy:
  s=once(s,'mFont.tahoma_7_green2.drawString(g, '+k+', num2 + 5, num3 + 15, 0);',
             'mFont.tahoma_7_green2.drawString(g, LocalTraining.IsPlaying ? OfflinePotentialLabel(Char.myCharz(), false, '+str(i)+') : '+k+', num2 + 5, num3 + 15, 0);')
 return s
edit(g/'Panel.cs',panel)

def bars(s):
 replacements={
  '(int)(c.cHP * hpBarW / c.cHPFull)':'NroSafeStats.Portion(c.cHP, c.cHPFull, (int)hpBarW)',
  '(int)(dHP * hpBarW / c.cHPFull)':'NroSafeStats.Portion(dHP, c.cHPFull, (int)hpBarW)',
  '(int)(c.dHP * hpBarW / c.cHPFull)':'NroSafeStats.Portion(c.dHP, c.cHPFull, (int)hpBarW)',
  '(int)(c.cMP * mpBarW / c.cMPFull)':'NroSafeStats.Portion(c.cMP, c.cMPFull, mpBarW)',
  '(int)(dMP * mpBarW / c.cMPFull)':'NroSafeStats.Portion(dMP, c.cMPFull, mpBarW)',
  'long num = dHP * hpBarW / c.cHPFull;':'long num = NroSafeStats.Portion(dHP, c.cHPFull, (int)hpBarW);',
  'long num2 = dMP * mpBarW / c.cMPFull;':'long num2 = NroSafeStats.Portion(dMP, c.cMPFull, mpBarW);',
  'long num3 = c.cHP * hpBarW / c.cHPFull;':'long num3 = NroSafeStats.Portion(c.cHP, c.cHPFull, (int)hpBarW);',
  '(int)c.cMP * mpBarW':'NroSafeStats.Portion(c.cMP, c.cMPFull, mpBarW)',
  '(int)dMP * mpBarW':'NroSafeStats.Portion(dMP, c.cMPFull, mpBarW)',
  '(int)(c.cHP * width / c.cHPFull)':'NroSafeStats.Portion(c.cHP, c.cHPFull, width)',
  '(int)(c.cMP * width / c.cMPFull)':'NroSafeStats.Portion(c.cMP, c.cMPFull, width)',
 }
 for a,b in replacements.items():
  count=s.count(a)
  if count<1 or count>3:raise ValueError(f'Unexpected bar anchor count {count}: {a}')
  s=s.replace(a,b)
 return s
edit(g/'GameScr.cs',bars)
def hp_bar(s):
 s=once(s,'long num = cHP * 100 / cHPFull / 10 - 1;', 'long num = NroSafeStats.Portion(cHP, cHPFull, 100) / 10 - 1;')
 s=once(s,'len = (int)(cHP * 100 / cHPFull * w_hp_bar) / 100;', 'len = NroSafeStats.Portion(cHP, cHPFull, w_hp_bar);')
 return once(s,'num = (int)(cHP * 100 / cHPFull);','num = NroSafeStats.Portion(cHP, cHPFull, 100);')
edit(g/'Char.cs',hp_bar)
PY_NRO_AUDIT_STATS


# Offline save, iOS device settings, and resource lifetime.
python3 - <<'PY_PERFORMANCE'
from pathlib import Path

scripts = Path("Assets/Scripts")
game = scripts / "Assembly-CSharp/Game1"

def edit(path, transform):
    source = path.read_text(encoding="utf-8-sig")
    updated = transform(source)
    if updated == source:
        raise SystemExit("No performance changes: " + str(path))
    path.write_text(updated, encoding="utf-8")

def once(source, before, after):
    if source.count(before) != 1:
        raise SystemExit("Performance patch expected one anchor: " + repr(before[:140]))
    return source.replace(before, after, 1)

def training(src):
    src = once(src, """        internal static void ApplyLocalHit(Mob target, Skill skill, Char attacker,
            long? imperialHit = null, bool imperialCritical = false, bool teleportSwordHit = false)
        {""", """        private static readonly NroCombatSaveQueue combatSaves = new NroCombatSaveQueue();
        internal static bool CombatSavePending => combatSaves.Pending;

        internal static void ApplyLocalHit(Mob target, Skill skill, Char attacker,
            long? imperialHit = null, bool imperialCritical = false, bool teleportSwordHit = false)
        {
            combatSaves.BeginHit();
            try { ApplyLocalHitCore(target, skill, attacker, imperialHit, imperialCritical, teleportSwordHit); }
            finally { combatSaves.EndHit(); }
        }

        private static void ApplyLocalHitCore(Mob target, Skill skill, Char attacker,
            long? imperialHit, bool imperialCritical, bool teleportSwordHit)
        {""")
    src = once(src, """        internal static void Save()
        {
            if (!playing)""", """        internal static void FlushPendingCombatSave()
        {
            double now = Time.realtimeSinceStartupAsDouble;
            if (!combatSaves.Due(now)) return;
            try { Save(); }
            catch (Exception error) { combatSaves.Retry(now); Debug.LogException(error); }
        }

        // Menu save/export and lifecycle share one path. Save() already flushes the prefs in-game.
        internal static void FlushForTransferOrLifecycle()
        {
            if (playing && currentMap != null) Save();
            else PlayerPrefs.Save();
        }

        internal static void SyncTrainingClockForOverlay() => economy?.CountTraining();
        internal static void CancelDodgeInputForOverlay() => dodge.CancelInputCapture();

        internal static void Save()
        {
            if (combatSaves.InHit)
            {
                combatSaves.Request(Time.realtimeSinceStartupAsDouble);
                return;
            }
            if (!playing)""")
    src = once(src, '            NroSaveCopy.ExportCurrent("Game1");', '''            combatSaves.Saved();
            NroSaveCopy.ExportCurrent("Game1");''')
    src = once(src, "            if (!TrainingActive || currentMap == null || lastTrainMap != TileMap.mapID ||",
        "            if (NroPortableSaveMenu.BlocksGameplay || !TrainingActive || currentMap == null || lastTrainMap != TileMap.mapID ||")
    src = once(src, """        private static void TrainTick(float now)
        {
            if (actors.Practicing""", """        private static void TrainTick(float now)
        {
            if (NroPortableSaveMenu.BlocksGameplay) return;
            if (actors.Practicing""")
    src = once(src, """        internal static bool ReadDodgeInput()
        {
            return playing &&""", """        internal static bool ReadDodgeInput()
        {
            return !NroPortableSaveMenu.BlocksGameplay && playing &&""")
    return src
edit(game / "LocalTraining.cs", training)

# The last hit is checkpointed at the end of a cinematic even if it lasted < .5s.
# Normal damage, including every target in the same AOE, is coalesced by LateUpdate.
def imperial(src):
    return once(src, '''            if (age >= ImperialSwordVisual.End) imperial = null;''',
        '''            if (age >= ImperialSwordVisual.End)
            {
                imperial = null;
                if (CombatSavePending) Save();
            }''')
edit(game / "LocalImperialSword.cs", imperial)

def economy(src):
    return once(src, "if (Training && lastTrainingClock>0)",
        "if (Training && lastTrainingClock>0 && !NroPortableSaveMenu.BlocksGameplay)")
edit(game / "OfflineEconomy.cs", economy)

def dodge(src):
    src = once(src, "        private bool captured;",
        "        private bool captured;\n        internal void CancelInputCapture() => captured = false;")
    return once(src, "if (tap.phase != UnityEngine.TouchPhase.Began) continue;",
        "if (tap.phase != UnityEngine.TouchPhase.Began || NroPortableSaveMenu.OwnsPointer(tap.position)) continue;")
edit(game / "OfflineDodge.cs", dodge)

def main(src):
    src = once(src, "private Vector2 lastMousePos;", """private int pointerSampleFrame = -1;
        private bool blockPointerUntilLift;
        private int lifecycleSavedUpdate = -1;
        private bool quitting;

        internal void CancelInputForSaveOverlay()
        {
            blockPointerUntilLift = true;
            GameCanvas.clearAllPointerEvent();
            GameCanvas.isPointerMove = false;
            GameCanvas.clearKeyHold();
            GameCanvas.clearKeyPressed();
            mScreen.keyTouch = -1;
            mScreen.keyMouse = -1;
            GameScr.gI().keyTouchSkill = -1;
            LocalTraining.CancelDodgeInputForOverlay();
        }

        private void LateUpdate()
        {
            if (main == this) LocalTraining.FlushPendingCombatSave();
        }

        private void SaveOnLifecycle()
        {
            // A quit directly after a pause normally has no intervening world tick.
            if (lifecycleSavedUpdate == updateCount && !LocalTraining.CombatSavePending) return;
            try
            {
                LocalTraining.FlushForTransferOrLifecycle();
                lifecycleSavedUpdate = updateCount;
            }
            catch (Exception error) { Debug.LogException(error); }
        }""")
    start = src.index("        internal void checkInput()")
    buttons = src.index("\t\t\tif (Input.anyKeyDown", start)
    end = src.index("\n\t\tprivate void OnApplicationQuit()", buttons)
    key_source = src[buttons:src.index("\t\t\tif (isPC)", buttons)]
    src = src[:start] + """        internal void checkInput()
        {
            if (Management.tab != TabType.Tab1 || GameMidlet.gameCanvas == null) return;
            bool overlay = NroPortableSaveMenu.BlocksGameplay;
            if (pointerSampleFrame != Time.frameCount)
            {
                pointerSampleFrame = Time.frameCount;
                if (overlay || (Input.GetMouseButtonDown(0) && NroPortableSaveMenu.OwnsPointer(Input.mousePosition)))
                    CancelInputForSaveOverlay();
                if (blockPointerUntilLift)
                {
                    // Discard the matching release instead of forwarding it as a new game tap.
                    if (!overlay && !Input.GetMouseButton(0) && !Input.GetMouseButtonUp(0)
                        && Input.touchCount == 0)
                        blockPointerUntilLift = false;
                }
                else
                {
                    LocalTraining.ExtraDodgeTouch();
                    PollGameplayPointer();
                }
            }
            if (overlay) return;
""" + key_source + """        }

        private void PollGameplayPointer()
        {
            var position = Input.mousePosition;
            int x = (int)(position.x / mGraphics.zoomLevel);
            int y = (int)((Screen.height - position.y) / mGraphics.zoomLevel) + mGraphics.addYWhenOpenKeyBoard;
            if (Input.GetMouseButtonDown(0)) GameMidlet.gameCanvas.pointerPressed(x, y);
            if (Input.GetMouseButton(0)) GameMidlet.gameCanvas.pointerDragged(x, y);
            if (Input.GetMouseButtonUp(0)) GameMidlet.gameCanvas.pointerReleased(x, y);
            if (isPC)
            {
                GameMidlet.gameCanvas.scrollMouse((int)(Input.GetAxis("Mouse ScrollWheel") * 10f));
                GameMidlet.gameCanvas.pointerMouse(x, (Screen.height - (int)position.y) / mGraphics.zoomLevel);
            }
        }
""" + src[end:]
    src = once(src, """private void OnApplicationQuit()
		{
			LocalTraining.Save();
			GameCanvas.bRun""", """private void OnApplicationQuit()
		{
            if (quitting || (main != null && main != this)) return;
            quitting = true;
            SaveOnLifecycle();
			GameCanvas.bRun""")
    src = once(src, """private void OnApplicationPause(bool paused)
		{
			if (paused)
			{
				LocalTraining.Save();
			}""", """private void OnApplicationPause(bool paused)
		{
            if (main != null && main != this) return;
            if (paused)
            {
                if (GameMidlet.gameCanvas != null) CancelInputForSaveOverlay();
                SaveOnLifecycle();
            }
            else lifecycleSavedUpdate = -1;""")
    return src
edit(game / "Main.cs", main)

def mod(src):
    src = once(src, "private static int isfpscao;", "private static int isfpscao = 60;")
    src = once(src, "\t\t\tisfpscao = 60;", "\t\t\tisfpscao = Mathf.Clamp(PlayerPrefs.GetInt(FpsHighKey, 60), 60, 1000);")
    src = once(src, "isHighFps = true;", "isHighFps = PlayerPrefs.GetInt(FpsKey, 60) != 30;")
    src = once(src, """			ChangeFPSTarget();
			if (autoWakeUp)""", """			ApplyFpsTarget();
			if (autoWakeUp)""")
    src = once(src, """				isfpscao = result;
				Application.targetFrameRate = result;""", """				SetFpsLimit(result);""")
    start = src.index("\t\tpublic void ChangeFPSTarget()")
    end = src.index("\n\t\tpublic static void changeStatusEffectInven()", start)
    return src[:start] + """        private const string FpsKey = "nro-ios-fps-choice";
        private const string FpsHighKey = "nro-high-fps-limit";

        private void ApplyFpsTarget()
        {
            Application.targetFrameRate = isHighFps ? isfpscao : 30;
        }

        internal void SetFpsLimit(int fps)
        {
            isHighFps = fps >= 60;
            if (isHighFps) isfpscao = Mathf.Clamp(fps, 60, 1000);
            ChangeFPSTarget();
        }

        public void ChangeFPSTarget()
        {
            ApplyFpsTarget();
            PlayerPrefs.SetInt(FpsKey, isHighFps ? isfpscao : 30);
            PlayerPrefs.SetInt(FpsHighKey, isfpscao);
            PlayerPrefs.Save();
        }
""" + src[end:]
edit(game / "ModFunc.cs", mod)

def menu(src):
    src = once(src, '    private const string FpsKey = "nro-ios-fps-choice";',
        '''    private static NroPortableSaveMenu instance;
    internal static bool BlocksGameplay => instance != null && (instance.opened || instance.picking);

    private static float MenuScale(Rect safe) => Mathf.Clamp(safe.height / 430f, 0.8f, 3f);
    private static Rect ToggleRect(float width) => new Rect(width - 94, 5, 88, 35);

    internal static bool OwnsPointer(Vector2 screenPoint)
    {
        if (instance == null) return false;
        if (BlocksGameplay) return true;
        Rect safe = Screen.safeArea;
        float scale = MenuScale(safe);
        var local = new Vector2((screenPoint.x - safe.xMin) / scale, (safe.yMax - screenPoint.y) / scale);
        return ToggleRect(safe.width / scale).Contains(local);
    }

    private void SetOpen(bool value)
    {
        if (opened == value || picking) return;
        // Settle the time up to opening, then resume the clock without billing menu time.
        Game1.LocalTraining.SyncTrainingClockForOverlay();
        opened = value;
        if (!opened) confirmImport = false;
        if (Game1.Main.main != null) Game1.Main.main.CancelInputForSaveOverlay();
    }''')
    start = src.index("    private void Awake()")
    end = src.index("    private void SaveFile(bool export)", start)
    # Keep the transaction phase's SaveFile and StartImport implementations untouched.
    src = src[:start] + '''    private void Awake() => instance = this;

    private void SetFps(int fps)
    {
        Game1.ModFunc.GI().SetFpsLimit(fps);
        status = "Đã chọn " + fps + " FPS.";
    }

    private static void Flush() => Game1.LocalTraining.FlushForTransferOrLifecycle();

''' + src[end:]
    src = once(src, "float scale = Mathf.Clamp(safe.height / 430f, 0.8f, 3f);",
        "float scale = MenuScale(safe);")
    src = once(src, "        Matrix4x4 old = GUI.matrix;",
        """        Matrix4x4 old = GUI.matrix;
        int oldDepth = GUI.depth;
        bool oldEnabled = GUI.enabled;
        GUI.depth = -100;
        try
        {""")
    src = once(src, '        if (GUI.Button(new Rect(width - 94, 5, 88, 35), "SAVE / FPS")) opened = !opened;',
        '''        GUI.enabled = oldEnabled && !picking;
        if (GUI.Button(ToggleRect(width), "SAVE / FPS")) SetOpen(!opened);''')
    src = once(src, "            GUI.enabled = !picking;", "            GUI.enabled = oldEnabled && !picking;")
    src = once(src, """            GUI.enabled = true;
            GUILayout.Label(status);
            if (GUILayout.Button("Đóng")) opened = false;""",
        '''            GUILayout.Label(status);
            if (GUILayout.Button("Đóng")) SetOpen(false);''')
    return once(src, "        GUI.matrix = old;",
        """        }
        finally
        {
            GUI.enabled = oldEnabled;
            GUI.depth = oldDepth;
            GUI.matrix = old;
        }""")
edit(scripts / "NroPortableSaveMenu.cs", menu)

def resize(src):
    start = src.index("\t\tpublic static Texture2D Resize(Texture2D texture2D")
    end = src.index("\n\t\tpublic static void resizeImage", start)
    return src[:start] + """        public static Texture2D Resize(Texture2D source, int width, int height)
        {
            if (source == null) throw new ArgumentNullException(nameof(source));
            width = Mathf.Max(1, width);
            height = Mathf.Max(1, height);
            RenderTexture previous = RenderTexture.active;
            RenderTexture temporary = null;
            Texture2D result = null;
            try
            {
                temporary = RenderTexture.GetTemporary(width, height, 0);
                Graphics.Blit(source, temporary);
                RenderTexture.active = temporary;
                result = new Texture2D(width, height);
                result.ReadPixels(new Rect(0f, 0f, width, height), 0, 0);
                result.Apply();
                return result;
            }
            catch
            {
                if (result != null) UnityEngine.Object.Destroy(result);
                throw;
            }
            finally
            {
                RenderTexture.active = previous;
                if (temporary != null) RenderTexture.ReleaseTemporary(temporary);
            }
        }
""" + src[end:]
edit(game / "GameCanvas.cs", resize)

def resources(src):
    src = once(src, "// File offsets target iOS StreamingAssets. Only load the current scale's index.",
        "// File offsets target iOS StreamingAssets. At most one lazy index per bundled zoom.")
    src = once(src, '''    static Dictionary<string,Entry> entries;
    static int scale;''',
        '''    static readonly Dictionary<string,Entry>[] indexes = new Dictionary<string,Entry>[5];
    static string indexedRoot;''')
    src = once(src, '''        frames = 1;
        lock (Gate)''',
        '''        frames = 1;
        if (zoom < 1 || zoom >= indexes.Length || key == null) return null;
        lock (Gate)''')
    src = once(src, '''                if (entries == null || scale != zoom)
                {''',
        '''                if (!string.Equals(indexedRoot, root, StringComparison.Ordinal))
                {
                    Array.Clear(indexes, 0, indexes.Length);
                    indexedRoot = root;
                }
                var entries = indexes[zoom];
                if (entries == null)
                {''')
    src = once(src, '''                    entries = next;
                    scale = zoom;''',
        '''                    entries = indexes[zoom] = next;''')
    return src
edit(scripts / "NroResources.cs", resources)
PY_PERFORMANCE

cat > Assets/Scripts/NroCombatSaveQueue.cs <<'CS_PERFORMANCE'
// First kill starts a bounded window; more kills never push the deadline out.
internal sealed class NroCombatSaveQueue
{
    private const double WindowSeconds = .5;
    private int hitDepth;
    private double dueAt;

    internal bool InHit => hitDepth != 0;
    internal bool Pending { get; private set; }
    internal void BeginHit() => ++hitDepth;
    internal void EndHit() => --hitDepth;
    internal void Request(double now)
    {
        if (Pending) return;
        Pending = true;
        dueAt = now + WindowSeconds;
    }
    internal bool Due(double now) => Pending && !InHit && now >= dueAt;
    internal void Saved() => Pending = false;
    internal void Retry(double now) => dueAt = now + 2;
}
CS_PERFORMANCE

# Follow-up: retain an exact fresh profile and idempotent rollback after failed import writes.
python3 - "." <<'PY_NRO_AUDIT_RECOVERY'
from pathlib import Path
import sys
base=Path(sys.argv[1] if len(sys.argv)>1 else '.')/'Assets/Scripts'
def once(s,a,b):
 if s.count(a)!=1: raise ValueError(f'Portable recovery anchor count {s.count(a)}: {a[:110]}')
 return s.replace(a,b,1)
p=base/'NroSaveCopy.cs'
s=p.read_text()
s=once(s,'''    private static string AppliedKey => Prefix + "portable-applied-Game1";''','''    private static string AppliedKey => Prefix + "portable-applied-Game1";
    private static string RolledBackKey => Prefix + "portable-rolled-back-Game1";
    private static bool recoveryFailedThisLaunch;
    internal static bool PortableBootStaging => staged != null;''')
s=once(s,'''        public bool previousReady;''','''        public bool previousReady, previousCounterPresent, previousMultiplierPresent;''')
s=once(s,'''        ApplyPortable(journal.previous.slot, journal.previous, journal.previousReady);
        SetPortableOptional(AppliedKey, journal.previousApplied);
        PlayerPrefs.Save();''','''        ApplyPortable(journal.previous.slot, journal.previous, journal.previousReady);
        // Restoring an empty profile must not accidentally create the counter key,
        // since *presence* of this key marks a profile as having progress.
        string train = Prefix+"local-training-"+journal.previous.slot;
        if (!journal.previousCounterPresent) PlayerPrefs.DeleteKey(train+"-counter");
        if (!journal.previousMultiplierPresent) PlayerPrefs.DeleteKey(train+"-mob-multiplier");
        SetPortableOptional(AppliedKey, journal.previousApplied);
        // Like the applied marker, this is persisted with the rollback. A journal
        // left behind by a cleanup failure can no longer rewind later progress.
        PlayerPrefs.SetString(RolledBackKey, journal.importId);
        try { PlayerPrefs.Save(); }
        catch
        {
            // The in-memory store may have been restored even though the durable
            // write failed. Do not treat its in-memory marker as a successful save.
            recoveryFailedThisLaunch = true;
            throw;
        }''')
s=once(s,'''        if (PlayerPrefs.GetString(AppliedKey) != journal.importId) RestoreJournal(journal);''','''        if (PlayerPrefs.GetString(AppliedKey) != journal.importId &&
            PlayerPrefs.GetString(RolledBackKey) != journal.importId) RestoreJournal(journal);''')
s=once(s,'''        if (slot != "Game1" || queuedThisLaunch) return true;
        try { RecoverJournal(); }''','''        if (slot != "Game1") return true;
        if (recoveryFailedThisLaunch) return false;
        try { RecoverJournal(); }''')
s=once(s,'''        if (File.Exists(JournalPath) || !File.Exists(PendingPath)) return true;''','''        if (queuedThisLaunch || File.Exists(JournalPath) || !File.Exists(PendingPath)) return true;''')
s=once(s,'''            previousReady = PlayerPrefs.HasKey(Prefix+"ready-"+slot),
            previousApplied = PlayerPrefs.GetString(AppliedKey)''','''            previousReady = PlayerPrefs.HasKey(Prefix+"ready-"+slot),
            previousCounterPresent = PlayerPrefs.HasKey(Prefix+"local-training-"+slot+"-counter"),
            previousMultiplierPresent = PlayerPrefs.HasKey(Prefix+"local-training-"+slot+"-mob-multiplier"),
            previousApplied = PlayerPrefs.GetString(AppliedKey)''')
# Use fresh recovery logic on a corrupt/missing active v2 even when a prior ready marker exists.
# Require a real candidate, keep the partial profile before recovery, and never invent new progress.
s=once(s,'''        if (PlayerPrefs.HasKey(marker)) return Valid(Read(slot,Prefix));
        bool partial = HasProgress(slot, Prefix);
        if (partial && Valid(Read(slot, Prefix))) return true;
        if (partial && !Valid(Read(slot, ""))) return false;''','''        bool partial = PlayerPrefs.HasKey(marker) || HasProgress(slot, Prefix);
        var current = Read(slot, Prefix);
        if (partial && Valid(current)) return true;
        if (partial && !Valid(Read(slot, ""))) return false;''')
p.write_text(s)
# Startup serializes all profile fields into the overlay. Do not flush unrelated PlayerPrefs
# as a side effect until the imported world has successfully booted and commits.
p=base/'Assembly-CSharp/Game1/LocalTraining.cs'
s=p.read_text()
s=once(s,'''            dungeons?.SaveDay();
            PlayerPrefs.Save();
            combatSaves.Saved();''','''            dungeons?.SaveDay();
            if (!NroSaveCopy.PortableBootStaging) PlayerPrefs.Save();
            combatSaves.Saved();''')
p.write_text(s)

p=base/'NroSaveCopy.cs'
s=p.read_text()
s=once(s,'''            if (PlayerPrefs.GetString(AppliedKey) == imported.importId)
            {
                BestEffortRemove(PendingPath);''','''            if (PlayerPrefs.GetString(AppliedKey) == imported.importId ||
                PlayerPrefs.GetString(RolledBackKey) == imported.importId)
            {
                BestEffortRemove(PendingPath);''')
s=once(s,'''    internal static void QueuePortableImport(string slot)
    {
        var record = ReadPortable(PortableIncoming, slot);
        record.importId = Guid.NewGuid().ToString("N");
        Directory.CreateDirectory(TransferDir);
        if (File.Exists(PendingPath))
            throw new InvalidOperationException("Đã có file chờ nhập. Hủy file cũ trước.");
        string tmp = PendingPath + ".tmp";
        File.WriteAllText(tmp, JsonUtility.ToJson(record));
        File.Move(tmp, PendingPath);
        queuedThisLaunch = true;
        try { File.Delete(PortableIncoming); }
        catch (IOException e) { Debug.LogWarning("NRO incoming cleanup: " + e.Message); }
    }''','''    private static void QueuePortableRecord(Record record)
    {
        record.importId = Guid.NewGuid().ToString("N");
        Directory.CreateDirectory(TransferDir);
        if (File.Exists(PendingPath))
            throw new InvalidOperationException("Đã có file chờ nhập. Hủy file cũ trước.");
        string tmp = PendingPath + ".tmp";
        File.WriteAllText(tmp, JsonUtility.ToJson(record));
        File.Move(tmp, PendingPath);
        queuedThisLaunch = true;
    }

    internal static void QueuePortableImport(string slot)
    {
        QueuePortableRecord(ReadPortable(PortableIncoming, slot));
        try { File.Delete(PortableIncoming); }
        catch (IOException e) { Debug.LogWarning("NRO incoming cleanup: " + e.Message); }
    }

    internal static string QueueLocalPortableRecovery(string slot)
    {
        if (slot != "Game1") throw new InvalidOperationException("Không có bản dự phòng tương thích.");
        if (File.Exists(PendingPath))
            throw new InvalidOperationException("Đã có file chờ nhập. Hủy file cũ trước.");

        var paths = new System.Collections.Generic.List<string>();
        string backups = Path.Combine(Application.persistentDataPath, "NRO-Backups");
        if (Directory.Exists(backups)) paths.AddRange(Directory.GetFiles(backups, slot+"-*.json"));
        if (Directory.Exists(TransferDir))
        {
            paths.AddRange(Directory.GetFiles(TransferDir, "before-import-*.json"));
            paths.AddRange(Directory.GetFiles(TransferDir, "before-migration-*.json"));
            paths.AddRange(Directory.GetFiles(TransferDir, "NRO-"+slot+"-*.json"));
        }
        paths.Sort((a,b) => File.GetLastWriteTimeUtc(b).CompareTo(File.GetLastWriteTimeUtc(a)));
        foreach (string path in paths)
        {
            Record record;
            try { record = ReadPortable(path, slot); }
            catch (Exception error)
            {
                Debug.LogWarning("NRO local backup skipped: " + Path.GetFileName(path) + ": " + error.Message);
                continue;
            }
            QueuePortableRecord(record);
            return Path.GetFileName(path);
        }
        throw new InvalidOperationException("Không tìm thấy bản dự phòng còn đọc được.");
    }''')
p.write_text(s)
p=base/'NroPortableSaveMenu.cs'
s=p.read_text()
s=once(s,'''        if (!opened) confirmImport = false;''','''        if (!opened) confirmImport = confirmRecovery = false;''')
s=once(s,'''    private bool opened, confirmImport, picking;''','''    private bool opened, confirmImport, confirmRecovery, picking;''')
s=once(s,'''            if (GUILayout.Button("Nhập file nhân vật", GUILayout.Height(30))) confirmImport = true;''','''            if (GUILayout.Button("Nhập file nhân vật", GUILayout.Height(30)))
            { confirmImport = true; confirmRecovery = false; }''')
s=once(s,'''            if (NroSaveCopy.PortablePending && GUILayout.Button("Hủy file đang chờ nhập"))''','''            if (!NroSaveCopy.PortablePending && GUILayout.Button("Khôi phục bản dự phòng trong máy", GUILayout.Height(30)))
            { confirmRecovery = true; confirmImport = false; }
            if (confirmRecovery)
            {
                GUILayout.Label("Dùng bản dự phòng hợp lệ gần nhất. Tiến trình đang dùng sẽ được giữ dự phòng khi thay thế.");
                GUILayout.BeginHorizontal();
                if (GUILayout.Button("Xác nhận"))
                {
                    confirmRecovery = false;
                    try
                    {
                        Flush();
                        string name = NroSaveCopy.QueueLocalPortableRecovery(Slot);
                        status = "Đã chọn " + name + ". Tắt hẳn game rồi mở lại.";
                    }
                    catch (Exception e) { status = e.Message; }
                }
                if (GUILayout.Button("Hủy")) confirmRecovery = false;
                GUILayout.EndHorizontal();
            }
            if (NroSaveCopy.PortablePending && GUILayout.Button("Hủy file đang chờ nhập"))''')
p.write_text(s)
PY_NRO_AUDIT_RECOVERY

# In-game dated backup chooser; do not automatically select the rolling save.
python3 - "$PWD" <<'PY_NRO_BACKUP_CHOOSER'
from pathlib import Path
import sys
root = Path(sys.argv[1]) / 'Assets/Scripts'
def replace_once(text, old, new):
    count = text.count(old)
    if count != 1:
        raise SystemExit(f'Expected one backup picker anchor, found {count}: {old[:120]!r}')
    return text.replace(old, new, 1)
p = root / 'NroSaveCopy.cs'
s = p.read_text(encoding='utf-8')
a = s.index('    internal static string QueueLocalPortableRecovery(string slot)')
b = s.index('    internal static void CancelPortableImport()', a)
s = s[:a] + '''    internal sealed class LocalBackup
    {
        internal readonly string Path, Name, Kind;
        internal readonly DateTime WrittenUtc;
        internal readonly long Bytes;

        internal LocalBackup(FileInfo file, string kind)
        {
            Path = file.FullName;
            Name = file.Name;
            Kind = kind;
            WrittenUtc = file.LastWriteTimeUtc;
            Bytes = file.Length;
        }

        internal string Label => WrittenUtc.ToLocalTime().ToString("dd/MM/yyyy HH:mm:ss") +
            " · " + Kind + "\\n" + Name;
    }

    static void AddLocalBackups(System.Collections.Generic.List<LocalBackup> copies,
        string folder, string pattern, string kind)
    {
        if (!Directory.Exists(folder)) return;
        foreach (string path in Directory.GetFiles(folder, pattern))
        {
            var file = new FileInfo(path);
            if (file.Exists && file.Length > 0 && file.Length <= MaxPortableBytes)
                copies.Add(new LocalBackup(file, kind));
        }
    }

    internal static LocalBackup[] ListLocalPortableBackups(string slot, bool includeCurrent)
    {
        if (slot != "Game1") return Array.Empty<LocalBackup>();
        var copies = new System.Collections.Generic.List<LocalBackup>();
        string backups = Path.Combine(Application.persistentDataPath, "NRO-Backups");
        AddLocalBackups(copies, backups, slot+"-original-*.json", "Save gốc trước nâng cấp");
        AddLocalBackups(copies, TransferDir, "before-import-*.json", "Trước khi nhập");
        AddLocalBackups(copies, TransferDir, "before-migration-*.json", "Trước khi chuyển save");
        AddLocalBackups(copies, TransferDir, "NRO-"+slot+"-*.json", "Sao lưu / xuất thủ công");
        AddLocalBackups(copies, TransferDir, "imported-*.json", "Bản thử nhập");
        if (includeCurrent) AddLocalBackups(copies, backups, slot+"-current.json", "Bản tự lưu đang cập nhật");
        copies.Sort((a, b) => {
            int byDate = b.WrittenUtc.CompareTo(a.WrittenUtc);
            return byDate != 0 ? byDate : string.CompareOrdinal(a.Name, b.Name);
        });
        return copies.ToArray();
    }

    internal static void QueueLocalPortableRecovery(string slot, LocalBackup selected, Action beforeQueue = null)
    {
        if (slot != "Game1" || selected == null)
            throw new InvalidOperationException("Chưa chọn bản dự phòng.");
        if (File.Exists(PendingPath))
            throw new InvalidOperationException("Đã có file chờ nhập. Hủy file cũ trước.");
        var info = new FileInfo(selected.Path);
        if (!info.Exists || info.Length != selected.Bytes || info.LastWriteTimeUtc != selected.WrittenUtc)
            throw new InvalidOperationException("Bản dự phòng đã thay đổi. Hãy tải lại danh sách và chọn lại.");
        var record = ReadPortable(selected.Path, slot);
        info.Refresh();
        if (!info.Exists || info.Length != selected.Bytes || info.LastWriteTimeUtc != selected.WrittenUtc)
            throw new InvalidOperationException("Bản dự phòng đã thay đổi. Hãy tải lại danh sách và chọn lại.");
        beforeQueue?.Invoke();
        QueuePortableRecord(record);
    }

''' + s[b:]
p.write_text(s, encoding='utf-8')
p = root / 'NroPortableSaveMenu.cs'
s = p.read_text(encoding='utf-8')
a = s.index('            if (!NroSaveCopy.PortablePending && GUILayout.Button("Khôi phục bản dự phòng trong máy"')
b = s.index('            if (NroSaveCopy.PortablePending && GUILayout.Button("Hủy file đang chờ nhập"))', a)
s = s[:a] + '''            if (!NroSaveCopy.PortablePending && GUILayout.Button("Khôi phục bản dự phòng trong máy", GUILayout.Height(30)))
            {
                confirmRecovery = !confirmRecovery;
                confirmImport = false;
                if (confirmRecovery) RefreshBackups();
            }
            if (confirmRecovery && !NroSaveCopy.PortablePending)
            {
                bool showCurrent = GUILayout.Toggle(includeRollingBackup, "Hiện thêm bản tự lưu đang cập nhật");
                if (showCurrent != includeRollingBackup)
                {
                    includeRollingBackup = showCurrent;
                    RefreshBackups();
                }
                if (GUILayout.Button("Tải lại danh sách")) RefreshBackups();
                if (backupChoices.Length == 0)
                    GUILayout.Label("Chưa có bản sao riêng. Có thể bật hiện bản tự lưu, nếu còn.");
                if (selectedBackup == null)
                {
                    foreach (var copy in backupChoices)
                        if (GUILayout.Button(copy.Label, GUILayout.MinHeight(40))) selectedBackup = copy;
                }
                else
                {
                    GUILayout.Label("Khôi phục bản đã chọn:");
                    GUILayout.Label(selectedBackup.Label);
                    GUILayout.Label("Tiến trình đang dùng được sao lưu trước khi thay thế.");
                    GUILayout.BeginHorizontal();
                    if (GUILayout.Button("Xác nhận bản này"))
                    {
                        try
                        {
                            NroSaveCopy.QueueLocalPortableRecovery(Slot, selectedBackup, Flush);
                            status = "Đã chọn " + selectedBackup.Name + ". Tắt hẳn game rồi mở lại.";
                            confirmRecovery = false;
                            selectedBackup = null;
                        }
                        catch (Exception e)
                        {
                            status = e.Message;
                            selectedBackup = null;
                        }
                    }
                    if (GUILayout.Button("Chọn bản khác")) selectedBackup = null;
                    GUILayout.EndHorizontal();
                }
            }
''' + s[b:]
s = replace_once(s, '    private Vector2 scroll;', '''    private Vector2 scroll;
    private bool includeRollingBackup;
    private NroSaveCopy.LocalBackup selectedBackup;
    private NroSaveCopy.LocalBackup[] backupChoices = Array.Empty<NroSaveCopy.LocalBackup>();

    private void RefreshBackups()
    {
        selectedBackup = null;
        try { backupChoices = NroSaveCopy.ListLocalPortableBackups(Slot, includeRollingBackup); }
        catch (Exception e)
        {
            status = e.Message;
            backupChoices = Array.Empty<NroSaveCopy.LocalBackup>();
        }
    }''')
p.write_text(s, encoding='utf-8')
PY_NRO_BACKUP_CHOOSER

# Synchronize the start-screen reward mode after the chosen profile has been staged.
python3 - "$PWD" <<'PY_REWARD_MODE'
from pathlib import Path
import sys
path = Path(sys.argv[1]) / 'Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs'
s = path.read_text(encoding='utf-8')
def replace(before, after):
    global s
    if s.count(before) != 1:
        raise SystemExit('NRO reward mode anchor mismatch: ' + before[:100])
    s = s.replace(before, after, 1)

replace('''        private static int mobMultiplier = 1;

        internal LocalTraining()
        {
            mobMultiplier = Mathf.Clamp(NroSaveCopy.GetGameInt(MobMultiplierKey, 1), 1, 3);''',
'''        private static int mobMultiplier = 1;
        private int? chosenMobMultiplier;

        private static int ReadMobMultiplier() =>
            Mathf.Clamp(NroSaveCopy.GetGameInt(MobMultiplierKey, 1), 1, 3);

        internal LocalTraining()
        {
            mobMultiplier = ReadMobMultiplier();''')
replace('''        private void SetMobMultiplier(int multiplier)
        {
            mobMultiplier = multiplier;''',
'''        private void SetMobMultiplier(int multiplier)
        {
            chosenMobMultiplier = multiplier;
            mobMultiplier = multiplier;''')
replace('''        private void PlaceStartButtons()
''',
'''        private void ApplyMobMultiplierForBoot()
        {
            // A choice explicitly made on this start screen overrides the imported
            // setting, but only the staged record is updated before it commits.
            mobMultiplier = chosenMobMultiplier ?? ReadMobMultiplier();
            if (chosenMobMultiplier.HasValue && NroSaveCopy.PortableBootStaging)
                NroSaveCopy.SetGameInt(MobMultiplierKey, mobMultiplier);
            right.caption = RewardCaption();
        }

        private void PlaceStartButtons()
''')
replace('''                    GameCanvas.startOKDlg("Không tìm thấy bản lưu phù hợp. Đã dừng để bảo vệ nhân vật.");
                    return;
                }
                CancelFlight();''',
'''                    GameCanvas.startOKDlg("Không tìm thấy bản lưu phù hợp. Đã dừng để bảo vệ nhân vật.");
                    return;
                }
                ApplyMobMultiplierForBoot();
                CancelFlight();''')
replace('''                NroSaveCopy.CompletePortableBoot();
            }
            catch (Exception error)
            {
                bool rejectedImport = NroSaveCopy.AbortPortableBoot();
                playing = false;''',
'''                NroSaveCopy.CompletePortableBoot();
                chosenMobMultiplier = null;
            }
            catch (Exception error)
            {
                bool rejectedImport = NroSaveCopy.AbortPortableBoot();
                // Returning to the menu shows the old profile, never the rejected mode.
                mobMultiplier = ReadMobMultiplier();
                right.caption = RewardCaption();
                playing = false;''')
path.write_text(s,encoding='utf-8')
PY_REWARD_MODE

# Complete the audit fixes after the existing stability phases.
python3 - <<'PY_NRO_PERF2'
from pathlib import Path
root = Path("Assets/Scripts")
game = root / "Assembly-CSharp/Game1"

def once(text, before, after):
    count = text.count(before)
    if count != 1:
        raise SystemExit("Second performance phase expected 1 anchor (found %s): %s" % (count, repr(before[:130])))
    return text.replace(before, after, 1)

def edit(file, transform):
    p = root / file
    p.write_text(transform(p.read_text(encoding="utf-8-sig")), encoding="utf-8")

def edit_game(file, transform):
    edit(game.relative_to(root) / file, transform)

def training(s):
    s = once(s, '''            try { ApplyLocalHitCore(target, skill, attacker, imperialHit, imperialCritical, teleportSwordHit); }
            finally { combatSaves.EndHit(); }''', '''            try { ApplyLocalHitCore(target, skill, attacker, imperialHit, imperialCritical, teleportSwordHit); }
            finally { combatSaves.EndHit(); }
            // Overworld queue deaths are rare and advance a durable cursor. Commit the
            // cursor and the resulting rewards together, outside the hit's nested saves.
            if (!combatSaves.InHit && actors?.BossDefeatCheckpointPending == true)
            {
                combatSaves.Request(Time.realtimeSinceStartupAsDouble);
                try { Save(); }
                catch (Exception error)
                {
                    combatSaves.Retry(Time.realtimeSinceStartupAsDouble);
                    Debug.LogException(error);
                }
            }''')
    s = once(s, '''            dungeons?.SaveDay();
            if (!NroSaveCopy.PortableBootStaging) PlayerPrefs.Save();
            combatSaves.Saved();''', '''            dungeons?.SaveDay();
            // Only expose the defeated boss cursor after the entire reward snapshot
            // has been serialized; an earlier standalone prefs flush cannot advance it.
            actors?.StageBossDefeatCheckpoint();
            if (!NroSaveCopy.PortableBootStaging) PlayerPrefs.Save();
            actors?.ConfirmBossDefeatCheckpoint();
            combatSaves.Saved();''')
    s = once(s, '''        internal static void SyncTrainingClockForOverlay() => economy?.CountTraining();''', '''        internal static bool CanOpenSaveOverlay()
        {
            if (!playing) return true;
            if (Flying || pendingMap != null || Char.ischangingMap || ImperialCasting || TeleportSwordCasting ||
                runtimeSkill != null || swordTarget != null || actors?.HasSaveOverlayThreat == true) return false;
            var player = Char.myCharz();
            return player != null && player.dart == null && player.skillPaint == null && !player.isPaintNewSkill;
        }

        internal static void SaveAndReturnToTitle()
        {
            // Keep Game1 intact if the save fails. Only switch screens after a complete flush.
            FlushForTransferOrLifecycle();
            playing = false;
            pendingMap = null;
            GameCanvas.endDlg();
            if (GameCanvas.menu != null) GameCanvas.menu.showMenu = false;
            if (GameCanvas.panel != null) GameCanvas.panel.isShow = false;
            GameCanvas.panel2 = null;
            GameCanvas.isLoading = false;
            GameCanvas.bRun = true;
            if (Main.main != null) Main.main.CancelInputForSaveOverlay();
            new LocalTraining().switchToMe();
        }

        internal static void SyncTrainingClockForOverlay() => economy?.CountTraining();''')
    # Save requests must retry even if a reward grant aborts after changing the live queue.
    return once(s, '''            if (!combatSaves.Due(now)) return;''',
        '''            if (actors?.BossDefeatCheckpointPending == true && !combatSaves.Pending)
                combatSaves.Request(now);
            if (!combatSaves.Due(now)) return;''')
edit_game("LocalTraining.cs", training)

def actors_patch(s):
    s = once(s, '''        private void WriteBossQueue(bool flush)
        {''', '''        internal bool BossDefeatCheckpointPending { get; private set; }

        internal bool HasSaveOverlayThreat => actors.Exists(actor =>
            actor.mob.hp > 0 &&
            (actor.engaged || actor.warningUntil != 0f || actor.mob.isBusyAttackSomeOne ||
             actor == drill && Practicing && Mathf.Abs(actor.mob.x - Char.myCharz().cx) <= 180 ||
             actor.damage > 0 && actor.target != null && actor.target.cHP > 0 &&
             Mathf.Abs(actor.mob.x - actor.target.cx) <= 72 && Mathf.Abs(actor.mob.y - actor.target.cy) <= 64));

        internal void StageBossDefeatCheckpoint()
        {
            if (BossDefeatCheckpointPending) WriteBossQueue(false);
        }

        internal void ConfirmBossDefeatCheckpoint()
        {
            if (!BossDefeatCheckpointPending) return;
            BossDefeatCheckpointPending = false;
            pendingBossQueueFlush = false;
            nextBossQueueFlush = Time.realtimeSinceStartup + 1f;
        }

        private void WriteBossQueue(bool flush)
        {''')
    s = once(s, '''                // The regular death handler then saves both changed queue and earned loot together.
                WriteBossQueue(false);''', '''                // Prefs flushes from unrelated menus or damage must not commit this
                // change before the rest of the kill reward is ready.
                BossDefeatCheckpointPending = true;''')
    s = once(s, '''                bossQueueState.hp = actor.mob.hp;
                WriteBossQueue(false);''', '''                bossQueueState.hp = actor.mob.hp;
                if (BossDefeatCheckpointPending) return true;
                WriteBossQueue(false);''')
    return once(s, '''        private void TickBossQueue()
        {
            FlushBossQueueDamage();''', '''        private void TickBossQueue()
        {
            if (BossDefeatCheckpointPending) return;
            FlushBossQueueDamage();''')
edit_game("LocalWorldActors.cs", actors_patch)

def main(s):
    s = once(s, "\t\tpublic static int a = 1;\n\n", "")
    s = once(s, """				if (GameMidlet.gameCanvas != null)
				{
					GameMidlet.gameCanvas.update();
				}""", """				if (GameMidlet.gameCanvas != null && !NroPortableSaveMenu.BlocksGameplay)
				{
					GameMidlet.gameCanvas.update();
				}""")
    s = once(s, """				if (!isPC)
				{
					_ = 1 / a;
				}
""", "")
    s = once(s, "if (GameCanvas.isWaiting())", "if (!LocalTraining.Enabled && GameCanvas.isWaiting())")
    return once(s, """		public static void exit()
		{
			if (isPC)
			{
				main.OnApplicationQuit();
			}
			else
			{
				a = 0;
			}
		}""", """		public static void exit()
		{
            if (LocalTraining.Enabled && !isPC)
            {
                try { LocalTraining.SaveAndReturnToTitle(); }
                catch (Exception error)
                {
                    Debug.LogException(error);
                    GameCanvas.bRun = true;
                    GameCanvas.startOKDlg("Chưa lưu được nhân vật. Hãy thử lại trước khi thoát.");
                }
                return;
            }
            if (main != null) main.OnApplicationQuit();
            else if (isPC) Application.Quit();
		}""")
edit_game("Main.cs", main)

def midlet(s):
    return once(s, """		public void exit()
		{
			if (Main.typeClient == 6)""", """		public void exit()
		{
            if (LocalTraining.Enabled && !Main.isPC)
            {
                Main.exit();
                return;
            }
			if (Main.typeClient == 6)""")
edit_game("GameMidlet.cs", midlet)

def menu(s):
    s = once(s, "    private string status = \"\";",
        "    private string status = \"\";\n    private double refusedUntil;")
    s = once(s, '''        if (opened == value || picking) return;
        // Settle''', '''        if (opened == value || picking) return;
        if (value && !Game1.LocalTraining.CanOpenSaveOverlay())
        {
            refusedUntil = Time.realtimeSinceStartupAsDouble + 3.0;
            return;
        }
        refusedUntil = 0;
        // Settle''')
    s = once(s, '''        if (GUI.Button(ToggleRect(width), "SAVE / FPS")) SetOpen(!opened);
        if (opened)''', '''        if (GUI.Button(ToggleRect(width), "SAVE / FPS")) SetOpen(!opened);
        if (!opened && Time.realtimeSinceStartupAsDouble < refusedUntil)
        {
            float noticeWidth = Mathf.Min(width - 12, 340);
            GUI.Box(new Rect(width - noticeWidth - 6, 45, noticeWidth, 28),
                "Hãy rời giao chiến hoặc đợi di chuyển xong.");
        }
        if (opened)''')
    s = once(s, '''            GUILayout.Label(status);
            if (GUILayout.Button("Đóng")) SetOpen(false);''', '''            if (Game1.LocalTraining.IsPlaying && GUILayout.Button("Lưu và về màn hình chính", GUILayout.Height(30)))
            {
                try { Game1.LocalTraining.SaveAndReturnToTitle(); SetOpen(false); }
                catch (Exception error) { status = "Chưa lưu được nhân vật. Hãy thử lại."; Debug.LogException(error); }
            }
            GUILayout.Label(status);
            if (GUILayout.Button("Đóng")) SetOpen(false);''')
    return s
edit("NroPortableSaveMenu.cs", menu)

def small_image(s):
    return once(s, '''                            if (sprite != null && sprite.w >= 4 && sprite.h >= 4) GameCanvas.resizeImage(sprite);''',
        '''                            if (sprite != null && sprite.w >= 4 && sprite.h >= 4)
                                GameCanvas.ResizeOwnedFallbackIcon(sprite);''')
edit_game("SmallImage.cs", small_image)

def canvas(s):
    return once(s, '''		public static void resizeImage(Image img)''', '''        // Only StreamingAssets PNGs decoded for this single icon are owned here.
        // Pixel sampling on CPU avoids a GPU readback for typical tiny icon fallbacks.
        internal static void ResizeOwnedFallbackIcon(Image image)
        {
            Texture2D original = image.texture;
            if (original == null) return;
            int width = Mathf.Max(1, image.w / 4 * mGraphics.zoomLevel);
            int height = Mathf.Max(1, image.h / 4 * mGraphics.zoomLevel);
            if (width == original.width && height == original.height) return;
            Texture2D result = null;
            try
            {
                if (original.isReadable && (long)original.width * original.height <= 65536L)
                {
                    var source = original.GetPixels32(0);
                    var pixels = new Color32[width * height];
                    for (int y = 0; y < height; y++)
                    {
                        int sourceRow = NroIconScaling.SourceIndex(y, original.height, height) * original.width;
                        for (int x = 0; x < width; x++)
                            pixels[y * width + x] = source[sourceRow + NroIconScaling.SourceIndex(x, original.width, width)];
                    }
                    result = new Texture2D(width, height, TextureFormat.RGBA32, false);
                    result.SetPixels32(pixels);
                    result.Apply(false);
                }
                else result = Resize(original, width, height);
                Image.setTextureQuality(result);
            }
            catch (Exception error)
            {
                if (result != null) UnityEngine.Object.Destroy(result);
                Debug.LogWarning("NRO icon resize: " + error.Message);
                return; // Keep the original sprite if scaling fails.
            }
            image.texture = result;
            image.w = result.width;
            image.h = result.height;
            UnityEngine.Object.Destroy(original);
        }

		public static void resizeImage(Image img)''')
edit_game("GameCanvas.cs", canvas)
PY_NRO_PERF2

cat > Assets/Scripts/NroIconScaling.cs <<'CS_NRO_PERF2'
internal static class NroIconScaling
{
    // Pixel-center nearest neighbour, matching point and clamp texture sampling.
    internal static int SourceIndex(int outputIndex, int sourceLength, int outputLength) =>
        (int)(((long)outputIndex * 2 + 1) * sourceLength / (2L * outputLength));
}
CS_NRO_PERF2
