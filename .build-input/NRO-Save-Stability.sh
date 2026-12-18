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

# Ensure quest allies summon once even when the opening hit kills their leader.

# Let the two quest prerequisite groups reinforce even on a lethal opening hit.
python3 - <<'PY_NRO_QUEST_SUMMONS'
from pathlib import Path

path = Path("Assets/Scripts/Assembly-CSharp/Game1/LocalWorldActors.cs")
source = path.read_text(encoding="utf-8-sig")

def patch_once(text, old, new):
    if text.count(old) != 1:
        raise SystemExit("Quest-summon patch: missing or repeated anchor: " + repr(old[:130]))
    return text.replace(old, new, 1)

source = patch_once(source, """        internal void RegisterHit(Mob target, Char attacker, bool died)
        {
            Actor actor = actors[target.mobId];
            bool sequential = RecordBossQueueHit(actor, died);
            if (!died)""", """        private static bool HasQuestPrerequisiteSummons(Actor actor) =>
            actor.boss?.key == "TIEU_DOI_TRUONG" || actor.boss?.key == "ANDROID_13";

        private void SummonReinforcements(Actor actor, bool sequential)
        {
            if (actor.boss == null || actor.reinforced) return;
            actor.reinforced = true;
            var summon = sequential ? null : Array.Find(LocalTraining.BossRules,
                rule => !rule.afterDefeat && rule.boss == actor.boss.key);
            if (summon == null) return;
            bool keepTrackedSlots = HasQuestPrerequisiteSummons(actor);
            for (int i = 0; i < summon.children.Length; i++)
            {
                string key = summon.children[i];
                int bossIndex = Array.FindIndex(Definitions.bosses, boss => boss.key == key);
                if (bossIndex < 0 || IsRemovedBoss(key)) continue;
                // Do not bypass a prerequisite's existing respawn or phase by adding a second copy.
                if (actors.Exists(other =>
                    (other.boss?.key == key || keepTrackedSlots && other.rootBoss == key) &&
                    (other.mob.hp > 0 || keepTrackedSlots && other.respawnAt > 0f))) continue;
                int x = Mathf.Clamp(actor.mob.x + 40 + i * 28, 24, TileMap.pxw - 24);
                AddBoss(Definitions.bosses[bossIndex], bossIndex, new Vector2Int(x, actor.mob.y));
            }
        }

        internal void RegisterHit(Mob target, Char attacker, bool died)
        {
            Actor actor = actors[target.mobId];
            bool sequential = RecordBossQueueHit(actor, died);
            // Quests 22/26 require the children before the parent. Summon the catalog
            // group even if the opening player hit kills the parent. The normal death,
            // quest progress, cooldown and reward paths still execute exactly once.
            if (died && !sequential && attacker.me && HasQuestPrerequisiteSummons(actor))
                SummonReinforcements(actor, false);
            if (!died)""")

source = patch_once(source, """                if (actor.boss != null && !actor.reinforced)
                {
                    actor.reinforced = true;
                    var summon = sequential ? null : Array.Find(LocalTraining.BossRules, rule => !rule.afterDefeat && rule.boss == actor.boss.key);
                    if (summon != null)
                    {
                        for (int i = 0; i < summon.children.Length; i++)
                        {
                            string key = summon.children[i];
                            int bossIndex = Array.FindIndex(Definitions.bosses, boss => boss.key == key);
                            if (bossIndex < 0 || IsRemovedBoss(key) || actors.Exists(other => other.boss?.key == key && other.mob.hp > 0)) continue;
                            int x = Mathf.Clamp(actor.mob.x + 40 + i * 28, 24, TileMap.pxw - 24);
                            AddBoss(Definitions.bosses[bossIndex], bossIndex, new Vector2Int(x, actor.mob.y));
                        }
                    }
                }
                SaveDungeonActor(actor, false);""", """                SummonReinforcements(actor, sequential);
                SaveDungeonActor(actor, false);""")

path.write_text(source, encoding="utf-8")
PY_NRO_QUEST_SUMMONS

# Achievement save and single-award wallet transactions.
python3 - "$PWD" <<'PY_ACHIEVEMENT_WALLET'
from pathlib import Path
import sys
root=Path(sys.argv[1])/'Assets/Scripts/Assembly-CSharp/Game1'
def exact(path,before,after):
    p=root/path
    s=p.read_text(encoding='utf-8')
    if s.count(before)!=1: raise SystemExit(f'Achievements expected one anchor in {path}: {before[:120]!r} / {s.count(before)}')
    p.write_text(s.replace(before,after,1),encoding='utf-8')
exact('OfflineEconomy.cs','''            public List<DungeonLoot> pendingDungeonLoot;''','''            public List<DungeonLoot> pendingDungeonLoot;
            public NroAchievements.Progress[] achievements;''')
exact('OfflineEconomy.cs','''        private Wallet wallet;''','''        private Wallet wallet;
        internal NroAchievements.Book AchievementBook { get; private set; }''')
exact('OfflineEconomy.cs','''            wallet.gems = global::System.Math.Max(0, wallet.gems);''','''            wallet.gems = global::System.Math.Max(0, wallet.gems);
            AchievementBook = new NroAchievements.Book(wallet.achievements);''')
exact('OfflineEconomy.cs','''            if (discipleGear != null) wallet.petBody = SaveItems(discipleGear);
            NroSaveCopy.SetGameString(saveKey, JsonUtility.ToJson(wallet));''','''            if (discipleGear != null) wallet.petBody = SaveItems(discipleGear);
            wallet.achievements = AchievementBook.Snapshot();
            NroSaveCopy.SetGameString(saveKey, JsonUtility.ToJson(wallet));''')
exact('OfflineEconomy.cs','''        internal bool HasShop(int npc) =>''','''        internal bool TryClaimAchievement(NroAchievements.Entry entry)
        {
            if (!LocalTraining.CanCommitAchievementReward(this)) return false;
            if (wallet.gems > int.MaxValue - NroAchievements.Reward)
            {
                Message("Ví Ngọc Xanh đã gần đầy. Hãy để trống chỗ nhận đủ 100 ngọc.");
                return false;
            }

            // Wallet and claimed marker are serialized together under one preference key.
            // A failed durable save restores both in memory (including the previously staged string).
            string previousSave = NroSaveCopy.GetGameString(saveKey);
            int previousGems = wallet.gems;
            if (!AchievementBook.BeginClaim(entry)) return false;
            try
            {
                // This direct award is exactly 100, not a mob drop and not affected by drop multipliers.
                wallet.gems += NroAchievements.Reward;
                UpdateBalance();
                LocalTraining.Save();
            }
            catch (Exception error)
            {
                wallet.gems = previousGems;
                AchievementBook.RevertClaim(entry);
                wallet.achievements = AchievementBook.Snapshot();
                NroSaveCopy.SetGameString(saveKey, previousSave);
                UpdateBalance();
                Debug.LogException(error);
                Message("Chưa lưu được thành tựu. Chưa nhận ngọc, hãy thử lại.");
                return false;
            }
            Message("Đã nhận 100 Ngọc Xanh · " + entry.Title);
            return true;
        }

        internal bool HasShop(int npc) =>''')
exact('LocalTraining.cs','''        internal static bool CombatSavePending => combatSaves.Pending;''','''        internal static bool CombatSavePending => combatSaves.Pending;
        internal static OfflineEconomy AchievementWallet => playing ? economy : null;
        internal static bool CanCommitAchievementReward(OfflineEconomy wallet) =>
            playing && ReferenceEquals(wallet, economy) && currentMap != null && pendingMap == null &&
            !combatSaves.InHit && !NroSaveCopy.PortableBootStaging;
        internal static void RequestAchievementSave() =>
            combatSaves.Request(Time.realtimeSinceStartupAsDouble);''')
PY_ACHIEVEMENT_WALLET

# Real gameplay achievements are observed at actual successful action sites.
python3 - "$PWD" <<'PY_ACHIEVEMENT_OBSERVERS'
"""Appendable NRO achievement observer generator; caller supplies extracted Unity root."""
from pathlib import Path
import sys

def apply_achievement_hooks(root):
    game=Path(root)/'Assets/Scripts/Assembly-CSharp/Game1'
    def changes(file, *pairs):
        f=game/file
        s=f.read_bytes().decode()
        nl='\r\n' if '\r\n' in s else '\n'
        s=s.replace('\r\n','\n')
        for old,new in pairs:
            count=s.count(old)
            if count != 1: raise ValueError(f'{file}: expected 1 anchor, got {count}: {old[:100]!r}')
            s=s.replace(old,new,1)
        f.write_bytes(s.replace('\n',nl).encode())

    changes('LocalTraining.cs',
        ('campaign?.EnterMap(map.id);','''campaign?.EnterMap(map.id);
            NroAchievements.Record("map-visit", NroAchievements.Id(map.id));
            if (map.planet >= 0 && map.planet <= 2)
                NroAchievements.Record("continent-visit", NroAchievements.Id(map.planet));'''),
        ('economy.BeginRevive();','''dungeons?.MarkAchievementKnockout();
                    economy.BeginRevive();'''),
        ('if (attacker.me && empowered && !teleportSwordHit && damage > 0)','''bool counterHit = attacker.me && empowered && !teleportSwordHit && damage > 0;
            if (counterHit)'''),
        ('''if (actors.RecordDrill(target,attacker,damageDealt)) return;
            actors.RegisterHit''','''if (actors.RecordDrill(target,attacker,damageDealt)) return;
            bool realEnemy = target.templateId != 0 && target.templateId != 82;
            string skillKey = skill.template == null ? "" : NroAchievements.Id(skill.template.id);
            if (realEnemy && damageDealt > 0 && attacker.me)
            {
                if (skillKey.Length > 0) NroAchievements.Record("skill-hit", skillKey);
                if (counterHit) NroAchievements.Record("counter-hit");
            }
            actors.RegisterHit'''),
        ('''bool realEnemy = target.templateId != 0 && target.templateId != 82;
            bool regularMob''','''bool regularMob'''),
        ('''string bossKey = actors.BossKey(target);
            if (target.isBoss && realEnemy)''','''string bossKey = actors.BossKey(target);
            if (realEnemy)
            {
                string mobKey = NroAchievements.Id(target.templateId);
                if (regularMob) NroAchievements.Record("mob-kill", mobKey);
                if (attacker.me)
                {
                    if (skillKey.Length > 0)
                    {
                        NroAchievements.Record("skill-kill", skillKey);
                        if (counterHit) NroAchievements.Record("counter-kill", skillKey);
                        if (critical) NroAchievements.Record("crit-kill", skillKey);
                        if (dungeonEnemy) NroAchievements.Record("dungeon-skill-kill", skillKey);
                    }
                }
                else NroAchievements.Record("pet-kill", mobKey);
                if (target.isBoss)
                {
                    if (!string.IsNullOrEmpty(bossKey)) NroAchievements.Record("boss-kill", bossKey);
                    NroAchievements.Record("boss-template-kill", mobKey);
                    if (attacker.me && skillKey.Length > 0) NroAchievements.Record("skill-boss-kill", skillKey);
                }
            }
            if (target.isBoss && realEnemy)'''),
        ('''internal static bool TryPerfectBossDodge(Char player, float impactAt, RectInt area, int? projectileX)
        {
            return playing && player.me && (actors.Practicing || !HasShield(player)) && dodge.TryPerfect(player, impactAt, area, projectileX);
        }''','''internal static bool TryPerfectBossDodge(Char player, float impactAt, RectInt area, int? projectileX, Mob source)
        {
            return playing && player.me && (actors.Practicing || !HasShield(player))
                && dodge.TryPerfect(player, impactAt, area, projectileX, actors.BossKey(source));
        }'''))

    changes('LocalWorldActors.cs',
        ('TryPerfectBossDodge(player, impactAt, area, null)','TryPerfectBossDodge(player, impactAt, area, null, mob)'),
        ('TryPerfectBossDodge(player, impactAt, area, actor.plasma ? (int?)mob.x : null)',
         'TryPerfectBossDodge(player, impactAt, area, actor.plasma ? (int?)mob.x : null, mob)'))

    changes('OfflineDodge.cs',
        ('internal bool TryPerfect(Char player, float impactAt, RectInt? area = null, int? projectileX = null)',
         'internal bool TryPerfect(Char player, float impactAt, RectInt? area = null, int? projectileX = null, string bossKey = null)'),
        ('LocalTraining.PerfectCounter();','''LocalTraining.PerfectCounter();
            NroAchievements.Record("perfect-dodge", bossKey ?? "");'''))

    changes('OfflineDungeons.cs',
        ('private bool canAdvance, cleared;','''private bool canAdvance, cleared;
        private bool achievementFlawless;

        internal void MarkAchievementKnockout()
        {
            if (Running) achievementFlawless = false;
        }'''),
        ('''exitMap = TileMap.mapID;
            current = dungeon;''','''exitMap = TileMap.mapID;
            current = dungeon;
            // A restored partial route cannot prove that nobody was knocked out.
            string achievementRoutePrefix = RouteKey(dungeon) + ":";
            achievementFlawless = !daily.stages.Exists(step => step?.key != null &&
                step.key.StartsWith(achievementRoutePrefix, StringComparison.Ordinal));'''),
        ('''daily.finished.Add(routeKey);
                    dirty = true;''','''daily.finished.Add(routeKey);
                    dirty = true;
                    NroAchievements.Record("dungeon-clear", routeKey);
                    if (achievementFlawless)
                        NroAchievements.Record("dungeon-clear-no-knockout", routeKey);'''))

    changes('OfflineGear.cs',
        ('''state.level++;
            FinishGearChange(slot);''','''state.level++;
            NroAchievements.Record("forge", NroAchievements.Id(state.level));
            FinishGearChange(slot);'''),
        ('''bag[slot].quantity++;
            }
            return true;
        }

        private bool TakeLoot''','''bag[slot].quantity++;
            }
            NroAchievements.Record("loot", NroAchievements.Id(templateId));
            return true;
        }

        private bool TakeLoot'''))

    changes('OfflineCampaign.cs',
        ('''progress.dailyClaims++;
                        progress.dailyId = -1;
                        LocalTraining.Save();''','''progress.dailyClaims++;
                        progress.dailyId = -1;
                        NroAchievements.Record("daily-claim", NroAchievements.Id(daily.id));
                        LocalTraining.Save();'''))

    changes('OfflineAccessories.cs',
        ('''ActivateCharm(item, ShopBoostDuration);
            RefreshShopBoostStats();
            return true;''','''ActivateCharm(item, ShopBoostDuration);
            RefreshShopBoostStats();
            if (IsShopBoost(item)) NroAchievements.Record("shop-boost", NroAchievements.Id(item));
            return true;'''))

    changes('OfflineEconomy.cs',
        ('''internal void CountTraining()
        {
            long now=BeanClock;''','''private double lastAchievementTrainingSample = -1d;
        internal void CountTraining()
        {
            long now=BeanClock;
            double sample = UnityEngine.Time.realtimeSinceStartupAsDouble;
            double observedMs = lastAchievementTrainingSample >= 0d ? (sample - lastAchievementTrainingSample) * 1000d : 0d;
            lastAchievementTrainingSample = sample;
            bool measureTraining = Training && Carries(trainingCard)
                && LocalTraining.IsPlaying && LocalTraining.WorldReady && !LocalTraining.WaitingForRevive
                && !LocalTraining.Flying && !NroPortableSaveMenu.BlocksGameplay;
            bool endlessTraining = trainingCard != null && trainingCard == perpetualCard;
            long beforeTraining = wallet.trainingMs;'''),
        ('''lastTrainingClock=now;
        }
        internal void PauseTraining''','''lastTrainingClock=now;
            // Sample periodically, do not count background/suspend or double count on extra saves.
            if (measureTraining && observedMs >= 1d && observedMs <= 1000d)
            {
                long activeMs = (long)observedMs;
                if (!endlessTraining) activeMs = global::System.Math.Min(activeMs, global::System.Math.Max(0L, beforeTraining - wallet.trainingMs));
                if (activeMs > 0) NroAchievements.Record("training-ms", count: activeMs);
            }
        }
        internal void PauseTraining'''),
        ('''wallet.beanReadyAt = now + BeanCooldownMs;
            player.cHP = player.cHPFull;''','''bool emergency = player.cHPFull > 0 && (decimal)player.cHP * 4m < player.cHPFull;
            wallet.beanReadyAt = now + BeanCooldownMs;
            player.cHP = player.cHPFull;'''),
        ('''if (!IsUnlimitedBean(item)) RemoveOne(index);
            LocalTraining.Save();''','''if (!IsUnlimitedBean(item)) RemoveOne(index);
            if (emergency) NroAchievements.Record("panic-bean");
            LocalTraining.Save();'''))

if __name__ == '__main__':
    apply_achievement_hooks(Path(sys.argv[1]))
PY_ACHIEVEMENT_OBSERVERS

# New Aru-only NPC and mobile-friendly measured achievement book.
python3 - "$PWD" <<'PY_ACHIEVEMENT_SCREEN'
SCREEN_SOURCE='using System;\nusing System.Globalization;\nusing UnityEngine;\n\nnamespace Game1\n{\n    internal sealed class NroAchievementScreen : MonoBehaviour\n    {\n        internal const int NpcTemplateId = 80;\n        internal const int AruMap = 0;\n        internal const int AruX = 576;\n        private static NroAchievementScreen instance;\n        private static readonly CultureInfo vi = CultureInfo.GetCultureInfo("vi-VN");\n        private bool opened;\n        private int page, group;\n        private string[] groups = Array.Empty<string>();\n        private NroAchievements.Entry[] visible = Array.Empty<NroAchievements.Entry>();\n        private NroAchievements.Entry detail;\n        private GUIStyle titleStyle, infoStyle, centerStyle, bodyStyle;\n        private readonly Color panel = new Color(.075f,.102f,.13f,.99f);\n        private readonly Color frame = new Color(.32f,.45f,.52f,1f);\n        private readonly Color fill = new Color(.28f,.78f,.49f,1f);\n        private readonly Color track = new Color(.14f,.21f,.27f,1f);\n\n        internal static bool BlocksGameplay => instance != null && instance.opened;\n\n        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]\n        private static void Install()\n        {\n            if (instance != null) return;\n            var obj = new GameObject("NRO-Achievements");\n            DontDestroyOnLoad(obj);\n            instance = obj.AddComponent<NroAchievementScreen>();\n        }\n\n        internal static void OpenFromNpc()\n        {\n            if (!LocalTraining.IsPlaying || TileMap.mapID != AruMap ||\n                NroPortableSaveMenu.BlocksGameplay || instance == null) return;\n            if (!LocalTraining.CanOpenSaveOverlay())\n            {\n                GameScr.info1.addInfo("Hãy rời giao chiến trước khi xem thành tựu.", 0);\n                return;\n            }\n            var screen = instance;\n            screen.groups = BuildGroups(NroAchievements.Entries);\n            screen.group = screen.page = 0;\n            screen.detail = null;\n            screen.ApplyFilter();\n            LocalTraining.SyncTrainingClockForOverlay();\n            screen.opened = true;\n            if (GameCanvas.menu != null) GameCanvas.menu.showMenu = false;\n            Main.main?.CancelInputForSaveOverlay();\n        }\n\n        private void Close()\n        {\n            LocalTraining.SyncTrainingClockForOverlay();\n            opened = false;\n            detail = null;\n            Main.main?.CancelInputForSaveOverlay();\n        }\n\n        internal static int ProgressPercent(long value, long target)\n        {\n            if (target <= 0 || value <= 0) return 0;\n            if (value >= target) return 100;\n            return (int)((decimal)value * 100m / target);\n        }\n\n        internal static int RowsFor(float panelHeight) =>\n            global::System.Math.Max(1, global::System.Math.Min(6, (int)global::System.Math.Floor((panelHeight - 153) / 49)));\n\n        internal static int PageCount(int entryCount, int rows) =>\n            global::System.Math.Max(1, (entryCount + global::System.Math.Max(1,rows) - 1) / global::System.Math.Max(1,rows));\n\n        internal static string[] BuildGroups(NroAchievements.Entry[] entries)\n        {\n            var result = new System.Collections.Generic.List<string> { "Tất cả" };\n            foreach (var entry in entries)\n                if (!string.IsNullOrEmpty(entry.Group) && !result.Contains(entry.Group))\n                    result.Add(entry.Group);\n            return result.ToArray();\n        }\n\n        internal static NroAchievements.Entry[] Filter(NroAchievements.Entry[] entries, string filter) =>\n            filter == null ? entries : Array.FindAll(entries, e => e.Group == filter);\n\n        private void ApplyFilter()\n        {\n            visible = Filter(NroAchievements.Entries, group == 0 ? null : groups[group]);\n            page = 0;\n        }\n\n        private void StepGroup(int direction)\n        {\n            group = (group + direction + groups.Length) % groups.Length;\n            ApplyFilter();\n        }\n\n        private static void PaintRect(Rect r, Color tint)\n        {\n            if (Event.current.type != EventType.Repaint || r.width <= 0 || r.height <= 0) return;\n            Color previous = GUI.color;\n            GUI.color = tint;\n            GUI.DrawTexture(r, Texture2D.whiteTexture);\n            GUI.color = previous;\n        }\n\n        private void PaintProgress(Rect rect,long amount,long target)\n        {\n            PaintRect(rect, track);\n            float ratio = target > 0 ? (float)((decimal)global::System.Math.Max(0, global::System.Math.Min(amount,target)) / target) : 0f;\n            if (ratio > 0) PaintRect(new Rect(rect.x, rect.y, rect.width * ratio, rect.height), fill);\n        }\n\n        private void EnsureStyles()\n        {\n            if (titleStyle != null) return;\n            titleStyle = new GUIStyle(GUI.skin.label) { fontSize = 18, fontStyle = FontStyle.Bold,\n                alignment = TextAnchor.MiddleLeft, clipping = TextClipping.Clip };\n            infoStyle = new GUIStyle(GUI.skin.label) { fontSize = 12, alignment = TextAnchor.MiddleLeft,\n                clipping = TextClipping.Clip };\n            centerStyle = new GUIStyle(infoStyle) { alignment = TextAnchor.MiddleCenter };\n            bodyStyle = new GUIStyle(titleStyle) { fontSize = 15, wordWrap = true, \n                alignment = TextAnchor.UpperLeft, clipping = TextClipping.Clip };\n            titleStyle.normal.textColor = new Color(.97f,.97f,.89f);\n            bodyStyle.normal.textColor = titleStyle.normal.textColor;\n            infoStyle.normal.textColor = new Color(.83f,.90f,.94f);\n            centerStyle.normal.textColor = infoStyle.normal.textColor;\n        }\n\n        private void OnGUI()\n        {\n            if (!opened) return;\n            if (!LocalTraining.IsPlaying || TileMap.mapID != AruMap) { Close(); return; }\n            Rect safe = Screen.safeArea;\n            if (safe.width < 1 || safe.height < 1) return;\n            float scale = Mathf.Min(safe.width / 340f, safe.height / 350f);\n            float width = Mathf.Min(620f, safe.width / scale - 14f);\n            float height = Mathf.Min(488f, safe.height / scale - 14f);\n            float left = safe.xMin + (safe.width - width * scale) / 2f;\n            float top = Screen.height - safe.yMax + (safe.height - height * scale) / 2f;\n            Matrix4x4 oldMatrix = GUI.matrix;\n            Color oldColor = GUI.color;\n            int oldDepth = GUI.depth;\n            bool oldEnabled = GUI.enabled;\n            try\n            {\n                GUI.matrix = Matrix4x4.TRS(new Vector3(left,top,0), Quaternion.identity, new Vector3(scale,scale,1));\n                GUI.depth = -160;\n                GUI.enabled = true;\n                GUI.color = Color.white;\n                EnsureStyles();\n                PaintRect(new Rect(0,0,width,height), frame);\n                PaintRect(new Rect(1,1,width-2,height-2), panel);\n                GUI.Label(new Rect(12,7,width-108,28), "SỔ THÀNH TỰU", titleStyle);\n                if (GUI.Button(new Rect(width-85,6,74,35), "Đóng")) { Close(); return; }\n                if (detail != null) PaintDetail(width,height);\n                else PaintList(width,height);\n            }\n            finally { GUI.matrix=oldMatrix; GUI.color=oldColor; GUI.depth=oldDepth; GUI.enabled=oldEnabled; }\n        }\n\n        private void PaintList(float width,float height)\n        {\n            int completed = 0, claimed = 0;\n            foreach (var entry in NroAchievements.Entries)\n            {\n                if (NroAchievements.Value(entry) >= entry.Target) completed++;\n                if (NroAchievements.IsClaimed(entry)) claimed++;\n            }\n            GUI.Label(new Rect(12,39,width-24,19), completed + "/" + NroAchievements.Entries.Length +\n                " hoàn thành  ·  " + claimed + " đã nhận thưởng", infoStyle);\n            if (GUI.Button(new Rect(11,63,42,34), "‹")) StepGroup(-1);\n            if (GUI.Button(new Rect(width-53,63,42,34), "›")) StepGroup(1);\n            GUI.Label(new Rect(57,65,width-114,30), groups[group] + "   (" + visible.Length + ")", centerStyle);\n            int rows = RowsFor(height);\n            int pages = PageCount(visible.Length, rows);\n            page = Mathf.Clamp(page,0,pages-1);\n            for (int i=0;i<rows;i++)\n            {\n                int index = page*rows+i;\n                if (index>=visible.Length) break;\n                var entry = visible[index];\n                long amount = NroAchievements.Value(entry);\n                bool received = NroAchievements.IsClaimed(entry);\n                string percent = received ? "Đã nhận" : ProgressPercent(amount,entry.Target) + "%";\n                float y = 104+i*49;\n                if (GUI.Button(new Rect(11,y,width-22,45), GUIContent.none)) { detail=entry; return; }\n                GUI.Label(new Rect(18,y+3,width-103,20), entry.Title, infoStyle);\n                GUI.Label(new Rect(width-82,y+3,64,20), percent, centerStyle);\n                PaintProgress(new Rect(20,y+29,width-40,6),amount,entry.Target);\n            }\n            float bottom = height-44;\n            bool enabled = GUI.enabled;\n            GUI.enabled = page>0;\n            if (GUI.Button(new Rect(11,bottom,83,34), "Trang trước")) page--;\n            GUI.enabled = page+1<pages;\n            if (GUI.Button(new Rect(width-94,bottom,83,34), "Trang sau")) page++;\n            GUI.enabled = enabled;\n            GUI.Label(new Rect(98,bottom,width-196,34), (page+1) + " / " + pages, centerStyle);\n        }\n\n        internal static string FormatTraining(long millis)\n        {\n            long seconds = global::System.Math.Max(0L, millis) / 1000;\n            return (seconds / 60).ToString(vi) + "p " + (seconds % 60).ToString("D2",vi) + "s";\n        }\n\n        private void PaintDetail(float width,float height)\n        {\n            var entry = detail;\n            long amount = NroAchievements.Value(entry);\n            int percent = ProgressPercent(amount,entry.Target);\n            bool received = NroAchievements.IsClaimed(entry);\n            GUI.Label(new Rect(15,51,width-30,51), entry.Title, bodyStyle);\n            GUI.Label(new Rect(15,102,width-30,24), entry.Group, infoStyle);\n            GUI.Label(new Rect(15,130,width-30,74), entry.Detail, bodyStyle);\n            string measured = entry.Kind == "training-ms"\n                ? FormatTraining(amount) + " / " + FormatTraining(entry.Target) + "   ·   " + percent + "%"\n                : amount.ToString("N0",vi) + " / " + entry.Target.ToString("N0",vi) + "   ·   " + percent + "%";\n            GUI.Label(new Rect(15,height-126,width-30,24), measured, infoStyle);\n            PaintProgress(new Rect(15,height-96,width-30,9),amount,entry.Target);\n            GUI.Label(new Rect(15,height-82,width-30,24), "Phần thưởng: 100 Ngọc Xanh", infoStyle);\n            if (GUI.Button(new Rect(11,height-44,84,34), "Quay lại")) { detail=null; return; }\n            bool enabled = GUI.enabled;\n            GUI.enabled = !received && percent==100;\n            string label = received ? "Đã nhận thưởng" : percent==100 ? "Nhận 100 Ngọc Xanh" : "Chưa hoàn thành";\n            if (GUI.Button(new Rect(width-173,height-44,162,34),label))\n                NroAchievements.Claim(entry);\n            GUI.enabled=enabled;\n        }\n    }\n}\n'
from pathlib import Path
import sys
root=Path(sys.argv[1])/"Assets/Scripts"
game=root/"Assembly-CSharp/Game1"
def edit(p,a,b):
 t=p.read_text(encoding="utf-8-sig")
 if t.count(a)!=1: raise RuntimeError((str(p),a,t.count(a)))
 p.write_text(t.replace(a,b),encoding="utf-8")
p=game/"LocalWorldActors.cs"
edit(p,"Npc.arrNpcTemplate = new NpcTemplate[Definitions.npcs.Length];",
"""Npc.arrNpcTemplate = new NpcTemplate[global::System.Math.Max(Definitions.npcs.Length, NroAchievementScreen.NpcTemplateId + 1)];""")
edit(p,"""                GameScr.vNpc.addElement(npc);
            }
            for (int i = 0; i < map.mobs.Length; i++) AddMob(map.mobs[i], i);""",
"""                GameScr.vNpc.addElement(npc);
            }
            if (map.id == NroAchievementScreen.AruMap)
            {
                const int type = NroAchievementScreen.NpcTemplateId;
                var model = Npc.arrNpcTemplate[49]; // Đường Tăng, original body and portrait.
                Npc.arrNpcTemplate[type] = new NpcTemplate
                {
                    npcTemplateId = type, name = "Sứ giả Thành tựu", headId = model.headId,
                    bodyId = model.bodyId, legId = model.legId, menu = Array.Empty<string[]>()
                };
                int x = NroAchievementScreen.AruX;
                int y = 432;
                if (!TileMap.tileTypeAt(x, y, 2)) y = LocalTraining.FindGround(x, 0).y;
                GameScr.vNpc.addElement(new Npc(GameScr.vNpc.size(), 0, x, y + 3, type, 4544));
            }
            for (int i = 0; i < map.mobs.Length; i++) AddMob(map.mobs[i], i);""")
edit(game/"LocalTraining.cs",
"""            InfoDlg.hide();
            LocalWorldCatalog.NpcSpawn npc = Array.Find(currentMap.npcs, item => item.typeId == npcId);""",
"""            InfoDlg.hide();
            if (npcId == NroAchievementScreen.NpcTemplateId && currentMap?.id == NroAchievementScreen.AruMap)
            {
                NroAchievementScreen.OpenFromNpc();
                return;
            }
            LocalWorldCatalog.NpcSpawn npc = Array.Find(currentMap.npcs, item => item.typeId == npcId);""")
p=root/"NroPortableSaveMenu.cs"
edit(p,"""    internal static bool BlocksGameplay => instance != null && (instance.opened || instance.picking);""",
"""    internal static bool BlocksGameplay => Game1.NroAchievementScreen.BlocksGameplay ||
        instance != null && (instance.opened || instance.picking);""")
edit(p,"        if (instance == null) return false;\n        if (BlocksGameplay) return true;",
"""        if (BlocksGameplay) return true;
        if (instance == null) return false;""")
edit(p,"        if (opened == value || picking) return;",
"""        if (opened == value || picking || (value && Game1.NroAchievementScreen.BlocksGameplay)) return;""")
target=game/"NroAchievementScreen.cs"
target.write_text(SCREEN_SOURCE,encoding="utf-8")
target.with_suffix(".cs.meta").write_text("fileFormatVersion: 2\nguid: 178e06ea721e4b2d8de64824feaab399\n", encoding="ascii")
PY_ACHIEVEMENT_SCREEN

cat > 'Assets/Scripts/Assembly-CSharp/Game1/NroAchievements.cs' <<'CS_NRO_ACHIEVEMENTS'
using System;
using System.Collections.Generic;
using System.Globalization;

namespace Game1
{
    internal static class NroAchievements
    {
        internal const int Reward = 100;
        internal sealed class Entry
        {
            internal readonly string Key, Title, Detail, Group, Kind;
            internal readonly long Target;
            internal readonly bool Distinct;
            private readonly HashSet<string> filter;
            internal Entry(string key, string title, string detail, string group, long target, string kind, string filterText, bool distinct)
            {
                Key = key; Title = title; Detail = detail; Group = group; Target = target; Kind = kind; Distinct = distinct;
                if (filterText != "*") filter = new HashSet<string>(filterText.Split('|'), StringComparer.Ordinal);
            }

            internal bool Matches(string parameter) => filter == null || filter.Contains(parameter);
        }

        // This optional array is stored in the existing Wallet record, alongside its gems.
        // Missing in legacy saves means an empty book (not a reset of any other game state).
        [Serializable]
        internal sealed class Progress
        {
            public string key;
            public long count;
            public string[] seen;
            public bool claimed;
        }

        private sealed class State
        {
            internal long Count;
            internal bool Claimed;
            internal HashSet<string> Seen;
        }

        internal static readonly Entry[] Entries = NroAchievementCatalog.Entries;
        private static readonly Dictionary<string, Entry> byKey = new Dictionary<string, Entry>(StringComparer.Ordinal);
        private static readonly Dictionary<string, List<Entry>> byKind = new Dictionary<string, List<Entry>>(StringComparer.Ordinal);

        static NroAchievements()
        {
            foreach (Entry entry in Entries)
            {
                byKey.Add(entry.Key, entry);
                if (!byKind.TryGetValue(entry.Kind, out List<Entry> bucket))
                {
                    bucket = new List<Entry>();
                    byKind.Add(entry.Kind, bucket);
                }
                bucket.Add(entry);
            }
        }

        private static bool ValidParameter(string parameter) => parameter != null && parameter.Length > 0 && parameter.Length <= 64;
        internal static string Id(int value) => value.ToString(CultureInfo.InvariantCulture);

        internal sealed class Book
        {
            private readonly Dictionary<string, State> states = new Dictionary<string, State>(StringComparer.Ordinal);
            private Progress[] cached;

            internal Book(Progress[] records)
            {
                if (records == null) return;
                foreach (Progress record in records)
                {
                    if (record == null || record.key == null || !byKey.TryGetValue(record.key, out Entry entry)) continue;
                    State state = GetOrCreate(entry);
                    state.Claimed |= record.claimed;
                    if (entry.Distinct)
                    {
                        if (record.seen == null) continue;
                        foreach (string parameter in record.seen)
                        {
                            if (state.Seen.Count >= entry.Target) break;
                            if (ValidParameter(parameter) && entry.Matches(parameter)) state.Seen.Add(parameter);
                        }
                    }
                    else state.Count = global::System.Math.Max(state.Count, global::System.Math.Max(0L, global::System.Math.Min(entry.Target, record.count)));
                }
            }

            private State GetOrCreate(Entry entry)
            {
                if (!states.TryGetValue(entry.Key, out State state))
                {
                    state = new State { Seen = entry.Distinct ? new HashSet<string>(StringComparer.Ordinal) : null };
                    states.Add(entry.Key, state);
                }
                return state;
            }

            internal long ValueOf(Entry entry)
            {
                if (entry == null || !states.TryGetValue(entry.Key, out State state)) return 0;
                if (state.Claimed) return entry.Target;
                return state.Seen != null ? state.Seen.Count : state.Count;
            }

            internal bool Claimed(Entry entry) => entry != null && states.TryGetValue(entry.Key, out State state) && state.Claimed;

            internal bool RecordEvent(string kind, string parameter, long count)
            {
                if (count <= 0 || string.IsNullOrEmpty(kind) || !byKind.TryGetValue(kind, out List<Entry> bucket)) return false;
                parameter = parameter ?? string.Empty;
                bool changed = false;
                foreach (Entry entry in bucket)
                {
                    if (!entry.Matches(parameter) || (entry.Distinct && !ValidParameter(parameter))) continue;
                    State state = GetOrCreate(entry);
                    if (state.Claimed) continue;
                    if (entry.Distinct)
                    {
                        if (state.Seen.Count < entry.Target && state.Seen.Add(parameter)) changed = true;
                    }
                    else if (state.Count < entry.Target)
                    {
                        state.Count += global::System.Math.Min(count, entry.Target - state.Count);
                        changed = true;
                    }
                }
                if (changed) cached = null;
                return changed;
            }

            internal bool BeginClaim(Entry entry)
            {
                if (entry == null || !byKey.TryGetValue(entry.Key, out Entry actual) || !ReferenceEquals(actual, entry)
                    || Claimed(entry) || ValueOf(entry) < entry.Target) return false;
                states[entry.Key].Claimed = true;
                cached = null;
                return true;
            }

            internal void RevertClaim(Entry entry)
            {
                if (states.TryGetValue(entry.Key, out State state)) state.Claimed = false;
                cached = null;
            }

            internal Progress[] Snapshot()
            {
                if (cached != null) return cached;
                var records = new List<Progress>(states.Count);
                foreach (Entry entry in Entries)
                {
                    if (!states.TryGetValue(entry.Key, out State state)) continue;
                    long count = state.Seen != null ? state.Seen.Count : state.Count;
                    if (count == 0 && !state.Claimed) continue;
                    string[] seen = null;
                    if (state.Seen != null)
                    {
                        seen = new string[state.Seen.Count];
                        state.Seen.CopyTo(seen);
                        Array.Sort(seen, StringComparer.Ordinal);
                    }
                    records.Add(new Progress { key = entry.Key, count = count, seen = seen, claimed = state.Claimed });
                }
                return cached = records.ToArray();
            }
        }

        internal static long Value(Entry entry) => LocalTraining.AchievementWallet?.AchievementBook.ValueOf(entry) ?? 0L;
        internal static bool IsClaimed(Entry entry) => LocalTraining.AchievementWallet?.AchievementBook.Claimed(entry) ?? false;
        internal static bool Claim(Entry entry) => LocalTraining.AchievementWallet?.TryClaimAchievement(entry) ?? false;

        internal static void Record(string kind, string parameter = "", long count = 1)
        {
            if (NroSaveCopy.PortableBootStaging) return;
            if (LocalTraining.AchievementWallet?.AchievementBook.RecordEvent(kind, parameter, count) == true &&
                kind != "training-ms")
                LocalTraining.RequestAchievementSave(); // Training already checkpoints every fifteen seconds.
        }
    }
}
CS_NRO_ACHIEVEMENTS
printf '%s\n' 'fileFormatVersion: 2' 'guid: fb87097ac4634daaa8e6f6de362973dc' > 'Assets/Scripts/Assembly-CSharp/Game1/NroAchievements.cs.meta'

cat > 'Assets/Scripts/Assembly-CSharp/Game1/NroAchievementCatalog.cs' <<'CS_NRO_ACHIEVEMENT_CATALOG'
namespace Game1
{
    internal static class NroAchievementCatalog
    {
        internal static readonly NroAchievements.Entry[] Entries = new NroAchievements.Entry[]
        {
            new NroAchievements.Entry("map0", "Miền Fide", "Ghé 8 bản đồ khác nhau tại miền fide.", "Đi xa", 8L, "map-visit", "63|64|65|66|67|68|69|70|71|72|73|74|75|76|77|79|80|81|82|83", true),
            new NroAchievements.Entry("map1", "Tương Lai", "Ghé 6 bản đồ khác nhau tại tương lai.", "Đi xa", 6L, "map-visit", "92|93|94|96|97|98|99|100|102|103", true),
            new NroAchievements.Entry("map2", "Miền Cold", "Ghé 6 bản đồ khác nhau tại miền cold.", "Đi xa", 6L, "map-visit", "105|106|107|108|109|110", true),
            new NroAchievements.Entry("world25", "Túi đầy dấu chân", "Ghé 25 bản đồ khác nhau.", "Đi xa", 25L, "map-visit", "*", true),
            new NroAchievements.Entry("world65", "Dấu chân khắp vũ trụ", "Ghé 65 bản đồ khác nhau.", "Đi xa", 65L, "map-visit", "*", true),
            new NroAchievements.Entry("three-planets", "Một vòng ba hành tinh", "Ghé đủ Trái Đất, Naméc và Xayda.", "Đi xa", 3L, "continent-visit", "0|1|2", true),
            new NroAchievements.Entry("visit114", "Chạm bến phi thuyền", "Ghé Cổng phi thuyền.", "Đi xa", 1L, "map-visit", "114", false),
            new NroAchievements.Entry("visit129", "Khán giả có vé", "Ghé Đại hội võ thuật.", "Đi xa", 1L, "map-visit", "129", false),
            new NroAchievements.Entry("visit126", "Đón tuyết ở Santa", "Ghé Thành phố Santa.", "Đi xa", 1L, "map-visit", "126", false),
            new NroAchievements.Entry("visit136", "Lối xuống hang sâu", "Ghé Hang Bạch Tuộc.", "Đi xa", 1L, "map-visit", "136", false),
            new NroAchievements.Entry("visit138", "Cập cảng cờ đen", "Ghé Cảng hải tặc.", "Đi xa", 1L, "map-visit", "138", false),
            new NroAchievements.Entry("visit140", "Vé đến Potaufeu", "Ghé Hang động Potaufeu.", "Đi xa", 1L, "map-visit", "140", false),
            new NroAchievements.Entry("visit165", "Lạc vào thần thoại", "Ghé Vùng đất thần thoại.", "Đi xa", 1L, "map-visit", "165", false),
            new NroAchievements.Entry("visit0", "Ghé lại quê Aru", "Ghé Làng Aru.", "Đi xa", 1L, "map-visit", "0", false),
            new NroAchievements.Entry("daily-ranger", "Bò Mộng đổi đề", "Nhận thưởng 5 nhiệm vụ ngày có mã khác nhau ở Bò Mộng.", "Hậu cần", 5L, "daily-claim", "*", true),
            new NroAchievements.Entry("visit42", "Vách núi quê nhà", "Ghé Vách núi Aru.", "Đi xa", 1L, "map-visit", "42", false),
            new NroAchievements.Entry("visit84", "Vị khách từ xa", "Ghé Siêu Thị.", "Đi xa", 1L, "map-visit", "84", false),
            new NroAchievements.Entry("planet0", "Người đi nhiều ở Trái Đất", "Ghé 6 bản đồ khác nhau trong vùng gốc của Trái Đất.", "Đi xa", 6L, "map-visit", "0|1|2|3|4|5|6|21|24|27|28|29|30|39|42|46|47|54|55|56|57|58|59|60|61|62", true),
            new NroAchievements.Entry("planet1", "Người đi nhiều ở Naméc", "Ghé 6 bản đồ khác nhau trong vùng gốc của Naméc.", "Đi xa", 6L, "map-visit", "7|8|9|10|11|12|13|22|25|31|32|33|34|40|43", true),
            new NroAchievements.Entry("planet2", "Người đi nhiều ở Xayda", "Ghé 6 bản đồ khác nhau trong vùng gốc của Xayda.", "Đi xa", 6L, "map-visit", "14|15|16|17|18|19|20|23|26|35|36|37|38|41|44|52|53", true),
            new NroAchievements.Entry("roster114", "Đội Cổng phi thuyền", "Hạ 4 boss khác nhau trong nhóm boss của Cổng phi thuyền.", "Săn boss", 4L, "boss-kill", "MABU_MAP|SUPER_BU|BU_TENK|DRABULA_TANG1", true),
            new NroAchievements.Entry("roster129", "Võ đài đợi người thắng", "Hạ 8 boss khác nhau trong nhóm boss của Đại hội võ thuật.", "Săn boss", 8L, "boss-kill", "SOI_HEC_QUYN|CHA_PA|DRACULA|VO_HINH|BONG_BANG|VUA_QUY_SATAN|THO_DAU_BAC|PON_PUT|CHAN_XU|TAU_PAY_PAY|YAMCHA|JACKY_CHUN|THIEN_XIN_HANG|THIEN_XIN_HANG_CLONE|LIU_LIU", true),
            new NroAchievements.Entry("roster138", "Bộ ba Cảng hải tặc", "Hạ 3 boss khác nhau trong nhóm boss của Cảng hải tặc.", "Săn boss", 3L, "boss-kill", "NAMI|CHOPPER|ROBIN", true),
            new NroAchievements.Entry("roster136", "Săn Hải tặc trong hang", "Hạ 3 boss khác nhau trong nhóm boss của Hang Bạch Tuộc.", "Săn boss", 3L, "boss-kill", "USOPP|FRANKY|BROOK", true),
            new NroAchievements.Entry("boss_super_bu", "Hết đường hợp thể", "Hạ Super Bư.", "Săn boss", 1L, "boss-kill", "SUPER_BU", false),
            new NroAchievements.Entry("boss_bu_tenk", "Chặn tên phá bĩnh", "Hạ Bư Tênk.", "Săn boss", 1L, "boss-kill", "BU_TENK", false),
            new NroAchievements.Entry("boss_drabula_tang1", "Nắm bóng trong tay", "Hạ Drabula.", "Săn boss", 1L, "boss-kill", "DRABULA_TANG1", false),
            new NroAchievements.Entry("boss_mabu_map", "Món ngọt để sau", "Hạ Mabư.", "Săn boss", 1L, "boss-kill", "MABU_MAP", false),
            new NroAchievements.Entry("boss_santa_claus", "Lễ hội dẹp quái", "Hạ Ông già Nôen.", "Săn boss", 1L, "boss-kill", "SANTA_CLAUS", false),
            new NroAchievements.Entry("boss_potaufeu_clone", "Bản sao đi sau", "Hạ Nhân bản Gohan.", "Săn boss", 1L, "boss-kill", "POTAUFEU_CLONE", false),
            new NroAchievements.Entry("boss_usopp", "Ống ngắm rơi rồi", "Hạ Usopp.", "Săn boss", 1L, "boss-kill", "USOPP", false),
            new NroAchievements.Entry("beam-underground", "Quét đường hầm", "Kết liễu 12 địch bằng Super Kame trong phó bản.", "Thử chiêu", 12L, "dungeon-skill-kill", "24", false),
            new NroAchievements.Entry("boss_brook", "Khúc nhạc xương", "Hạ Brook.", "Săn boss", 1L, "boss-kill", "BROOK", false),
            new NroAchievements.Entry("boss_nami", "Chớp tắt trên cảng", "Hạ Nami.", "Săn boss", 1L, "boss-kill", "NAMI", false),
            new NroAchievements.Entry("three-elixirs", "Ba bình tiếp sức", "Kích hoạt đủ ba vật phẩm Cuồng Nộ, Bổ Huyết và Giáp Xên.", "Hậu cần", 3L, "shop-boost", "381|382|384", true),
            new NroAchievements.Entry("boss_robin", "Một nghìn cánh tay", "Hạ Robin.", "Săn boss", 1L, "boss-kill", "ROBIN", false),
            new NroAchievements.Entry("boss_liu_liu", "Chiếc ghế đổi chủ", "Hạ Liu Liu.", "Săn boss", 1L, "boss-kill", "LIU_LIU", false),
            new NroAchievements.Entry("boss_vua_quy_satan", "Màn cuối của Quỷ vương", "Hạ Vua Quỷ Sa tăng.", "Săn boss", 1L, "boss-kill", "VUA_QUY_SATAN", false),
            new NroAchievements.Entry("boss_thien_xin_hang", "Ba mắt vẫn trượt", "Hạ Thiên Xin Hăng.", "Săn boss", 1L, "boss-kill", "THIEN_XIN_HANG", false),
            new NroAchievements.Entry("boss_jacky_chun", "Võ sư cuối buổi", "Hạ Jacky Chun.", "Săn boss", 1L, "boss-kill", "JACKY_CHUN", false),
            new NroAchievements.Entry("boss_soi_hec_quyn", "Răng nanh chạm đất", "Hạ Sói Hẹc Quyn.", "Săn boss", 1L, "boss-kill", "SOI_HEC_QUYN", false),
            new NroAchievements.Entry("dungeon-multi-tech", "Không một bài tủ", "Trong phó bản, kết liễu địch bằng 4 chiêu khác nhau.", "Thử chiêu", 4L, "dungeon-skill-kill", "*", true),
            new NroAchievements.Entry("boss_species", "Sổ mặt boss", "Hạ 25 loại boss khác nhau.", "Săn boss", 25L, "boss-kill", "*", true),
            new NroAchievements.Entry("boss_many", "Đêm dài săn boss", "Hạ 75 boss.", "Săn boss", 75L, "boss-kill", "*", false),
            new NroAchievements.Entry("dg1", "Về đích: Doanh trại Độc Nhãn", "Hoàn thành Doanh trại Độc Nhãn.", "Phó bản", 1L, "dungeon-clear", "1:0|1:110", false),
            new NroAchievements.Entry("dg2", "Về đích: Bản đồ kho báu", "Hoàn thành Bản đồ kho báu.", "Phó bản", 1L, "dungeon-clear", "2:0|2:110", false),
            new NroAchievements.Entry("dg3", "Về đích: Khí gas hủy diệt", "Hoàn thành Khí gas hủy diệt.", "Phó bản", 1L, "dungeon-clear", "3:0|3:110", false),
            new NroAchievements.Entry("dg4", "Về đích: Con đường rắn độc", "Hoàn thành Con đường rắn độc.", "Phó bản", 1L, "dungeon-clear", "4:0|4:110", false),
            new NroAchievements.Entry("dg5", "Về đích: Đại hội võ thuật", "Hoàn thành Đại hội võ thuật.", "Phó bản", 1L, "dungeon-clear", "5:0|5:110", false),
            new NroAchievements.Entry("dg6", "Về đích: Phi thuyền Babiday", "Hoàn thành Phi thuyền Babiday.", "Phó bản", 1L, "dungeon-clear", "6:0|6:110", false),
            new NroAchievements.Entry("dg7", "Về đích: Ngũ Hành Sơn", "Hoàn thành Ngũ Hành Sơn.", "Phó bản", 1L, "dungeon-clear", "7:0|7:110", false),
            new NroAchievements.Entry("dg8", "Về đích: Potaufeu", "Hoàn thành Potaufeu.", "Phó bản", 1L, "dungeon-clear", "8:0|8:110", false),
            new NroAchievements.Entry("dg9", "Về đích: Hành tinh ngục tù", "Hoàn thành Hành tinh ngục tù.", "Phó bản", 1L, "dungeon-clear", "9:0|9:110", false),
            new NroAchievements.Entry("dgall", "Sổ ải không trang trắng", "Hoàn thành đủ 9 phó bản khác nhau ở cấp thường.", "Phó bản", 9L, "dungeon-clear", "1:0|2:0|3:0|4:0|5:0|6:0|7:0|8:0|9:0", true),
            new NroAchievements.Entry("dgclean1", "Trại không cần cáng", "Hoàn thành Doanh trại Độc Nhãn mà không gục trong lượt đó.", "Phó bản", 1L, "dungeon-clear-no-knockout", "1:0|1:110", false),
            new NroAchievements.Entry("dgclean3", "Khí cạn, quân còn", "Hoàn thành Khí gas hủy diệt mà không gục trong lượt đó.", "Phó bản", 1L, "dungeon-clear-no-knockout", "3:0|3:110", false),
            new NroAchievements.Entry("dgclean4", "Đường rắn vững chân", "Hoàn thành Con đường rắn độc mà không gục trong lượt đó.", "Phó bản", 1L, "dungeon-clear-no-knockout", "4:0|4:110", false),
            new NroAchievements.Entry("dgclean5", "Đài võ không ngã", "Hoàn thành Đại hội võ thuật mà không gục trong lượt đó.", "Phó bản", 1L, "dungeon-clear-no-knockout", "5:0|5:110", false),
            new NroAchievements.Entry("dgclean6", "Rời tàu bằng hai chân", "Hoàn thành Phi thuyền Babiday mà không gục trong lượt đó.", "Phó bản", 1L, "dungeon-clear-no-knockout", "6:0|6:110", false),
            new NroAchievements.Entry("dgclean8", "Rời Potaufeu an toàn", "Hoàn thành Potaufeu mà không gục trong lượt đó.", "Phó bản", 1L, "dungeon-clear-no-knockout", "8:0|8:110", false),
            new NroAchievements.Entry("skill1", "Sóng xanh cổ điển", "Kết liễu 25 địch bằng Kamejoko.", "Thử chiêu", 25L, "skill-kill", "1", false),
            new NroAchievements.Entry("skillboss1", "Chốt trận bằng Kamejoko", "Kết liễu một boss bằng Kamejoko.", "Thử chiêu", 1L, "skill-boss-kill", "1", false),
            new NroAchievements.Entry("skill10", "Triệu kiếm xuống trận", "Kết liễu 30 địch bằng Vạn Kiếm Tu Tiên.", "Thử chiêu", 30L, "skill-kill", "10", false),
            new NroAchievements.Entry("skillboss10", "Chốt trận bằng Vạn Kiếm Tu Tiên", "Kết liễu một boss bằng Vạn Kiếm Tu Tiên.", "Thử chiêu", 1L, "skill-boss-kill", "10", false),
            new NroAchievements.Entry("skill20", "Kiếm không vội", "Kết liễu 18 địch bằng Dịch Chuyển Tức Thời.", "Thử chiêu", 18L, "skill-kill", "20", false),
            new NroAchievements.Entry("skillboss20", "Chốt trận bằng Dịch Chuyển Tức Thời", "Kết liễu một boss bằng Dịch Chuyển Tức Thời.", "Thử chiêu", 1L, "skill-boss-kill", "20", false),
            new NroAchievements.Entry("skill22", "Đỏ mưa trên ải", "Kết liễu 50 địch bằng Nhất Kiếm Khai Hoàng.", "Thử chiêu", 50L, "skill-kill", "22", false),
            new NroAchievements.Entry("skillboss22", "Chốt trận bằng Nhất Kiếm Khai Hoàng", "Kết liễu một boss bằng Nhất Kiếm Khai Hoàng.", "Thử chiêu", 1L, "skill-boss-kill", "22", false),
            new NroAchievements.Entry("skill24", "Xuyên hàng dọc", "Kết liễu 45 địch bằng Super Kame.", "Thử chiêu", 45L, "skill-kill", "24", false),
            new NroAchievements.Entry("skillboss24", "Chốt trận bằng Super Kame", "Kết liễu một boss bằng Super Kame.", "Thử chiêu", 1L, "skill-boss-kill", "24", false),
            new NroAchievements.Entry("skillmix", "Không chỉ một bài", "Kết liễu địch bằng 5 kỹ năng khác nhau.", "Thử chiêu", 5L, "skill-kill", "*", true),
            new NroAchievements.Entry("bosskill_skillmix", "Đổi chiêu hạ trùm", "Dùng 3 kỹ năng khác nhau để kết liễu boss.", "Thử chiêu", 3L, "skill-boss-kill", "*", true),
            new NroAchievements.Entry("dodge", "Lách vừa kịp", "Thực hiện 25 cú né hoàn hảo.", "Né đòn", 25L, "perfect-dodge", "*", false),
            new NroAchievements.Entry("counter", "Né rồi trả đòn", "Đánh trúng 15 đòn phản công sau né hoàn hảo.", "Né đòn", 15L, "counter-hit", "*", false),
            new NroAchievements.Entry("bean", "Đậu cứu nguy", "Dùng đậu thần 5 lần khi còn dưới 25% HP.", "Hậu cần", 5L, "panic-bean", "*", false),
            new NroAchievements.Entry("training_time", "Giữ nhịp tự luyện", "Tích lũy 30 phút tự luyện thực tế.", "Luyện tập", 1800000L, "training-ms", "*", false),
            new NroAchievements.Entry("pet_together", "Cùng đệ tử lên đường", "Để đệ tử kết liễu 40 quái.", "Đồng hành", 40L, "pet-kill", "*", false),
            new NroAchievements.Entry("pet_mix", "Đệ tử có sổ săn", "Để đệ tử kết liễu 8 loại quái khác nhau.", "Đồng hành", 8L, "pet-kill", "*", true),
            new NroAchievements.Entry("loot_god", "Đồ thần không nằm mãi dưới đất", "Nhặt 4 món Thần Linh rơi trên đất.", "Hậu cần", 4L, "loot", "555|556|562|563|561", false),
            new NroAchievements.Entry("loot_destroy", "Nặng tay nhặt báu", "Nhặt 2 món Hủy Diệt rơi trên đất.", "Hậu cần", 2L, "loot", "650|651|657|658|656", false),
            new NroAchievements.Entry("loot_mix", "Chiến lợi phẩm có gu", "Nhặt được 6 mẫu trang bị Thần Linh hoặc Hủy Diệt khác nhau.", "Hậu cần", 6L, "loot", "555|556|562|563|561|650|651|657|658|656", true),
            new NroAchievements.Entry("forge_any", "Lửa lò có công", "Nâng trang bị thành công 10 lần.", "Hậu cần", 10L, "forge", "*", false),
            new NroAchievements.Entry("forge_7", "Một lần rực lò", "Nâng thành công một món trang bị lên +7.", "Hậu cần", 1L, "forge", "7", false),
            new NroAchievements.Entry("mobpack0", "Tuần tra buổi sớm", "Hạ đủ 4 loại: Khủng long, Lợn lòi, Quỷ đất, Khủng long mẹ.", "Săn quái", 4L, "mob-kill", "1|2|3|4", true),
            new NroAchievements.Entry("mobpack1", "Thợ săn đường mòn", "Hạ đủ 4 loại: Lợn lòi mẹ, Quỷ đất mẹ, Thằn lằn bay, Phi long.", "Săn quái", 4L, "mob-kill", "5|6|7|8", true),
            new NroAchievements.Entry("mobpack2", "Sổ tay ngoài đồng", "Hạ đủ 4 loại: Quỷ bay, Thằn lằn mẹ, Phi long mẹ, Quỷ bay mẹ.", "Săn quái", 4L, "mob-kill", "9|10|11|12", true),
            new NroAchievements.Entry("mobpack3", "Vượt dải đất đá", "Hạ đủ 4 loại: Ốc mượn hồn, Ốc sên, Heo Xayda mẹ, Heo rừng.", "Săn quái", 4L, "mob-kill", "13|14|15|16", true),
            new NroAchievements.Entry("mobpack4", "Dò dấu chân lạ", "Hạ đủ 4 loại: Heo da xanh, Heo Xayda, Heo rừng mẹ, Heo xanh mẹ.", "Săn quái", 4L, "mob-kill", "17|18|19|20", true),
            new NroAchievements.Entry("mobpack5", "Một vòng vùng sâu", "Hạ đủ 4 loại: Alien, Bulon, Ukulele, Quỷ mập.", "Săn quái", 4L, "mob-kill", "21|22|23|24", true),
            new NroAchievements.Entry("mobpack6", "Đánh thức rừng", "Hạ đủ 4 loại: Tambourine, Drum, Akkuman, Thằn lằn bay 2.", "Săn quái", 4L, "mob-kill", "25|26|27|28", true),
            new NroAchievements.Entry("critical-mixer", "Gom ba vệt vàng", "Dùng 3 chiêu khác nhau để kết liễu địch bằng chí mạng.", "Thử chiêu", 3L, "crit-kill", "*", true),
            new NroAchievements.Entry("mobpack8", "Gác đường cũ", "Hạ đủ 4 loại: Quỷ địa ngục, Lính độc nhãn, Lính độc nhãn, Sói xám.", "Săn quái", 4L, "mob-kill", "33|34|35|36", true),
            new NroAchievements.Entry("mobpack9", "Tổ săn cơ động", "Hạ đủ 4 loại: Robot bay, Robot thép, Nappa, Soldier.", "Săn quái", 4L, "mob-kill", "37|38|39|40", true),
            new NroAchievements.Entry("close-shortcut", "Nắm đấm xuyên ải", "Kết liễu 15 địch trong phó bản bằng Kaioken cũ.", "Thử chiêu", 15L, "dungeon-skill-kill", "9", false),
            new NroAchievements.Entry("mobpack11", "Đội tiên phong", "Hạ đủ 4 loại: Quỷ đầu vàng, Quỷ da tím, Quỷ già, Cá sấu.", "Săn quái", 4L, "mob-kill", "45|46|47|48", true),
            new NroAchievements.Entry("safety-armor", "Ba lần có giáp", "Kích hoạt Giáp Xên 3 lần thành công, không tính lúc thuốc đang còn hiệu lực.", "Hậu cần", 3L, "shop-boost", "384", false),
            new NroAchievements.Entry("mobpack13", "Bỏ túi bốn dấu", "Hạ đủ 4 loại: Lính vũ trụ, Khỉ lông đen, Khỉ giáp sắt, Khỉ lông đỏ.", "Săn quái", 4L, "mob-kill", "53|54|55|56", true),
            new NroAchievements.Entry("tactical-finisher", "Đao phản công", "Sau né hoàn hảo, kết liễu 5 địch bằng đòn phản công.", "Né đòn", 5L, "counter-kill", "*", false),
            new NroAchievements.Entry("boss-move-response", "Ngắt nhịp bằng nắm đấm", "Né hoàn hảo rồi kết liễu địch bằng phản công Kaioken.", "Né đòn", 1L, "counter-kill", "9", false),
            new NroAchievements.Entry("ceiling-hit", "Chớp vàng sau màn nước", "Kết liễu địch bằng đòn chí mạng của Dịch Chuyển Tức Thời.", "Thử chiêu", 1L, "crit-kill", "20", false),
        };
    }
}
CS_NRO_ACHIEVEMENT_CATALOG
printf '%s\n' 'fileFormatVersion: 2' 'guid: 87d5bb46900445099ca8b3b7b62edaa0' > 'Assets/Scripts/Assembly-CSharp/Game1/NroAchievementCatalog.cs.meta'

# Living World simulation: persistent local profile, training and ranking.

python3 - "$PWD" <<'PY_NRO_LIVING_CORE'
from pathlib import Path
import sys
g=Path(sys.argv[1])/'Assets/Scripts/Assembly-CSharp/Game1'
def once(f,a,b):
    p=g/f
    s=p.read_text(encoding='utf-8')
    if s.count(a)!=1:raise SystemExit('Living World core anchor failed: '+f+' '+a[:100])
    p.write_text(s.replace(a,b,1),encoding='utf-8')
once('OfflineEconomy.cs','''            public NroAchievements.Progress[] achievements;''','''            public NroAchievements.Progress[] achievements;
            public OfflineLivingWorld.SaveData livingWorld;''')
once('OfflineEconomy.cs','''        internal NroAchievements.Book AchievementBook { get; private set; }''','''        internal NroAchievements.Book AchievementBook { get; private set; }
        internal OfflineLivingWorld.Session LivingWorld { get; private set; }''')
once('OfflineEconomy.cs','''            AchievementBook = new NroAchievements.Book(wallet.achievements);''','''            AchievementBook = new NroAchievements.Book(wallet.achievements);
            LivingWorld = new OfflineLivingWorld.Session(wallet.livingWorld, DateTime.UtcNow.Ticks);''')
once('OfflineEconomy.cs','''            wallet.achievements = AchievementBook.Snapshot();
            NroSaveCopy.SetGameString(saveKey, JsonUtility.ToJson(wallet));''','''            wallet.achievements = AchievementBook.Snapshot();
            wallet.livingWorld = LivingWorld.Snapshot();
            NroSaveCopy.SetGameString(saveKey, JsonUtility.ToJson(wallet));''')
once('LocalTraining.cs','''        internal static OfflineEconomy AchievementWallet => playing ? economy : null;''','''        internal static OfflineEconomy AchievementWallet => playing ? economy : null;
        internal static bool CanShowLivingActors(int mapId) => playing && economy != null &&
            currentMap != null && currentMap.id == mapId && currentMap.configOk && currentMap.width >= 20 &&
            currentMap.kind != 1 && mapId != 42 && mapId != 43 && mapId != 44 && mapId != 51 &&
            !InDungeon && !Flying && pendingMap == null && !WaitingForRevive;''')
PY_NRO_LIVING_CORE

cat > 'Assets/Scripts/Assembly-CSharp/Game1/OfflineLivingWorld.cs' <<'CS_NRO_LIVING_CORE'
using System;
using System.Collections.Generic;
using UnityEngine;

namespace Game1
{
    /// Simulated players only. The Wallet saves this world with the local character;
    /// no server, player identifiers, market or network service is involved.
    internal static class OfflineLivingWorld
    {
        private const int MaxVisible = 3;
        private const long MaxStrength = 100000000000000L;
        private const long StepTicks = 120L * TimeSpan.TicksPerSecond;
        private const long MaxCatchUp = 4L * TimeSpan.TicksPerHour;
        private const long SocialCap = 1000000;

        internal sealed class Profile
        {
            internal readonly string Id, Name, Personality, Activity, Role;
            internal readonly string[] Gear;
            internal readonly long Power;
            internal readonly bool Friend, IsPlayer;
            internal readonly int Wins, ActorId, Look, MapId, BodyPart, LegPart;

            internal Profile(string id, string name, string personality, string activity, string role,
                string[] gear, long power, bool friend, bool isPlayer, int wins, int actorId, int look, int mapId, int bodyPart=-1, int legPart=-1)
            {
                Id=id; Name=name; Personality=personality; Activity=activity; Role=role; Gear=gear;
                Power=power; Friend=friend; IsPlayer=isPlayer; Wins=wins; ActorId=actorId; Look=look; MapId=mapId; BodyPart=bodyPart; LegPart=legPart;
            }
        }

        private sealed class GearSet
        {
            internal readonly int Body, Legs;
            internal readonly string[] Names;
            internal GearSet(int body,int legs,params string[] names) { Body=body; Legs=legs; Names=names; }
        }
        // Authentic equipped items/body/leg parts from the bundled offline shops for each race and gear tier.
        private static readonly GearSet[,] Clothing={
            { new GearSet(14,15,"Áo vải 3 lỗ","Quần vải đen","Găng vải đen","Giầy nhựa"),
              new GearSet(65,66,"Áo vải Kame","Quần vải Kame","Găng vải Kame","Giày nhựa Kame"),
              new GearSet(155,156,"Áo bạc Goku","Quần bạc Goku","Găng bạc Goku","Giày bạc Goku") },
            { new GearSet(10,11,"Áo sợi len","Quần sợi len","Găng sợi len","Giầy sợi len"),
              new GearSet(67,68,"Áo choàng len","Quần len cứng","Găng len cứng","Giày nhựa cứng"),
              new GearSet(149,150,"Áo sắt Tron","Quần sắt Tron","Găng sắt Tron","Giày sắt Tron") },
            { new GearSet(16,17,"Áo vải thô","Quần vải thô","Găng vải thô","Giầy vải thô"),
              new GearSet(69,70,"Áo giáp bạc","Quần giáp bạc","Găng bạc","Giày bạc"),
              new GearSet(147,148,"Áo lông đỏ","Quần lông đỏ","Găng lông đỏ","Giày lông đỏ") }
        };

        private sealed class Citizen
        {
            internal readonly string Name, Personality, Role;
            internal readonly int Look;
            internal readonly long InitialPower;
            internal readonly int[] Route;
            internal Citizen(string name, string personality, string role, int look, long initial, int[] route)
            { Name=name; Personality=personality; Role=role; Look=look; InitialPower=initial; Route=route; }
        }

        private static readonly int[] EarthRoad={0,1,2,3,4,5,6,27,28,29,30};
        private static readonly int[] NamekRoad={7,8,9,11,12,13,10,31,32,33,34};
        private static readonly int[] SaiyaRoad={14,15,16,17,18,20,19,35,36,37,38};
        private static readonly int[] FideRoad={63,65,66,67,68,69,70,71,72,73,75,77,79,80,82};
        private static readonly int[] ColdRoad={105,106,107,108,109,110};
        private static readonly int[] FutureRoad={92,93,94,96,97,98,99,100,104};
        private static readonly int[] TournamentRoad={114,129,126,103,104};
        private static readonly Citizen[] Citizens = {
            new Citizen("Mây Nhỏ",       "Hoà đồng, thích rủ đi chung",    "trainer", 0,     90000, EarthRoad),
            new Citizen("Kha Mộc",       "Kiên nhẫn, hay săn đồ rơi",      "collector",1,   155000, EarthRoad),
            new Citizen("Nắng Lạc",      "Thích ghé đường mới",            "traveler",2,   285000, EarthRoad),
            new Citizen("Hạ Mực",        "Ham đấu giao hữu",               "challenger",3, 610000, EarthRoad),
            new Citizen("Lá Cọ",         "Ít nói, luyện tập đều đặn",       "trainer",2,   890000, NamekRoad),
            new Citizen("Khoai Tím",     "Thận trọng, mê sưu tầm",          "collector",0, 1170000, NamekRoad),
            new Citizen("Sen Xanh",      "Bình tĩnh, thích đi xa",          "traveler",1,  1800000, NamekRoad),
            new Citizen("Rêu Bạc",       "Thích so tài nhưng chơi đẹp",     "challenger",3,2450000, NamekRoad),
            new Citizen("Bão Cát",       "Nóng tính, hay săn trùm",         "hunter",3,    4200000, SaiyaRoad),
            new Citizen("Vân Đá",        "Kỷ luật, luyện đều từng trận",    "trainer",1,   6100000, SaiyaRoad),
            new Citizen("Vũ Lửa",        "Dễ kết bạn, không ngại thua",     "challenger",2,7800000, SaiyaRoad),
            new Citizen("Mảnh Sao",      "Ưa nhặt chiến lợi phẩm",          "collector",0, 9700000, SaiyaRoad),
            new Citizen("Lam Tiễn",      "Cạnh tranh, ưu tiên boss",        "hunter",0,   13800000, FideRoad),
            new Citizen("Tiểu Vũ",       "Bền bỉ, chuyên dụ quái",          "trainer",3,  20800000, FideRoad),
            new Citizen("Mực Đêm",       "Thích khám phá ngoài tuyến",      "traveler",2, 38100000, FideRoad),
            new Citizen("Đốm Lửa",       "Tỉ mỉ, nhặt và nâng đồ",           "collector",1,52000000, FideRoad),
            new Citizen("Tuyết Lam",     "Điềm tĩnh, chờ đúng lúc mới đánh","hunter",1,   85000000, ColdRoad),
            new Citizen("Cá Băng",       "Vui vẻ, mê đặt chân tới nơi lạ",  "traveler",0,115000000, ColdRoad),
            new Citizen("Diệp Tương Lai","Hay phân tích đòn đối thủ",      "challenger",2,175000000, FutureRoad),
            new Citizen("Thợ Đồng Hồ",   "Cẩn thận, thích đồ khó kiếm",     "collector",3,260000000, FutureRoad),
            new Citizen("Kiếm Hạo",      "Hiếu thắng, ghé võ đài thường",   "hunter",3,   510000000, TournamentRoad),
            new Citizen("Ngân Mộc",      "Thân thiện, săn trùm thuần thục", "hunter",2,   730000000, TournamentRoad),
            new Citizen("Tàn Phong",     "Trầm tính, đánh có tính toán",    "challenger",1,925000000, TournamentRoad),
            new Citizen("Hạc Đêm",       "Điềm đạm, không bỏ cuộc",         "trainer",0,  1400000000, TournamentRoad)
        };

        [Serializable]
        internal sealed class CitizenSave
        {
            public int index, map, kills, loot, travels, wins, played;
            public long power;
            public bool friend;
        }

        [Serializable]
        internal sealed class SaveData
        {
            public long clock;
            public CitizenSave[] citizens;
        }

        internal sealed class Session
        {
            private readonly SaveData data;
            private readonly CitizenSave[] citizens;
            private readonly Profile[] visible = new Profile[MaxVisible];
            private static readonly Profile[] NoProfiles=Array.Empty<Profile>();
            private Profile[] visibleSnapshot=NoProfiles;
            private int activeMap=-1;
            private double nextPresenceUpdate;
            private double nextClockCheck;
            private double nextSave;
            private bool dirty;
            private long nextArrivalUtc;

            internal Session(SaveData saved, long now)
            {
                citizens=new CitizenSave[Citizens.Length];
                if (saved?.citizens != null)
                {
                    foreach (CitizenSave c in saved.citizens)
                    {
                        if (c == null || c.index < 0 || c.index >= citizens.Length || citizens[c.index] != null) continue;
                        if (c.map < 0 || c.map > 32767) c.map=Citizens[c.index].Route[0];
                        c.power=Cap(c.power, Citizens[c.index].InitialPower, MaxStrength);
                        c.kills=(int)Cap(c.kills,0,SocialCap); c.loot=(int)Cap(c.loot,0,SocialCap);
                        c.travels=(int)Cap(c.travels,0,SocialCap); c.played=(int)Cap(c.played,0,SocialCap);
                        c.wins=(int)Cap(c.wins,0,c.played);
                        citizens[c.index]=c;
                    }
                }
                for (int i=0;i<citizens.Length;i++) if (citizens[i] == null)
                {
                    Citizen d=Citizens[i];
                    int origin=i<4 ? 0 : ((i%4)<2 ? 0 : global::System.Math.Min(2,d.Route.Length-1));
                    citizens[i]=new CitizenSave { index=i, map=d.Route[origin], power=d.InitialPower };
                }
                data=new SaveData { clock=saved == null || saved.clock <= 0 ? now : Cap(saved.clock,0,DateTime.MaxValue.Ticks), citizens=citizens };
                Simulate(now,-1);
            }

            internal SaveData Snapshot()
            {
                dirty=false;
                return data;
            }

            internal bool TakeDue(double realtime)
            {
                if (!dirty || realtime<nextSave) return false;
                nextSave=realtime+45d;
                return true;
            }

            private static long Cap(long value,long min,long max) => global::System.Math.Max(min,global::System.Math.Min(max,value));
            private static void Increment(ref int value) { if(value<SocialCap) value++; }
            private static uint Mix(uint x)
            {
                unchecked { x^=x>>16; x*=0x7feb352dU; x^=x>>15; x*=0x846ca68bU; return x^(x>>16); }
            }

            internal bool Simulate(long now,int keptMap)
            {
                now=Cap(now,0,DateTime.MaxValue.Ticks);
                if(now<=data.clock) return false; // No growth or rewind if the local clock goes back.
                long raw=now-data.clock;
                if(raw<StepTicks) return false;
                long steps=Cap(raw,0,MaxCatchUp)/StepTicks;
                data.clock=now-raw%StepTicks;
                for(int i=0;i<citizens.Length;i++)
                {
                    CitizenSave c=citizens[i]; Citizen d=Citizens[i];
                    long rate=global::System.Math.Min(2600000L,150L+d.InitialPower/2200L+d.Look*850L);
                    if(d.Role=="trainer") rate=rate*5/4;
                    c.power=Cap(c.power+steps*rate,d.InitialPower,MaxStrength);
                    // Keep currently rendered characters stable between short ticks.
                    if(c.map!=keptMap && steps>0 && d.Route.Length>1)
                    {
                        int location=Array.IndexOf(d.Route,c.map);
                        uint day=unchecked((uint)(data.clock/StepTicks));
                        uint wave=Mix(day+(uint)(i+1)*17U);
                        if(steps>=4 || wave%5==0)
                            c.map=d.Route[(location+1+(int)(wave%(uint)global::System.Math.Min(3,d.Route.Length)))%d.Route.Length];
                    }
                }
                dirty=true;
                return true;
            }

            internal Profile[] Visible(int map,long now,double realtime)
            {
                if (map<0) return NoProfiles;
                if (realtime>=nextClockCheck)
                {
                    nextClockCheck=realtime+3d;
                    Simulate(now,map);
                }
                if(map==activeMap && realtime<nextPresenceUpdate) return visibleSnapshot;
                bool entering=activeMap!=map;
                activeMap=map;
                nextPresenceUpdate=realtime+2d;
                int count=0;
                for(int i=0;i<citizens.Length && count<MaxVisible;i++)
                    if(citizens[i].map==map) visible[count++]=Build(citizens[i]);
                // Arrivals are deterministic comings and goings, not a second duplicate
                // actor. Reuse one actual roster member and persist its destination.
                if(count<2 && (entering || now>=nextArrivalUtc))
                {
                    int budget=count==0?2:1;
                    int start=(int)(Mix(unchecked((uint)map + (uint)(data.clock / StepTicks))) % (uint)citizens.Length);
                    for(int j=0;j<citizens.Length && budget>0;j++)
                    {
                        int i=(start+j)%citizens.Length;
                        var c=citizens[i]; var d=Citizens[i];
                        if(c.map==map || (j<citizens.Length/2 && Array.IndexOf(d.Route,map)<0)) continue;
                        c.map=map;
                        Increment(ref c.travels);
                        visible[count++]=Build(c);
                        budget--;
                    }
                    nextArrivalUtc=now+10L*TimeSpan.TicksPerSecond;
                    dirty=true;
                }
                if(count==0) return visibleSnapshot=NoProfiles;
                var result=new Profile[count];
                Array.Copy(visible,result,count);
                return visibleSnapshot=result;
            }

            internal Profile ProfileById(string id)
            {
                if(!TryIndex(id,out int index)) return null;
                return Build(citizens[index]);
            }
            internal Profile[] Ranking(Profile player)
            {
                var list=new Profile[citizens.Length+(player==null?0:1)];
                for(int i=0;i<citizens.Length;i++) list[i]=Build(citizens[i]);
                if(player!=null)list[list.Length-1]=player;
                Array.Sort(list,(a,b)=>{
                    int order=b.Power.CompareTo(a.Power);
                    return order!=0 ? order : string.CompareOrdinal(a.Id,b.Id);
                });
                return list;
            }

            private static bool TryIndex(string id,out int index)
            {
                index=-1;
                return id!=null && id.StartsWith("wanderer-",StringComparison.Ordinal) &&
                    int.TryParse(id.Substring(9),out index) && index>=0 && index<Citizens.Length &&
                    id=="wanderer-"+index;
            }

            internal bool Befriend(string id,out string message,out bool changed)
            {
                changed=false;
                if(!TryIndex(id,out int i)){message="Không tìm thấy người chơi mô phỏng.";return false;}
                var c=citizens[i]; var d=Citizens[i];
                if(c.friend){message="Bạn và "+d.Name+" đã là bạn.";return true;}
                c.friend=true;
                dirty=true;
                nextPresenceUpdate=0;
                changed=true;
                message=d.Name+" đã đồng ý kết bạn.";
                return true;
            }

            internal void Record(string id,string action)
            {
                if(!TryIndex(id,out int i))return;
                CitizenSave c=citizens[i]; Citizen d=Citizens[i];
                long reward=0;
                switch(action)
                {
                    case "kill": Increment(ref c.kills); reward=250L+c.power/11500L; break;
                    case "pickup": Increment(ref c.loot); reward=120L+c.power/40000L; break;
                    case "boss": reward=70L+c.power/90000L; break;
                    case "travel":
                        Increment(ref c.travels);
                        int from=Array.IndexOf(d.Route,c.map);
                        c.map=d.Route[(from+1)%d.Route.Length];
                        nextPresenceUpdate=0;
                        break;
                    default: return; // Ordinary hit pulses never write a save.
                }
                c.power=Cap(c.power+reward,d.InitialPower,MaxStrength);
                dirty=true;
            }

            internal bool DuelResult(string id,bool playerWon,bool draw=false)
            {
                if(!TryIndex(id,out int i))return false;
                CitizenSave c=citizens[i];
                Increment(ref c.played);
                if(!playerWon && !draw)Increment(ref c.wins);
                c.power=Cap(c.power+(draw?100L:playerWon?80L:200L),Citizens[i].InitialPower,MaxStrength);
                dirty=true;
                nextPresenceUpdate=0;
                return true;
            }

            private static Profile Build(CitizenSave c)
            {
                Citizen d=Citizens[c.index];
                int tier=c.loot>=20 || c.power>=500000000 ? 2 : c.loot>=4 || c.power>=2000000 ? 1 : 0;
                int look=(d.Look + c.index/4*2)%9;
                var gear=Clothing[look%3,tier];
                string activity=d.Role=="hunter"?"Săn boss":d.Role=="traveler"?"Đi thăm map":d.Role=="collector"?"Săn nhặt đồ":d.Role=="challenger"?"Tìm bạn giao hữu":"Luyện quái";
                return new Profile("wanderer-"+c.index,d.Name,d.Personality,activity,d.Role,
                    gear.Names,Cap(c.power + c.power*tier/25L,0,MaxStrength),c.friend,false,c.wins,
                    -20000-c.index,look,c.map,gear.Body,gear.Legs);
            }
        }

        private static readonly Dictionary<Char,string> Presence=new Dictionary<Char,string>();
        private static string duelCandidate;
        private static Session World => LocalTraining.AchievementWallet?.LivingWorld;
        internal static bool DuelActive => OfflineLivingDuel.Active;
        internal static Profile ProfileFor(string id) => World?.ProfileById(id);
        internal static bool IsActor(Char actor) => actor!=null &&
            (Presence.ContainsKey(actor) || (actor.charID<=-20000 && actor.charID > -20000-Citizens.Length));

        internal static Profile[] VisibleRoster(int mapId)
        {
            var world=World;
            if(world==null || !LocalTraining.CanShowLivingActors(mapId))return Array.Empty<Profile>();
            double at=Time.realtimeSinceStartupAsDouble;
            var result=world.Visible(mapId,DateTime.UtcNow.Ticks,at);
            if(world.TakeDue(at))LocalTraining.RequestAchievementSave();
            return result;
        }

        internal static void SetPresence(Char actor,string id)
        {
            if(actor!=null && ProfileFor(id)!=null)Presence[actor]=id;
        }
        internal static void RemovePresence(Char actor) { if(actor!=null)Presence.Remove(actor); }
        internal static void ClearPresence() { Presence.Clear(); duelCandidate=null; }

        internal static bool TryGetProfile(Char actor,out Profile profile)
        {
            profile=null;
            if(actor==null || World==null || !Presence.TryGetValue(actor,out string id))return false;
            profile=ProfileFor(id);
            return profile!=null && profile.MapId==TileMap.mapID && LocalTraining.CanShowLivingActors(TileMap.mapID);
        }

        private static bool Present(string id)
        {
            foreach(var pair in Presence)
                if(pair.Value==id && TryGetProfile(pair.Key,out _))return true;
            return false;
        }

        internal static bool TryInviteFriend(string id,out string message)
        {
            var world=World;
            if(world==null || !Present(id)){message="Người chơi này không đứng ở map hiện tại.";return false;}
            bool ok=world.Befriend(id,out message,out bool changed);
            if(changed)LocalTraining.RequestAchievementSave();
            return ok;
        }

        internal static bool TryInviteDuel(string id,out string message)
        {
            var profile=ProfileFor(id);
            if(profile==null || !Present(id) || !LocalTraining.CanOpenSaveOverlay())
            {message="Hãy gặp người chơi AI ở nơi an toàn, ngoài giao chiến.";return false;}
            if(!OfflineLivingDuel.TryOpen(profile,out message))return false;
            duelCandidate=id;
            return true;
        }

        internal static void RecordDuelResult(string id,bool playerWon,bool draw=false)
        {
            if(duelCandidate==null || duelCandidate!=id)return;
            duelCandidate=null;
            if(World?.DuelResult(id,playerWon,draw)==true) LocalTraining.RequestAchievementSave();
        }

        internal static void RecordAction(string id,string action)
        {
            if(LocalTraining.CanShowLivingActors(TileMap.mapID))World?.Record(id, action);
        }

        internal static Profile[] GetRanking()
        {
            var world=World;
            var player=Char.myCharz();
            if(world==null || player==null)return Array.Empty<Profile>();
            var gear=new List<string>(5);
            if(player.arrItemBody!=null)
                foreach(var item in player.arrItemBody)
                {
                    string name=item?.template?.name;
                    if(!string.IsNullOrEmpty(name))gear.Add(name);
                    if(gear.Count==5)break;
                }
            return world.Ranking(new Profile("player",player.cName,"Bạn","Đang chơi","player",
                gear.ToArray(),global::System.Math.Max(0,player.cPower),false,true,0,player.charID,0,TileMap.mapID));
        }
    }
}
CS_NRO_LIVING_CORE
printf '%s\n' 'fileFormatVersion: 2' 'guid: abad40c4f3224df388d477f8602ec660' > 'Assets/Scripts/Assembly-CSharp/Game1/OfflineLivingWorld.cs.meta'

python3 - "$PWD" <<'PY_NRO_LIVING_COMBAT'
from pathlib import Path
import sys
root=Path(sys.argv[1])
game=root/'Assets/Scripts/Assembly-CSharp/Game1'
def edit(file,*pairs):
 p=game/file
 b=p.read_bytes()
 eol='\r\n' if b'\r\n' in b else '\n'
 s=b.decode().replace('\r\n','\n')
 for a,v in pairs:
  assert s.count(a)==1,(file,a[:80],s.count(a))
  s=s.replace(a,v,1)
 p.write_bytes(s.replace('\n',eol).encode())

edit('OfflineCampaign.cs',('''        internal void Defeat(int map, int mob, string boss, bool arena)''','''        internal bool ProtectLivingWorldMob(int mob)
        {
            var step = Step;
            if (step != null && (step.kind == "m" || step.kind == "d") && step.values.Contains(mob))
                return true;
            // Do not expire a quest or change save state just because an AI is searching.
            var daily = Daily;
            DateTime today = DateTime.Now;
            return daily != null && progress.day == today.Year * 1000 + today.DayOfYear &&
                daily.mob == mob && progress.dailyDone < progress.dailyTarget;
        }

        internal void Defeat(int map, int mob, string boss, bool arena)'''))
edit('LocalTraining.cs',('''        internal static void MarkDungeonDirty() => dungeons?.MarkDirty();''','''        internal static void MarkDungeonDirty() => dungeons?.MarkDirty();

        private static bool CanLivingWorldFight =>
            CanShowLivingActors(TileMap.mapID) && !TeleportSwordCasting;

        internal static bool LivingPlayerFocus(Mob mob) => Char.myCharz()?.mobFocus == mob;

        internal static bool ProtectLivingWorldMob(int template) =>
            campaign?.ProtectLivingWorldMob(template) == true;

        internal static Mob FindLivingTarget(int actorId, int x, int y, bool wantsBoss) =>
            CanLivingWorldFight ? actors?.FindLivingTarget(actorId, x, y, wantsBoss) : null;

        internal static bool AttackFromLiving(int actorId, Mob mob, int x, int y, long damage, out bool killed)
        {
            killed = false;
            return CanLivingWorldFight && actors != null &&
                actors.AttackFromLiving(actorId, mob, x, y, damage, out killed);
        }

        internal static void ReleaseLivingTarget(int actorId, Mob mob) =>
            actors?.ReleaseLivingTarget(actorId, mob);

        internal static bool KeepsLivingMobDefeated(Mob mob) =>
            playing && actors?.KeepsLivingMobDefeated(mob) == true;'''),
('''            long damageDealt = global::System.Math.Min(target.hp, damage);''','''            if (damage > 0) actors.ClaimLivingMobForPlayer(target);
            long damageDealt = global::System.Math.Min(target.hp, damage);'''))

edit('LocalWorldActors.cs',('''            internal int patrol = 1;''','''            internal int patrol = 1;
            internal int livingOwner;
            internal float livingLeaseUntil;
            internal bool humanClaimed, livingDefeated;
            internal long livingMobChip;'''),
('''        private static bool HasQuestPrerequisiteSummons(Actor actor) =>''','''        private const float LivingLease = 3.5f;
        private const long LivingSearchRadius = 420L;
        private const long LivingReach = 200L;
        private const long LivingVertical = 56L;

        private static long LivingBossFloor(long maxHp) => maxHp - maxHp / 4L;

        private bool LivingEligible(Actor actor, int owner, bool wantsBoss, float now)
        {
            Mob mob = actor.mob;
            if (dungeonStage != null || actor == drill || actor.damage <= 0 ||
                actor.respawnAt != 0f || actor.livingDefeated || actor.humanClaimed ||
                actor.engaged || actor.target != null || actor.warningUntil != 0f ||
                mob.status == 0 || mob.status == 1 || mob.hp <= 0L ||
                mob.templateId == 0 || mob.templateId == 82 || LocalTraining.TeleportSwordLocks(mob) || LocalTraining.LivingPlayerFocus(mob))
                return false;
            if (mob.isBoss != wantsBoss || (actor.livingOwner != 0 &&
                actor.livingOwner != owner && actor.livingLeaseUntil > now))
                return false;
            return wantsBoss ? mob.hp > LivingBossFloor(mob.maxHp) :
                !LocalTraining.ProtectLivingWorldMob(mob.templateId);
        }

        internal Mob FindLivingTarget(int owner, int x, int y, bool wantsBoss)
        {
            if (owner >= 0) return null;
            float now = LocalTraining.Focus.Clock;
            Actor best = null;
            long distance = LivingSearchRadius * LivingSearchRadius + 1L;
            foreach (Actor candidate in actors)
            {
                if (!LivingEligible(candidate, owner, wantsBoss, now)) continue;
                long dx = (long)candidate.mob.x - x, dy = (long)candidate.mob.y - y;
                if (global::System.Math.Abs(dx) > LivingSearchRadius ||
                    global::System.Math.Abs(dy) > LivingVertical) continue;
                long next = dx * dx + 4L * dy * dy;
                if (next >= distance) continue;
                best = candidate;
                distance = next;
            }
            if (best == null) return null;
            foreach (Actor candidate in actors)
                if (candidate != best && candidate.livingOwner == owner)
                    candidate.livingOwner = 0;
            best.livingOwner = owner;
            best.livingLeaseUntil = now + LivingLease;
            return best.mob;
        }

        internal void ReleaseLivingTarget(int owner, Mob mob)
        {
            if (owner < 0 && mob != null && Contains(mob) && actors[mob.mobId].livingOwner == owner)
                actors[mob.mobId].livingOwner = 0;
        }

        internal bool KeepsLivingMobDefeated(Mob mob) =>
            mob != null && Contains(mob) && actors[mob.mobId].livingDefeated;

        internal void ClaimLivingMobForPlayer(Mob mob)
        {
            Actor actor = actors[mob.mobId];
            actor.humanClaimed = true;
            actor.livingOwner = 0;
            // Preserve effective damage/lifesteal when entering a normal AI fight.
            // Boss chip remains visible as assistance, while bosses always need a real finisher.
            if (!mob.isBoss && actor.livingMobChip > 0L)
                mob.hp += global::System.Math.Min(actor.livingMobChip, global::System.Math.Max(0L, mob.maxHp - mob.hp));
            actor.livingMobChip = 0L;
        }

        internal bool AttackFromLiving(int owner, Mob mob, int x, int y, long damage, out bool killed)
        {
            killed = false;
            if (owner >= 0 || mob == null || damage <= 0L || !Contains(mob)) return false;
            Actor actor = actors[mob.mobId];
            float now = LocalTraining.Focus.Clock;
            if (actor.livingOwner != owner || actor.livingLeaseUntil <= now ||
                !LivingEligible(actor, owner, mob.isBoss, now) ||
                global::System.Math.Abs((long)mob.x - x) > LivingReach ||
                global::System.Math.Abs((long)mob.y - y) > LivingVertical)
                return false;
            long floor = mob.isBoss ? LivingBossFloor(mob.maxHp) : 0L;
            long perHit = global::System.Math.Max(1L, mob.maxHp / (mob.isBoss ? 40L : 3L));
            long landed = global::System.Math.Min(global::System.Math.Min(damage, perHit), mob.hp - floor);
            if (landed <= 0L) return false;
            actor.livingLeaseUntil = now + LivingLease;
            mob.hp -= landed;
            mob.updateHp_bar();
            if (!mob.isBoss) actor.livingMobChip += landed;
            if (mob.hp != 0L) return true;

            // Do not route these through ApplyLocalHit/RegisterHit: no player/pet rewards,
            // saves, quest progress, dungeon clears, boss phases, or player loot are created here.
            actor.livingDefeated = true;
            actor.livingOwner = 0;
            actor.respawnAt = now + RespawnDelay(actor);
            StopAttack(mob);
            mob.startDie();
            killed = true;
            return true;
        }

        private static bool HasQuestPrerequisiteSummons(Actor actor) =>'''),
('''                    actor.reinforced = false;
                    actor.nextSpecial = 0f;''','''                    actor.reinforced = false;
                    actor.humanClaimed = actor.livingDefeated = false;
                    actor.livingOwner = 0;
                    actor.livingMobChip = 0L;
                    actor.nextSpecial = 0f;'''))
edit('Mob.cs',('''hp = LocalTraining.KeepsDungeonMobDefeated(this) ? 0L : getTemplate().hp;''','''hp = LocalTraining.KeepsDungeonMobDefeated(this) || LocalTraining.KeepsLivingMobDefeated(this)
                        ? 0L : getTemplate().hp;'''))
PY_NRO_LIVING_COMBAT

python3 - "$PWD" <<'PY_NRO_LIVING_ACTORS'
ACTOR_SOURCE='using System;\nusing System.Collections.Generic;\nusing UnityEngine;\n\nnamespace Game1\n{\n    // Presentation and navigation only. LocalWorldActors owns the real HP/kill decision.\n    internal static class LivingWorldActors\n    {\n        private const int VisibleLimit = 3, DropLimit = 6, GridLimit = 96, Tile = 24;\n        private const float PlanInterval = .22f, RosterInterval = .85f, Windup = .24f, Recover = .38f;\n        private static readonly List<Unit> units = new List<Unit>(VisibleLimit);\n        private static readonly List<Drop> drops = new List<Drop>(DropLimit);\n        private static readonly GridNode[] frontier = new GridNode[GridLimit];\n        private static readonly HashSet<int> visited = new HashSet<int>();\n        private static readonly int[] RowOffsets = { 0, -1, 1, -2, 2 };\n        private static int map = -1;\n        private static float rosterAt;\n        private static string duelId;\n        private static VisualActor duelSprite;\n\n        private sealed class Unit\n        {\n            internal OfflineLivingWorld.Profile profile;\n            internal VisualActor sprite;\n            internal Mob target;\n            internal float decisionAt, readyAt, hitAt, effectUntil, travelAt;\n            internal float x, y, fromX, fromY, toX, toY, stepAge, stepDuration, arc;\n            internal int strikeX, strikeY;\n            internal bool moving, attacking, departed;\n        }\n\n        private sealed class VisualActor : Char\n        {\n            internal Unit unit;\n            internal int tint;\n            // This local NPC is not a network/pet Char. No stock update or networking.\n            public override void update() { }\n            public override void paint(mGraphics g)\n            {\n                if (GameScr.notPaint || !isPaint() || ModFunc.AnPlayer || !CanPaint(this)) return;\n                paintCharBody(g, cx, cy, cdir, cf, true);\n                if (unit != null) PaintStrike(g, unit);\n                mFont.tahoma_7b_white.drawString(g, cName, cx, cy - 39, mFont.CENTER);\n                g.setColor(tint);\n                g.fillRect(cx - 2, cy - 42, 4, 1);\n            }\n        }\n\n        private struct Drop\n        {\n            internal int owner, x, y, tint;\n            internal float expires;\n        }\n\n        private struct GridNode\n        {\n            internal int x, row, firstX, firstRow;\n            internal GridNode(int x, int row, int firstX, int firstRow)\n            { this.x = x; this.row = row; this.firstX = firstX; this.firstRow = firstRow; }\n        }\n\n        internal static bool IsActor(Char actor) => actor is VisualActor visual && visual.unit != null;\n\n        private static bool ValidPart(int i) =>\n            GameScr.parts != null && i >= 0 && i < GameScr.parts.Length && GameScr.parts[i] != null && GameScr.parts[i].pi != null;\n\n        private static bool CanPaint(Char actor) =>\n            ValidPart(actor.head) && ValidPart(actor.body) && ValidPart(actor.leg);\n\n        private static VisualActor MakeCharacter(OfflineLivingWorld.Profile profile)\n        {\n            int look = (profile.Look & 0x7fffffff) % 9;\n            int gender = look % 3, hair = look / 3;\n            int h = CreateCharScr.hairIDOld[gender][hair];\n            int b = ValidPart(profile.BodyPart) ? profile.BodyPart : CreateCharScr.defaultBody[gender];\n            int l = ValidPart(profile.LegPart) ? profile.LegPart : CreateCharScr.defaultLeg[gender];\n            if (!ValidPart(h) || !ValidPart(b) || !ValidPart(l)) return null;\n            return new VisualActor\n            {\n                charID = profile.ActorId, cName = profile.Name, cgender = gender, head = h, body = b, leg = l,\n                bag = -1, statusMe = 1, cHP = 5000, cHPFull = 5000, cMP = 5000, cMPFull = 5000,\n                isShadown = false, tint = gender == 0 ? 0xf9cf82 : gender == 1 ? 0x84efc0 : 0x9ad1ff\n            };\n        }\n\n        internal static void PaintDuelOpponent(mGraphics g, OfflineLivingWorld.Profile profile, int x, int y, int direction, int pose)\n        {\n            if (profile == null) return;\n            if (!string.Equals(duelId, profile.Id, StringComparison.Ordinal) || duelSprite == null)\n            {\n                duelId = profile.Id;\n                duelSprite = MakeCharacter(profile);\n            }\n            if (duelSprite == null || !CanPaint(duelSprite)) return;\n            int frame = pose == 1 ? 7 : pose == 2 ? 15 : pose == 3 ? 17 : 0;\n            duelSprite.paintCharBody(g, x, y, direction < 0 ? -1 : 1, frame, false);\n        }\n\n        private static void Remove(Unit unit)\n        {\n            if (unit.target != null) LocalTraining.ReleaseLivingTarget(unit.sprite.charID, unit.target);\n            OfflineLivingWorld.RemovePresence(unit.sprite);\n            GameScr.vCharInMap.removeElement(unit.sprite);\n            Char player = Char.myCharz();\n            if (player.charFocus == unit.sprite) player.charFocus = null;\n        }\n\n        internal static void Reset()\n        {\n            for (int i = 0; i < units.Count; i++) Remove(units[i]);\n            units.Clear();\n            drops.Clear();\n            OfflineLivingWorld.ClearPresence();\n            map = -1;\n            rosterAt = 0f;\n        }\n\n        private static bool ClearOfPortal(int x, int y)\n        {\n            for (int i = 0; i < TileMap.vGo.size(); i++)\n            {\n                if (TileMap.vGo.elementAt(i) is Waypoint w && x >= w.minX - 22 && x <= w.maxX + 22 &&\n                    y >= w.minY - 22 && y <= w.maxY + 22) return false;\n            }\n            return true;\n        }\n\n        private static bool SafeFoot(int x, int row) =>\n            x >= 36 && x <= TileMap.pxw - 36 && row >= 2 && LocalTraining.Walkable(x, row)\n            && (!TileMap.isInAirMap() || row * Tile < TileMap.pxh - 48) && ClearOfPortal(x, row * Tile);\n\n        private static bool FindSpawn(int aroundX, int aroundY, int slot, out int x, out int y)\n        {\n            int col = aroundX / Tile, row = aroundY / Tile;\n            int side = slot % 2 == 0 ? 1 : -1;\n            for (int k = 0; k < 12; k++)\n            {\n                int dx = (2 + slot + k / 2) * side * (k % 2 == 0 ? 1 : -1);\n                x = (col + dx) * Tile + Tile / 2;\n                if (global::System.Math.Abs(x - aroundX) < 42) continue;\n                bool distant = true;\n                for (int i = 0; i < units.Count; i++)\n                    if (global::System.Math.Abs(units[i].x - x) < 24) { distant = false; break; }\n                if (!distant) continue;\n                for (int r = 0; r < 7; r++)\n                {\n                    int candidateRow = row + (r + 1) / 2 * (r % 2 == 0 ? 1 : -1);\n                    if (!SafeFoot(x, candidateRow)) continue;\n                    y = candidateRow * Tile;\n                    return true;\n                }\n            }\n            x = y = 0;\n            return false;\n        }\n\n        private static bool IsWanted(string id, IEnumerable<OfflineLivingWorld.Profile> roster)\n        {\n            foreach (var p in roster) if (p != null && p.Id == id) return true;\n            return false;\n        }\n\n        private static void SyncRoster(int mapId, float now)\n        {\n            var roster = OfflineLivingWorld.VisibleRoster(mapId);\n            for (int i = units.Count - 1; i >= 0; i--)\n            {\n                if (roster != null && IsWanted(units[i].profile.Id, roster) &&\n                    GameScr.vCharInMap.contains(units[i].sprite)) continue;\n                Remove(units[i]);\n                units.RemoveAt(i);\n            }\n            if (roster == null) return;\n            Char player = Char.myCharz();\n            foreach (var p in roster)\n            {\n                if (p == null || p.IsPlayer || p.ActorId >= 0 || p.ActorId == player.charID) continue;\n                Unit existing = null;\n                for (int i = 0; i < units.Count; i++)\n                    if (units[i].profile.Id == p.Id) { existing = units[i]; break; }\n                if (existing != null)\n                {\n                    existing.profile = p;\n                    if (ValidPart(p.BodyPart)) existing.sprite.body = p.BodyPart;\n                    if (ValidPart(p.LegPart)) existing.sprite.leg = p.LegPart;\n                    continue;\n                }\n                if (units.Count >= VisibleLimit || GameScr.findCharInMap(p.ActorId) != null ||\n                    !FindSpawn(player.cx, player.cy, units.Count, out int x, out int y)) continue;\n                var ch = MakeCharacter(p);\n                if (ch == null) continue;\n                var unit = new Unit\n                {\n                    profile = p, sprite = ch, x = x, y = y, decisionAt = now + units.Count * .09f,\n                    travelAt = now + 8f + (p.Look & 7) * .65f\n                };\n                ch.unit = unit;\n                Place(unit, x, y);\n                GameScr.vCharInMap.addElement(ch);\n                units.Add(unit);\n            }\n            for (int i = 0; i < units.Count; i++)\n                OfflineLivingWorld.SetPresence(units[i].sprite, units[i].profile.Id);\n        }\n\n        private static void Place(Unit u, float x, float y)\n        {\n            u.x = x;\n            u.y = y;\n            var ch = u.sprite;\n            ch.cx = ch.cxSend = ch.cxFocus = Mathf.RoundToInt(x);\n            ch.cy = ch.cySend = ch.cyFocus = Mathf.RoundToInt(y);\n        }\n\n        private static bool Traversable(int fromX, int fromY, int endX, int endY, float arc)\n        {\n            // Samples both feet and head even on stairs/jumps; never set any waypoint command.\n            for (int i = 1; i <= 5; i++)\n            {\n                float t = i / 6f;\n                int x = Mathf.RoundToInt(Mathf.Lerp(fromX, endX, t));\n                int y = Mathf.RoundToInt(Mathf.Lerp(fromY, endY, t) - arc * (4f * t * (1f - t)));\n                if (y < 26 || !ClearOfPortal(x, y) || TileMap.tileTypeAt(x, y - 3, 2) ||\n                    TileMap.tileTypeAt(x, y - 26, 2)) return false;\n            }\n            return true;\n        }\n\n        private static float ArcHeight(int x1, int y1, int x2, int y2)\n        {\n            if (y1 == y2 && global::System.Math.Abs(x2 - x1) <= Tile) return 0f;\n            return 15f + global::System.Math.Abs(y1 - y2) * .30f;\n        }\n\n        private static bool SearchStep(Unit u, int wantedX, int wantedY, out int toX, out int toY)\n        {\n            toX = Mathf.RoundToInt(u.x);\n            toY = Mathf.RoundToInt(u.y);\n            int startX = toX, startRow = toY / Tile;\n            int best = Score(startX, startRow * Tile, wantedX, wantedY);\n            frontier[0] = new GridNode(startX, startRow, -1, -1);\n            visited.Clear();\n            visited.Add(startRow * TileMap.tmw + startX / Tile);\n            int head = 0, end = 1;\n            while (head < end && end < GridLimit)\n            {\n                GridNode node = frontier[head++];\n                int preferred = wantedX < node.x ? -1 : 1;\n                for (int sideIndex = 0; sideIndex < 2 && end < GridLimit; sideIndex++)\n                {\n                    int side = sideIndex == 0 ? preferred : -preferred;\n                    for (int width = 1; width <= 2 && end < GridLimit; width++)\n                    {\n                        int destX = node.x + side * width * Tile;\n                        for (int r = 0; r < RowOffsets.Length && end < GridLimit; r++)\n                        {\n                            int destRow = node.row + RowOffsets[r], y = destRow * Tile;\n                            int key = destRow * TileMap.tmw + destX / Tile;\n                            if (visited.Contains(key) || !SafeFoot(destX, destRow)) continue;\n                            float arc = ArcHeight(node.x, node.row * Tile, destX, y);\n                            if (!Traversable(node.x, node.row * Tile, destX, y, arc)) continue;\n                            int firstX = node.firstX < 0 ? destX : node.firstX;\n                            int firstRow = node.firstRow < 0 ? destRow : node.firstRow;\n                            frontier[end++] = new GridNode(destX, destRow, firstX, firstRow);\n                            visited.Add(key);\n                            int score = Score(destX, y, wantedX, wantedY);\n                            if (score >= best) continue;\n                            toX = firstX;\n                            toY = firstRow * Tile;\n                            best = score;\n                            if (best <= 13) return true;\n                        }\n                    }\n                }\n            }\n            return toX != startX;\n        }\n\n        private static int Score(int x, int y, int dx, int dy) => global::System.Math.Abs(x - dx) + 2 * global::System.Math.Abs(y - dy);\n\n        private static bool BeginStep(Unit u, int x, int y)\n        {\n            if (!SearchStep(u, x, y, out int endX, out int endY)) return false;\n            u.fromX = u.x;\n            u.fromY = u.y;\n            u.toX = endX;\n            u.toY = endY;\n            u.arc = ArcHeight((int)u.x, (int)u.y, endX, endY);\n            u.stepAge = 0f;\n            u.stepDuration = Mathf.Clamp(global::System.Math.Abs(endX - u.x) / 105f, .22f, .52f);\n            u.sprite.cdir = endX >= u.x ? 1 : -1;\n            u.moving = true;\n            return true;\n        }\n\n        private static void Move(Unit u, float dt)\n        {\n            u.stepAge += dt;\n            float f = Mathf.Clamp01(u.stepAge / u.stepDuration);\n            Place(u, Mathf.Lerp(u.fromX, u.toX, f),\n                Mathf.Lerp(u.fromY, u.toY, f) - u.arc * (4f * f * (1f - f)));\n            if (f >= 1f)\n            {\n                u.moving = false;\n                u.sprite.cf = 0;\n                u.sprite.statusMe = 1;\n            }\n            else\n            {\n                u.sprite.cf = u.arc > 0f ? (f < .52f ? 7 : 12) : 2 + (int)(u.stepAge * 19f) % 5;\n                u.sprite.statusMe = u.arc > 0f ? 3 : 2;\n            }\n        }\n\n        private static int OwnedDrop(int actorId)\n        {\n            for (int i = 0; i < drops.Count; i++) if (drops[i].owner == actorId) return i;\n            return -1;\n        }\n\n        private static void AddDrop(Unit u, int x, int y, float now)\n        {\n            if (drops.Count >= DropLimit) drops.RemoveAt(0);\n            // A private visual token, not ItemMap, never part of any wallet/inventory.\n            int floor = Mathf.Clamp((y + Tile - 1) / Tile, 2, global::System.Math.Max(2, TileMap.tmh - 2));\n            for (int i = 0; i < 5; i++)\n            {\n                if (floor + i >= TileMap.tmh - 1) break;\n                if (!SafeFoot(x, floor + i)) continue;\n                drops.Add(new Drop { owner = u.sprite.charID, x = x, y = (floor + i) * Tile, tint = u.sprite.tint, expires = now + 8f });\n                return;\n            }\n        }\n\n        private static bool SeekDrop(Unit u, float now)\n        {\n            int index = OwnedDrop(u.sprite.charID);\n            if (index < 0) return false;\n            var d = drops[index];\n            if (global::System.Math.Abs(d.x - u.x) <= 25f && global::System.Math.Abs(d.y - u.y) <= 28f)\n            {\n                drops.RemoveAt(index);\n                OfflineLivingWorld.RecordAction(u.profile.Id, "pickup");\n                u.readyAt = global::System.Math.Max(u.readyAt, now + .28f);\n                return true;\n            }\n            return BeginStep(u, d.x, d.y);\n        }\n\n        private static bool StrikeClear(int x, int y, Mob target)\n        {\n            int height = global::System.Math.Max(8, global::System.Math.Min(24, target.h / 2));\n            for (int i = 1; i < 7; i++)\n            {\n                float t = i / 7f;\n                int px = Mathf.RoundToInt(Mathf.Lerp(x, target.x, t));\n                int py = Mathf.RoundToInt(Mathf.Lerp(y - 17, target.y - height, t));\n                if (TileMap.tileTypeAt(px, py, 2)) return false;\n            }\n            return true;\n        }\n\n        private static bool WantsBoss(OfflineLivingWorld.Profile p) =>\n            string.Equals(p.Role, "hunter", StringComparison.Ordinal) ||\n            (p.Activity ?? "").IndexOf("boss", StringComparison.OrdinalIgnoreCase) >= 0;\n\n        private static bool TryDepart(Unit u, float now)\n        {\n            if (u.profile.Role != "traveler" || now < u.travelAt || u.target != null) return false;\n            int goalX = 0, goalY = 0, best = int.MaxValue;\n            for (int i = 0; i < TileMap.vGo.size(); i++)\n            {\n                if (!(TileMap.vGo.elementAt(i) is Waypoint gate)) continue;\n                if (gate.minX > 80 && gate.maxX < TileMap.pxw - 80) continue;\n                int side = gate.minX <= 80 ? 1 : -1;\n                int inner = side > 0 ? gate.maxX : gate.minX;\n                for (int offset = 25; offset <= 55; offset += 10)\n                {\n                    int x = ((inner + side * offset) / Tile) * Tile + Tile / 2;\n                    int center = gate.maxY / Tile;\n                    for (int j = 0; j < RowOffsets.Length; j++)\n                    {\n                        int row = center + RowOffsets[j];\n                        int cost = Score((int)u.x, (int)u.y, x, row * Tile);\n                        if (cost >= best || !SafeFoot(x, row)) continue;\n                        goalX = x; goalY = row * Tile; best = cost;\n                    }\n                }\n            }\n            if (best == int.MaxValue) { u.travelAt = now + 4f; return false; }\n            if (best <= 24)\n            {\n                OfflineLivingWorld.RecordAction(u.profile.Id, "travel");\n                u.departed = true;\n                return true;\n            }\n            if (BeginStep(u, goalX, goalY)) return true;\n            u.travelAt = now + 4f;\n            return false;\n        }\n\n        private static void Plan(Unit u, float now)\n        {\n            if (SeekDrop(u, now) || TryDepart(u, now)) return;\n            var ch = u.sprite;\n            Mob found = LocalTraining.FindLivingTarget(ch.charID, ch.cx, ch.cy, WantsBoss(u.profile));\n            if (!ReferenceEquals(u.target, found))\n            {\n                if (u.target != null) LocalTraining.ReleaseLivingTarget(ch.charID, u.target);\n                u.target = found;\n            }\n            if (found != null && found.hp > 0)\n            {\n                ch.cdir = found.x >= ch.cx ? 1 : -1;\n                if (global::System.Math.Abs(found.x - ch.cx) <= 58 && global::System.Math.Abs(found.y - ch.cy) <= 38 && StrikeClear(ch.cx, ch.cy, found))\n                {\n                    if (now < u.readyAt) return;\n                    u.attacking = true;\n                    u.hitAt = now + Windup;\n                    u.strikeX = found.x;\n                    u.strikeY = found.y - global::System.Math.Max(8, found.h / 2);\n                    ch.cf = 7;\n                    return;\n                }\n                if (BeginStep(u, found.x - ch.cdir * 30, found.y)) return;\n                LocalTraining.ReleaseLivingTarget(ch.charID, u.target);\n                u.target = null;\n            }\n            // Quietly pace between nearby safe cells rather than teleporting to a new enemy.\n            if (now >= u.readyAt)\n            {\n                int direction = ((int)(now / 3f) + (u.profile.Look & 31)) % 2 == 0 ? -1 : 1;\n                int desired = Mathf.Clamp(ch.cx + direction * 48, 40, TileMap.pxw - 40);\n                BeginStep(u, desired, ch.cy);\n                u.readyAt = now + 1.6f;\n            }\n        }\n\n        private static void ResolveStrike(Unit u, float now)\n        {\n            u.attacking = false;\n            u.readyAt = now + Recover;\n            var ch = u.sprite;\n            Mob target = u.target;\n            if (target == null || target.hp <= 0 || !StrikeClear(ch.cx, ch.cy, target) ||\n                !LocalTraining.AttackFromLiving(ch.charID, target, ch.cx, ch.cy,\n                    global::System.Math.Max(1L, u.profile.Power / 300L), out bool killed))\n            {\n                ch.cf = 0;\n                return;\n            }\n            ch.cf = 15;\n            u.strikeX = target.x;\n            u.strikeY = target.y - global::System.Math.Max(8, target.h / 2);\n            u.effectUntil = now + .20f;\n            OfflineLivingWorld.RecordAction(u.profile.Id, target.isBoss ? "boss" : "hit");\n            if (!killed) return;\n            OfflineLivingWorld.RecordAction(u.profile.Id, "kill");\n            AddDrop(u, target.x, target.y, now);\n            LocalTraining.ReleaseLivingTarget(ch.charID, target);\n            u.target = null;\n        }\n\n        internal static void Tick()\n        {\n            if (!LocalTraining.IsPlaying || LocalTraining.InDungeon)\n            {\n                if (map >= 0) Reset();\n                return;\n            }\n            if (!LocalTraining.WorldReady || LocalTraining.Flying || LocalTraining.WaitingForRevive ||\n                LocalTraining.ImperialCasting || LocalTraining.TeleportSwordCasting || NroPortableSaveMenu.BlocksGameplay)\n                return;\n            int activeMap = TileMap.mapID;\n            float now = Time.unscaledTime;\n            if (activeMap != map)\n            {\n                Reset();\n                map = activeMap;\n            }\n            if (!LocalTraining.CanShowLivingActors(activeMap))\n            {\n                if (units.Count > 0) Reset();\n                return;\n            }\n            if (now >= rosterAt)\n            {\n                rosterAt = now + RosterInterval;\n                SyncRoster(activeMap, now);\n            }\n            float dt = Mathf.Min(.10f, Time.unscaledDeltaTime);\n            for (int i = drops.Count - 1; i >= 0; i--)\n                if (drops[i].expires <= now) drops.RemoveAt(i);\n            for (int i = 0; i < units.Count; i++)\n            {\n                Unit u = units[i];\n                if (u.moving) { Move(u, dt); continue; }\n                if (u.attacking)\n                {\n                    if (now >= u.hitAt) ResolveStrike(u, now);\n                    continue;\n                }\n                if (now > u.effectUntil && u.sprite.cf != 0) u.sprite.cf = 0;\n                if (now < u.decisionAt) continue;\n                u.decisionAt = now + PlanInterval;\n                Plan(u, now);\n                if (u.departed)\n                {\n                    Remove(u);\n                    units.RemoveAt(i--);\n                    rosterAt = now;\n                }\n            }\n        }\n\n        private static void PaintStrike(mGraphics g, Unit u)\n        {\n            float left = u.effectUntil - Time.unscaledTime;\n            if (left <= 0f) return;\n            int x = u.sprite.cx + u.sprite.cdir * 9, y = u.sprite.cy - 19;\n            g.setColor(u.sprite.tint);\n            g.drawLine(x, y, u.strikeX, u.strikeY);\n            g.drawLine(u.strikeX - 5, u.strikeY + 3, u.strikeX + 5, u.strikeY - 3);\n            g.setColor(0xfff4e0);\n            g.fillRect(u.strikeX, u.strikeY, 2, 2);\n        }\n\n        internal static void PaintLoot(mGraphics g)\n        {\n            if (!LocalTraining.IsPlaying || map != TileMap.mapID || LocalTraining.InDungeon) return;\n            float t = Time.unscaledTime;\n            for (int i = 0; i < drops.Count; i++)\n            {\n                var d = drops[i];\n                if (t >= d.expires || d.x < GameScr.cmx - 12 || d.x > GameScr.cmx + GameScr.gW + 12) continue;\n                int y = d.y - 5 - Mathf.RoundToInt(Mathf.Sin(t * 5f + i) * 2f);\n                g.setColor(d.tint); g.fillRect(d.x - 1, y - 3, 3, 7);\n                g.fillRect(d.x - 3, y - 1, 7, 3);\n                g.setColor(0xffffe8); g.fillRect(d.x, y, 1, 1);\n            }\n        }\n    }\n}\n'
from pathlib import Path
import sys
def apply_living_actor_hooks(unity, sources=None):
    p = Path(unity)/'Assets/Scripts/Assembly-CSharp/Game1'
    def edit(path, changes):
        f=p/path
        text=f.read_bytes().decode()
        sep='\r\n' if '\r\n' in text else '\n'
        text=text.replace('\r\n','\n')
        for old,new in changes:
            if text.count(old)!=1: raise ValueError(f'Unexpected {path} anchor: {old!r}')
            text=text.replace(old,new,1)
        f.write_bytes(text.replace('\n',sep).encode())
    content=ACTOR_SOURCE.encode('utf-8')
    dst=p/'LivingWorldActors.cs'; meta=dst.with_suffix('.cs.meta')
    if dst.exists() or meta.exists(): raise ValueError('Living world renderer file already exists')
    dst.write_bytes(content)
    meta.write_text('fileFormatVersion: 2\nguid: 912d34a142b340f78e60584f758365b1\n')
    edit('GameScr.cs',[
        ('\t\t\tLocalTraining.Tick();','\t\t\tLocalTraining.Tick();\n            LivingWorldActors.Tick();'),
        ('\t\t\tLocalTraining.PaintSwords(g);','\t\t\tLocalTraining.PaintSwords(g);\n            LivingWorldActors.PaintLoot(g);'),
    ])
if __name__=='__main__': apply_living_actor_hooks(Path(sys.argv[1]))
PY_NRO_LIVING_ACTORS

cat > 'Assets/Scripts/Assembly-CSharp/Game1/OfflineLivingDuel.cs' <<'CS_NRO_LIVING_DUEL'
using System;
using UnityEngine;

namespace Game1
{
    // This state is wholly separate from Char, mobs, gear, and the combat/economy APIs.
    internal sealed class LivingDuelPractice
    {
        internal const float Limit = 20f;
        internal const int StartPlayer = 10, StartRival = 12;
        internal enum Beat { Ready, Warning, Strike, Recover, End }
        internal enum Outcome { Ongoing, Win, Loss, Tie }
        private static readonly float[] rhythm = { 2.27f, 2.08f, 2.43f };
        private const float WarningTime=.85f, HitHold=.18f, RecoverTime=.84f;
        private float nextHit=1.90f, previousHit=-100f, nextAttack, nextDodge, evadeUntil, playerPulse;
        private int beatIndex;
        private readonly int rhythmOffset;
        private readonly float pace;
        internal LivingDuelPractice(int style=0)
        {
            rhythmOffset=style;
            pace=style==1?.89f:style==2?1.13f:1f;
            if(style==1)nextHit=1.72f;
        }
        internal float Clock { get; private set; }
        internal int Player { get; private set; } = StartPlayer;
        internal int Rival { get; private set; } = StartRival;
        internal Outcome Result { get; private set; }
        internal string Cue { get; private set; } = "Chờ đối thủ lấy đà rồi né.";
        internal bool Evading => Clock < evadeUntil;
        internal float UntilImpact => global::System.Math.Max(0f,nextHit-Clock);
        internal float WindupFill => global::System.Math.Min(1f, global::System.Math.Max(0f, 1f-UntilImpact/WarningTime));
        internal bool PlayerSwinging => Clock < playerPulse;
        internal bool CanAttack => Result == Outcome.Ongoing && Clock >= nextAttack && !Evading;
        internal bool CanDodge => Result == Outcome.Ongoing && Clock >= nextDodge;
        internal Beat Phase => Result != Outcome.Ongoing ? Beat.End :
            Clock < previousHit + HitHold ? Beat.Strike :
            Clock < previousHit + RecoverTime ? Beat.Recover :
            Clock >= nextHit - WarningTime ? Beat.Warning : Beat.Ready;

        internal void Step(float time)
        {
            if (Result != Outcome.Ongoing || time <= 0f || float.IsNaN(time)) return;
            Clock = global::System.Math.Min(Limit, Clock+time);
            while (Clock >= nextHit && Result == Outcome.Ongoing)
            {
                if (nextHit < evadeUntil) Cue = "Né trúng nhịp! Phản đòn ngay.";
                else { Player=global::System.Math.Max(0,Player-2); Cue="Trúng đòn tập · −2 điểm thể lực."; }
                previousHit=nextHit;
                nextHit+=rhythm[(beatIndex++ + rhythmOffset)%rhythm.Length]*pace;
                if (Player==0) Finish(Outcome.Loss);
            }
            if (Result==Outcome.Ongoing && Clock>=Limit)
            {
                // Compare fractions so the two intentionally different bars are fair.
                int a=Player*StartRival, b=Rival*StartPlayer;
                Finish(a>b ? Outcome.Win : a<b ? Outcome.Loss : Outcome.Tie);
            }
        }

        internal void Attack()
        {
            if (!CanAttack) return;
            nextAttack=Clock+.46f;
            playerPulse=Clock+.24f;
            Beat phase=Phase;
            int hit=phase==Beat.Recover ? 3 : phase==Beat.Ready ? 1 : 0;
            if (hit==0) { Cue="Đối thủ đang thủ. Canh né trước."; return; }
            Rival=global::System.Math.Max(0,Rival-hit);
            Cue=hit==3 ? "Phản đòn chuẩn! −3 điểm đối thủ." : "Đòn thăm dò · −1 điểm đối thủ.";
            if (Rival==0) Finish(Outcome.Win);
        }

        internal void Dodge()
        {
            if (!CanDodge) return;
            nextDodge=Clock+.67f;
            evadeUntil=Clock+.30f;
            nextAttack=global::System.Math.Max(nextAttack,Clock+.17f);
            Cue="Đang né đòn.";
        }

        private void Finish(Outcome result) { Result=result; }
    }

    internal sealed class OfflineLivingDuel : MonoBehaviour
    {
        private static OfflineLivingDuel instance;
        private OfflineLivingWorld.Profile opponent;
        private LivingDuelPractice bout;
        private int map;
        private bool suspended, skipFrame;
        private GUIStyle heading, line, small;
        private readonly mGraphics portraitGraphics = new mGraphics();
        private readonly Color panel = new Color(.065f,.10f,.15f,.99f);
        private readonly Color ink = new Color(.87f,.93f,1);
        private readonly Color aqua = new Color(.40f,.86f,.75f);
        private readonly Color red = new Color(.95f,.46f,.32f);
        internal static bool Active => instance!=null && instance.opponent!=null;

        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]
        private static void Install()
        {
            if (instance!=null) return;
            var obj=new GameObject("NRO-OfflineLivingDuel");
            DontDestroyOnLoad(obj);
            instance=obj.AddComponent<OfflineLivingDuel>();
        }

        internal static bool TryOpen(OfflineLivingWorld.Profile profile, out string message)
        {
            if (profile==null || profile.IsPlayer || string.IsNullOrEmpty(profile.Id) || instance==null ||
                !LocalTraining.IsPlaying)
            { message="Không mở được lời mời đấu tập."; return false; }
            var player=Char.myCharz();
            if (player==null || player.cHP<=0 || player.isDie || Char.ischangingMap)
            { message="Không mở được lời mời đấu tập."; return false; }
            if (Active || NroPortableSaveMenu.BlocksGameplay || !LocalTraining.CanOpenSaveOverlay())
            { message="Hãy rời giao chiến rồi mới gửi lời mời."; return false; }
            LocalTraining.SyncTrainingClockForOverlay();
            instance.opponent=profile;
            instance.map=TileMap.mapID;
            instance.bout=null;
            instance.skipFrame=true;
            instance.suspended=false;
            if (GameCanvas.menu!=null) GameCanvas.menu.showMenu=false;
            Main.main?.CancelInputForSaveOverlay();
            message="";
            return true;
        }

        private bool WorldStillSafe()
        {
            if (!LocalTraining.IsPlaying || TileMap.mapID!=map || Char.ischangingMap) return false;
            var player=Char.myCharz();
            return player!=null && player.cHP>0 && !player.isDie;
        }

        private void StartBout()
        {
            if (!WorldStillSafe() || !LocalTraining.CanOpenSaveOverlay()) { Close(); return; }
            bout=new LivingDuelPractice(opponent.Role=="challenger"?1:opponent.Role=="traveler"?2:0);
            skipFrame=true;
        }

        private void Close()
        {
            LocalTraining.SyncTrainingClockForOverlay();
            opponent=null;
            bout=null;
            Main.main?.CancelInputForSaveOverlay();
        }

        private void OnApplicationPause(bool paused)
        {
            suspended=paused;
            if (Active) skipFrame=true;
        }

        private void Update()
        {
            if (opponent==null) return;
            if (!WorldStillSafe()) { Close(); return; }
            if (suspended || bout==null || bout.Result!=LivingDuelPractice.Outcome.Ongoing) return;
            if (skipFrame) { skipFrame=false; return; }
            bout.Step(Mathf.Min(.15f,Time.unscaledDeltaTime));
            RecordCompletedBout();
        }

        private LivingDuelPractice recorded;
        private void RecordCompletedBout()
        {
            if (bout==null || ReferenceEquals(recorded,bout) || bout.Result==LivingDuelPractice.Outcome.Ongoing)
                return;
            recorded=bout;
            OfflineLivingWorld.RecordDuelResult(opponent.Id,bout.Result==LivingDuelPractice.Outcome.Win,bout.Result==LivingDuelPractice.Outcome.Tie);
        }

        private void EnsureStyles()
        {
            if (heading!=null) return;
            heading=new GUIStyle(GUI.skin.label){alignment=TextAnchor.MiddleCenter,fontSize=20,fontStyle=FontStyle.Bold};
            line=new GUIStyle(heading){fontSize=14,fontStyle=FontStyle.Normal,wordWrap=true};
            small=new GUIStyle(line){fontSize=12};
            heading.normal.textColor=ink;line.normal.textColor=ink;small.normal.textColor=ink;
        }

        private static void Fill(Rect rect,Color tint)
        {
            if (rect.width<=0 || Event.current.type!=EventType.Repaint) return;
            var old=GUI.color; GUI.color=tint;
            GUI.DrawTexture(rect,Texture2D.whiteTexture); GUI.color=old;
        }

        private void Bar(Rect r,int value,int max,Color tint)
        {
            Fill(r,new Color(.17f,.23f,.31f,1f));
            Fill(new Rect(r.x,r.y,r.width*value/max,r.height),tint);
        }

        private void OnGUI()
        {
            if (opponent==null || suspended || !WorldStillSafe()) return;
            Rect safe=Screen.safeArea;
            if (safe.width<=0 || safe.height<=0) return;
            float px=Mathf.Min(safe.width/350f,safe.height/350f);
            const float w=330,h=330;
            float x=safe.xMin+(safe.width-w*px)/2;
            float y=Screen.height-safe.yMax+(safe.height-h*px)/2;
            Matrix4x4 previous=GUI.matrix;
            int depth=GUI.depth;
            Color color=GUI.color;
            bool enabled=GUI.enabled;
            try
            {
                GUI.matrix=Matrix4x4.TRS(new Vector3(x,y,0),Quaternion.identity,new Vector3(px,px,1));
                GUI.depth=-160; GUI.color=Color.white; GUI.enabled=true;
                EnsureStyles();
                Fill(new Rect(0,0,w,h),new Color(.30f,.39f,.49f));
                Fill(new Rect(1,1,w-2,h-2),panel);
                GUI.Label(new Rect(8,5,w-16,32),"ĐẤU TẬP OFFLINE",heading);
                GUI.Label(new Rect(9,34,w-18,24),opponent.Name+" · "+opponent.Role,line);
                if (bout==null)
                {
                    GUI.Label(new Rect(24,65,w-48,61),"Mời đối thủ AI đấu tập 20 giây? Không cược, không mất HP/KI hay đồ thật.",line);
                    PaintFighter(w/2,217,0,68f);
                    GUI.Label(new Rect(20,222,w-40,42),"Đợi đòn đỏ, bấm Né rồi phản đòn khi đối thủ hở.",small);
                    if (GUI.Button(new Rect(18,275,123,42),"Hủy")) { Close(); return; }
                    if (GUI.Button(new Rect(151,275,161,42),"Đồng ý đấu tập")) StartBout();
                    return;
                }

                var phase=bout.Phase;
                GUI.Label(new Rect(15,63,145,25),"Bạn  "+bout.Player+"/10",small);
                GUI.Label(new Rect(172,63,145,25),"Đối thủ  "+bout.Rival+"/12",small);
                Bar(new Rect(18,88,141,10),bout.Player,LivingDuelPractice.StartPlayer,aqua);
                Bar(new Rect(171,88,141,10),bout.Rival,LivingDuelPractice.StartRival,red);
                int seconds = Mathf.CeilToInt(LivingDuelPractice.Limit-bout.Clock);
                GUI.Label(new Rect(8,103,w-16,25),"Còn "+seconds+" giây • thể lực tập",small);
                PaintRing(w,phase);
                string cue=phase==LivingDuelPractice.Beat.Warning ? (bout.UntilImpact <= .25f ? "NÉ NGAY!" : "ĐỐI THỦ ĐANG LẤY ĐÀ") :
                  phase==LivingDuelPractice.Beat.Recover ? "ĐANG HỞ · PHẢN ĐÒN!" : bout.Cue;
                if (bout.Result!=LivingDuelPractice.Outcome.Ongoing)
                    cue=bout.Result==LivingDuelPractice.Outcome.Win ? "Bạn thắng trận tập!" :
                        bout.Result==LivingDuelPractice.Outcome.Tie ? "Hòa trận tập." : "Đối thủ thắng trận tập.";
                GUI.Label(new Rect(10,230,w-20,36),cue,line);
                if (bout.Result!=LivingDuelPractice.Outcome.Ongoing)
                {
                    if (GUI.Button(new Rect(88,276,154,42),"Xong")) Close();
                }
                else
                {
                    GUI.enabled=bout.CanAttack;
                    if (GUI.Button(new Rect(14,276,100,42),"Đánh")) { bout.Attack(); RecordCompletedBout(); }
                    GUI.enabled=bout.CanDodge;
                    if (GUI.Button(new Rect(120,276,100,42),"Né")) bout.Dodge();
                    GUI.enabled=true;
                    if (GUI.Button(new Rect(226,276,90,42),"Dừng")) Close();
                }
            }
            finally { GUI.matrix=previous;GUI.depth=depth;GUI.color=color;GUI.enabled=enabled; }
        }

        private void PaintRing(float w,LivingDuelPractice.Beat phase)
        {
            if (Event.current.type!=EventType.Repaint) return;
            bool warning=phase==LivingDuelPractice.Beat.Warning;
            bool strike=phase==LivingDuelPractice.Beat.Strike;
            bool recover=phase==LivingDuelPractice.Beat.Recover;
            Fill(new Rect(16,131,w-32,93),warning?new Color(.31f,.10f,.11f):new Color(.12f,.18f,.23f));
            Fill(new Rect(21,216,w-42,3),new Color(.33f,.42f,.5f));
            if (warning||strike||recover)
                Fill(new Rect(21,216,(w-42)*(warning?bout.WindupFill:1f),3),recover?aqua:red);
            float playerX=bout.Evading?61:82;
            if (bout.PlayerSwinging) playerX+=15;
            var glow=bout.Evading?aqua:new Color(.69f,.79f,.95f);
            // Practice-only player silhouette; no Char position/animation is changed.
            Fill(new Rect(playerX-8,162,16,15),glow);
            Fill(new Rect(playerX-12,177,24,20),glow);
            Fill(new Rect(playerX-9,197,8,16),glow);
            Fill(new Rect(playerX+1,197,8,16),glow);
            Fill(new Rect(playerX+9,179,bout.PlayerSwinging?34:13,6),glow);
            if (strike) Fill(new Rect(110,179,113,4),red);
            PaintFighter(strike?228:251,214,warning?1:strike?2:recover?3:0,68f);
        }

        private void PaintFighter(float x,float y,int pose,float referenceHeight)
        {
            if (Event.current.type!=EventType.Repaint) return;
            int zoom=global::System.Math.Max(1,mGraphics.zoomLevel);
            float scale=referenceHeight/(34f*zoom);
            Matrix4x4 previous=GUI.matrix;
            try
            {
                GUIUtility.ScaleAroundPivot(new Vector2(scale,scale),new Vector2(x,y));
                LivingWorldActors.PaintDuelOpponent(portraitGraphics,opponent,
                    Mathf.RoundToInt(x/zoom),Mathf.RoundToInt(y/zoom),-1,pose);
            }
            finally { GUI.matrix=previous; }
        }
    }
}
CS_NRO_LIVING_DUEL
printf '%s\n' 'fileFormatVersion: 2' 'guid: fd544525ee3c462f92690ade0b9d9cb3' > 'Assets/Scripts/Assembly-CSharp/Game1/OfflineLivingDuel.cs.meta'

# Connect the offline AI roster, profile, offers and ranking to native game input.
python3 - <<'PY_NRO_LIVING_UI'
from pathlib import Path
root = Path("Assets/Scripts")
g = root / "Assembly-CSharp/Game1"

def replace_once(text, before, after):
    count = text.count(before)
    if count != 1:
        raise SystemExit("Living World UI expected one anchor, got " + str(count) + ": " + repr(before[:125]))
    return text.replace(before, after, 1)

def edit(path, transforms):
    data = path.read_text(encoding="utf-8-sig")
    for before, after in transforms:
        data = replace_once(data, before, after)
    path.write_text(data, encoding="utf-8")

edit(root / "NroPortableSaveMenu.cs", [
    ('''    internal static bool BlocksGameplay => Game1.NroAchievementScreen.BlocksGameplay ||
        instance != null && (instance.opened || instance.picking);''',
     '''    internal static bool SaveOwnsModal => Game1.NroAchievementScreen.BlocksGameplay ||
        instance != null && (instance.opened || instance.picking);
    internal static bool BlocksGameplay => SaveOwnsModal || Game1.OfflineLivingWorldUi.IsOpen ||
        Game1.OfflineLivingDuel.Active;'''),
    ('''        if (opened == value || picking || (value && Game1.NroAchievementScreen.BlocksGameplay)) return;''',
     '''        if (opened == value || picking || (value && (Game1.NroAchievementScreen.BlocksGameplay ||
            Game1.OfflineLivingWorldUi.IsOpen || Game1.OfflineLivingDuel.Active))) return;'''),
    ('''        GUI.enabled = oldEnabled && !picking;
        if (GUI.Button(ToggleRect(width), "SAVE / FPS")) SetOpen(!opened);''',
     '''        GUI.enabled = oldEnabled && !picking;
        if (Game1.OfflineLivingDuel.Active) return; // Its own confirm/duel IMGUI owns these events.
        if (Game1.OfflineLivingWorldUi.IsOpen)
        {
            Game1.OfflineLivingWorldUi.Paint(width, height);
            return;
        }
        if (GUI.Button(ToggleRect(width), "SAVE / FPS")) SetOpen(!opened);''')
])

edit(g / "LocalTraining.cs", [
    ('''            campaign.AddNpcActions(actions, npcId);
            if (npcId == 21)''',
     '''            campaign.AddNpcActions(actions, npcId);
            // NPC 7 is already present in the Aru catalog; keep its quest and shop actions.
            if (currentMap.id == 0 && npcId == 7)
                actions.addElement(new Command("Bảng hạng AI", OfflineLivingWorldUi.OpenRanking));
            if (npcId == 21)''')
])

edit(g / "GameScr.cs", [
    ('''		public void playerMenu(Char c)
		{
			auto = 0;''',
     '''		public void playerMenu(Char c)
		{
            if (OfflineLivingWorldUi.TryHandleTouch(c)) { auto = 0; return; }
			auto = 0;'''),
    ('''			IMapObject mapObject = findClickToItem(num, num2);
			if (mapObject == null)
			{
				return false;
			}
			if (Char.myCharz().isAttacPlayerStatus()''',
     '''			IMapObject mapObject = findClickToItem(num, num2);
			if (mapObject == null)
			{
				return false;
			}
            if (mapObject is Char living && OfflineLivingWorldUi.TryHandleTouch(living)) { auto = 0; return true; }
			if (Char.myCharz().isAttacPlayerStatus()'''),
    ('''		private void doDoubleClickToObj(IMapObject obj)
		{
			if (!ModFunc.isEditButton''',
     '''		private void doDoubleClickToObj(IMapObject obj)
		{
            if (!ModFunc.isEditButton && !ModFunc.isShowFilterList && !ModFunc.isShowMenuChat &&
                obj is Char living && OfflineLivingWorldUi.TryHandleTouch(living)) { auto = 0; return; }
			if (!ModFunc.isEditButton'''),
    ('''				if (Char.myCharz().charFocus != null)
				{
					InfoDlg.showWait();
					if (GameCanvas.panel.vPlayerMenu.size() <= 0)''',
     '''				if (Char.myCharz().charFocus != null)
				{
                    if (OfflineLivingWorldUi.TryHandleTouch(Char.myCharz().charFocus)) { auto = 0; break; }
					InfoDlg.showWait();
					if (GameCanvas.panel.vPlayerMenu.size() <= 0)'''),
    ('''            if (LocalTraining.TeleportSwordCasting) return;
			tam++;''',
     '''            if (LocalTraining.TeleportSwordCasting) return;
            if (OfflineLivingWorldUi.IsWorldActor(Char.myCharz().charFocus)) { auto = 0; return; }
			tam++;'''),
    ('''		public void doUseSkill(Skill skill, bool isShortcut)
		{
			if (LocalTraining.TryCastImperialSword''',
     '''		public void doUseSkill(Skill skill, bool isShortcut)
		{
            if (OfflineLivingWorldUi.IsWorldActor(Char.myCharz().charFocus)) { auto = 0; return; }
			if (LocalTraining.TryCastImperialSword''')
])

edit(g / "Char.cs", [
    ('''		public bool isMeCanAttackOtherPlayer(Char cAtt)
		{
			if (cAtt != null''',
     '''		public bool isMeCanAttackOtherPlayer(Char cAtt)
		{
            if (OfflineLivingWorldUi.IsWorldActor(cAtt)) return false; // No normal PvP/network combat for simulated players.
			if (cAtt != null'''),
    ('''		public void setSkillPaint(SkillPaint skillPaint, int sType)
		{
			hasSendAttack = false;''',
     '''		public void setSkillPaint(SkillPaint skillPaint, int sType)
		{
            if (me && OfflineLivingWorldUi.IsWorldActor(charFocus)) return;
			hasSendAttack = false;''')
])
PY_NRO_LIVING_UI

cat > Assets/Scripts/Assembly-CSharp/Game1/OfflineLivingWorldUi.cs <<'CS_NRO_LIVING_UI'
using System;
using UnityEngine;

namespace Game1
{
    // Fits into the existing SAFE/FPS modal host; opening it uses the same game-input
    // capture and no other actor advances until the UI hands control back to the player.
    internal static class OfflineLivingWorldUi
    {
        private enum View { Closed, Profile, Ranking }
        private const int RowsPerPage = 5;
        private static View view;
        private static Char boundActor;
        private static OfflineLivingWorld.Profile profile;
        private static OfflineLivingWorld.Profile[] ranking;
        private static int page, myRank;
        private static Vector2 scroll;
        private static string status = "";
        private static GUIStyle wrap, heading;
        internal static bool IsOpen => view != View.Closed;

        internal static bool IsWorldActor(Char actor) =>
            actor != null && OfflineLivingWorld.IsActor(actor);

        internal static bool TryHandleTouch(Char actor)
        {
            if (!IsWorldActor(actor)) return false;
            OpenProfile(actor);
            return true;
        }

        private static bool CanOpen()
        {
            if (NroPortableSaveMenu.SaveOwnsModal || OfflineLivingDuel.Active ||
                !LocalTraining.IsPlaying || !LocalTraining.CanOpenSaveOverlay())
            {
                OfflineEconomy.Message("Xong giao chiến rồi mở mục Thế giới AI.");
                return false;
            }
            return true;
        }

        private static void SetView(View next)
        {
            if (view == next) return;
            LocalTraining.SyncTrainingClockForOverlay();
            view = next;
            scroll = Vector2.zero;
            if (Main.main != null) Main.main.CancelInputForSaveOverlay();
            if (next == View.Closed)
            {
                boundActor = null;
                profile = default;
                ranking = null;
                status = "";
                page = 0;
                myRank = -1;
            }
        }

        internal static void OpenProfile(Char actor)
        {
            if (actor == null || !OfflineLivingWorld.TryGetProfile(actor, out var value) || value.IsPlayer) return;
            if (!CanOpen()) return;
            Char player = Char.myCharz();
            if (global::System.Math.Abs((long)player.cx - actor.cx) > 92 || global::System.Math.Abs((long)player.cy - actor.cy) > 64)
            {
                OfflineEconomy.Message("Đến gần " + value.Name + " để mở hồ sơ.");
                return;
            }
            boundActor = actor;
            profile = value;
            ranking = null;
            status = "";
            if (GameCanvas.menu != null) GameCanvas.menu.showMenu = false;
            SetView(View.Profile);
        }

        internal static void OpenRanking()
        {
            if (!CanOpen()) return;
            var rows = OfflineLivingWorld.GetRanking();
            if (rows == null || rows.Length == 0)
            {
                OfflineEconomy.Message("Chưa có bảng xếp hạng AI.");
                return;
            }
            // Sort a snapshot, never the simulation's array. Resolve ties consistently.
            ranking = (OfflineLivingWorld.Profile[])rows.Clone();
            Array.Sort(ranking, CompareProfiles);
            myRank = Array.FindIndex(ranking, row => row.IsPlayer);
            page = 0;
            boundActor = null;
            status = "";
            if (GameCanvas.menu != null) GameCanvas.menu.showMenu = false;
            SetView(View.Ranking);
        }

        internal static int CompareProfiles(OfflineLivingWorld.Profile a, OfflineLivingWorld.Profile b)
        {
            int score = b.Power.CompareTo(a.Power);
            if (score != 0) return score;
            int name = string.Compare(a.Name, b.Name, StringComparison.Ordinal);
            return name != 0 ? name : string.Compare(a.Id, b.Id, StringComparison.Ordinal);
        }

        internal static int PageCount(int total) => Mathf.Max(1, (total + RowsPerPage - 1) / RowsPerPage);
        private static string Power(long value) => global::System.Math.Max(0, value).ToString("N0", System.Globalization.CultureInfo.InvariantCulture).Replace(',', '.');

        private static void InviteFriend()
        {
            if (boundActor == null || profile.Friend) return;
            OfflineLivingWorld.TryInviteFriend(profile.Id, out status);
            if (OfflineLivingWorld.TryGetProfile(boundActor, out var update)) profile = update;
        }

        private static void OpenDuel()
        {
            if (boundActor == null) return;
            var invited = profile;
            SetView(View.Closed);
            if (!OfflineLivingWorld.TryInviteDuel(invited.Id, out string message) && !string.IsNullOrEmpty(message))
                OfflineEconomy.Message(message);
        }

        internal static void Paint(float width, float height)
        {
            if (!IsOpen) return;
            if (wrap == null)
            {
                wrap = new GUIStyle(GUI.skin.label) { wordWrap = true, fontSize = 13 };
                heading = new GUIStyle(GUI.skin.label) { fontStyle = FontStyle.Bold, fontSize = 17 };
            }
            float w = Mathf.Min(width - 12f, 490f);
            float h = Mathf.Min(height - 12f, 370f);
            GUI.Box(new Rect(0, 0, width, height), GUIContent.none);
            var panel = new Rect((width - w) * .5f, (height - h) * .5f, w, h);
            GUI.Box(panel, GUIContent.none);
            GUI.BeginGroup(panel);
            try
            {
                if (GUI.Button(new Rect(w - 71f, 8f, 62f, 38f), "Đóng"))
                {
                    SetView(View.Closed);
                    return;
                }
                switch (view)
                {
                    case View.Ranking: PaintRanking(w, h); break;
                    case View.Profile: PaintProfile(w, h); break;
                }
            }
            finally { GUI.EndGroup(); }
        }

        private static void PaintRanking(float w, float h)
        {
            if (ranking == null || ranking.Length == 0) { SetView(View.Closed); return; }
            GUI.Label(new Rect(12f, 8f, w - 94f, 24f), "Bảng xếp hạng sức mạnh", heading);
            GUI.Label(new Rect(12f, 34f, w - 94f, 44f),
                "Offline: nhân vật của bạn và các đối thủ AI.\n" +
                (myRank < 0 ? "" : "Bạn đang hạng #" + (myRank + 1) + "/" + ranking.Length + "."), wrap);
            int pages = PageCount(ranking.Length);
            page = Mathf.Clamp(page, 0, pages - 1);
            float startY = 83f;
            float rowHeight = Mathf.Min(38f, (h - startY - 54f) / RowsPerPage);
            for (int i = 0; i < RowsPerPage && page * RowsPerPage + i < ranking.Length; i++)
            {
                int index = page * RowsPerPage + i;
                var row = ranking[index];
                string label = "#" + (index + 1) + "  " + row.Name + (row.IsPlayer ? " (Bạn)" : " (AI)") +
                    "   ·   " + Power(row.Power);
                var place = new Rect(12f, startY + i * rowHeight, w - 24f, rowHeight - 3f);
                if (GUI.Button(place, label))
                {
                    profile = row;
                    boundActor = null; // Ranking views cannot invite a distant AI.
                    status = "";
                    SetView(View.Profile);
                    return;
                }
            }
            float third = (w - 26f) / 3f;
            bool enabled = GUI.enabled;
            GUI.enabled = enabled && page > 0;
            if (GUI.Button(new Rect(12f, h - 45f, third - 3f, 36f), "Trang trước")) page--;
            GUI.enabled = enabled && myRank >= 0 && myRank / RowsPerPage != page;
            if (GUI.Button(new Rect(12f + third, h - 45f, third - 3f, 36f), "Hạng của tôi")) page = myRank / RowsPerPage;
            GUI.enabled = enabled && page + 1 < pages;
            if (GUI.Button(new Rect(12f + 2f * third, h - 45f, third - 3f, 36f), "Trang sau")) page++;
            GUI.enabled = enabled;
        }

        private static void PaintProfile(float w, float h)
        {
            GUI.Label(new Rect(12f, 10f, w - 92f, 26f), profile.Name ?? "Hồ sơ", heading);
            GUI.Label(new Rect(12f, 38f, w - 94f, 30f), profile.IsPlayer ? "Nhân vật của bạn" : "Nhân vật AI • offline", wrap);
            string[] gear = profile.Gear ?? Array.Empty<string>();
            const float itemHeight = 27f;
            float contentWidth = w - 50f;
            var viewport = new Rect(12f, 70f, w - 24f, h - 123f);
            float contentHeight = 145f + Mathf.Max(1, gear.Length) * itemHeight + (string.IsNullOrEmpty(status) ? 0f : 52f);
            scroll = GUI.BeginScrollView(viewport, scroll, new Rect(0, 0, contentWidth, contentHeight));
            try
            {
                GUI.Label(new Rect(0f, 0f, contentWidth, 24f), "Sức mạnh: " + Power(profile.Power), wrap);
                GUI.Label(new Rect(0f, 25f, contentWidth, 37f), "Tính cách: " + (profile.Personality ?? "—"), wrap);
                GUI.Label(new Rect(0f, 62f, contentWidth, 37f), "Đang làm: " + (profile.Activity ?? "—"), wrap);
                GUI.Label(new Rect(0f, 99f, contentWidth, 24f), "Thắng đấu tập: " + profile.Wins +
                    (profile.Friend && !profile.IsPlayer ? "  ·  Đã kết bạn" : ""), wrap);
                GUI.Label(new Rect(0f, 124f, contentWidth, 24f), "Trang bị đang mặc", heading);
                if (gear.Length == 0) GUI.Label(new Rect(0f, 149f, contentWidth, itemHeight), "Không có trang bị hiển thị.", wrap);
                else for (int i = 0; i < gear.Length; i++)
                    GUI.Label(new Rect(0f, 149f + i * itemHeight, contentWidth, itemHeight), "• " + gear[i], wrap);
                if (!string.IsNullOrEmpty(status))
                    GUI.Label(new Rect(0f, 148f + Mathf.Max(1, gear.Length) * itemHeight, contentWidth, 50f), status, wrap);
            }
            finally { GUI.EndScrollView(); }
            if (boundActor != null && !profile.IsPlayer)
            {
                float half = (w - 25f) * .5f;
                bool enabled = GUI.enabled;
                GUI.enabled = enabled && !profile.Friend;
                if (GUI.Button(new Rect(12f, h - 44f, half - 3f, 35f), profile.Friend ? "Đã kết bạn" : "Kết bạn")) InviteFriend();
                GUI.enabled = enabled;
                if (GUI.Button(new Rect(12f + half, h - 44f, half - 3f, 35f), "Mời đấu tập")) OpenDuel();
            }
            else if (ranking != null && GUI.Button(new Rect(12f, h - 44f, w - 24f, 35f), "Về bảng xếp hạng")) SetView(View.Ranking);
        }

    }
}

CS_NRO_LIVING_UI
printf '%s\n' 'fileFormatVersion: 2' 'guid: 5a481d18cac2491fa10da8878ea0e399' > Assets/Scripts/Assembly-CSharp/Game1/OfflineLivingWorldUi.cs.meta


# Persistent Living World rivals, revenge training, and a consent-only companion.
cat > 'Assets/Scripts/Assembly-CSharp/Game1/OfflineRivalry.cs' <<'CS_NRO_RIVALRY'
using System;

namespace Game1
{
    // Wallet-owned rivalry state for the bounded, local roster only.
    internal static class OfflineRivalry
    {
        internal const int MaxRank = 4;
        internal const int TeamThreshold = 3;
        private const int MaxPending = 3, MaxCount = 1000000;
        private const long Second = TimeSpan.TicksPerSecond;
        private const long OfferDelay = 45L * Second, RivalDelay = 300L * Second;
        private const long GlobalDelay = 90L * Second, TrainingDelay = 90L * Second;
        private const long OfferExpiry = TimeSpan.TicksPerHour;

        [Serializable] internal sealed class Record
        {
            public int index, wins, losses, draws, rank, pending;
            public long lastBout, nextOffer, nextTrain;
            public string last;
        }

        [Serializable] internal sealed class SaveData
        {
            public Record[] records;
            public string ally;
            public long nextGlobalOffer;
        }

        internal readonly struct View
        {
            internal readonly int Wins, Losses, Draws, Rank;
            internal readonly bool Allied, Training, MayTeam;
            internal readonly string Recent;
            internal View(Record r, bool allied, bool friend)
            {
                Wins=r.wins; Losses=r.losses; Draws=r.draws; Rank=r.rank;
                Allied=allied; Training=r.pending>0;
                MayTeam=friend && r.wins+r.losses+r.draws>=TeamThreshold;
                Recent=r.last ?? "";
            }
        }

        internal sealed class Book
        {
            private readonly SaveData data;
            internal int Ally { get; private set; } = -1;

            internal Book(SaveData saved,int rosterSize,long now)
            {
                data=new SaveData { records=new Record[rosterSize] };
                if(saved?.records!=null)
                    foreach(Record row in saved.records)
                    {
                        if(row==null || !Valid(row.index) || data.records[row.index]!=null)continue;
                        data.records[row.index]=new Record{
                            index=row.index, wins=Limit(row.wins,MaxCount), losses=Limit(row.losses,MaxCount),
                            draws=Limit(row.draws,MaxCount), rank=Limit(row.rank,MaxRank),
                            pending=Limit(row.pending,MaxPending),
                            lastBout=ClampTime(now,row.lastBout,0), nextOffer=ClampTime(now,row.nextOffer,RivalDelay),
                            nextTrain=ClampTime(now,row.nextTrain,TrainingDelay), last=ReadRecent(row.last)
                        };
                    }
                for(int i=0;i<data.records.Length;i++)
                    if(data.records[i]==null)data.records[i]=new Record{index=i,last=""};
                if(saved!=null)
                {
                    data.nextGlobalOffer=ClampTime(now,saved.nextGlobalOffer,GlobalDelay);
                    if(TryId(saved.ally,out int i)) Ally=i;
                }
                data.ally=Ally<0 ? "" : Id(Ally);
            }

            private static string Id(int i) => "wanderer-"+i;
            private bool Valid(int i) => i>=0 && i<data.records.Length;
            private bool TryId(string s,out int i)
            {
                i=-1;
                return s!=null && s.StartsWith("wanderer-",StringComparison.Ordinal) &&
                    int.TryParse(s.Substring(9),out i) && Valid(i) && s==Id(i);
            }
            private static int Limit(int n,int max) => global::System.Math.Max(0,global::System.Math.Min(max,n));
            private static long After(long now,long delta) => global::System.Math.Min(DateTime.MaxValue.Ticks,now+delta);
            private static long ClampTime(long now,long value,long max) =>
                global::System.Math.Max(0L,global::System.Math.Min(value,After(now,max)));

            private static string ReadRecent(string raw)
            {
                if(string.IsNullOrEmpty(raw))return "";
                var result="";
                for(int i=global::System.Math.Max(0,raw.Length-4);i<raw.Length;i++)
                    if(raw[i]=='W'||raw[i]=='L'||raw[i]=='D')result+=raw[i];
                return result;
            }

            internal SaveData Snapshot() => data;
            internal View Summary(int i,bool friend) => Valid(i) ? new View(data.records[i],Ally==i,friend) : default;

            internal void AcceptResult(int i,bool playerWon,bool draw,long now)
            {
                if(!Valid(i))return;
                Record r=data.records[i];
                char outcome;
                if(draw){r.draws=Limit(r.draws+1,MaxCount);outcome='D';}
                else if(playerWon)
                {
                    r.wins=Limit(r.wins+1,MaxCount);outcome='W';
                    if(r.rank<MaxRank)
                    {
                        if(r.pending==0)r.nextTrain=After(now,TrainingDelay);
                        r.pending=Limit(r.pending+1,MaxPending);
                    }
                }
                else {r.losses=Limit(r.losses+1,MaxCount);outcome='L';}
                r.last=ReadRecent(r.last+outcome);
                r.lastBout=now;
                r.nextOffer=global::System.Math.Max(r.nextOffer,After(now,OfferDelay));
            }

            // A verified ordinary kill or an elapsed local training update can consume
            // one pending session. Wall-clock jumps cannot consume an entire queue.
            internal long Train(int i,long now,long power)
            {
                if(!Valid(i))return 0;
                Record r=data.records[i];
                if(r.pending<=0 || r.rank>=MaxRank || now<r.nextTrain)return 0;
                r.pending--;
                r.rank++;
                if(r.rank>=MaxRank)r.pending=0;
                r.nextTrain=After(now,TrainingDelay);
                return global::System.Math.Max(3000L,global::System.Math.Min(2500000L,power/100L));
            }

            internal bool CanApproach(int i,long now)
            {
                if(!Valid(i)||Ally==i || now<data.nextGlobalOffer)return false;
                Record r=data.records[i];
                return (r.wins>0 || r.losses>0) && r.lastBout>0 && now>=r.nextOffer &&
                    now>=r.lastBout && now-r.lastBout<=OfferExpiry &&
                    r.last.Length>0 && r.last[r.last.Length-1]!='D';
            }

            internal bool Offer(int i,long now,out bool aiWonLast)
            {
                aiWonLast=false;
                if(!CanApproach(i,now))return false;
                Record r=data.records[i];
                aiWonLast=r.last[r.last.Length-1]=='L';
                r.nextOffer=After(now,RivalDelay);
                data.nextGlobalOffer=After(now,GlobalDelay);
                return true;
            }

            internal bool SetAlly(int i,bool friend,bool enabled)
            {
                if(!Valid(i))return false;
                if(enabled)
                {
                    if(!Summary(i,friend).MayTeam)return false;
                    Ally=i;data.ally=Id(i);
                    return true;
                }
                if(Ally!=i)return false;
                Ally=-1;data.ally="";
                return true;
            }
        }

        internal static float DuelPace(int rank) => 1f - global::System.Math.Max(0,global::System.Math.Min(MaxRank,rank))*.035f;
        internal static int DuelStamina(int rank) => global::System.Math.Max(0,global::System.Math.Min(MaxRank,rank));
    }
}
CS_NRO_RIVALRY
printf '%s\n' 'fileFormatVersion: 2' 'guid: bc281442049449f6bafeb917843d784b' > 'Assets/Scripts/Assembly-CSharp/Game1/OfflineRivalry.cs.meta'
python3 - "$PWD" <<'PY_NRO_RIVALRY'
from pathlib import Path
import sys
g=Path(sys.argv[1])/"Assets/Scripts/Assembly-CSharp/Game1"
def edit(file, *changes):
    p=g/file
    s=p.read_text(encoding="utf-8")
    for a,b in changes:
        if s.count(a)!=1: raise SystemExit(f"Rivalry anchor in {file}: {a[:170]!r}, got {s.count(a)}")
        s=s.replace(a,b,1)
    p.write_text(s,encoding="utf-8")

edit("OfflineLivingWorld.cs",
    ("            internal readonly long Power;\n", "            internal readonly long Power;\n            internal readonly OfflineRivalry.View Rivalry;\n"),
    ("int bodyPart=-1, int legPart=-1)", "int bodyPart=-1, int legPart=-1, OfflineRivalry.View rivalry=default)"),
    ("BodyPart=bodyPart; LegPart=legPart;\n", "BodyPart=bodyPart; LegPart=legPart; Rivalry=rivalry;\n"),
    ("            public CitizenSave[] citizens;\n","            public CitizenSave[] citizens;\n            public OfflineRivalry.SaveData rivalry;\n"),
    ("            private readonly CitizenSave[] citizens;\n","            private readonly CitizenSave[] citizens;\n            private readonly OfflineRivalry.Book rivals;\n"),
    ("                data=new SaveData { clock=saved == null || saved.clock <= 0 ? now : Cap(saved.clock,0,DateTime.MaxValue.Ticks), citizens=citizens };",
'''                rivals=new OfflineRivalry.Book(saved?.rivalry,Citizens.Length,now);
                if(rivals.Ally>=0 && !rivals.Summary(rivals.Ally,citizens[rivals.Ally].friend).MayTeam)
                    rivals.SetAlly(rivals.Ally,false,false);
                data=new SaveData { clock=saved == null || saved.clock <= 0 ? now : Cap(saved.clock,0,DateTime.MaxValue.Ticks),
                    citizens=citizens, rivalry=rivals.Snapshot() };'''),
    ("                    c.power=Cap(c.power+steps*rate,d.InitialPower,MaxStrength);","                    c.power=Cap(c.power+steps*rate+rivals.Train(i,now,c.power),d.InitialPower,MaxStrength);"),
    ("                    if(c.map!=keptMap && steps>0 && d.Route.Length>1)","                    if(i!=rivals.Ally && c.map!=keptMap && steps>0 && d.Route.Length>1)"),
    ('''                int count=0;
                for(int i=0;i<citizens.Length && count<MaxVisible;i++)
                    if(citizens[i].map==map) visible[count++]=Build(citizens[i]);''',
'''                int count=0, ally=rivals.Ally, priority=-1;
                if(ally>=0)
                {
                    var companion=citizens[ally];
                    if(companion.map!=map){companion.map=map;dirty=true;}
                    visible[count++]=Build(companion);
                }
                // Reserve one existing slot for a relevant rematch, not another actor.
                for(int i=0;i<citizens.Length;i++)
                    if(i!=ally && citizens[i].map==map && rivals.CanApproach(i,now))
                    {priority=i;visible[count++]=Build(citizens[i]);break;}
                for(int i=0;i<citizens.Length && count<MaxVisible;i++)
                    if(i!=ally && i!=priority && citizens[i].map==map) visible[count++]=Build(citizens[i]);'''),
    ("                        if(c.map==map || (j<citizens.Length/2", "                        if(i==rivals.Ally || c.map==map || (j<citizens.Length/2"),
    ("            internal bool Befriend(string id,out string message,out bool changed)",
'''            internal bool IsAlly(string id) => TryIndex(id,out int i) && rivals.Ally==i;
            internal bool CanApproach(string id,long now) => TryIndex(id,out int i) && rivals.CanApproach(i,now);
            internal bool Offer(string id,long now,out bool aiWon)
            {
                aiWon=false;
                if(!TryIndex(id,out int i) || !rivals.Offer(i,now,out aiWon))return false;
                dirty=true;
                return true;
            }
            internal bool Team(string id,bool enabled)
            {
                if(!TryIndex(id,out int i) || !rivals.SetAlly(i,citizens[i].friend,enabled))return false;
                dirty=true;
                nextPresenceUpdate=0;
                return true;
            }

            internal bool Befriend(string id,out string message,out bool changed)'''),
    ('''                    case "kill": Increment(ref c.kills); reward=250L+c.power/11500L; break;''',
'''                    case "training-kill":
                        reward=rivals.Train(i,DateTime.UtcNow.Ticks,c.power);
                        goto case "kill";
                    case "kill": Increment(ref c.kills); reward+=250L+c.power/11500L; break;'''),
    ('''                if(!playerWon && !draw)Increment(ref c.wins);
                c.power''',
'''                if(!playerWon && !draw)Increment(ref c.wins);
                rivals.AcceptResult(i,playerWon,draw,DateTime.UtcNow.Ticks);
                c.power'''),
    ("            private static Profile Build(CitizenSave c)", "            private Profile Build(CitizenSave c)"),
    ("                string activity=d.Role==", "                var rivalry=rivals.Summary(c.index,c.friend);\n                string activity=rivalry.Allied ? \"Đồng đội đi cùng\" : rivalry.Training ? \"Đang tập chuẩn bị tái đấu\" : d.Role=="),
    ("-20000-c.index,look,c.map,gear.Body,gear.Legs);","-20000-c.index,look,c.map,gear.Body,gear.Legs,rivalry);"),
    ("        internal static bool TryInviteFriend(string id,out string message)",
'''        internal static bool IsAlly(string id) => World?.IsAlly(id)==true;
        internal static bool RivalApproaches(string id) => World?.CanApproach(id,DateTime.UtcNow.Ticks)==true;

        private static bool Near(string id,int dx,int dy)
        {
            var player=Char.myCharz();
            if(player==null || player.cHP<=0)return false;
            foreach(var pair in Presence)
                if(pair.Value==id && TryGetProfile(pair.Key,out _) &&
                    global::System.Math.Abs((long)pair.Key.cx-player.cx)<=dx &&
                    global::System.Math.Abs((long)pair.Key.cy-player.cy)<=dy)return true;
            return false;
        }

        internal static bool TryRivalOffer(Profile profile)
        {
            if(profile==null || NroPortableSaveMenu.BlocksGameplay || !LocalTraining.CanOpenSaveOverlay() ||
                !Near(profile.Id,72,50))return false;
            var world=World;
            if(world==null || !world.Offer(profile.Id,DateTime.UtcNow.Ticks,out bool aiWon))return false;
            OfflineEconomy.Message(aiWon
                ? profile.Name+" nhắn: Lần trước tôi dẫn trước. Rảnh thì đấu lại!"
                : profile.Name+" nhắn: Tôi tập thêm rồi. Thử tái đấu khi bạn sẵn sàng nhé!");
            LocalTraining.RequestAchievementSave();
            return true;
        }

        internal static bool TrySetAlliance(string id,bool enabled,out string message)
        {
            var world=World;
            if(world==null || !Near(id,92,64) || !LocalTraining.CanOpenSaveOverlay())
            {message="Hãy đến gần AI ở chỗ an toàn để đổi tổ đội.";return false;}
            if(!world.Team(id,enabled))
            {message="Cần kết bạn và hoàn thành ít nhất 3 trận đấu tập.";return false;}
            LocalTraining.RequestAchievementSave();
            message=enabled ? "Đã kết đội. AI sẽ theo bạn và chỉ hỗ trợ đánh quái thường ngoài phó bản."
                : "Đã rời tổ đội; vẫn giữ kết bạn và lịch sử.";
            return true;
        }

        internal static bool TryInviteFriend(string id,out string message)''')
)

edit("LivingWorldActors.cs",
    ('''            if (SeekDrop(u, now) || TryDepart(u, now)) return;
            var ch = u.sprite;
            Mob found = LocalTraining.FindLivingTarget(ch.charID, ch.cx, ch.cy, WantsBoss(u.profile));''',
'''            var ch = u.sprite;
            bool companion = OfflineLivingWorld.IsAlly(u.profile.Id);
            bool wantsTalk = !companion && OfflineLivingWorld.RivalApproaches(u.profile.Id);
            var player = Char.myCharz();
            if (player != null && (wantsTalk || companion))
            {
                long dx = global::System.Math.Abs((long)player.cx - ch.cx);
                long dy = global::System.Math.Abs((long)player.cy - ch.cy);
                if (wantsTalk && dx<=72 && dy<=50) OfflineLivingWorld.TryRivalOffer(u.profile);
                if ((wantsTalk && dx<=200 && dy<=100 && LocalTraining.CanOpenSaveOverlay()) ||
                    (companion && (dx>96 || dy>58)))
                {
                    if (u.target != null) LocalTraining.ReleaseLivingTarget(ch.charID, u.target);
                    u.target=null;
                    int side=ch.cx<player.cx ? -1 : 1;
                    if (wantsTalk && dx<=72 && dy<=50) return;
                    BeginStep(u,player.cx+side*40,player.cy);
                    return;
                }
            }
            if (!companion && (SeekDrop(u, now) || TryDepart(u, now))) return;
            Mob found = LocalTraining.FindLivingTarget(ch.charID, ch.cx, ch.cy, !companion && WantsBoss(u.profile));
            if (companion && found != null && found.isBoss)
            {
                LocalTraining.ReleaseLivingTarget(ch.charID,found);
                found=null;
            }'''),
    ('''            // Quietly pace between nearby safe cells rather than teleporting to a new enemy.
            if (now >= u.readyAt)''',
'''            // A companion stays near the player; ordinary visitors can pace.
            if (companion && player != null)
            {
                if (global::System.Math.Abs((long)player.cx-ch.cx)>46 || global::System.Math.Abs((long)player.cy-ch.cy)>24)
                    BeginStep(u,player.cx+(ch.cx<player.cx?-36:36),player.cy);
                return;
            }
            // Quietly pace between nearby safe cells rather than teleporting to a new enemy.
            if (now >= u.readyAt)'''),
    ('''            Mob target = u.target;
            if (target == null || target.hp <= 0 || !StrikeClear''',
'''            Mob target = u.target;
            if (target!=null && target.isBoss && OfflineLivingWorld.IsAlly(u.profile.Id))
            {
                LocalTraining.ReleaseLivingTarget(ch.charID,target);
                u.target=null;
                return;
            }
            if (target == null || target.hp <= 0 || !StrikeClear'''),
    ('''            OfflineLivingWorld.RecordAction(u.profile.Id, "kill");''',
'''            OfflineLivingWorld.RecordAction(u.profile.Id, target.isBoss ? "kill" : "training-kill");''')
)

edit("OfflineLivingDuel.cs",
    ("internal LivingDuelPractice(int style=0)", "internal LivingDuelPractice(int style=0,int training=0)"),
    ('''            pace=style==1?.89f:style==2?1.13f:1f;
            if(style==1)nextHit=1.72f;''',
'''            pace=(style==1?.89f:style==2?1.13f:1f)*OfflineRivalry.DuelPace(training);
            if(style==1)nextHit=1.72f;
            nextHit*=OfflineRivalry.DuelPace(training);
            RivalMax=StartRival+OfflineRivalry.DuelStamina(training);
            Rival=RivalMax;'''),
    ("        internal int Rival { get; private set; } = StartRival;","        internal int RivalMax { get; }\n        internal int Rival { get; private set; }"),
    ("int a=Player*StartRival, b=Rival*StartPlayer;","int a=Player*RivalMax, b=Rival*StartPlayer;"),
    ('''            bout=new LivingDuelPractice(opponent.Role=="challenger"?1:opponent.Role=="traveler"?2:0);''',
'''            bout=new LivingDuelPractice(opponent.Role=="challenger"?1:opponent.Role=="traveler"?2:0,opponent.Rivalry.Rank);'''),
    ('''                GUI.Label(new Rect(172,63,145,25),"Đối thủ  "+bout.Rival+"/12",small);''',
'''                GUI.Label(new Rect(172,63,145,25),"Đối thủ  "+bout.Rival+"/"+bout.RivalMax,small);'''),
    ("bout.Rival,LivingDuelPractice.StartRival,red);","bout.Rival,bout.RivalMax,red);")
)

edit("OfflineLivingWorldUi.cs",
    ('''        private static string status = "";''','''        private static string status = "";
        private static bool confirmTeam;'''),
    ("            view = next;\n            scroll", "            view = next;\n            confirmTeam = false;\n            scroll"),
    ('''            float contentHeight = 145f + Mathf.Max(1, gear.Length) * itemHeight + (string.IsNullOrEmpty(status) ? 0f : 52f);''',
'''            bool showRivalry = !profile.IsPlayer;
            bool mayChooseTeam = boundActor!=null && showRivalry &&
                (profile.Rivalry.MayTeam || profile.Rivalry.Allied);
            float summaryY = 148f + Mathf.Max(1,gear.Length)*itemHeight;
            float statusY = summaryY + (showRivalry ? 104f : 0f) + (mayChooseTeam ? 88f : 0f);
            float contentHeight = Mathf.Max(154f,statusY + (string.IsNullOrEmpty(status) ? 0f : 52f));'''),
    ('''                if (!string.IsNullOrEmpty(status))
                    GUI.Label(new Rect(0f, 148f + Mathf.Max(1, gear.Length) * itemHeight, contentWidth, 50f), status, wrap);''',
'''                if(showRivalry)
                {
                    var r=profile.Rivalry;
                    GUI.Label(new Rect(0f,summaryY,contentWidth,25f),"Đối thủ & tổ đội",heading);
                    GUI.Label(new Rect(0f,summaryY+25f,contentWidth,26f),
                        "Bạn: "+r.Wins+" thắng / "+r.Losses+" thua / "+r.Draws+" hòa  ·  AI luyện cấp "+r.Rank,wrap);
                    string recent=string.IsNullOrEmpty(r.Recent)?"Chưa đấu":r.Recent.Replace("W","thắng ").Replace("L","thua ").Replace("D","hòa ").Trim();
                    GUI.Label(new Rect(0f,summaryY+50f,contentWidth,31f),"Gần đây: "+recent,wrap);
                    GUI.Label(new Rect(0f,summaryY+77f,contentWidth,27f),r.Allied ? "Đang là đồng đội" :
                        r.Training ? "AI đang luyện để tái đấu" : "Kết bạn + 3 lần đấu tập để mở tổ đội.",wrap);
                }
                if(mayChooseTeam)
                {
                    bool leave=profile.Rivalry.Allied;
                    if(!confirmTeam)
                    {
                        if(GUI.Button(new Rect(0f,summaryY+105f,contentWidth,36f),leave?"Rời tổ đội":"Mời đi cùng"))
                            confirmTeam=true;
                    }
                    else
                    {
                        GUI.Label(new Rect(0f,summaryY+104f,contentWidth,40f),
                            leave?"Rời đội vẫn giữ lịch sử và kết bạn.":"Chỉ một đồng đội, hỗ trợ quái thường ngoài phó bản.",wrap);
                        float teamHalf=(contentWidth-4f)*.5f;
                        if(GUI.Button(new Rect(0f,summaryY+144f,teamHalf,37f),"Hủy"))confirmTeam=false;
                        if(GUI.Button(new Rect(teamHalf+4f,summaryY+144f,teamHalf,37f),"Xác nhận"))
                        {
                            OfflineLivingWorld.TrySetAlliance(profile.Id,!leave,out status);
                            if(OfflineLivingWorld.TryGetProfile(boundActor,out var updated))profile=updated;
                            confirmTeam=false;
                        }
                    }
                }
                if(!string.IsNullOrEmpty(status))
                    GUI.Label(new Rect(0f,statusY,contentWidth,50f),status,wrap);''')
)

PY_NRO_RIVALRY


# Offline 16-way tournament and UTC+7 claim ledger, after LivingWorld/Rivalry
python3 - <<'PY_NRO_CUP_STATE'
from pathlib import Path
import sys
d=Path("Assets/Scripts/Assembly-CSharp/Game1")
if any((d/n).exists() for n in ('NroCupRules.cs','NroCupRules.cs.meta','NroCupBridge.cs','NroCupBridge.cs.meta')): raise SystemExit('Tournament sources already exist; prepare a clean project.')
def edit(name,old,new):
 p=d/name;b=p.read_bytes()
 s=b.decode("utf-8").replace("\r\n","\n")
 if s.count(old)!=1:raise SystemExit("Tournament hook mismatch: "+name+" "+old[:48]+" "+str(s.count(old)))
 p.write_bytes(s.replace(old,new,1).replace("\n","\r\n" if b"\r\n" in b else "\n").encode("utf-8"))
edit("OfflineEconomy.cs","public OfflineLivingWorld.SaveData livingWorld;","public OfflineLivingWorld.SaveData livingWorld;\n            public NroCup.State tournament;")
a="        internal bool HasShop(int npc) =>"
edit("OfflineEconomy.cs",a,"        internal NroCup.State Tournament => wallet.tournament;\n\n        // The rank receipt, pending balance and green gems belong to ONE wallet JSON.\n        internal bool CommitTournament(NroCup.State next,int award,out string message)\n        {\n            message=\"Chưa lưu được giải đấu. Hãy thử lại.\";\n            if(next==null || !LocalTraining.CanCommitAchievementReward(this))return false;\n            var old=wallet.tournament;\n            if(award<0 || (award>0 && (old==null || old.pending!=award || next.pending!=0)))return false;\n            if(award>0 && wallet.gems>int.MaxValue-award){message=\"Ví Ngọc Xanh không còn đủ chỗ.\";return false;}\n            string before=NroSaveCopy.GetGameString(saveKey);int oldGems=wallet.gems;\n            try{\n                wallet.tournament=next;wallet.gems+=award;\n                if(award!=0)UpdateBalance();\n                LocalTraining.Save();\n            }\n            catch(Exception err){\n                wallet.tournament=old;wallet.gems=oldGems;\n                NroSaveCopy.SetGameString(saveKey,before);\n                if(award!=0)UpdateBalance();\n                Debug.LogException(err);return false;\n            }\n            message=\"\";return true;\n        }\n\n"+a)
edit("GameScr.cs","LivingWorldActors.Tick();","LivingWorldActors.Tick();\n            NroCup.Poll();")
PY_NRO_CUP_STATE
cat > 'Assets/Scripts/Assembly-CSharp/Game1/NroCupRules.cs' <<'CS_NroCupRules'
using System;
using System.Collections.Generic;
using M = global::System.Math;

namespace Game1
{
    // Daily 16-player elimination; pure rules kept separate from the wallet and Unity display.
    internal static partial class NroCup
    {
        internal const int SeasonDays=7, Exchanges=9;
        internal const string PlayerId="player";
        [Serializable] public sealed class Fighter
        {
            public string id,name; public long power; public int look,body,leg,wins,margin,seed,training;
        }
        [Serializable] public sealed class Match
        {
            public int a=-1,b=-1,winner=-1,scoreA,scoreB,played,seed;
            public bool walkover;
            public int[] attacksA=new int[Exchanges], attacksB=new int[Exchanges],
                         hpA=new int[Exchanges], hpB=new int[Exchanges];
        }
        [Serializable] public sealed class Honor { public int season,points; public string id,name; }
        [Serializable] public sealed class SeasonRow { public string id,name; public int points,wins,bonus,days; }
        [Serializable] public sealed class State
        {
            public int version,firstDay,season,day,rank,lastPayDay=-1,lastPayRank,lastPayAmount;
            public long pending;
            public bool joined,hasPlayed;
            public string lastNotice;
            public Fighter[] entrants;
            public Match[] matches;
            public Honor[] history=new Honor[0];
            public SeasonRow[] ledger=new SeasonRow[0];
        }
        internal static int DayKey(DateTime utc) => (int)((utc.Ticks-13L*TimeSpan.TicksPerHour)/TimeSpan.TicksPerDay);
        internal static DateTime CutoffUtc(int day) => new DateTime(((long)day+1)*TimeSpan.TicksPerDay+13L*TimeSpan.TicksPerHour,DateTimeKind.Utc);
        internal static int RewardForRank(int rank) => rank==1 ? 300 : rank>=2 && rank<=5 ? 100 : rank>=6 && rank<=10 ? 50 : 0;
        static int Hash(string s,int salt)
        {
            unchecked {
                uint n=2166136261u^(uint)salt;
                for(int i=0;i<s.Length;i++) n=(n^s[i])*16777619u;
                n^=n>>16;n*=2246822519u;n^=n>>13;n*=3266489917u;n^=n>>16;
                return (int)(n&0x7fffffff);
            }
        }
        static int Mix(int seed,int t,int salt)
        {
            unchecked { uint n=(uint)seed+0x9e3779b9u*(uint)(t+1)+(uint)salt*0x85ebca6bu;
                n=(n^(n>>16))*0x21f0aaadu;n=(n^(n>>15))*0x735a2d97u;return (int)((n^(n>>15))&0x7fffffff); }
        }
        static SeasonRow Row(State s,string id,string name)
        {
            foreach(var r in s.ledger) if(r.id==id){r.name=name;return r;}
            var entry=new SeasonRow{id=id,name=name};
            Array.Resize(ref s.ledger,s.ledger.Length+1);s.ledger[s.ledger.Length-1]=entry;return entry;
        }
        internal static bool RosterReady(Fighter[] roster)
        {
            if(roster==null)return false;
            var ids=new HashSet<string>(StringComparer.Ordinal); bool mine=false;
            foreach(var x in roster) if(x!=null && !string.IsNullOrEmpty(x.id)){ids.Add(x.id);if(x.id==PlayerId)mine=true;}
            return mine && ids.Count>=16;
        }
        internal static State Create(int day,Fighter[] roster)
        {
            if(!RosterReady(roster))return null;
            var s=new State{version=1,firstDay=day,season=1}; StartDay(s,day,roster); return s;
        }
        static void StartDay(State s,int day,Fighter[] roster)
        {
            var seen=new HashSet<string>(StringComparer.Ordinal); var list=new List<Fighter>();
            Fighter player=null;
            foreach(var f in roster)
            {
                if(f==null||string.IsNullOrEmpty(f.id)||!seen.Add(f.id))continue;
                if(f.id==PlayerId)player=f;else list.Add(f);
            }
            list.Sort((x,y)=>{int c=Hash(x.id,day).CompareTo(Hash(y.id,day));return c!=0?c:string.CompareOrdinal(x.id,y.id);});
            var selected=list.GetRange(0,15);selected.Add(player);
            selected.Sort((x,y)=>{int c=Hash(x.id,unchecked(day*53+11)).CompareTo(Hash(y.id,unchecked(day*53+11)));
                return c!=0?c:string.CompareOrdinal(x.id,y.id);});
            s.day=day;s.entrants=new Fighter[16];s.matches=new Match[15];s.joined=false;s.hasPlayed=false;s.rank=0;
            for(int i=0;i<16;i++){
                var f=selected[i];var r=Row(s,f.id,f.name);
                decimal p=M.Max(1,f.power)*(100m+(f.id==PlayerId?0:r.bonus))/100m;
                s.entrants[i]=new Fighter{id=f.id,name=f.name,power=(long)M.Min(p,long.MaxValue),
                    look=f.look,body=f.body,leg=f.leg,seed=i,training=f.id==PlayerId?0:r.bonus};
            }
            for(int i=0;i<15;i++)s.matches[i]=new Match{a=i<8?i*2:-1,b=i<8?i*2+1:-1,seed=Mix(day,i,17)};
        }
        internal static int IndexMine(State s) => s?.entrants==null?-1:Array.FindIndex(s.entrants,x=>x.id==PlayerId);
        internal static int[] StandingOrder(State s)
        {
            if(s?.entrants==null)return new int[0];
            var order=new int[s.entrants.Length];for(int i=0;i<order.Length;i++)order[i]=i;
            Array.Sort(order,(i,j)=>{var a=s.entrants[i];var b=s.entrants[j];
                int c=b.wins.CompareTo(a.wins);if(c==0)c=b.margin.CompareTo(a.margin);
                if(c==0)c=a.seed.CompareTo(b.seed);return c;});return order;
        }
        internal static int FindRank(State s,int entrant) => Array.IndexOf(StandingOrder(s),entrant)+1;
        static void Finish(State s,int idx,int winner)
        {
            var m=s.matches[idx];m.winner=winner;s.entrants[winner].wins++;
            int spread=m.scoreA-m.scoreB;
            s.entrants[m.a].margin+=spread;s.entrants[m.b].margin-=spread;
            if(idx<14){int parent=idx<8?8+idx/2:idx<12?12+(idx-8)/2:14;
                if((idx&1)==0)s.matches[parent].a=winner;else s.matches[parent].b=winner;}
        }
        // Punch interrupts blast; blast outranges evade; evade counters punch.
        static int Outcome(int a,int b) => a==b?0:((a+1)%3==b?1:-1);
        static int Action(State s,Match m,bool left)
        {
            var f=s.entrants[left?m.a:m.b]; int pattern=Mix(m.seed,m.played,left?3:7)%100;
            int style=Hash(f.id,47)%3;
            if(m.played>0 && pattern<28+M.Min(22,f.training/3)){
                int previous=left?m.attacksB[m.played-1]:m.attacksA[m.played-1];
                return (previous+2)%3;
            }
            return pattern<59?style:Mix(m.seed,m.played,left?11:13)%3;
        }
        internal static int Forecast(State s,int idx,bool left) => Action(s,s.matches[idx],left);
        static int Hit(int move,int outcome,int edge,int noise)
            => M.Max(1, (move==2?8:move==1?15:12) + (outcome>0?10:outcome<0?-8:0)+edge+noise);
        static void Exchange(State s,int idx,int a,int b)
        {
            var m=s.matches[idx];int k=m.played;int result=Outcome(a,b);
            double ratio=M.Log10((double)s.entrants[m.a].power)-M.Log10((double)s.entrants[m.b].power);
            int edge=(int)M.Round(M.Max(-6.0,M.Min(6.0,ratio*2.0)));
            m.attacksA[k]=a;m.attacksB[k]=b;
            edge+=M.Min(6,s.entrants[m.a].training/10)-M.Min(6,s.entrants[m.b].training/10);
            int da=Hit(a,result,edge,Mix(m.seed,k,19)%5-2), db=Hit(b,-result,-edge,Mix(m.seed,k,23)%5-2);
            if(result>0 && a==2)db=0; if(result<0 && b==2)da=0;
            m.scoreA=M.Min(100,m.scoreA+da);m.scoreB=M.Min(100,m.scoreB+db);
            m.hpA[k]=100-m.scoreB;m.hpB[k]=100-m.scoreA;m.played++;
            if(m.scoreA==100||m.scoreB==100||m.played==Exchanges){
                int winner= m.scoreA!=m.scoreB?(m.scoreA>m.scoreB?m.a:m.b):
                    da!=db?(da>db?m.a:m.b):(s.entrants[m.a].seed<s.entrants[m.b].seed?m.a:m.b);
                Finish(s,idx,winner);
            }
        }
        internal static bool Manual(State s,int idx,int choice)
        {
            if(s==null||!s.joined||idx<0||idx>=15||choice<0||choice>2)return false;
            var m=s.matches[idx];int me=IndexMine(s);
            if(m.winner>=0||m.a<0||m.b<0||(m.a!=me&&m.b!=me))return false;
            bool left=m.a==me;int rival=Action(s,m,!left);
            Exchange(s,idx,left?choice:rival,left?rival:choice);
            if(m.winner>=0)s.hasPlayed=true;
            s.rank=s.hasPlayed?FindRank(s,me):0;return true;
        }
        internal static bool SimOne(State s,int i)
        {
            if(s==null||i<0||i>=15)return false;
            int me=IndexMine(s);var m=s.matches[i];
            if(m.winner>=0||m.a<0||m.b<0||m.a==me||m.b==me)return false;
            while(m.winner<0)Exchange(s,i,Action(s,m,true),Action(s,m,false));
            if(s.hasPlayed)s.rank=FindRank(s,me);return true;
        }
        internal static int SimAllAvailable(State s)
        {int count=0;for(int i=0;i<15;i++)if(SimOne(s,i))count++;return count;}
        static void Settle(State s)
        {
            int me=IndexMine(s);
            for(int i=0;i<15;i++){
                var m=s.matches[i];if(m.winner>=0)continue;
                if(!SimOne(s,i)){
                    // At the bell an unfinished personal bout is a forfeit, NEVER a played match.
                    m.walkover=true;
                    if(m.a==me)m.scoreB=100;else m.scoreA=100;
                    Finish(s,i,m.a==me?m.b:m.a);
                }
            }
            var order=StandingOrder(s);int rank=s.hasPlayed?Array.IndexOf(order,me)+1:0;
            int reward=RewardForRank(rank);
            if(s.lastPayDay<s.day){
                s.lastPayDay=s.day;s.lastPayRank=rank;s.lastPayAmount=reward;
                s.pending=s.pending>long.MaxValue-reward?long.MaxValue:s.pending+reward;
                for(int pos=0;pos<order.Length;pos++){
                    if(order[pos]==me&&!s.hasPlayed)continue;
                    var f=s.entrants[order[pos]];var row=Row(s,f.id,f.name);
                    row.points+=16-pos+(pos==0?4:0);row.wins+=f.wins;row.days++;
                }
            }
        }
        static void EndSeason(State s,int nextSeason)
        {
            SeasonRow champion=null;
            foreach(var r in s.ledger){
                if(r.days==0)continue;
                if(champion==null||r.points>champion.points||
                   (r.points==champion.points&&(r.wins>champion.wins||
                    (r.wins==champion.wins && string.CompareOrdinal(r.id,champion.id)<0))))champion=r;
            }
            if(champion!=null){
                var h=new Honor{season=s.season,id=champion.id,name=champion.name,points=champion.points};
                Array.Resize(ref s.history,s.history.Length+1);s.history[s.history.Length-1]=h;
            }
            foreach(var r in s.ledger){
                if(r.id!=PlayerId && r.days>0)r.bonus=M.Min(150,r.bonus+2+M.Min(15,r.points/r.days*3/4));
                r.points=r.wins=r.days=0;
            }
            s.season=nextSeason;
        }
        internal static bool Shift(State s,int day,Fighter[] roster)
        {
            if(s==null||day<=s.day||!RosterReady(roster))return false;
            Settle(s);int n=(day-s.firstDay)/SeasonDays+1;
            if(n>s.season)EndSeason(s,n);
            // No loop over absent days: no phantom tournaments, payouts or champions.
            StartDay(s,day,roster);
            s.lastNotice=s.lastPayRank==0?"Kỳ trước: chưa hoàn tất trận cá nhân.":("Kỳ trước: hạng "+s.lastPayRank+" · "+s.lastPayAmount+" Ngọc Xanh.");
            return true;
        }
    }
}
CS_NroCupRules
printf '%s\n' 'fileFormatVersion: 2' 'guid: 3e0e87fc00894d588a55aafa21f69821' > 'Assets/Scripts/Assembly-CSharp/Game1/NroCupRules.cs.meta'
cat > 'Assets/Scripts/Assembly-CSharp/Game1/NroCupBridge.cs' <<'CS_NroCupBridge'
using System;
using UnityEngine;

namespace Game1
{
    internal static partial class NroCup
    {
        internal static State Current { get {var s=LocalTraining.AchievementWallet?.Tournament;return s!=null && s.version==1?s:null;} }
        internal static int Mine() => IndexMine(Current);
        internal static int[] Standings() => StandingOrder(Current);
        static Fighter[] Roster()
        {
            var all=OfflineLivingWorld.GetRanking();var result=new Fighter[all.Length];
            for(int i=0;i<all.Length;i++){
                var x=all[i];var p=x.IsPlayer?Char.myCharz():null;
                result[i]=new Fighter{id=x.Id,name=x.Name,power=x.Power,look=p==null?x.Look:p.head,
                    body=p==null?x.BodyPart:p.body,leg=p==null?x.LegPart:p.leg};
            }
            return result;
        }
        // Unity serializes fields on this plain value tree. All changes are prepared on a detached copy.
        static State Copy(State s) => JsonUtility.FromJson<State>(JsonUtility.ToJson(s));
        static int Today() => DayKey(DateTime.UtcNow);
        internal static bool OpenOrSync()
        {
            var w=LocalTraining.AchievementWallet;if(w==null||!LocalTraining.CanCommitAchievementReward(w))return false;
            var stored=w.Tournament;int day=Today();
            if(stored!=null && stored.version!=0 && stored.version!=1)return false; // never overwrite future save formats
            if(stored!=null && stored.version==1 && day<=stored.day)return IsUsable(stored);
            var roster=Roster();if(!RosterReady(roster))return false;
            State next;
            if(stored==null || stored.version==0)next=Create(day,roster);
            else{
                if(!IsUsable(stored))return false;
                next=Copy(stored); if(!Shift(next,day,roster))return false;
            }
            string msg;return next!=null && w.CommitTournament(next,0,out msg);
        }
        internal static bool IsUsable(State s)
        {
            if(s==null||s.version!=1||s.firstDay>s.day||s.season<1||s.pending<0||
               s.ledger==null||s.history==null||s.entrants==null||s.entrants.Length!=16||s.matches==null||s.matches.Length!=15)return false;
            foreach(var f in s.entrants)if(f==null||string.IsNullOrEmpty(f.id)||f.power<1)return false;
            foreach(var r in s.ledger)if(r==null||string.IsNullOrEmpty(r.id))return false;
            if(IndexMine(s)<0)return false;
            foreach(var m in s.matches)if(m==null||m.a< -1||m.b< -1||m.a>=16||m.b>=16||
                 m.winner< -1||m.winner>=16||m.played<0||m.played>Exchanges||
                 m.attacksA==null||m.attacksA.Length!=Exchanges||m.attacksB==null||m.attacksB.Length!=Exchanges||
                 m.hpA==null||m.hpA.Length!=Exchanges||m.hpB==null||m.hpB.Length!=Exchanges)return false;
            return true;
        }
        static bool Prepare(out OfflineEconomy w,out State s,out string msg)
        {
            w=LocalTraining.AchievementWallet;s=null;msg="";
            if(w==null||!OpenOrSync()){msg="Chưa thể lưu giải đấu. Hãy thử lại khi bản đồ đã tải xong.";return false;}
            if(Today()!=Current.day){msg="Đồng hồ đang sớm hơn kỳ đã lưu. Không mở lại kỳ cũ.";return false;}
            s=Copy(Current);return s!=null;
        }
        static bool SaveAction(OfflineEconomy w,State s,string success,out string msg)
        {
            if(Today()!=s.day){OpenOrSync();msg="Đã sang kỳ mới lúc 20h. Hãy chọn lại trận.";return false;}
            if(!w.CommitTournament(s,0,out msg))return false;msg=success;return true;
        }
        internal static bool Join(out string msg)
        {
            if(!Prepare(out var w,out var s,out msg))return false;
            if(s.joined){msg="Bạn đã ghi danh kỳ này.";return false;}
            s.joined=true;return SaveAction(w,s,"Đã ghi danh. Hãy đấu trọn một trận để được xếp hạng.",out msg);
        }
        internal static bool Fight(int idx,int choice,out string msg)
        {
            int prior=Current?.day??-1;
            if(!Prepare(out var w,out var s,out msg))return false;
            if(s.day!=prior||!Manual(s,idx,choice)){msg="Trận này chưa sẵn sàng hoặc đã kết thúc.";return false;}
            return SaveAction(w,s,s.matches[idx].winner>=0?"Đã chốt kết quả trận.":"Đã ghi nhận hiệp đấu.",out msg);
        }
        internal static bool Advance(out string msg)
        {
            if(!Prepare(out var w,out var s,out msg))return false;
            int done=SimAllAvailable(s);if(done==0){msg="Chưa có cặp AI mới. Bạn có thể xem lại trận đã đấu.";return false;}
            return SaveAction(w,s,"Đã đấu "+done+" cặp AI. Chọn trận để xem diễn biến.",out msg);
        }
        internal static bool AdvanceMatch(int idx,out string msg)
        {
            int prior=Current?.day??-1;if(!Prepare(out var w,out var s,out msg))return false;
            if(prior!=s.day||!SimOne(s,idx)){msg="Không có cặp AI sẵn sàng ở ô này.";return false;}
            return SaveAction(w,s,"Đã có diễn biến của cặp đấu.",out msg);
        }
        internal static bool Claim(out string msg)
        {
            if(!Prepare(out var w,out var s,out msg))return false;
            long amount=s.pending;
            if(amount<=0){msg="Không có ngọc chờ nhận. Chốt hạng mỗi tối 20:00 giờ Việt Nam.";return false;}
            if(amount>int.MaxValue){msg="Số ngọc vượt sức chứa của ví.";return false;}
            s.pending=0;if(!w.CommitTournament(s,(int)amount,out msg))return false;
            msg="Đã nhận "+amount+" Ngọc Xanh.";return true;
        }
        internal static string NextPayout()
        {
            var s=Current;if(s==null)return "20:00 giờ Việt Nam";
            var wait=CutoffUtc(s.day)-DateTime.UtcNow;
            if(wait.TotalSeconds<=0)return "Đang chốt kỳ 20:00";
            return "20:00 giờ Việt Nam · còn "+(int)wait.TotalHours+"g "+wait.Minutes.ToString("00")+"p";
        }
        static float pollAt;
        internal static void Poll()
        {
            // Do not enroll the player or start a tournament just because the app was opened.
            var s=Current;if(s==null||Time.unscaledTime<pollAt)return;
            pollAt=Time.unscaledTime+2f;if(Today()>s.day)OpenOrSync();
        }
    }
}
CS_NroCupBridge
printf '%s\n' 'fileFormatVersion: 2' 'guid: f051ac60d43e49878fac62369c2c85e4' > 'Assets/Scripts/Assembly-CSharp/Game1/NroCupBridge.cs.meta'

# Daily tournament: use the existing two registration desks without altering NPC or boss data.
cat > Assets/Scripts/Assembly-CSharp/Game1/NroCupUi.cs <<'NRO_CUP_SCREEN'
using System;
using UnityEngine;
namespace Game1
{
    // Tournament presentation never touches live mob, duel or character HP. Replay samples
    // the immutable per-exchange tape from NroCup and paints private copies of real game sprites.
    internal static class NroCupUi
    {
        static readonly Color Ink = new Color(.045f,.085f,.13f,1f), Card = new Color(.09f,.16f,.23f,1f),
            Gold = new Color(.99f,.77f,.34f,1f), Teal = new Color(.23f,.86f,.78f,1f),
            Red = new Color(1,.44f,.33f,1f), Ice = new Color(.89f,.95f,1f,1f);
        static readonly string[] Tabs = {"Lịch đấu", "BXH", "Vô địch", "Thưởng"};
        static readonly string[] Actions = {"Đấm", "Chưởng", "Né"};
        static GUIStyle text,title,middle,micro,btn,smallBtn;
        static string notice="";
        static int map,day,tab,page,duel=-1,from,until; 
        static double nextSync, replayAt, replayBase;
        static bool open,seasonRanks;
        static NroCup.State cachedTable;static NroCup.SeasonRow[] seasonTable;
        static int[] rankTable;
        static void CacheRanks(NroCup.State s){
            if(object.ReferenceEquals(cachedTable,s))return;
            cachedTable=s;rankTable=NroCup.Standings();
            seasonTable=System.Array.FindAll(s.ledger??new NroCup.SeasonRow[0],row=>row!=null&&row.days>0);
            System.Array.Sort(seasonTable,(a,b)=>{
                int c=b.points.CompareTo(a.points);if(c!=0)return c;
                c=b.wins.CompareTo(a.wins);return c!=0?c:string.CompareOrdinal(a.id,b.id);
            });
        }
        static readonly Char[] sprites=new Char[2];
        static readonly int[] spriteKeys={-1,-1};
        static readonly mGraphics brush=new mGraphics();
        internal static bool IsOpen => open;
        static bool Arena(int id) => id==52 || id==129;
        internal static void Open()
        {
            if (!LocalTraining.IsPlaying || !Arena(TileMap.mapID) || NroPortableSaveMenu.BlocksGameplay ||
                !LocalTraining.CanOpenSaveOverlay()) { OfflineEconomy.Message("Hãy dừng giao chiến trước khi ghi danh."); return; }
            if (!NroCup.OpenOrSync() || NroCup.Current==null) { OfflineEconomy.Message("Chưa mở được sổ đại hội."); return; }
            LocalTraining.SyncTrainingClockForOverlay();
            map=TileMap.mapID; day=NroCup.Current.day; open=true; tab=page=0; nextSync=0;
            notice=NroCup.Current.lastNotice ?? ""; ClearStage(); CancelInput();
        }
        static void CancelInput(){ if(Main.main!=null) Main.main.CancelInputForSaveOverlay(); }
        static void ClearStage(){duel=-1; from=until=0; sprites[0]=sprites[1]=null;spriteKeys[0]=spriteKeys[1]=-1;}
        static void Close(){open=false;cachedTable=null;rankTable=null;seasonTable=null; ClearStage(); LocalTraining.SyncTrainingClockForOverlay(); CancelInput();}
        static Rect R(float x,float y,float w,float h)=>new Rect(x,y,w,h);
        static void Fill(Rect r,Color c)
        {
            if(Event.current.type!=EventType.Repaint||r.width<=0||r.height<=0)return;
            var prev=GUI.color; GUI.color=c;GUI.DrawTexture(r,Texture2D.whiteTexture);GUI.color=prev;
        }
        static void Write(Rect r,string s,GUIStyle style,Color col)
        {
            var previous=GUI.contentColor; GUI.contentColor=col; GUI.Label(r,s,style);GUI.contentColor=previous;
        }
        static bool Button(Rect r,string s,bool enabled=true,bool small=false)
        {
            bool prev=GUI.enabled; GUI.enabled=prev&&enabled;
            bool hit=GUI.Button(r,s,small?smallBtn:btn);GUI.enabled=prev;return hit;
        }
        static GUIStyle Style(GUIStyle basis,int size,TextAnchor anchor,bool bold)
        {
            var s=new GUIStyle(basis){fontSize=size,alignment=anchor,wordWrap=false,clipping=TextClipping.Clip,
                fontStyle=bold?FontStyle.Bold:FontStyle.Normal};s.normal.textColor=Color.white;return s;
        }
        static void Styles()
        {
            if(text!=null)return;
            text=Style(GUI.skin.label,14,TextAnchor.MiddleLeft,false);
            micro=Style(text,12,TextAnchor.MiddleLeft,false);
            title=Style(text,18,TextAnchor.MiddleLeft,true);
            middle=Style(text,15,TextAnchor.MiddleCenter,true);
            btn=Style(GUI.skin.button,14,TextAnchor.MiddleCenter,true);
            smallBtn=Style(GUI.skin.button,12,TextAnchor.MiddleCenter,false);
        }
        static string Round(int index) => index<8?"Vòng 16":index<12?"Tứ kết":index<14?"Bán kết":"Chung kết";
        static bool Valid(NroCup.State s,int idx) => s.entrants!=null&&idx>=0&&idx<s.entrants.Length&&s.entrants[idx]!=null;
        static string Name(NroCup.State s,int idx) => Valid(s,idx)?s.entrants[idx].name:"Chờ đối thủ";
        static bool Ready(NroCup.State s,NroCup.Match m) => m!=null&&Valid(s,m.a)&&Valid(s,m.b);
        static int Active(NroCup.State s)
        {
            int me=NroCup.Mine();
            if(me<0||!s.joined||s.matches==null)return -1;
            for(int i=0;i<s.matches.Length;i++){var m=s.matches[i];if(Ready(s,m)&&m.winner<0&&(m.a==me||m.b==me))return i;}
            return -1;
        }
        static double Clock=>Time.realtimeSinceStartupAsDouble;
        internal static void Paint(float width,float height)
        {
            if(!open)return;
            if(!LocalTraining.IsPlaying||TileMap.mapID!=map){Close();return;}
            double now=Clock;
            if(now>=nextSync){nextSync=now+1; if(!NroCup.OpenOrSync()||NroCup.Current==null){Close();return;}}
            var s=NroCup.Current;
            if(day!=s.day){day=s.day;ClearStage();page=0;notice=s.lastNotice??"";}
            Styles();
            // Design grid: physical touch targets scale with the same safe area as SAVE / FPS.
            float w=Mathf.Min(610,width-8), h=Mathf.Min(409,height-8);
            if(w<190||h<165){Close();return;}
            float sc=Mathf.Min(1,Mathf.Min(w/397f,h/306f));
            w/=sc;h/=sc;
            Matrix4x4 old=GUI.matrix;
            Fill(R(0,0,width,height),new Color(.014f,.026f,.045f,.92f));
            GUI.BeginGroup(R((width-w*sc)/2,(height-h*sc)/2,w*sc,h*sc));
            try
            {
                GUIUtility.ScaleAroundPivot(new Vector2(sc,sc),Vector2.zero);
                Fill(R(0,0,w,h),Ink); Fill(R(0,0,4,h),Gold);
                if(Button(R(w-65,6,58,32),"Đóng")){Close();return;}
                Write(R(13,5,w-83,32),"ĐẠI HỘI VÕ THUẬT   /   MÙA "+s.season,title,Gold);
                if(duel>=0) { PaintStage(s,w,h);return; }
                float tw=(w-22)/4;
                for(int i=0;i<Tabs.Length;i++){
                    var r=R(11+i*tw,44,tw-3,34);
                    if(Button(r,Tabs[i])){tab=i;page=0;notice="";}
                    if(tab==i)Fill(R(r.x,r.yMax-3,r.width,3),Teal);
                }
                if(tab==0) Bracket(s,w,h); else if(tab==1) Rankings(s,w,h); else if(tab==2) Honors(s,w,h); else Rewards(s,w,h);
                if(!string.IsNullOrEmpty(notice)) Write(R(13,h-34,w-26,30),notice,micro,Gold);
            }
            finally{GUI.matrix=old;GUI.EndGroup();}
        }
        static int Rows(float h) => Mathf.Clamp((int)((h-184)/35),2,6);
        static void Pager(float w,float y,int length,int rows)
        {
            int max=global::System.Math.Max(0,(length-1)/rows);page=Mathf.Clamp(page,0,max);
            if(Button(R(w-155,y,40,32),"‹",page>0))page--;
            Write(R(w-113,y,58,32),(page+1)+"/"+(max+1),middle,Ice);
            if(Button(R(w-56,y,44,32),"›",page<max))page++;
        }
        static void StartStage(NroCup.State s,int idx,int start)
        {
            var m=s.matches[idx];ClearStage();duel=idx;from=Mathf.Clamp(start,0,m.played);until=m.played;
            replayBase=0;replayAt=Clock;
        }
        static void Bracket(NroCup.State s,float w,float h)
        {
            if(s.matches==null)return;
            int active=Active(s),n=Rows(h),me=NroCup.Mine();int total=s.matches.Length;
            float first=86; int top=Mathf.Clamp(page*n,0,global::System.Math.Max(0,total-1));
            for(int j=0;j<n&&top+j<total;j++){
                int i=top+j;var m=s.matches[i];if(m==null)continue;
                float y=first+35*j; Fill(R(11,y,w-22,32),Card);
                Write(R(17,y,68,32),Round(i),micro,Teal);
                Write(R(87,y,w-176,32),Name(s,m.a)+"  ·  "+Name(s,m.b),text,Ice);
                bool ready=Ready(s,m),logged=m.played>0;
                if(Button(R(w-88,y,76,32),logged?"Xem lại":i==active?"Vào đấu":"Xem",ready&&(logged||i==active||m.winner<0&&(m.a!=me&&m.b!=me)),true)){
                    // Materialise an actual AI-v-AI log if this row is not recorded yet.
                    if(!logged&&i!=active){
                        if(!NroCup.AdvanceMatch(i,out notice))return;
                        s=NroCup.Current;
                    }
                    StartStage(s,i,0);return;
                }
            }
            float controls=h-75;
            if(!s.joined){
                if(Button(R(12,controls,102,36),"Ghi danh")){NroCup.Join(out notice);page=0;}
            } else if(active>=0){
                if(Button(R(12,controls,116,36),"Trận của tôi"))StartStage(s,active,s.matches[active].played);
            }else if(Button(R(12,controls,122,36),"Tiếp tục giải",s.matches.Length>0&&s.matches[s.matches.Length-1].winner<0)){
                NroCup.Advance(out notice);
            }
            Pager(w,controls,total,n);
        }
        static void Rankings(NroCup.State s,float w,float h)
        {
            CacheRanks(s);
            if(seasonRanks){
                int rows=Rows(h),len=seasonTable.Length;
                for(int j=0;j<rows&&page*rows+j<len;j++){
                    int k=page*rows+j;var r=seasonTable[k];float y=85+j*35;
                    Fill(R(12,y,w-24,32),Card);Write(R(22,y,52,32),"#"+(k+1),middle,Gold);
                    Write(R(81,y,w-186,32),r.name,text,r.id==NroCup.PlayerId?Teal:Ice);
                    Write(R(w-102,y,90,32),r.points+" điểm",text,Ice);
                }
                if(len==0)Write(R(14,96,w-28,36),"Điểm mùa cập nhật sau lần chốt hạng đầu tiên.",middle,Ice);
                if(Button(R(14,h-75,135,32),"Xem BXH kỳ này",true,true)){seasonRanks=false;page=0;}
                Pager(w,h-75,len,rows);return;
            }
            var ranks=rankTable;if(ranks==null)return;
            int n=Rows(h);int top=page*n;int me=NroCup.Mine();
            for(int j=0;j<n&&top+j<ranks.Length;j++){
                int i=ranks[top+j]; if(!Valid(s,i))continue;var f=s.entrants[i];float y=85+j*35;
                Fill(R(12,y,w-24,32),Card);Write(R(21,y,53,32),"#"+(top+j+1),middle,Gold);
                Write(R(82,y,w-180,32),f.name+(i==me?"  (bạn)":""),text,i==me?Teal:Ice);
                Write(R(w-97,y,83,32),f.wins+" thắng",text,Ice);
            } 
            if(Button(R(14,h-75,135,32),"Xem BXH cả mùa",true,true)){seasonRanks=true;page=0;}
            Pager(w,h-75,ranks.Length,n);
        }
        static void Honors(NroCup.State s,float w,float h)
        {
            int count=s.history==null?0:s.history.Length,n=Rows(h);
            for(int j=0;j<n&&j+page*n<count;j++){
                var f=s.history[count-1-(j+page*n)];if(f==null)continue;float y=86+j*35;
                Fill(R(12,y,w-24,32),Card);Write(R(21,y,103,32),"Mùa "+f.season,middle,Gold);
                Write(R(130,y,w-149,32),f.name,text,Ice);
            }
            if(count==0)Write(R(18,100,w-36,48),"Chưa có mùa nào khép lại.",middle,Ice);
            Write(R(14,h-76,w-172,34),NroCup.SeasonDays+" ngày / mùa",text,Teal);Pager(w,h-75,count,n);
        }
        static void Rewards(NroCup.State s,float w,float h)
        {
            float y=86,step=Mathf.Min(32,(h-171)/5);
            Write(R(16,y,w-32,step),"20:00 mỗi tối · giờ Việt Nam",title,Gold);y+=step;
            Write(R(16,y,w-32,step),"Top 1: 300 ngọc   •   Top 2–5: 100   •   Top 6–10: 50",text,Ice);y+=step;
            Write(R(16,y,w-32,step),s.hasPlayed?"Hạng hiện tại: #"+s.rank:"Cần tự đấu xong ít nhất một trận để xếp thưởng.",text,Teal);y+=step;
            Write(R(16,y,w-32,step),"Kỳ chốt tiếp: "+NroCup.NextPayout(),text,Ice);y+=step;
            if(s.lastPayDay>0)Write(R(16,y,w-32,step),"Lần chốt trước: "+(s.lastPayRank>0?"#"+s.lastPayRank:"Không xếp hạng")+" · "+s.lastPayAmount+" ngọc",micro,Ice);
            if(Button(R(15,h-76,Mathf.Min(298,w-30),37),"Nhận "+s.pending+" ngọc xanh",s.pending>0))NroCup.Claim(out notice);
        }
        static readonly int[] Frames={0,7,15,17};
        const float Exchange=1.06f;
        static int At(int[] a,int ix,int fallback)
        {return a!=null&&ix>=0&&ix<a.Length?a[ix]:fallback;}
        static int Hp(int[] log,int i)=>Mathf.Clamp(At(log,i,100),0,100);
        static void PaintStage(NroCup.State s,float w,float h)
        {
            if(s.matches==null||duel<0||duel>=s.matches.Length||!Ready(s,s.matches[duel])){ClearStage();return;}
            var m=s.matches[duel]; double elapsed=global::System.Math.Max(0,Clock-replayAt+replayBase);
            float u=(float)global::System.Math.Min(until-from,elapsed/Exchange);
            int whole=(int)u,i=from+whole;float t=u-whole;
            bool done=i>=until, mine=duel==Active(s);
            int pa=done?0:At(m.attacksA,i,0),pb=done?0:At(m.attacksB,i,0);
            int hpIndex=i-(t<.57f||done?1:0);
            int hpA=Hp(m.hpA,hpIndex),hpB=Hp(m.hpB,hpIndex);
            float top=49,bottom=h-88;
            PaintGround(w,top,bottom);
            FighterBars(w,top,s,m,hpA,hpB);
            float y=top+(bottom-top)*.83f;float sx=w*.25f,ex=w*.75f;
            float span=ex-sx;
            float ax=sx,bx=ex,ay=y,by=y;
            int poseA=0,poseB=0;
            if(!done){
                // The charge, contact and recovery use the exact logged moves, HP and direction.
                float approach=Mathf.Sin(Mathf.Clamp01((t-.16f)/.64f)*Mathf.PI);
                float dodge=Mathf.Sin(Mathf.Clamp01((t-.27f)/.54f)*Mathf.PI);
                ax+=(pa==0? .42f*span*approach:pa==2?-.075f*span*dodge:0);
                bx-=(pb==0? .42f*span*approach:pb==2?-.075f*span*dodge:0);
                ay-=pa==2?25*dodge:0;by-=pb==2?25*dodge:0;
                float recoil=(t>=.56f&&t<=.8f)?Mathf.Sin((t-.56f)/.24f*Mathf.PI):0;
                if(Hp(m.hpA,i)<Hp(m.hpA,i-1))ax-=8*recoil;
                if(Hp(m.hpB,i)<Hp(m.hpB,i-1))bx+=8*recoil;
                poseA=t<.25f?1:t<.63f?(pa==2?1:2):3;
                poseB=t<.25f?1:t<.63f?(pb==2?1:2):3;
                if(pa==1)Blast(ax,bx,ay-30,by-30,t,Teal);
                if(pb==1)Blast(bx,ax,by-26,ay-26,t,Gold);
            }
            float size=Mathf.Clamp((bottom-top-46)*.62f,44,82);
            PaintSprite(s,m.a,0,ax,ay,1,poseA,size);PaintSprite(s,m.b,1,bx,by,-1,poseB,size);
            if(!done&&t>=.54f&&t<.85f){
                float pulse=Mathf.Sin((t-.54f)/.31f*Mathf.PI);
                if(Hp(m.hpA,i)<Hp(m.hpA,i-1))Spark(ax,ay-size*.55f,pulse,Gold);
                if(Hp(m.hpB,i)<Hp(m.hpB,i-1))Spark(bx,by-size*.55f,pulse,Teal);
            }
            string line=(!done)?"Hiệp "+(i+1)+" · "+Actions[Mathf.Clamp(pa,0,2)]+" / "+Actions[Mathf.Clamp(pb,0,2)]:
                m.winner>=0?"Chiến thắng: "+Name(s,m.winner):mine?"Đối thủ chuẩn bị: "+Actions[NroCup.Forecast(s,duel,m.a!=NroCup.Mine())]:"Đang chờ kết quả";
            Write(R(12,bottom,w-24,29),line,middle,done?Gold:Ice);
            if(Button(R(12,h-52,77,39),"‹ Lịch đấu",true,true)){ClearStage();return;}
            if(mine&&done){
                float gap=4,bw=(w-110)/3;
                for(int k=0;k<3;k++)if(Button(R(97+k*(bw+gap),h-52,bw,39),Actions[k])){
                    int before=m.played;
                    if(NroCup.Fight(duel,k,out notice)){
                        var fresh=NroCup.Current; StartStage(fresh,duel,before);
                    }else{ClearStage();}
                    return;
                }
            }else if(!done){
                if(Button(R(w-117,h-52,105,39),"Tua đến cuối",true,true)){from=until;replayAt=Clock;}
            }else if(until>0&&Button(R(w-112,h-52,100,39),"Xem lại")){
                StartStage(s,duel,0);
            }
        }
        static void PaintGround(float w,float y,float bottom)
        {
            Rect zone=R(11,y,w-22,bottom-y);
            Fill(zone,new Color(.12f,.22f,.30f));
            if(Event.current.type!=EventType.Repaint)return;
            var bg=NroArenaArt.Backdrop;
            if(bg!=null) GUI.DrawTexture(zone,bg,ScaleMode.ScaleAndCrop,false);
            else{
                Fill(R(11,y+zone.height*.40f,w-22,zone.height*.36f),new Color(.20f,.31f,.39f));
                Fill(R(11,y+zone.height*.76f,w-22,zone.height*.24f),new Color(.25f,.36f,.39f));
            }
            Fill(R(11,bottom-13,w-22,2),Gold);
        }
        static void FighterBars(float w,float y,NroCup.State s,NroCup.Match m,int hpA,int hpB)
        {
            float bw=(w-55)/2;
            for(int k=0;k<2;k++){
                float x=k==0?17:w-17-bw;int ix=k==0?m.a:m.b,hp=k==0?hpA:hpB;Color accent=k==0?Teal:Gold;
                Fill(R(x,y+4,bw,30),Ink);
                Write(R(x+5,y+4,bw-46,22),Name(s,ix),micro,Ice);
                Write(R(x+bw-40,y+4,39,22),hp+"%",micro,accent);
                Fill(R(x+3,y+26,(bw-6)*hp/100,5),accent);
            }
        }
        static void Blast(float x,float end,float y,float ey,float t,Color color)
        {
            if(t<.21f||t>.61f)return;
            float p=Mathf.Clamp01((t-.32f)/.26f),a=Mathf.Lerp(x,end,p),b=Mathf.Lerp(y,ey,p);
            int dir=end>=x?1:-1;
            Fill(R(dir>0?a-21:a,b-2,21,4),color);Fill(R(a-7,b-5,14,10),color);Fill(R(a-4,b-3,8,6),Color.white);
        }
        static void Spark(float x,float y,float k,Color color)
        {
            for(int i=0;i<8;i++){float a=i*Mathf.PI/4,r=6+12*k; 
                Fill(R(x+Mathf.Cos(a)*r-2,y+Mathf.Sin(a)*r-2,4,4),color);}
            Fill(R(x-7*k,y-2,14*k,4),Color.white);Fill(R(x-2,y-7*k,4,14*k),Color.white);
        }
        static bool Part(int id)=>GameScr.parts!=null&&id>=0&&id<GameScr.parts.Length&&GameScr.parts[id]!=null&&GameScr.parts[id].pi!=null;
        static Char Build(NroCup.State s,int idx)
        {
            var f=s.entrants[idx]; int look=(f.look&int.MaxValue)%9,g=look%3;
            int hd=CreateCharScr.hairIDOld[g][look/3],b=Part(f.body)?f.body:CreateCharScr.defaultBody[g],l=Part(f.leg)?f.leg:CreateCharScr.defaultLeg[g];
            if(idx==NroCup.Mine()){var p=Char.myCharz();if(p!=null&&Part(p.head)&&Part(p.body)&&Part(p.leg)){hd=p.head;b=p.body;l=p.leg;g=p.cgender;}}
            if(!Part(hd)||!Part(l)||!Part(b))return null;
            return new Char{ cName=f.name, head=hd,body=b,leg=l,cgender=g,bag=-1,statusMe=1,cHP=100,cHPFull=100};
        }
        static void PaintSprite(NroCup.State s,int idx,int k,float x,float y,int dir,int pose,float height)
        {
            if(Event.current.type!=EventType.Repaint)return;
            if(spriteKeys[k]!=idx){sprites[k]=Build(s,idx);spriteKeys[k]=idx;}
            var sp=sprites[k];Fill(R(x-height*.23f,y-2,height*.46f,4),new Color(.05f,.08f,.13f,.65f));
            if(sp==null){
                // Parts may still be loading on a stripped mobile build; preserve the duel silhouette.
                Color c=k==0?Teal:Gold;float p=height/22;
                Fill(R(x-3*p,y-20*p,6*p,5*p),c);Fill(R(x-4*p,y-16*p,8*p,9*p),c);
                Fill(R(x-4*p,y-8*p,3*p,8*p),c);Fill(R(x+p,y-8*p,3*p,8*p),c);
                Fill(R(dir>0?x:x-8*p,y-14*p,pose==2?8*p:5*p,2*p),Ice);return;
            }
            int z=global::System.Math.Max(1,mGraphics.zoomLevel);float fac=height/(34f*z);var previous=GUI.matrix;
            try{GUIUtility.ScaleAroundPivot(new Vector2(fac,fac),new Vector2(x,y));sp.paintCharBody(brush,Mathf.RoundToInt(x/z),Mathf.RoundToInt(y/z),dir,Frames[Mathf.Clamp(pose,0,3)],false);}
            finally{GUI.matrix=previous;}
        }
    }
}
NRO_CUP_SCREEN
printf '%s\n' 'fileFormatVersion: 2' 'guid: a14b09cd5fbd4093a68453b9390f02ce' > Assets/Scripts/Assembly-CSharp/Game1/NroCupUi.cs.meta
python3 - <<'NRO_CUP_REGISTER'
from pathlib import Path
def edit(path,items):
    path=Path(path); s=path.read_text(encoding='utf-8-sig')
    for anchor,replacement in items:
        if s.count(anchor)!=1:raise SystemExit('Tournament UI anchor failed: '+anchor)
        s=s.replace(anchor,replacement,1)
    path.write_text(s,encoding='utf-8')
a='            campaign.AddNpcActions(actions, npcId);'
edit('Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs',[(a,a+'\n            if ((currentMap.id == 52 || currentMap.id == 129) && npcId == 23)\n                actions.addElement(new Command("Đại hội theo mùa", NroCupUi.Open));')])
a='internal static bool BlocksGameplay => '
b='if (opened == value || picking || '
c='        if (Game1.OfflineLivingDuel.Active) return;'
edit('Assets/Scripts/NroPortableSaveMenu.cs',[(a,a+'Game1.NroCupUi.IsOpen || '),(b,b+'(value && Game1.NroCupUi.IsOpen) || '),(c,'        if (Game1.NroCupUi.IsOpen) { Game1.NroCupUi.Paint(width,height); return; }\n'+c)])
NRO_CUP_REGISTER


# Two-level martial tournament scenery: only the offline 768x552 arena's tile rendering.
python3 - <<'PY_NRO_TOURNAMENT_ART'
from pathlib import Path
import base64, hashlib, io, zipfile
blob = base64.b64decode('''UEsDBBQAAAAIAAAAIVgNWjkrku0BAHntAQA3AAAAQXNzZXRzL1Jlc291cmNlcy9CdW5kbGVkR2FtZURhdGEvTnJvVG91cm5hbWVudENvdXJ0LnBu
ZwAjQNy/iVBORw0KGgoAAAANSUhEUgAAAwAAAADgCAMAAACD8/GjAAADAFBMVEX96qT62Zf8zYvsypXswZXywIDlvpXZvpvkupLguJPeuJPquH3h
tofbuJfatZTbtY3WtpfNtprcsovir3XXsY/YroXUsZLTrpDUronOsZfOrpTPrY3Kr5nKrZLCrpjbqHzgo1XTqoLTo3DPqonQqIHPonTMqYvLpofM
pH7Ln3TGqpHGpozHpYfGo4bHo3/GoYHGnn3HnHLBqJPApI7Aoom9oYy+nofAoITBn37AnX6/m3u5o5K4nou5nIKzno6jn4vPllnCl229lnS5l3y6
lHG0mIOwl4exlIG0lHu0k3PFj1i2j2ywkHexjm7LgVi5gkuxiGOxe0ark4SilIumjX6dioGpjnOoinGkiHOoh2ajg2yagXCpgFeef16eeFild0Of
bj6MjoKNhICHiGuJf3aJfmaJeGx8d26TdVmFdFpwg2tte2lzd2lkd2Vxc2xycmFkcmVbcmGKbFaRakF6a2N9aVRsbWprZ2lsa19saVZgbWVgZ2df
al5faVJVbGRUaGNUaF1TaUWhYD6KYDmAX0NzYlp1XUdpYmNkYmVnXl9oYVRoW1NhY2dfYGVfX2NeXGFgYFxfWlxgX1JfWk9YYmBYXmJZXGJOY11P
Xl1YWmFYWV9YWVxRWV5VYlZMYFdPW1ZQXlJRWlFQXEaKUjVxUTNoUDpmSi2TLjVtPip+HzFrGy5ZVlpUVVtYU1FZUURcRzNcRClXQChaKChSVVxR
U1lMVVtMUlpOUFdJUFlNU1JOTlNNUkxNUUROTFFLS1FIS1FMS0ZLREJRPilNMSVFWlVDVlRDWURDVFI+U1FBU0VGT1RAUFA7T09BT0U6T0JFTFVA
S1FATEY5TE02S044S0NESE9AR09CREs6SEs2SEs6REpARkVARTw3RkY3Rj40R0ozRUkxQ0gzRUQyQ0MyRD8xRDA9P0U0PkM+PTk0PTkwQEQvPkMv
PT0vPTMsP0IsPUErOj8qOjoqOy45NDEuNDUpNTkpMzAmNTckMTUjMSoxKyYiKywsIx8dKCoaJiUYHyEZYvSMAAEAAElEQVR42nT9C1ibV5YmCruS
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
WJR50glwkr1vtrrd2wYreBHsrpJqbTy1ZiYnm5+a4ZpBQxcXc4utRuv6uuspxUNdJjfLiTO7TTzKgoCEW3nJZ7jWZbtSGQm6t412F3UAJHOTARBQ
qIOjSHB7e93utprsVrdZyYIdBrOUB2ejiAFgO/KYayhgmY4Gg2XNtRM4GLxw4U5WSXdcfPdwfGzc8AXV3MBAP2VD51Xl5uU1NFTkYrEiNz0F7ynp
eSwp+mpKOlUKTI9Wg05509LzTlblksY+KR3d719tz4026uSlddkpV98UgS5roGDm1csn9aCv08bz589/8skneP35z86f/9nP8ekXv8T1/uUvPmXt
I/aaWtNPkwe3q1dXQ3AC5uNiSvtK40/HJUJbxjlpVKRiAvJfUDDh5BYDAGazCXekyAA+I1VmwgIIpQaTecdkW7Za7O4AuE7EbjEYhLzMMxxyWTP5
mbhpO3ZcQXdrMoejVJoMAiJAXMX9zkwuh29ScIVuGyQfDwWPS2MFQAIAk87O+yYOh/errXD4KMgFSgLhX31mu08R0s5ojBT+s4KfwRhQdJCYbSu0
eUNwvvrWraamqalNAGBzLg3yf+FC1tDw/PzL0pJu1mCpkxKAgNSflM9VV1fPEmGau9v39wGA0SCqCjH45V/mVFezIZFr3q/XA/Pz3n1VEtv9pDjc
GwB8qUoY8t7tLrctgtzPOgPe/c20W7dyBu8NvxkNQPmo8/fKUykKdO2ibsIWcq10wAIIFJQLJFgMukjRmGm8uxTMQ1kM9xTkkwzAQ7cbvKjIaAex
jFiLiw+2HwcPgmZustRtMNrN8G6NRlbkECL8LLgbgA0oKJKazNIi4zZ1KFNGxbaZB4/KIBQWK03FvGIeuBSHHF+w/G14GduUG2d2GYlYsb4eivyR
uWd5XUbrdmQf57eSzjKAD7rWXMGbcVmlCarYpD5yARJVWYNXL587G83Iv3ru3NlomJ9KoNCsjx+8/8EZFsr/4F2qj0KvbA9W5eQsFT2heP/7FNx/
98yZ938Hn97FZ9YHcIbF+9+NzgaJI9//0x998PMfvfuHP/vRj7DDj/79//Mnf/qH/89/+v1/9s/+8E/++R/8i3/x//kX//G//sc/+Ce/9bu/+7u/
9Vu/9Rtvv01RkO+9fepN+97bf/AnbDBBSm3tpG9u/kJM0nBSd/xbSd2lp3/Q2KHoaI0W9G7uICf4V9+wvhXKTZQKhXyuUCikpDiD3cZS1E121zb4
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
qvNiJsXqWkgh5a6ZG87npm00r2HUqNuW77SU1YCXvBDuXQyUkVTFWEIyYM0nTg/dkyjcmeggptsKY+hhtNiZ2EFUjBdm0gvCdKNrdnDZ5H1xFQcX
TcFg4xv0YSG97d3BPg0EPkUg9Pq6DvzxMPQafn15lQ3X+Bf0mLPx563XP+XFfTAbW/7rwrRdM/ZBEF9Lr0c4raFokTzYw/iOOifFvr6rH1BLAwQU
AAAACAAAACFY2amVkmStAgAtrQIANgAAAEFzc2V0cy9SZXNvdXJjZXMvQnVuZGxlZEdhbWVEYXRhL05yb1RvdXJuYW1lbnRIYWxsLnBuZwApQNa/
iVBORw0KGgoAAAANSUhEUgAAA8AAAAFACAMAAABEJ+VYAAADAFBMVEXw6+bO5OrQ3eXG3eW84efA3uW63+b+69X/6Y345MDp4c/v18zZ197v17n1
14rQ2OTK2eXQ192/2Ojx0sn3y8ngz8Pdyr/aysDZxrvZwr3WzcrWxr3WxbrVw7nIzNXPwrvq0LDlyKrryo3wyGHXxrbVwrbSwbbNwbbZxJuo5/Kw
4emp4emm4u2l4emi4u2h4eq04Oas4Oed4uye4eqa4Oya4OuW4Ou03+en3+iZ3+yZ3+qZ3eeX3uq02eyz1eiu1uqx0+at0uap0uenzuWs0uGmzeGk
yt6nxtScyt6bxtmUy92TxdmUwtaXwc+MwdPTvrTOvrXNvLLNu67KvLXKvLLKubHJua/Ota/GubHGt7DGta3Es6zZuZvguF/FtKrLs5TaqF3Jqn6/
t7PCtarCs6zCsqq9sau8rqm8rqa+r5e3qqW5qZ25pZOivMuTvMyLvdCJusiWs8KJs8SFs8SesbaQqLOjrZeupZ+uop6boaWpoY2At8Z+ssN9s7h9
rb18q6l0r71zrrBzqrBsqa52pLRzpJxno65mop3Sl1rDk0azmYG5jkOnnJqhmpmflpahlIuijHPCgVevgEGlfkunezjEalyvZVOhbUWNlpt1maiW
jYiDkHaMhIiQgXaBgICFdnKScUR1dHaPYk2PZTF5Y1x7XzxpnKtgnKdkk6ZjmpdlmYBikIhalZxUk5lUjZRXh5hNhpdZhXdNg4BIhJdHg4VFfYZo
bndkb2FhZG5hYmNaXWdWWmVcWlxEeIRGdXA6c3pDYmlEYFQtYGa3UEimU0uXUEqqSkWhQj6GTkqDTTyBRECCOThoT09rTjlpRERrQzprPDtfOztk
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
esz4QzCqAIREdiGwfvcLysPglSWSP3f7PsnNh1NTJX33wuvygOQYrs+yPOT65wOYDmtdCQMPEFoq7JwcB71Pl+LTx8xmzT8zZ4Lc190rGtaIhhyi
mBnQvTmvW8fgScUW2Pfvl4p4p++ZbRt170b+5OuvFk9Po96nnl/PbLc599l+np9sE6kbRwY/v9u0gaHe5Onr09e4mufXZpNQ/mW29nRv8cX6+Q/p
L/TjX0/3/nQeZjqSB7+00yh3uvzq9Xn0C/1gzi0CdYpD5TpfPj299H/xlRwPfv3rX/3q1zg+34He3XpURsl5+Gw/ygfuGB7MzXwBxxcv/pT74iv3
Cr+enVGPPhmv8tXrl188mLmdM5Cv5PG+ePbDzlcPfuP5lXPlXy8v8xy536J3ZjLMnw88Lxf59+yTeN01xtN6lue9D9b/9PqrB547451uAGrG9oAF
01/NPdX3PyeladGMQ0C/nrniV1+c/rD31d2xTZfI3Ovt64BO4K9nznFqKGZre+U7v/5ksA++mDt5f/TVV+57v/7VLHmY7WUfeI7epr568AuLe+dY
xHN+9cCUCs+7hHJ3D9IHd3ZIFZI4Oj32fnGXLv/xEf3j+ry7xampoPfc04ZoJ6cnp6dvtXP3e7Nr1p3jlMedF3ePy3bp/PT89JcP/Yr5slYomhcs
MD8+eeucdfTp9fX1+XXx3L3ML/86PS02KufH//lxKnuCTS/8yW1KpVPzCPzs+FTK32VSdGrwabN6PvM0cu45j1984P/0+Htj/OfL3vmxOz/ToX/6
RqnozOcni3TCST2vvjeF++Y4ke3Ljn/hvqYg6fz806uZJrZmsTjk83bx+L943H1k0tipmbWZeZiZjvNSrXpuKMPQo4585nJF8+ynzvjv3vCXxzH7
4vy6fPoPv3J5dfl3n0m+Ins2H89Q0tvTT5f90ztP2aVoX35GBp8Qxme0clok8R1N54N/3JOmSNx6fYubWW29+3Dx7s2bw8OzdwcHb97gn3sc/KfH
m4PZcz8/2X1ve/viu62tre3nvLH0Ytt+d7Z9YNrA8MTDwzefHgdv/u5x4N5YBzx7T61Q18sdfjLCz65w4N748ODdu62tNwfSMWoDI8TcbG0dHPK8
7e1378yF/pNB3T0OOZhDGeCB+0Xz3idT5XzjcNs5dI6evzr8ZF5kKrVe0JlYPQ7ecbDvttbuHhfbG1vb77bvHubrpuZw2x3CobycPe/g8B8QwC/R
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
nPZ4JLqczrcWh9KUgDasHAPtryrsanpDDFmnXIOadJZQtGd5TIXibuWgLX80OFS1ZpxbtjKx1WdfMCfpt0Ihp1BL8lpxY0g6qU3hCTJPxF62OHXZ
Q5b5XJLldq2iqlzG50VrzIAnw8aSesdKrJtGWzJ82f62eTvuOexWa/6/AHuA/BNywrFUAAAAAElFTkSuQmCCUEsDBBQAAAAIAAAAIViHqDpQ4AAA
AGMBAAA7AAAAQXNzZXRzL1Jlc291cmNlcy9CdW5kbGVkR2FtZURhdGEvTnJvVG91cm5hbWVudEhhbGwucG5nLm1ldGFtj01OwzAQRvc5hY+QhpCQ
HACpi6ioCd2P7XFx5T+NHbUFcXfcJlRCYmV9b8ZP3yht8NWThXRAitq7nlXFcdYyv616Ulw0bdN0vGxL3nUo5aZ+ea5LIYUqJrykmXBrg6eE1BeM
RSQNRn+ifOg2VeZWBwsh3lYYQwfc4KDDAKFnZWY67hHkjS7ZwmWVj9mVHWVVZwwmfMDoZxLr3h1s40TgYgBCJ67LwL3tplHAry8tsuka/oIRU9Lu
uPb6p3x1Hyht8n2Dl+tvxs4E4T33eoTDErIWyYHZ8ROKFHv29V38AFBLAwQUAAAACAAAACFYSxgpPCAFAAC4DAAAMwAAAEFzc2V0cy9TY3JpcHRz
L0Fzc2VtYmx5LUNTaGFycC9HYW1lMS9Ocm9BcmVuYUFydC5jc51WbXPbNgz+nl+B9pO9KortxKm7xLlLky7LXdv1Ove2faQl2tJCkzqSsuO0+e97
QPlNfmm36c5nCQRB4MEDgKXL9Zi+6NzP3+lxruXF0ZEWE+kKkUi6w1v76OsR4Tk5oY/C51NJY0gpMcamuRZeuoi08eQSK6U+rjYK638mn0kqi0Ja
snyI0ClZOc6dt7Bj9NJqYkrr58Km9CBlwbtySyNjPG+aZVIHQwkOtQJypczMkaC/y0kRUSG0I2PJZeJBujjYzLWXVgtFzuOghBIlnKOP1lxbqcW1
9UGrioqfwuZTxLFUH8hHX1rZuYXxaa7gaVT5eHFox9AYRZlQ6rMU6UKZXw9usFg0Ws3ps0w8/VIqRX3Scha+G61RRPxrh18TGfmhp3xaw8rRhshX
bxGxOHhog3eAn4F9kPPmyu4ai4DfiBovWLlZE9eV+GEdOO5tKS92FhfnY/2zdEAkQXreG5Ferly8arAT9Z3PtS8roamXptaaz2tIQKBr5QyVTqY0
nAeuTIRPMnIFwBTe2JgGWe4oNdIFpip4EfTAJJAzpCteGdxmzxrRtyJ5SK0pqH+1BnzNEf5ak+Dl21KnSqZcQrfCixPwb4CTuLi0/xV6Lzczu31q
SNjAzj8JrDQmd1YUWZ44Gh9KGpenIRBdVgGiKjQZRGkBR+FiuteoIYfSpFEZEgMxfJ7mDrDkHiWV+FKobaNpDn8dAnQnCWovdyHWEfynIfAgb8Jm
M0OacgVTKG4+1GdC4wj3gOV4l17vTSLUwCI6kDG+d5+UmDMtv32jAcx8EEUM/+5v6UWf2p03m/LiccbS1+e9ujRjabfbae7haaARnHZbRN0oF87r
KsWHtIZAcJAjvP6aAYE/VfpXlf+j/N+w4sst7jMwwQ30Am4JiG59XiVrbsVS3689PcGzFVviJ2Mm7+VUqojMI1bG8Vh6oK6dQhv5s9GEfL4j/6ux
5diNUWixRnGx3325jxP+rqt4O/9Bs1hthJFgMJ5lud/TOEA6Lg+Sk6GSExKe5p3zMzSuPJXHoXeNFIZPtdDrxXSNl9PWWShpMAqNYJ/NwqR5OaEx
JpijmZgzc61UuRw5boqycGFCsZG7LKdU6IwUJHzg/KzVi3eMvsUqJyyi405Ep63zqN7D43a7dXbebXcWvTzu9d50T896vRHj/sjYR/TU3EUgGF6m
ni0j+nYX5nlSfH8rAr0xGqOzlCGUQoEVGQ0lel0QzIR6EAB2GVtE4IfGnEUdEfOF63Gf2d/FpIBK6BSKO//8eIiZm4aBUoB8wBB91YywrFDdYXyj
cDC0Q2PYNTpCEhtMWqbg2XnrAi+X9AH9YxR/EI+Nbvc0CleQG6GnwsUZHSPuJqu96lOntVvoe8ADTp1WtH+4xq3Xp9/LRX0YjXDbUZjZX2tURlVc
HJhatbH4fHCKT02eVl7XhncU6nle/WVRdVUop9W3WSybxfrTwVmORcf4AjNo7zYcxwsZXfapxQ0Hn1f9GujLllPfyhDcWjFbuPxH7jO83vCl0DVW
YKPp/ERPEVsN/9yzw0vGf0A+xFlOt3AH237j2xEmSKlAoBkqH4PIFRgSfNlb3AXDnQ8UKwyPsOriaUrPfaLqBWBznXVoHOgaMh3ztaQ9ohN2IIZ5
n+0iA+evaA/J/l3orXXUSxQ2g95L3RpJy2mM5LKv4R234nHmm9sjA+mVmvsyDnnF+O7GweuXmymd/d+Y2FItn41Nq6hOKDT/a6xIw/E6zO+HXNXZ
89Hz0T9QSwMEFAAAAAgAAAAhWDLD9nSJAAAAowAAADgAAABBc3NldHMvU2NyaXB0cy9Bc3NlbWJseS1DU2hhcnAvR2FtZTEvTnJvQXJlbmFBcnQu
Y3MubWV0YU3MQQrCMBBA0X1OMUeoNSk0BxBcSMGFG3GRzEwkkiZlmoIo3t3gyu3n80JMfCgyu3phWWPJFnp13yJZcH3QFLxHDIbMaLR33Yg70oPG
vRm8OpVcjvNSpLJYBbCyRJfii+nPAiAObkv1zIGFM/Jq4XprnZ+MW23bJNQA6H6tWdmlyT8YazvfH/UFUEsBAhQDFAAAAAgAAAAhWA1aOSuS7QEA
ee0BADcAAAAAAAAAAAAAAIABAAAAAEFzc2V0cy9SZXNvdXJjZXMvQnVuZGxlZEdhbWVEYXRhL05yb1RvdXJuYW1lbnRDb3VydC5wbmdQSwECFAMU
AAAACAAAACFYSsBxcd4AAABjAQAAPAAAAAAAAAAAAAAAgAHn7QEAQXNzZXRzL1Jlc291cmNlcy9CdW5kbGVkR2FtZURhdGEvTnJvVG91cm5hbWVu
dENvdXJ0LnBuZy5tZXRhUEsBAhQDFAAAAAgAAAAhWNmplZJkrQIALa0CADYAAAAAAAAAAAAAAIABH+8BAEFzc2V0cy9SZXNvdXJjZXMvQnVuZGxl
ZEdhbWVEYXRhL05yb1RvdXJuYW1lbnRIYWxsLnBuZ1BLAQIUAxQAAAAIAAAAIViHqDpQ4AAAAGMBAAA7AAAAAAAAAAAAAACAAdecBABBc3NldHMv
UmVzb3VyY2VzL0J1bmRsZWRHYW1lRGF0YS9Ocm9Ub3VybmFtZW50SGFsbC5wbmcubWV0YVBLAQIUAxQAAAAIAAAAIVhLGCk8IAUAALgMAAAzAAAA
AAAAAAAAAACAARCeBABBc3NldHMvU2NyaXB0cy9Bc3NlbWJseS1DU2hhcnAvR2FtZTEvTnJvQXJlbmFBcnQuY3NQSwECFAMUAAAACAAAACFYMsP2
dIkAAACjAAAAOAAAAAAAAAAAAAAAgAGBowQAQXNzZXRzL1NjcmlwdHMvQXNzZW1ibHktQ1NoYXJwL0dhbWUxL05yb0FyZW5hQXJ0LmNzLm1ldGFQ
SwUGAAAAAAYABgBjAgAAYKQEAAAA''')
assert hashlib.sha256(blob).hexdigest() == 'b010547ec79111750679e9cba64843f5b713b6e148ba41126e7694a95b158a03', 'NRO arena art pack checksum mismatch'
script = Path('Assets/Scripts/Assembly-CSharp/Game1/TileMap.cs')
source = script.read_bytes()
sep = b'\r\n' if b'\r\n' in source else b'\n'
old = sep.join([b'\t\t\tGameScr.gI().paintBgItem(g, 1);',
 b'\t\t\tfor (int i = 0; i < GameScr.vItemMap.size(); i++)',
 b'\t\t\t{',b'\t\t\t\t((ItemMap)GameScr.vItemMap.elementAt(i)).paintAuraItemEff(g);', b'\t\t\t}'])
new = sep.join([b'\t\t\tbool arenaArt = NroArenaArt.TryPaint(g);', b'\t\t\tif (!arenaArt) GameScr.gI().paintBgItem(g, 1);']) + sep + old.split(sep,1)[1] + sep + b'\t\t\tif (arenaArt) return;'
if source.count(new) != 1:
    if source.count(old) != 1: raise SystemExit('NRO arena art: unexpected tile render path, left files untouched')
    source = source.replace(old,new,1)
with zipfile.ZipFile(io.BytesIO(blob)) as archive:
    files = [(Path(i.filename), archive.read(i)) for i in archive.infolist()]
    for p,data in files:
        if p.exists() and p.read_bytes()!=data: raise SystemExit('NRO arena art: refusing to overwrite different file '+str(p))
    for p,data in files:
        if not p.exists(): p.write_bytes(data)
if script.read_bytes()!=source: script.write_bytes(source)
print('NRO tournament arena #129: two-tier world-space scenery ready')
PY_NRO_TOURNAMENT_ART


# Fixed x2 outdoor ordinary-monster progression; preserve legacy gem payout only.
python3 - <<'PY_NRO_FIXED_TNSM'
from pathlib import Path
import hashlib
p=Path("Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs")
s=p.read_text(encoding="utf-8-sig")
def once(before,after):
    global s
    if s.count(before)!=1:raise SystemExit('NRO x2 anchor mismatch: '+repr(before[:145]))
    s=s.replace(before,after,1)
start=s.index('        private const string MobMultiplierKey = SaveKey + "-mob-multiplier";')
end=s.index('        private void PlaceStartButtons()',start)
if hashlib.sha256(s[start:end].encode()).hexdigest() != "01be6acd16aea74cfcd88cb838fc6fdb40d3d7cb08114664916863178f2a3a39":
    raise SystemExit("NRO x2: unexpected edits inside the legacy start selector.")
s=s[:start]+'''        private const int RegularMobProgressionMultiplier = 2;
        // Keep the old save key only for the existing gem payout, never TN/SM.
        private const string LegacyGemMultiplierKey = SaveKey + "-mob-multiplier";
        private static int legacyGemMultiplier = 1;
        private static int ReadLegacyGemMultiplier() =>
            Mathf.Clamp(NroSaveCopy.GetGameInt(LegacyGemMultiplierKey, 1), 1, 3);
        private static int ResolveDefeatProgressionMultiplier(bool regularMob, bool dungeonEnemy) =>
            dungeonEnemy ? OfflineDungeons.ProgressionMultiplier : regularMob ? RegularMobProgressionMultiplier : 1;

        internal LocalTraining()
        {
            legacyGemMultiplier = ReadLegacyGemMultiplier();
            center = new Command("Bắt đầu", StartPlaying) { w = 76 };
        }

'''+s[end:]
once('''            const int gap = 8;
            center.x = global::System.Math.Max(1, GameCanvas.hw - center.w - gap / 2);
            right.x = center.x + center.w + gap;
            center.y = right.y = GameCanvas.h - cmdH - 6;''',
     '''            center.x = global::System.Math.Max(1, GameCanvas.hw - center.w / 2);
            center.y = GameCanvas.h - cmdH - 6;''')
once('"Thưởng TNSM và Ngọc Xanh từ quái thường"','"Quái thường x" + RegularMobProgressionMultiplier + " TN/SM"')
once('                ApplyMobMultiplierForBoot();','                legacyGemMultiplier = ReadLegacyGemMultiplier();')
once('                chosenMobMultiplier = null;\n','')
once('''                // Returning to the menu shows the old profile, never the rejected mode.
                mobMultiplier = ReadMobMultiplier();
                right.caption = RewardCaption();''','''                // Load the old gem payout again after rolling back a failed import.
                legacyGemMultiplier = ReadLegacyGemMultiplier();''')
once('            int gemMultiplier = regularMob ? mobMultiplier : 1;','            int gemMultiplier = regularMob ? legacyGemMultiplier : 1;')
once('            // The dungeon multiplier replaces the start-screen mode for TN/SM only.',
     '            // Dungeon TN/SM keeps its own rate and does not multiply by the outdoor rate.')
once('            int progressionMultiplier = dungeonEnemy ? OfflineDungeons.ProgressionMultiplier : gemMultiplier;',
     '            int progressionMultiplier = ResolveDefeatProgressionMultiplier(regularMob, dungeonEnemy);')
if any(x in s for x in ("chosenMobMultiplier","ChooseMobMultiplier","SetMobMultiplier","RewardCaption()","ApplyMobMultiplierForBoot()")):
    raise SystemExit("NRO x2: a legacy selector reference survived.")
p.write_text(s,encoding="utf-8")
PY_NRO_FIXED_TNSM



# Offline combat numbers, per-defeat progression and active item/shield HUD.
python3 - <<'PY_NRO_COMBAT_HUD'
from pathlib import Path
base=Path("Assets/Scripts/Assembly-CSharp/Game1")

def change(name, edits):
    p=base/name
    b=p.read_bytes()
    eol="\r\n" if b"\r\n" in b else "\n"
    s=b.decode("utf-8").replace("\r\n","\n")
    for old,new in edits:
        if s.count(old)!=1:raise SystemExit(f"Combat HUD/display anchor mismatch: {name}: {old[:85]!r} (count {s.count(old)})")
        s=s.replace(old,new,1)
    p.write_bytes(s.replace("\n",eol).encode("utf-8"))

change("LocalTraining.cs",[
('''            economy.CollectHudItems(hud);
            long now = mSystem.currentTimeMillis();
            float effectNow = Focus.Clock;
            for (int i = 0; i < player.vSkill.size(); i++)
            {
                if (!(player.vSkill.elementAt(i) is Skill skill) || skill.template == null) continue;
                hud.Add(skill.template.iconId, OfflineTimerHud.RemainingCooldown(skill, now), cooldown: true);
                switch (skill.template.id)
                {
                    case 19:
                        if (HasShield(player))
                            hud.Add(skill.template.iconId, OfflineTimerHud.EffectMs(shieldUntil - effectNow));
                        break;
                    case 27:
                        hud.Add(skill.template.iconId, OfflineTimerHud.EffectMs(transformedUntil - effectNow));
                        break;
                }
            }
            disciple?.CollectHudTime(hud, effectNow);
            return true;''','''            economy.CollectHudItems(hud);
            if (HasShield(player))
            {
                int icon = -1;
                if (player.vSkill != null)
                    for (int i = 0; i < player.vSkill.size(); i++)
                        if (player.vSkill.elementAt(i) is Skill shield && shield.template != null && shield.template.id == 19)
                        {
                            icon = shield.template.iconId;
                            break;
                        }
                hud.Add(icon, OfflineTimerHud.EffectMs(shieldUntil - Focus.Clock));
            }
            return true;'''),
('''            player.cTiemNang = AddPositive(oldPotential, gain);
            disciple?.GainPower(gain);
''','''            player.cTiemNang = AddPositive(oldPotential, gain);
            disciple?.GainPower(gain);
            NroDefeatRewardText.Add(target.x, target.y - target.h,
                player.cTiemNang - oldPotential, player.cPower - oldPower);
''')])

change("LocalDisciple.cs",[
('''        internal void CollectHudTime(OfflineTimerHud hud, float now)
        {
            if (porata == null && IsFused)
                hud.Add(-1, OfflineTimerHud.EffectMs(fusionUntil - now), sprite: GameScr.imgFusion);
            else if (!IsFused)
                hud.Add(-1, OfflineTimerHud.EffectMs(canFuseAt - now), cooldown: true, sprite: GameScr.imgFusion);
        }

''','')])

change("OfflineAccessories.cs",[
('''            hud.AddItem(UnlimitedBeanTemplate, BeanRemainingMs, cooldown: true);
''','')])

change("LocalImperialSword.cs",[
('''                critical = critical, text = damage.ToString()
''','''                critical = critical, text = critical ? NroCombatLabels.Dotted(damage) : damage.ToString()
''')])

change("OfflineCampaign.cs",[
('''                    player.cPower += global::System.Math.Min(finished.power, long.MaxValue - player.cPower);
                    player.cTiemNang += global::System.Math.Min(finished.potential, long.MaxValue - player.cTiemNang);
                    wallet.Credit(10);
                    OfflineEconomy.Message("Đã hoàn thành " + finished.name + " · +10 Ngọc Xanh");''','''                    long previousPower = player.cPower, previousPotential = player.cTiemNang;
                    player.cPower += global::System.Math.Min(finished.power, long.MaxValue - player.cPower);
                    player.cTiemNang += global::System.Math.Min(finished.potential, long.MaxValue - player.cTiemNang);
                    wallet.Credit(10);
                    string progression = NroCombatLabels.Reward(player.cTiemNang - previousPotential, player.cPower - previousPower);
                    OfflineEconomy.Message("Đã hoàn thành " + finished.name +
                        (progression.Length > 0 ? " · " + progression : "") + " · +10 Ngọc Xanh");''')])

change("GameScr.cs",[
('''\t\t\tflyTextString[num] = flyString;''','''\t\t\tflyTextString[num] = LocalTraining.IsPlaying && color == mFont.FATAL
                ? NroCombatLabels.Critical(flyString) : flyString;'''),
('''\t\t\tmSystem.paintFlyText(g);
\t\t\tGameCanvas.debug("PA14", 1);''','''\t\t\tmSystem.paintFlyText(g);
            NroDefeatRewardText.Paint(g);
\t\t\tGameCanvas.debug("PA14", 1);'''),
('''            internal bool Cooldown;
            internal Image Sprite;''',''''''),
('''        internal void Add(int icon, long remainingMs, bool cooldown = false, Image sprite = null)
        {
            if (remainingMs > 0)
                entries.Add(new Counter { Icon = icon, Remaining = remainingMs, Cooldown = cooldown, Sprite = sprite });
        }

        internal void AddItem(short item, long remainingMs, bool cooldown = false)
        {
            if (remainingMs <= 0) return;
            Add(ItemTemplates.get(item)?.iconID ?? -1, remainingMs, cooldown);
        }

        internal static long RemainingCooldown(Skill skill, long now)
        {
            if (skill == null || skill.coolDown <= 0 || skill.lastTimeUseThisSkill <= 0) return 0;
            long elapsed = global::System.Math.Max(0L, now - skill.lastTimeUseThisSkill);
            return global::System.Math.Max(0L, skill.coolDown - elapsed);
        }
''','''        internal void Add(int icon, long remainingMs)
        {
            if (remainingMs > 0)
                entries.Add(new Counter { Icon = icon, Remaining = remainingMs });
        }

        internal void AddItem(short item, long remainingMs)
        {
            if (remainingMs <= 0) return;
            Add(ItemTemplates.get(item)?.iconID ?? -1, remainingMs);
        }
'''),
('''            if (ms < 3000) return -((ms - 1) / 100 + 1); // A 0.3s skill is not a one second skill.''',
 '''            if (ms < 3000) return -((ms - 1) / 100 + 1); // Preserve the last tenth of an active effect.'''),
('''            // Skill cooldowns and short effects first. Preserve a stable order for long boosts.
            bool aQuick = a.Cooldown || a.Remaining <= 120000;
            bool bQuick = b.Cooldown || b.Remaining <= 120000;''','''            // Short effects first. Preserve a stable order for long boosts.
            bool aQuick = a.Remaining <= 120000;
            bool bQuick = b.Remaining <= 120000;'''),
('''            int byIcon = a.Icon.CompareTo(b.Icon);
            return byIcon == 0 ? a.Cooldown.CompareTo(b.Cooldown) : byIcon;''','''            return a.Icon.CompareTo(b.Icon);'''),
('''            g.setColor(counter.Cooldown ? 0x15273d : 0x143329, .92f);
            g.fillRect(x, y, CellWidth - 2, CellHeight - 2);
            g.setColor(counter.Cooldown ? 0x8dc5ff : 0x8de2af);
            g.fillRect(x, y + 1, 2, CellHeight - 4);
            Image icon = counter.Sprite ?? SmallImage.HudIcon(counter.Icon);''','''            g.setColor(0x143329, .92f);
            g.fillRect(x, y, CellWidth - 2, CellHeight - 2);
            g.setColor(0x8de2af);
            g.fillRect(x, y + 1, 2, CellHeight - 4);
            Image icon = counter.Icon >= 0 ? SmallImage.HudIcon(counter.Icon) : null;'''),
('''mFont.tahoma_7_white.drawString(g, counter.Cooldown ? "HC" : "HL",''','''mFont.tahoma_7_white.drawString(g, "HL",'''),
('''            // Tiny baseline mark redundantly separates hồi chiêu from hiệu lực even without color.
            if (counter.Cooldown)
            {
                g.setColor(0x8dc5ff);
                g.fillRect(x + 4, y + 14, 12, 1);
            }
''','')])
PY_NRO_COMBAT_HUD
cat > Assets/Scripts/Assembly-CSharp/Game1/NroCombatLabels.cs <<'CS_NRO_COMBAT_LABELS'
using System.Globalization;
using UnityEngine;

namespace Game1
{
    internal static class NroCombatLabels
    {
        static readonly NumberFormatInfo Numbers = new NumberFormatInfo
        {
            NumberGroupSeparator = ".",
            NumberGroupSizes = new[] {3},
            NumberDecimalDigits = 0
        };

        internal static string Dotted(long value) => value.ToString("N0", Numbers);

        internal static string Critical(string text)
        {
            if (!long.TryParse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out long value)) return text;
            return (text[0] == '+' ? "+" : "") + Dotted(value);
        }

        internal static string Reward(long potential, long power)
        {
            if (potential <= 0 && power <= 0) return "";
            if (potential == power) return "+" + Dotted(potential) + " TN/SM";
            if (potential <= 0) return "+" + Dotted(power) + " SM";
            if (power <= 0) return "+" + Dotted(potential) + " TN";
            return "+" + Dotted(potential) + " TN · +" + Dotted(power) + " SM";
        }
    }

    // Independent of the five normal fly-text slots so a damage burst never
    // suppresses every TN/SM popup. One paint-only entry per defeat, no cast total.
    internal static class NroDefeatRewardText
    {
        private const int Capacity = 16, MaxPaint = 5;
        private const float Life = 1.16f;
        private struct Entry {internal int x, y, map; internal float born; internal string text;}
        private static readonly Entry[] rows = new Entry[Capacity];
        private static int cursor;

        internal static void Add(int x, int y, long potential, long power)
        {
            if (potential <= 0 && power <= 0) return;
            // The reward is always applied first. Skip text for enemies far off screen.
            if (x < GameScr.cmx - 26 || x > GameScr.cmx + GameScr.gW + 26) return;
            rows[cursor] = new Entry {x=x,y=y,map=TileMap.mapID,born=LocalTraining.Focus.Clock,
                text=NroCombatLabels.Reward(potential,power)};
            cursor=(cursor+1)%Capacity;
        }

        internal static void Paint(mGraphics g)
        {
            if (!LocalTraining.IsPlaying || Event.current == null || Event.current.type != EventType.Repaint) return;
            var font=mFont.tahoma_7b_green2;
            int left=-g.getTranslateX(), top=-g.getTranslateY(), w=GameCanvas.w, h=GameCanvas.h;
            int painted=0, z=mGraphics.zoomLevel;
            float now=LocalTraining.Focus.Clock;
            if (z<=0 || w<24 || h<24 || font==null) return;
            for (int i=0;i<Capacity && painted<MaxPaint;i++)
            {
                var row=rows[(cursor+Capacity-1-i)%Capacity];
                float age=now-row.born;
                if (row.text==null || row.map!=TileMap.mapID || age<0 || age>=Life) continue;
                if (row.x<left-18 || row.x>left+w+18 || row.y<top-45 || row.y>top+h+45) continue;
                int half=global::System.Math.Min(w/2, font.getWidth(row.text)/2+4);
                int x=left+Mathf.Clamp(row.x-left,half,w-half);
                int y=top+Mathf.Clamp(row.y-top+12-Mathf.RoundToInt(17f*age)+painted*12,6,h-16);
                font.drawString(g,row.text,x,y,mFont.CENTER,mFont.tahoma_7b_dark);
                painted++;
            }
        }
    }
}
CS_NRO_COMBAT_LABELS
printf '%s\n' 'fileFormatVersion: 2' 'guid: 03358420584c4dc6be1985af851fe3a8' > Assets/Scripts/Assembly-CSharp/Game1/NroCombatLabels.cs.meta


# Master bulk potential options. Base-stat purchases remain permanent while fused.
python3 - <<'PY_NRO_MASTER_BULK_STATS'
from pathlib import Path
base=Path("Assets/Scripts/Assembly-CSharp/Game1")
def patch(name,*edits):
 p=base/name
 b=p.read_bytes()
 eol="\r\n" if b"\r\n" in b else "\n"
 s=b.decode("utf-8").replace("\r\n","\n")
 for a,v in edits:
  if s.count(a)!=1:raise SystemExit(f"Potential menu anchor failed: {name}: {a[:85]!r}")
  s=s.replace(a,v,1)
 p.write_bytes(s.replace("\n",eol).encode("utf-8"))

patch("Panel.cs",
('''        private static readonly int[] MainPotentialSteps = { 1, 10, 100 };
        private static readonly int[] PetPotentialSteps = { 1, 10, 100, 1000 };
        private static readonly string[] PotentialStatNames = { "HP", "KI", "Sức đánh", "Giáp", "Chí mạng" };''',
'''        private static readonly int[] MainPotentialSteps = { 1, 10, 100 };
        private static readonly int[] MainVitalPotentialSteps = { 1, 10, 100, 5000 };
        private static readonly int[] MainAttackPotentialSteps = { 1, 10, 100, 1000 };
        private static readonly int[] NarrowVitalPotentialSteps = { 5000, 1, 10, 100 };
        private static readonly int[] NarrowAttackPotentialSteps = { 1000, 1, 10, 100 };
        private static readonly int[] PetPotentialSteps = { 1, 10, 100, 1000 };
        private static readonly string[] PotentialStatNames = { "HP", "KI", "SĐ", "Giáp", "Chí mạng" };

        internal static int[] OfflinePotentialSteps(bool forPet, int stat, int width)
        {
            if (forPet) return PetPotentialSteps;
            // Native cards use 60 px; keep the new bulk purchase visible first if
            // the four amounts do not fit. The existing custom option still scrolls.
            if (stat < 2 && stat >= 0) return width < 242 ? NarrowVitalPotentialSteps : MainVitalPotentialSteps;
            if (stat == 2) return width < 242 ? NarrowAttackPotentialSteps : MainAttackPotentialSteps;
            return MainPotentialSteps;
        }'''),
('''                ? NinjaUtil.getMoneys(price) + " TN: +" + gain + (stat == 4 ? "%" : "")''',
 '''                ? NroCombatLabels.Dotted(price) + " TN: +" + NroCombatLabels.Dotted(gain) + (stat == 4 ? "%" : "")'''),
('''            if (LocalTraining.DiscipleFused) { OfflineEconomy.Message("Hãy tách hợp thể trước."); return; }
            var choices = new MyVector();
            foreach (int amount in forPet ? PetPotentialSteps : MainPotentialSteps)
            {
                if (!LocalTraining.TryPotentialQuote(unit, forPet, stat, amount, out long shownPrice, out long gain)) continue;
                string title = "+" + gain + (stat == 4 ? "% " : " ") + PotentialStatNames[stat] +
                    "\\n-" + NinjaUtil.getMoneys(shownPrice);''',
'''            if (forPet && LocalTraining.DiscipleFused) { OfflineEconomy.Message("Hãy tách hợp thể trước."); return; }
            var choices = new MyVector();
            foreach (int amount in OfflinePotentialSteps(forPet, stat, GameCanvas.w))
            {
                if (!LocalTraining.TryPotentialQuote(unit, forPet, stat, amount, out long shownPrice, out long gain)) continue;
                string amountLabel = "+" + NroCombatLabels.Dotted(gain) + (stat == 4 ? "%" : "");
                string title = amountLabel + " " + PotentialStatNames[stat];
                if (mFont.tahoma_7_yellow.getWidth(title) > 50) title = amountLabel;
                title += "\\n-" + NroCombatLabels.Dotted(shownPrice);'''),
('''                    Char current = forPet ? Char.myPetz() : Char.myCharz();
                    if (current != unit ||''',
'''                    if (!LocalTraining.IsPlaying) return;
                    Char current = forPet ? Char.myPetz() : Char.myCharz();
                    if (current != unit ||'''))

patch("LocalTraining.cs",
('''            if (count <= 0 || count > short.MaxValue || DiscipleFused)
            {
                return;
            }''',
'''            // This is the master's permanent base, even while an earring or a
            // time-limited fusion is active. The pet path above keeps its own guard.
            if (!playing || economy == null || count <= 0 || count > short.MaxValue)
            {
                return;
            }'''),
('''                case 1: player.cMPFull = player.cMPGoc = NroSafeStats.Add(player.cMPGoc, gain); break;
                case 2: player.cDamFull = player.cDamGoc = NroSafeStats.Add(player.cDamGoc, gain); break;
                case 3: player.cDefull = player.cDefGoc = NroSafeStats.Add(player.cDefGoc, gain); break;
                case 4: player.cCriticalFull = ++player.cCriticalGoc; break;''',
'''                case 1: player.cMPGoc = NroSafeStats.Add(player.cMPGoc, gain); break;
                case 2: player.cDamGoc = NroSafeStats.Add(player.cDamGoc, gain); break;
                case 3: player.cDefGoc = NroSafeStats.Add(player.cDefGoc, gain); break;
                case 4: player.cCriticalGoc++; break;'''))
PY_NRO_MASTER_BULK_STATS


# Restore offline training through cinematic completion, cancellation and failed attack input.
python3 - <<'PY_NRO_AUTO_RESUME'
from pathlib import Path

gs = Path("Assets/Scripts/Assembly-CSharp/Game1")
scripts = gs.parent.parent
def change(source, anchor, target):
    if source.count(anchor) != 1:
        raise SystemExit(f"offline auto-resume anchor expected once, found {source.count(anchor)}: {anchor[:110]!r}")
    return source.replace(anchor, target, 1)

def edit(path, changes):
    content = path.read_text(encoding="utf-8-sig")
    for old, new in changes:
        content = change(content, old, new)
    path.write_text(content, encoding="utf-8")

p = gs / "LocalTraining.cs"
s = p.read_text(encoding="utf-8-sig")
old = s[s.index("        private static Skill TrainSkillAt"):s.index("        private static bool TrainLootLanding")]
s = change(s, old, '''        private static bool TrainTargetLine(int x, int y, int targetY)
        {
            // Same no-attack tile check as GameScr.checkClickToBotton; test candidate footings
            // as well, rather than choosing a spot where the normal cast always rejects.
            while (targetY < y)
            {
                y -= 5;
                if (TileMap.tileTypeAt(x, y, 8192)) return false;
            }
            return true;
        }

        private static Skill TrainSkillAt(Char p, Mob target, int x, int y, float now, long ms,
            bool ready, bool movement, bool ordinary)
        {
            Skill choice = null;
            foreach (Skill sk in GameScr.onScreenSkill)
            {
                if (sk?.template == null || (sk.template.maxPoint > 0 && sk.point <= 0)) continue;
                int id = sk.template.id;
                if (id < 0 || (ready && (ms - sk.lastTimeUseThisSkill < sk.coolDown || now < trainRetryUntil[id]))) continue;
                // The bundled Earth Kaioken remains the real learned attack, not a substitute
                // for another race, a removed hotbar skill, or a free attack while low on KI.
                if (id == 9 && (p.cgender != 0 || !sk.template.isAttackSkill())) continue;
                if (ordinary && id != 1 && id != 9) continue;
                bool support = id == 19 || id == 27;
                if (support && (movement || (id == 19 ? HasShield(p) : now < transformedUntil))) continue;
                if (id == 24)
                {
                    if (!SuperKameHits(x, y, target.x < x ? -1 : 1, TileMap.pxw / 2, target)) continue;
                }
                else if (!support && id != ImperialSwordSkillId &&
                    (Mathf.Abs(target.getX() - x) > sk.dx || Mathf.Abs(target.getY() - y) > sk.dy)) continue;
                if ((id == 1 || id == 9) && (!GameScr.gI().isMeCanAttackMob(target) || !TrainTargetLine(x, y, target.getY()))) continue;
                long cost = sk.template.manaUseType == 1 ? NroSafeStats.PercentOf(p.cMPFull, sk.manaUse) :
                    sk.template.manaUseType == 2 ? global::System.Math.Max(1L, sk.manaUse) : sk.manaUse;
                if (cost > p.cMP) continue;
                if (ordinary && id == 9) return sk;
                if (choice == null || choice.coolDown < sk.coolDown) choice = sk;
            }
            return choice;
        }

        private static bool TrainPlan(Char p, Mob target, float now, long ms, bool ordinary, out Skill skill,
            out Vector2Int point)
        {
            point = new Vector2Int(p.cx, p.cy);
            skill = TrainSkillAt(p, target, p.cx, p.cy, now, ms, true, false, ordinary);
            if (skill != null) return true; // Do not move into melee range for an in-range attack.
            bool waitingInRange = TrainSkillAt(p, target, p.cx, p.cy, now, ms, false, true, ordinary) != null;
            int side = p.cx <= target.x ? -1 : 1;
            int best = int.MaxValue;
            for (int j = 0; j < 3; j++)
            {
                int x = target.x + (j == 0 ? side * 21 : j == 1 ? -side * 21 : 0);
                for (int row = target.y / 24 - 2; row <= target.y / 24 + 4; row++)
                {
                    int y = row * 24;
                    int score = Mathf.Abs(y - target.y) + j * 3;
                    if (score >= best || (Mathf.Abs(x - p.cx) <= 3 && Mathf.Abs(y - p.cy) <= 3) ||
                        !TrainFooting(x, row) || TrainSkillAt(p, target, x, y, now, ms, waitingInRange, true, ordinary) == null) continue;
                    // If already in range for a cooling skill, only re-position for a ready attack.
                    point = new Vector2Int(x, y);
                    best = score;
                }
            }
            return waitingInRange || best < int.MaxValue;
        }

        private static bool FindTrainPlan(Char p, float now, long ms, bool ordinary, out Skill choice, out Vector2Int landing)
        {
            choice = null;
            landing = Vector2Int.zero;
            if (TrainTarget(trainMob) && TrainPlan(p, trainMob, now, ms, ordinary, out choice, out landing)) return true;
            Mob best = null;
            long nearest = long.MaxValue;
            for (int i = 0; i < GameScr.vMob.size(); i++)
            {
                if (!(GameScr.vMob.elementAt(i) is Mob m) || !TrainTarget(m)) continue;
                long dx = (long)m.x - p.cx, dy = (long)m.y - p.cy;
                long distance = dx * dx + dy * dy;
                if (distance >= nearest || !TrainPlan(p, m, now, ms, ordinary, out Skill planned, out Vector2Int place)) continue;
                best = m;
                nearest = distance;
                choice = planned;
                landing = place;
            }
            if (best == null) return false;
            trainMob = best;
            return true;
        }

''')
old = s[s.index("        private static float nextTrain,"):s.index("        private static bool SuperKameHits")]
s = change(s, old, '''        private static float nextTrain, nextTrainCount, nextTrainSave, trainMoveReadyAt;
        private static readonly float[] trainRetryUntil = new float[128];
        private static Mob trainMob;
        private static int trainOrdinaryAttacks, trainNoOrdinaryPlans;
        private static float trainIntroUntil, trainVisualSince = -1f, trainVisualLastTick;
        private static SkillPaint trainObservedPaint;
        private static PlayerDart trainObservedDart;
        private static Arrow trainObservedArrow;
        private static bool trainObservedNewPaint;

        private static void ClearTrainingWatch()
        {
            trainVisualSince = -1f;
            trainObservedPaint = null;
            trainObservedDart = null;
            trainObservedArrow = null;
        }

        internal static void ResetTrainingAction()
        {
            trainMob = null;
            trainMoveReadyAt = trainIntroUntil = 0;
            trainOrdinaryAttacks = 0;
            trainNoOrdinaryPlans = 0;
            Array.Clear(trainRetryUntil, 0, trainRetryUntil.Length);
            ClearTrainingWatch();
        }

        private static void MarkTrainingCinematic(float intro = 0f)
        {
            if (!TrainingActive) return;
            trainOrdinaryAttacks = 3;
            trainNoOrdinaryPlans = 0;
            trainIntroUntil = Focus.Clock + intro;
            ClearTrainingWatch();
        }

        private static bool TrainingVisualBusy(Char p, float now)
        {
            if (p.skillPaint == null && !p.isPaintNewSkill && p.dart == null && p.arr == null)
            {
                ClearTrainingWatch();
                return false;
            }
            bool lostProjectileTarget = (p.dart != null || p.arr != null) && p.charFocus == null &&
                (p.mobFocus == null || p.mobFocus.hp <= 0 || p.mobFocus.isDie || !actors.Contains(p.mobFocus));
            if (lostProjectileTarget)
            {
                p.ReleaseStalledOfflineTrainingPaint();
                ClearTrainingWatch();
                return false;
            }
            if (trainVisualSince < 0f || now - trainVisualLastTick > .5f || !ReferenceEquals(trainObservedPaint, p.skillPaint) ||
                !ReferenceEquals(trainObservedDart, p.dart) || !ReferenceEquals(trainObservedArrow, p.arr) ||
                trainObservedNewPaint != p.isPaintNewSkill)
            {
                trainVisualSince = now;
                trainObservedPaint = p.skillPaint;
                trainObservedDart = p.dart;
                trainObservedArrow = p.arr;
                trainObservedNewPaint = p.isPaintNewSkill;
            }
            // The legacy projectile can chase forever; a dead/detached target can also
            // leave a dead painter around. Never finish it by applying an extra hit.
            trainVisualLastTick = now;
            if (now - trainVisualSince < 3f) return true;
            p.ReleaseStalledOfflineTrainingPaint();
            ClearTrainingWatch();
            return false;
        }

        private static void TrainTick(float now)
        {
            if (NroPortableSaveMenu.BlocksGameplay || !MenuReady())
            {
                ClearTrainingWatch(); // A modal pause is not time spent watching a stalled attack.
                return;
            }
            if (actors.Practicing && economy.Training) economy.PauseTraining();
            if (!economy.Training)
            {
                if (trainMob != null || trainOrdinaryAttacks > 0 || trainVisualSince >= 0f || trainMoveReadyAt != 0)
                    ResetTrainingAction();
                return;
            }
            if (now >= nextTrainCount)
            {
                nextTrainCount = now + .25f;
                economy.CountTraining();
                if (now >= nextTrainSave) { nextTrainSave = now + 15; Save(); }
            }
            var p = Char.myCharz();
            if (!economy.Training || now < nextTrain || now < trainMoveReadyAt ||
                GameCanvas.isPointerDown || WaitingForRevive || Flying || pendingMap != null ||
                ImperialCasting || TeleportSwordCasting || IsDodging(p) || !CanCastImperial(p) ||
                p.statusMe == 5 || p.statusMe == 14 || p.isLockMove || InfoDlg.isLock || Char.isLockKey ||
                p.isLockAttack || GameScr.gI().mobCapcha != null ||
                GameCanvas.keyHold[1] || GameCanvas.keyHold[3] ||
                GameCanvas.keyHold[Main.isPC ? 21 : 2] || GameCanvas.keyHold[Main.isPC ? 23 : 4] ||
                GameCanvas.keyHold[Main.isPC ? 24 : 6] || GameCanvas.keyHold[Main.isPC ? 25 : 5]) return;
            if (runtimeSkill != null || swordTarget != null ||
                (TileMap.mapID == swordMap && swordVolley.TrainingVisualActive(now)) || now < trainIntroUntil ||
                currentMap == null || currentMap.id != TileMap.mapID || now < canTravelAt) return;
            nextTrain = now + .10f;
            if (p.cHP < p.cHPFull * .45 || p.cMP < p.cMPFull * .18) economy.TryUseQuickBean();
            if (TrainingVisualBusy(p, now) || p.currentMovePoint != null) return;
            if (!TrainTarget(trainMob)) trainMob = null;
            if (!TrainTarget(p.mobFocus)) p.mobFocus = null;
            if (TrainPickup(p, now)) return; // Each real drop stays queued on the map until granted.
            long ms = mSystem.currentTimeMillis();
            Skill choice = null;
            Vector2Int landing = Vector2Int.zero;
            bool found = trainOrdinaryAttacks > 0 && FindTrainPlan(p, now, ms, true, out choice, out landing);
            if (found) trainNoOrdinaryPlans = 0;
            if (!found)
            {
                // If ordinary combat is unavailable (e.g. only a special is equipped),
                // permit the normal configured rotation after several *unpaused* attempts.
                if (trainOrdinaryAttacks > 0 && ++trainNoOrdinaryPlans < 8) return;
                trainNoOrdinaryPlans = 8;
                if (!FindTrainPlan(p, now, ms, false, out choice, out landing)) return;
            }
            p.charFocus = null;
            p.npcFocus = null;
            p.itemFocus = null;
            p.mobFocus = trainMob;
            if (p.cx != landing.x || p.cy != landing.y)
            {
                dodge.BlinkForTraining(p, landing, trainMob.x >= landing.x ? 1 : -1);
                trainMoveReadyAt = now + .16f;
                return;
            }
            if (choice == null) return; // Keep this target while its reachable skills cool down.
            p.cdir = trainMob.x >= p.cx ? 1 : -1;
            p.myskill = choice;
            int chosenId = choice.template.id;
            long startedBefore = choice.lastTimeUseThisSkill;
            // doFire may return without starting anything. Back off this skill instead
            // of retrying the same silent rejection ten times per second.
            trainRetryUntil[chosenId] = now + .65f;
            GameScr.gI().doFire(true, true, keepPosition: true, trainingCast: true);
            if (choice.lastTimeUseThisSkill == startedBefore) return;
            trainRetryUntil[chosenId] = 0;
            if ((chosenId == 1 || chosenId == 9) && trainOrdinaryAttacks > 0)
            {
                trainOrdinaryAttacks--;
                trainNoOrdinaryPlans = 0;
            }
        }

''')
s = change(s, '''            lastTrainMap = map.id;
            trainMob = null;
            trainMoveReadyAt = 0;''', '''            lastTrainMap = map.id;
            ResetTrainingAction();''')
s = change(s, '''            swordHitAt = started + SwordVolleyEffect.ImpactTime;
            swordVolley.Start''', '''            swordHitAt = started + SwordVolleyEffect.ImpactTime;
            MarkTrainingCinematic();
            swordVolley.Start''')
s = change(s, '''                shieldOwner = null;
                shieldUntil''', '''                ResetTrainingAction();
                shieldOwner = null;
                shieldUntil''')
s = change(s, '''            TickRuntimeCombat(Char.myCharz());
            CheckTrainPosition(Char.myCharz());
            TrainTick(now);
            TickImperial(Char.myCharz(), now);''', '''            TickRuntimeCombat(Char.myCharz());
            TickImperial(Char.myCharz(), now);
            CheckTrainPosition(Char.myCharz());
            TrainTick(now);''')
s = change(s, '''                formStarted = Focus.Clock;
                transformedUntil''', '''                formStarted = Focus.Clock;
                MarkTrainingCinematic(.40f);
                transformedUntil''')
s = change(s, '''            runtimeMap = TileMap.mapID;
            runtimeHit = false;''', '''            runtimeMap = TileMap.mapID;
            runtimeHit = false;
            MarkTrainingCinematic();''')
p.write_text(s, encoding="utf-8")

edit(gs / "OfflineEconomy.cs", [
    ('''            wallet.trainingOn=false;
            LocalTraining.Save();
        }
        internal void ToggleTraining''', '''            wallet.trainingOn=false;
            LocalTraining.ResetTrainingAction();
            LocalTraining.Save();
        }
        internal void ToggleTraining'''),
])
edit(gs / "LocalImperialSword.cs", [
    ('''            GameScr.gI().auto = 0;
            imperial = new ImperialCast''', '''            GameScr.gI().auto = 0;
            MarkTrainingCinematic();
            imperial = new ImperialCast'''),
])
edit(gs / "LocalTeleportSword.cs", [
    ('''            teleportSwordDamage = 0;
            teleportSword = new TeleportSwordCast''', '''            teleportSwordDamage = 0;
            MarkTrainingCinematic();
            teleportSword = new TeleportSwordCast'''),
])
edit(scripts / "SwordVolleyEffect.cs", [
    ('''    internal void Stop()
''', '''    internal bool TrainingVisualActive(float now)
    {
        float age = now - startedAt;
        return age >= 0f && age < EndTime;
    }

    internal void Stop()
'''),
])
edit(gs / "Char.cs", [
    ('''		private void updateSkillPaint()
''', '''        // Used only after the offline trainer observes one stuck visual across
        // several active seconds; a cancelled attack must not synthesize damage.
        internal void ReleaseStalledOfflineTrainingPaint()
        {
            indexSkill = 0;
            isPaintNewSkill = false;
            timeReset_newSkill = 0;
            skillPaint = skillPaintRandomPaint = null;
            dart = null;
            arr = null;
            eff0 = eff1 = eff2 = null;
            i0 = i1 = i2 = 0;
            effPaints = null;
        }

		private void updateSkillPaint()
'''),
])
edit(gs / "GameScr.cs", [
    ('''		public bool isAttack(bool keepPosition = false)''', '''		public bool isAttack(bool keepPosition = false, bool trainingCast = false)'''),
    ('''				isAutoPlay = true;
				if (!isMeCanAttackMob''', '''				if (!trainingCast) isAutoPlay = true;
				if (!isMeCanAttackMob'''),
    ('''|| num == -1 || num > num2)''', '''|| num == -1 || (!trainingCast && num > num2))'''),
    ('''		public void doFire(bool isFireByShortCut, bool skipWaypoint, bool keepPosition = false)''',
     '''		public void doFire(bool isFireByShortCut, bool skipWaypoint, bool keepPosition = false, bool trainingCast = false)'''),
    ('''				else if (isAttack(keepPosition))''', '''				else if (isAttack(keepPosition, trainingCast))'''),
    ('''		private void checkAuto()
		{
			long num''', '''		private void checkAuto()
		{
            if (LocalTraining.TrainingActive) { auto = 0; return; }
			long num'''),
    ('''			if (isAutoPlay && GameCanvas.gameTick % 20 == 0)''', '''			if (!LocalTraining.IsPlaying && isAutoPlay && GameCanvas.gameTick % 20 == 0)'''),
])
PY_NRO_AUTO_RESUME


# Dịch Chuyển Tức Thời: horizontal hand-anchored swing and a delayed silhouette-aligned light cut.
# Rendering only: the original cast clock, collision, movement, hit, crit, save and scene return remain intact.
python3 - <<'PY_NRO_HORIZONTAL_SWORD'
from pathlib import Path
root=Path("Assets/Scripts/Assembly-CSharp/Game1")
baseline={}
def read(name):
    p=root/name
    raw=p.read_bytes()
    baseline[p]=(raw, b"\r\n" in raw, raw.startswith(b"\xef\xbb\xbf"))
    return raw.decode("utf-8-sig").replace("\r\n","\n")
def replace(s,old,new):
    if s.count(old)!=1: raise SystemExit("NRO horizontal sword: ambiguous patch anchor "+repr(old[:120]))
    return s.replace(old,new,1)
def between(s,start,end,new):
    if s.count(start)!=1 or s.count(end)!=1: raise SystemExit("NRO horizontal sword: unexpected render section "+start)
    a=s.index(start); b=s.index(end,a)
    return s[:a]+new+s[b:]

visual=read("LocalTeleportSwordVisual.cs")
mob=read("Mob.cs")
actors=read("LocalWorldActors.cs")
mark="internal virtual void DescribeTeleportCut("
if mark in mob:
    if "private static void PaintHorizontalSwing(" in visual and "internal override void DescribeTeleportCut(" in actors:
        print("NRO horizontal sword already applied"); raise SystemExit(0)
    raise SystemExit("NRO horizontal sword: incomplete previous patch")

visual=replace(visual, '        private static readonly float[] LightningJags = { 0, -8, 6, -10, 4, -6, 8, -8, 4, -5, 0 };\n','')
visual=replace(visual, '''            int spread = Mathf.RoundToInt(w * .32f);
            int approach = Mathf.RoundToInt(w * .078f), behind = Mathf.RoundToInt(w * .13f);''','''            target.DescribeTeleportCut(-dir, out int neckX, out int neckUp, out int bodyHalf);
            // Tight-space casting keeps the same actor anchor through the entire scene.
            // The cut itself always belongs to the target, never to the caster at the wall.
            int spread = Mathf.RoundToInt(w * .32f);
            int approach = Mathf.Clamp(Mathf.RoundToInt(w * .078f), 18, 36) + Mathf.Clamp(bodyHalf - 17, 0, 12);
            approach = Mathf.Min(approach, Mathf.Max(1, spread));
            int behind = Mathf.RoundToInt(w * .13f);''')
visual=replace(visual, '''            int heroX = stationary || age < Appear ? foeX - dir * spread :
                foeX + dir * Mathf.RoundToInt(Mathf.Lerp(-approach, behind, coast));''','''            int heroX = stationary ? foeX - dir * approach : age < Appear ? foeX - dir * spread :
                foeX + dir * Mathf.RoundToInt(Mathf.Lerp(-approach, behind, coast));''')
visual=replace(visual, '            int slashX = stationary ? heroX : foeX;', '''            int slashX = Mathf.Clamp(foeX + neckX, left + w / 6, left + 5 * w / 6);
            int cutY = Mathf.Max(top + 12, surface - neckUp);
            int cutReach = Mathf.Min(Mathf.Clamp(bodyHalf + 26, 34, 84),
                Mathf.Max(1, Mathf.Min(slashX - left, left + w - slashX) - 6));''')
visual=replace(visual, '''                if (impactConfirmed) PaintSlash(g, slashX, surface, dir, age - SlashAt, true);''','''                if (impactConfirmed) PaintSlashReflection(g, slashX, surface, cutReach, dir, age - SlashAt);''')
visual=replace(visual, '''                int strike = swing ? Mathf.Min(3, Mathf.FloorToInt(Ease(SwingAt, SwingEnd, age) * 4f)) : 0;
                int pose = swing ? 9 : crossing ? 4 + step % 3 : 0;
                int atlasPose = swing ? 16 + strike : crossing ? 0 : Mathf.FloorToInt(age * 4f) % 8;''','''                float swingProgress = Mathf.InverseLerp(SwingAt, SwingEnd, age);
                // Atlas 18 is a palm spell with an orb, not a sword pose. Use ready,
                // fully extended, and follow-through frames to visibly travel across the chest.
                int strike = swingProgress < .20f ? 0 : swingProgress < .78f ? 1 : 2;
                int pose = swing ? 9 + strike : crossing ? 4 + step % 3 : 0;
                int atlasPose = crossing ? 0 : age >= Appear && age < WalkAt
                    ? (swing ? (strike == 2 ? 19 : 16 + strike) : age < SwingAt ? 16 : 19)
                    : Mathf.FloorToInt(age * 4f) % 8;''')
visual=between(visual, '                    float wrist = Ease(SwingAt,','            if (age >= RestoreStart)', '''                    bool custom = HongLien.Worn(player) && lienAtlas != null;
                    GripPoint(heroX, heroY, dir, custom, atlasPose, crossing, swingProgress, out int handX, out int handY);
                    float vanish = Ease(SwingEnd, BladeGone, age);
                    if (swing || (age >= SwingEnd && age < SwingEnd + .15f))
                        PaintHorizontalSwing(g, heroX, handX, handY, dir, age);
                    // The projected blade foreshortens during the crossing of the wrist;
                    // the lit edge and its wake then resolve along the horizontal plane.
                    float reach = swing ? Mathf.Lerp(22f, 43f, Ease(.13f, .55f, swingProgress)) : 35f;
                    float lift = age < SwingAt ? -6f : crossing ? 6f : Mathf.Lerp(-3f, 1f, swingProgress);
                    PaintBlade(g, handX, handY, dir, reach, lift, vanish, age);
                }
                if (impactConfirmed) PaintHorizontalCut(g, slashX, cutY, cutReach, dir, age - SlashAt);
            }
''')
visual=replace(visual, '        private static void PaintBlade(mGraphics g, int x, int y, int dir, float swing, float dissolve, float age)', '''        private static void GripPoint(int x, int feet, int dir, bool custom, int pose, bool walking, float swing, out int atX, out int atY)
        {
            // The 16/17/19 pivots are measured on the real Hồng Liên atlas.
            // Ordinary characters use the same native body progression as the animation.
            int dx = custom ? walking ? -13 : pose == 16 ? 12 : pose == 17 ? 18 : pose == 19 ? 15 : -13
                : walking ? 7 : swing < .20f ? 6 : swing < .78f ? 13 : 9;
            int dy = custom ? walking ? 30 : pose == 16 ? 30 : pose == 17 ? 38 : pose == 19 ? 36 : 30
                : walking ? 15 : swing < .20f ? 18 : swing < .78f ? 23 : 21;
            atX = x + dir * dx;
            atY = feet - dy;
        }

        private static void PaintHorizontalSwing(mGraphics g, int hero, int grip, int y, int dir, float age)
        {
            var brush = new Brush(g);
            float p = Ease(SwingAt, SwingEnd, age);
            float a = Ease(SwingAt, SwingAt + .028f, age) * (1f - Ease(SwingEnd, SwingEnd + .15f, age));
            if (a <= 0f) return;
            int from = hero - dir * Mathf.RoundToInt(Mathf.Lerp(17f, 4f, p));
            int tip = grip + dir * Mathf.RoundToInt(Mathf.Lerp(24f, 47f, p));
            int lead = grip + dir * 11;
            int turn = Mathf.RoundToInt(Mathf.Sin(p * Mathf.PI) * 3f);
            brush.setColor(0x775CD5, .24f * a);
            brush.drawLine(from, y + 5, tip, y, 8f);
            brush.setColor(0x72DFD8, .48f * a);
            brush.drawLine(from, y + 5, lead, y + turn, 3f);
            brush.drawLine(lead, y + turn, tip, y, 3f);
            brush.setColor(0xF4FFEC, .90f * a);
            brush.drawLine(grip, y + 1, tip, y + 1, 1.55f);
            brush.setColor(0xD1CCFF, .48f * a);
            brush.drawLine(from + dir * 9, y + 8, lead - dir * 4, y + 5);
        }

        private static void PaintBlade(mGraphics g, int x, int y, int dir, float extended, float lift, float dissolve, float age)''')
visual=replace(visual, '            float dx = dir * Mathf.Lerp(25f, 37f, swing), dy = Mathf.Lerp(-29f, 7f, swing);','            float dx = dir * extended, dy = lift;')
visual=between(visual, '        private static void LightningPoint(', '        internal static void PaintDamage(', '''        private static void PaintSlashReflection(mGraphics g, int x, int surface, int half, int dir, float age)
        {
            if (age < 0f || age >= .76f) return;
            var brush = new Brush(g);
            float fading = 1f - Ease(.14f, .76f, age);
            int span = Mathf.RoundToInt(half * Mathf.Lerp(.40f, 1f, Ease(0f, .17f, age)));
            for (int i = 0; i < 3; i++)
            {
                int drift = dir * Mathf.RoundToInt(4f * Mathf.Sin(age * 16f + i * 1.5f));
                int reach = span * (6 - i) / 7;
                brush.setColor(i == 0 ? 0xB2FCF3 : 0x7D8AC8, fading * (.23f - i * .05f));
                brush.drawLine(x + drift - reach, surface + 4 + 3 * i,
                    x + drift + reach, surface + 4 + 3 * i, i == 0 ? 2f : 1f);
            }
        }

        private static void PaintHorizontalCut(mGraphics g, int x, int lineY, int half, int dir, float age)
        {
            if (age < 0f || age >= 1.04f) return;
            var brush = new Brush(g);
            float fading = 1f - Ease(.20f, 1.04f, age);
            float grow = Ease(0f, .135f, age);
            // Open through the body on the first frame, then expand toward both sides.
            // No sprite splitting; core is always level and the ornamental sparks float away.
            int reach = Mathf.Max(1, Mathf.RoundToInt(half * Mathf.Lerp(.52f, 1f, grow)));
            const int segments = 8;
            for (int i = 0; i < segments; i++)
            {
                float u = i / (float)segments, v = (i + 1f) / segments;
                int from = x + dir * Mathf.RoundToInt((u * 2f - 1f) * reach);
                int to = x + dir * Mathf.RoundToInt((v * 2f - 1f) * reach);
                float taper = Mathf.Sin((u + v) * .5f * Mathf.PI);
                float a = fading * (.46f + .54f * taper);
                int tone = ColorAt(.32f + u * .62f);
                brush.setColor(0x6343AB, a * .21f);
                brush.drawLine(from, lineY, to, lineY, 4f + 8f * taper);
                brush.setColor(tone, a * .76f);
                brush.drawLine(from, lineY, to, lineY, 1.7f + 2.7f * taper);
                brush.setColor(0xFFFFE9, a * .96f);
                brush.drawLine(from, lineY, to, lineY, 1.2f + taper * .60f);

                if (i < 1 || i > 6 || age < .025f) continue;
                int side = i % 2 == 0 ? -1 : 1;
                float drift = Ease(.024f, .35f, age);
                int shift = dir * Mathf.RoundToInt((3f + 7f * taper) * drift);
                int lift = side * Mathf.RoundToInt((2f + 8f * taper) * drift);
                int sparkX = to + shift;
                int sparkY = lineY + lift;
                int tail = dir * Mathf.RoundToInt((3f + 9f * taper) * drift);
                brush.setColor(tone, a * .55f * (1f - Ease(.32f, .70f, age)));
                brush.drawLine(to, lineY, sparkX, sparkY, 1.3f);
                brush.drawLine(sparkX, sparkY, sparkX + tail, sparkY - side * 2, 1f);
                brush.setColor(0xF3FEF5, a * .64f);
                brush.fillRect(sparkX + tail + dir * (2 + i % 3),
                    sparkY + side * Mathf.RoundToInt(3f + 9f * drift), 2, 1 + i % 2);
            }
        }

''')

# The target's paint method determines the frame, flip, and offset; the cut reads
# the same geometry, with fallback for incomplete stock/mod sprite metadata.
mob=replace(mob, '\t\tinternal virtual void PaintTeleportSwordBody(mGraphics g, int atX, int atY, int facing)', '''        internal virtual void DescribeTeleportCut(int facing, out int offsetX, out int neckUp, out int half)
        {
            if (!changBody)
            {
                DescribeEffectCut(getTemplate()?.data, frame, facing, out offsetX, out neckUp, out half);
                return;
            }
            Image changed = SmallImage.HudIcon(smallBody);
            int sizeY = changed != null ? changed.getHeight() : 18;
            int sizeX = changed != null ? changed.getWidth() : 18;
            offsetX = 0;
            neckUp = 9 + System.Math.Max(3, sizeY * 2 / 3);
            half = System.Math.Max(5, System.Math.Min(60, sizeX / 2));
        }

        protected void DescribeEffectCut(EffectData data, int pose, int facing, out int offsetX, out int neckUp, out int half)
        {
            offsetX = 0;
            neckUp = System.Math.Max(8, h * 7 / 10);
            half = System.Math.Max(6, System.Math.Min(w / 2, 60));
            if (data?.frame == null || data.imgInfo == null || pose < 0 || pose >= data.frame.Length) return;
            Frame shape = data.frame[pose];
            if (shape?.dx == null || shape.dy == null || shape.idImg == null) return;
            int n = System.Math.Min(shape.idImg.Length, System.Math.Min(shape.dx.Length, shape.dy.Length));
            int top = int.MaxValue, bottom = int.MinValue, left = int.MaxValue, right = int.MinValue;
            for (int i = 0; i < n; ++i)
            {
                ImageInfo part = data.getImageInfo(shape.idImg[i]);
                if (part == null || part.w < 2 || part.h < 2) continue;
                top = System.Math.Min(top, shape.dy[i]);
                bottom = System.Math.Max(bottom, shape.dy[i] + part.h);
                left = System.Math.Min(left, shape.dx[i]);
                right = System.Math.Max(right, shape.dx[i] + part.w);
            }
            if (bottom <= top || right <= left) return;
            // Compact frames are whole-body. Multipart humanoids often have tall
            // hair or horns: use the bottom of a true near-top head part instead
            // of a fixed percentage through the eyes. Ignore transparent 1px markers.
            int height = bottom - top, line = top + height * 41 / 100;
            int middle = (left + right) / 2, score = 0;
            for (int i = 0; i < n; ++i)
            {
                ImageInfo part = data.getImageInfo(shape.idImg[i]);
                if (part == null || part.w < 5 || part.h < System.Math.Max(3, height / 6) ||
                    part.h * 3 > height * 2 || shape.dy[i] - top > height * 14 / 100) continue;
                int center = shape.dx[i] + part.w / 2;
                int value = 4 * part.w * part.h / (4 + System.Math.Abs(center - middle));
                if (value <= score) continue;
                score = value;
                line = shape.dy[i] + part.h - System.Math.Max(1, part.h / 14);
            }
            line = System.Math.Max(top + 1, System.Math.Min(line, top + height * 72 / 100));
            int band = System.Math.Max(2, height / 14);
            int neckL = int.MaxValue, neckR = int.MinValue;
            for (int i = 0; i < n; ++i)
            {
                ImageInfo part = data.getImageInfo(shape.idImg[i]);
                if (part == null || part.w < 2 || part.h < 2 ||
                    shape.dy[i] > line + band || shape.dy[i] + part.h < line - band) continue;
                neckL = System.Math.Min(neckL, shape.dx[i]);
                neckR = System.Math.Max(neckR, shape.dx[i] + part.w);
            }
            if (neckR <= neckL) { neckL = left; neckR = right; }
            offsetX = System.Math.Max(-32, System.Math.Min(32, facing * (neckL + neckR) / 2));
            neckUp = System.Math.Max(4, GameCanvas.transY - line);
            half = System.Math.Max(5, System.Math.Min(60, (neckR - neckL) / 2));
        }

\t\tinternal virtual void PaintTeleportSwordBody(mGraphics g, int atX, int atY, int facing)''')
actors=replace(actors, '        internal override void PaintTeleportSwordBody(mGraphics graphics, int atX, int atY, int facing)', '''        internal override void DescribeTeleportCut(int facing, out int offsetX, out int neckUp, out int half)
        {
            if (outfit == null)
            {
                DescribeEffectCut(getTemplate()?.data, 0, facing, out offsetX, out neckUp, out half);
                return;
            }
            // Humanoid bosses are assembled from separate head/body sprites.
            // Put the line near their seam, rather than one fixed y for every boss head.
            offsetX = 0;
            neckUp = 22;
            half = 14;
            int[][] pose = Char.CharInfo?[0];
            Part[] parts = GameScr.parts;
            if (pose == null || parts == null || outfit.head < 0 || outfit.head >= parts.Length ||
                outfit.body < 0 || outfit.body >= parts.Length) return;
            PartImage[] heads = parts[outfit.head]?.pi, torso = parts[outfit.body]?.pi;
            if (heads == null || torso == null || pose[0][0] >= heads.Length || pose[2][0] >= torso.Length) return;
            PartImage headPart = heads[pose[0][0]], bodyPart = torso[pose[2][0]];
            if (headPart == null || bodyPart == null) return;
            Image head = SmallImage.HudIcon(headPart.id), body = SmallImage.HudIcon(bodyPart.id);
            int headH = head != null ? head.getHeight() : 20;
            int bodyW = body != null ? body.getWidth() : 26;
            int headTop = -pose[0][2] + headPart.dy, shoulder = -pose[2][2] + bodyPart.dy;
            neckUp = Mathf.Clamp(-Mathf.RoundToInt((headTop + headH * .88f + shoulder) * .5f), 7, 68);
            offsetX = Mathf.Clamp(facing * (pose[2][1] + bodyPart.dx + bodyW / 2), -16, 16);
            half = Mathf.Clamp(bodyW / 2, 6, 60);
        }

        internal override void PaintTeleportSwordBody(mGraphics graphics, int atX, int atY, int facing)''')

for name, code in (("LocalTeleportSwordVisual.cs",visual),("Mob.cs",mob),("LocalWorldActors.cs",actors)):
    p=root/name
    raw, crlf, bom=baseline[p]
    data=code.replace("\n","\r\n").encode() if crlf else code.encode()
    p.write_bytes((b"\xef\xbb\xbf" if bom else b"")+data)
print("NRO #20: visual-only horizontal swing, sprite-bound delayed neck-height cut and water reflection")
PY_NRO_HORIZONTAL_SWORD


# Flat Capsule picker: one native horizontal row, one canonical destination per map ID.
python3 - <<'PY_NRO_FLAT_CAPSULE'
from pathlib import Path
p=Path("Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs")
raw=p.read_bytes()
eol="\r\n" if b"\r\n" in raw else "\n"
s=raw.decode("utf-8").replace("\r\n","\n")
def replace(a,b):
 global s
 if s.count(a)!=1: raise SystemExit("Flat Capsule: missing/ambiguous anchor: "+a[:70])
 s=s.replace(a,b,1)
def between(a,b,new):
 if s.count(a)!=1 or s.count(b)!=1:raise SystemExit("Flat Capsule: section mismatch: "+a[:70])
 old=s[s.index(a):s.index(b,s.index(a))]
 replace(old,new)
between('        private static readonly string[] CapsuleGroupNames','        internal static void OpenCapsule(Item ticket)', '''        private const int CapsuleArena = 9, CapsuleSnake = 10, CapsuleMountain = 11, CapsuleShip = 12;
        private const int CapsuleTreasure = 13, CapsulePotaufeu = 14, CapsuleYardart = 15, CapsuleAncient = 16;
        private const int CapsuleMyth = 17, CapsuleShadow = 18, CapsuleStars = 19, CapsuleCelestial = 20;
        private static readonly string[] CapsuleGroupNames =
        {
            "Trái Đất", "Namếc", "Xayda", "Nơi khác", "Fide", "Tương Lai", "Cold", "Doanh Trại", "Khí Ga",
            "Võ đài", "Đường Rắn Độc", "Ngũ Hành Sơn", "Phi thuyền", "Kho Báu", "Potaufeu",
            "Yardart", "Xayda cổ", "Miền thần thoại", "Miền bóng tối", "Hành tinh xa", "Thiên Tử"
        };
        private static Dictionary<int, int> capsuleRegions;
        private static LocalWorldCatalog.Map[] capsuleSource;
        private static OfflineDungeons capsuleRouteSource;
        private static List<LocalWorldCatalog.Map>[] capsuleStops;
        private static Dictionary<int, string> capsuleNames;

''')
between('        private static void ShowCapsuleGroups(Item ticket, int page)','        private static System.Collections.Generic.Dictionary<int, int> BuildCapsuleRegions', '''        private static void ShowCapsuleGroups(Item ticket, int focusGroup)
        {
            GameCanvas.menu.showMenu=false;
            if (!economy.Carries(ticket) || Flying || WaitingForRevive) return;
            IndexCapsuleStops();
            var list = new MyVector();
            int focus = 0;
            for (int i = 0; i < CapsuleGroupNames.Length; i++)
            {
                int group = i;
                bool course = group == CapsuleCamp || group == CapsuleGas;
                if (!course && capsuleStops[group].Count == 0) continue;
                if (group == focusGroup) focus = list.size();
                list.addElement(new Command(CapsuleGroupNames[group], () => CapsuleRegionPage(ticket, group, 0)));
            }
            list.addElement(new Command("Hủy", () => GameCanvas.menu.showMenu=false));
            // Menu.startAt() uses 60-unit touch buttons and native horizontal swiping.
            // Its pos argument is ignored; restore the region after returning from its list.
            GameCanvas.menu.startAt(list, 0);
            if (focus != 0)
            {
                int offset = GameCanvas.menu.menuX + focus * GameCanvas.menu.menuW
                    + GameCanvas.menu.menuW / 2 - GameCanvas.w / 2;
                Menu.cmx = Menu.cmtoX = Mathf.Clamp(offset, 0, Menu.cmxLim);
                if (GameCanvas.menu.menuSelectedItem >= 0) GameCanvas.menu.menuSelectedItem = focus;
            }
        }

        private static void IndexCapsuleStops()
        {
            var maps = LocalWorldCatalog.Maps;
            if (capsuleStops != null && ReferenceEquals(maps, capsuleSource) && ReferenceEquals(dungeons, capsuleRouteSource)) return;
            var regions = BuildCapsuleRegions(maps);
            // These routes were public flight stops before; change their menus, not their entry rules.
            AddCapsuleCourseRegion(regions, 2, CapsuleTreasure);
            AddCapsuleCourseRegion(regions, 4, CapsuleSnake);
            AddCapsuleCourseRegion(regions, 5, CapsuleArena);
            AddCapsuleCourseRegion(regions, 6, CapsuleShip);
            AddCapsuleCourseRegion(regions, 7, CapsuleMountain);
            AddCapsuleCourseRegion(regions, 8, CapsulePotaufeu);

            var seen = new HashSet<int>();
            var buckets = new List<LocalWorldCatalog.Map>[CapsuleGroupNames.Length];
            var captions = new Dictionary<int, string>();
            for (int i = 0; i < buckets.Length; i++) buckets[i] = new List<LocalWorldCatalog.Map>();
            foreach (var map in maps)
            {
                // Match LocalWorldCatalog.FindMap: the first VALID record wins. Never dedupe by name.
                if (!ValidFlightMap(map) || !seen.Add(map.id) || dungeons.IsCapsuleCourseMap(map.id)) continue;
                int group = FlightGroup(map, regions);
                buckets[group].Add(map);
            }
            for (int i = 0; i < buckets.Length; i++)
            {
                var stops = buckets[i];
                stops.Sort((a,b) => (i == CapsuleOther && a.id == 84 ? -1 : a.id)
                    .CompareTo(i == CapsuleOther && b.id == 84 ? -1 : b.id));
                var counts = new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);
                foreach (var m in stops)
                {
                    string key = (m.name ?? "").Trim();
                    counts.TryGetValue(key, out int count);
                    counts[key] = count + 1;
                }
                var indices = new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);
                foreach (var m in stops)
                {
                    string key = (m.name ?? "").Trim();
                    indices.TryGetValue(key, out int index);
                    indices[key] = ++index;
                    captions.Add(m.id, key.Length == 0 ? "Map " + m.id : counts[key] == 1 ? key : key + " · " + index);
                }
            }
            capsuleStops = buckets;
            capsuleNames = captions;
            capsuleSource = maps;
            capsuleRouteSource = dungeons;
        }

        private static void AddCapsuleCourseRegion(Dictionary<int,int> groups, int routeId, int group)
        {
            var route = dungeons.CapsuleRoute(routeId);
            if (route == null) return;
            foreach (int id in route.maps) if (!groups.ContainsKey(id)) groups.Add(id, group);
        }

        private static int FlightGroup(LocalWorldCatalog.Map m, Dictionary<int,int> groups)
        {
            if (groups.TryGetValue(m.id, out int group)) return group;
            // Identical names on separate map IDs are kept, including alternate arena/ship entrances.
            switch (m.id)
            {
                case 51: case 52: case 112: case 113: case 145: return CapsuleArena;
                case 127: return CapsuleShip;
                case 48: case 49: case 50: case 111: return 0;
                case 164: return 1;
                case 168: case 169: case 170: case 171: return CapsuleShadow;
                case 173: case 174: return CapsuleCelestial;
            }
            if (m.id >= 85 && m.id <= 91) return CapsuleStars; // M-2 through Tigere in this catalog
            if (m.id >= 0 && m.id <= 44 && m.planet >= 0 && m.planet <= 2) return m.planet;
            return CapsuleOther; // Includes newly added world maps even without a named area.
        }

''')
replace('        private static Dictionary<int, int> capsuleRegions;\n','')
replace('''            foreach (var map in maps)
                if (map != null && map.planet == 2 && map.kind == 0 && ValidFlightMap(map))
                    walkable[map.id] = map;''','''            var seen = new HashSet<int>();
            foreach (var map in maps)
                if (ValidFlightMap(map) && seen.Add(map.id) && map.planet == 2 && map.kind == 0)
                    walkable.Add(map.id, map);''')
replace('            return regions;\n        }\n\n        private static void AddCapsuleRegion','''            AddCapsuleRegion(walkable, regions, 131, CapsuleYardart);
            AddCapsuleRegion(walkable, regions, 160, CapsuleAncient);
            AddCapsuleRegion(walkable, regions, 165, CapsuleMyth);
            return regions;
        }

        private static void AddCapsuleRegion''')
a=s.index('        private static void CapsuleRegionPage(')
b=s.index('        private static void BeginFlight(',a)
section=s[a:b]; old=section
for x,y in [
('int group, int groupPage, int start)','int group, int start)'),
('ticket, group, groupPage,','ticket, group,'),
('ticket, course, group, groupPage,','ticket, course, group,'),
('ShowCapsuleGroups(ticket, groupPage)','ShowCapsuleGroups(ticket, group)'),
('''            var maps = Array.FindAll(LocalWorldCatalog.Maps, m => ValidFlightMap(m) && m.id != TileMap.mapID
                && !dungeons.IsCapsuleCourseMap(m.id) && FlightGroup(m.id) == group);
            Array.Sort(maps, (left, right) => (group == CapsuleOther && left.id == 84 ? -1 : left.id)
                .CompareTo(group == CapsuleOther && right.id == 84 ? -1 : right.id));''','''            var maps = capsuleStops[group].FindAll(m => m.id != TileMap.mapID);'''),
('maps.Length','maps.Count'),
('course.maps.Count','course.maps.Length'),
('new Command(dest.name,','new Command(capsuleNames[dest.id],'),
('new Command(map.name,','new Command("Ải " + number + ": " + map.name,'),
('''new Command("Trước", () => CapsuleRegionPage(ticket, group, start - page))''','''new Command("Trước", () => CapsuleRegionPage(ticket, group, Mathf.Max(0, start - page)))'''),
('''new Command("Trước", () => CapsuleCoursePage(ticket, course, group, start - page))''','''new Command("Trước", () => CapsuleCoursePage(ticket, course, group, Mathf.Max(0, start - page)))''')
]:
 if x not in section: raise SystemExit("Flat Capsule destination changed: "+x)
 section=section.replace(x,y)
replace(old,section)
if 'Thêm vùng' in s or 'CapsuleGroupPages' in s or 'groupPage' in section:raise SystemExit("Legacy Capsule navigation leaked")
p.write_bytes(s.replace("\n",eol).encode("utf-8"))
print("Flat Capsule: native swipe root, grouped catalog IDs, dungeon entry rules unchanged")
PY_NRO_FLAT_CAPSULE



# NRO #20 cinematic refit, applied after the existing horizontal-sword phase. Visuals only.
python3 - <<'PY_NRO_SWORD_CINEMATIC_REFIT'
from pathlib import Path
import hashlib,base64
p=Path("Assets/Scripts/Assembly-CSharp/Game1/LocalTeleportSwordVisual.cs")
a=Path("Assets/Resources/BundledGameData/NroSwordCinematic.png")
raw=p.read_bytes()
s=raw.decode("utf-8-sig").replace("\r\n","\n")
png=base64.b64decode('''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''')
assert hashlib.sha256(png).hexdigest()=="941e9fb9b2e3202f5a0f68f782b3bc340ea204cfab68ef6231360efcceefa074", "Invalid sword atlas"
meta="""fileFormatVersion: 2
guid: 941a921a5f438ef190b9c033f5476982
TextureImporter:
  serializedVersion: 12
  mipmaps:
    enableMipMap: 0
  isReadable: 0
  alphaIsTransparency: 1
  nPOTScale: 0
  maxTextureSize: 512
  textureSettings:
    serializedVersion: 2
    filterMode: 1
    wrapU: 1
    wrapV: 1
  externalObjects: {}
""".encode()
outputs=((a,png),(a.with_suffix(".png.meta"),meta))
if "static void DrawJian(" in s:
    if any(not path.is_file() or path.read_bytes()!=data for path,data in outputs): raise SystemExit("NRO recut output is incomplete")
    print("NRO #20 cinematic refit already applied");raise SystemExit(0)
def once(old,new):
    global s
    if s.count(old)!=1: raise SystemExit("NRO #20 unexpected source anchor: "+old[:90])
    s=s.replace(old,new,1)
def sub(first,last,new):
    global s
    if s.count(first)!=1 or s.count(last)!=1: raise SystemExit("NRO #20 unexpected source range: "+first)
    x=s.index(first); y=s.index(last,x); s=s[:x]+new+s[y:]
sub('        private static readonly int[] Pearl', '        private static Texture2D seaAtlas', '''        private static Texture2D jian;
        private static bool artRead;
''')
once('            if (!seaLoaded) { seaLoaded = true; seaAtlas = LoadPng("TeleportSwordSea"); }','''            if (!seaLoaded) { seaLoaded = true; seaAtlas = LoadPng("TeleportSwordSea"); }
            if (!artRead) { artRead = true; jian = Resources.Load<Texture2D>("BundledGameData/NroSwordCinematic"); }''')
once('Mathf.Clamp(Mathf.RoundToInt(w * .078f), 18, 36) + Mathf.Clamp(bodyHalf - 17, 0, 12)', 'Mathf.Clamp(Mathf.RoundToInt(w * .105f), 25, 46) + Mathf.Clamp(bodyHalf - 15, 0, 10)')
once('Mathf.Clamp(bodyHalf + 26, 34, 84)', 'Mathf.Clamp(bodyHalf + 19, 28, 68)')
once('''                if (impactConfirmed) PaintSlashReflection(g, slashX, surface, cutReach, dir, age - SlashAt);''','''                float afterHit = impactConfirmed ? age - SlashAt : -1f;
                if (afterHit >= .045f && afterHit < .68f)
                {
                    float rippleGlow = Ease(.045f, .15f, afterHit) * (1f - Ease(.18f, .68f, afterHit));
                    Ribbon(g, 3, slashX, surface + 3f, cutReach * 1.78f, 6f, .5f, 1, 0f, rippleGlow * .38f);
                }''')
once('''                PaintPuddle(g, foeX, surface, age);''','''                float lean = BodyLean(age);
                float twitch = afterHit > 0f && afterHit < .29f ?
                    Mathf.Sin(Mathf.PI * afterHit / .29f) * (1f - afterHit / .29f) : 0f;
                int recoil = dir * Mathf.RoundToInt(5f * twitch);
                PaintPuddle(g, foeX + recoil, surface, age);''')
fixed='''                    PaintCaster(g, player, heroX, heroY, dir, pose, atlasPose, crossing ? step : -1);'''
if s.count(fixed)!=2: raise SystemExit("NRO #20 actor layer changed")
s=s.replace(fixed,'''                    PaintLeaningCaster(g, player, heroX, heroY, dir, pose, atlasPose, crossing ? step : -1, lean);''')
once('target.PaintTeleportSwordBody(g, foeX, surface, -dir);','target.PaintTeleportSwordBody(g, foeX + recoil, surface, -dir);')
sub('                    bool custom = HongLien.Worn(player) && lienAtlas != null;', '            if (age >= RestoreStart)', '''                    bool custom = HongLien.Worn(player) && lienAtlas != null;
                    GripPoint(heroX, heroY, dir, custom, atlasPose, crossing, swingProgress, out int handX, out int handY);
                    // Rotating around the feet also rotates the grip. The blade stays locked to the fist.
                    float phi = lean * dir * Mathf.PI / 180f;
                    float dx = handX - heroX, dy = handY - heroY;
                    handX = heroX + Mathf.RoundToInt(dx * Mathf.Cos(phi) - dy * Mathf.Sin(phi));
                    handY = heroY + Mathf.RoundToInt(dx * Mathf.Sin(phi) + dy * Mathf.Cos(phi));
                    float aim = age < SwingAt ? Mathf.Lerp(.72f, -.65f, Ease(Appear + .04f, SwingAt, age)) :
                        Mathf.Lerp(-.65f, 1f, Ease(.035f, .56f, swingProgress));
                    if (crossing) aim = .79f;
                    float lift = crossing ? 13f : age < SwingAt ? -13f : Mathf.Lerp(-8f, 5f, Ease(.17f, .87f, swingProgress));
                    float vanish = Ease(WalkAt - .10f, BladeGone, age);
                    float wake = Ease(SwingAt + .023f, SwingAt + .080f, age) * (1f - Ease(SwingAt + .11f, SwingEnd + .21f, age));
                    if (wake > .005f)
                    {
                        int tip = handX + dir * 45;
                        Ribbon(g, 1, (heroX + tip) * .5f, handY + 3f,
                            Mathf.Max(14f, Mathf.Abs(tip - heroX) + 22f), 21f, .5f, dir, 0f, wake * .91f);
                    }
                    DrawJian(g, handX, handY, dir, aim, lift, vanish);
                }
                if (afterHit >= 0f) PaintLightningCut(g, slashX, cutY, cutReach, dir, afterHit);
            }
''')
sub('        private static void PaintHorizontalSwing(','        private static float Ease(','''        private static float BodyLean(float age) =>
            -5f * Ease(Appear, SwingAt, age) * (1f - Ease(SwingAt, SwingAt + .075f, age))
            + 8f * Ease(SwingAt + .020f, SwingAt + .115f, age) * (1f - Ease(SwingEnd - .02f, WalkAt, age));

        private static void PaintLeaningCaster(mGraphics g, Char p, int x, int y, int dir, int pose, int atlasPose, int step, float lean)
        {
            Matrix4x4 prior = GUI.matrix;
            try
            {
                int z = mGraphics.zoomLevel;
                if (Mathf.Abs(lean) > .08f)
                    GUIUtility.RotateAroundPivot(dir * lean, new Vector2((x + g.getTranslateX()) * z, (y + g.getTranslateY()) * z));
                PaintCaster(g, p, x, y, dir, pose, atlasPose, step);
            }
            finally { GUI.matrix = prior; }
        }

        private static void Ribbon(mGraphics g, int row, float x, float y, float width, float height, float pivot, int dir, float tilt, float alpha)
        {
            if (jian == null || alpha <= .003f) return;
            int z = mGraphics.zoomLevel;
            float px = (x + g.getTranslateX()) * z, py = (y + g.getTranslateY()) * z;
            Matrix4x4 before = GUI.matrix;
            try
            {
                Vector2 grip = new Vector2(px, py);
                if (dir < 0) GUIUtility.ScaleAroundPivot(new Vector2(-1f, 1f), grip);
                if (Mathf.Abs(tilt) > .08f) GUIUtility.RotateAroundPivot(tilt, grip);
                AtlasFrame(jian, row, 1, 4, new Rect(px - width * z * pivot, py - height * z * .5f, width * z, height * z), alpha);
            }
            finally { GUI.matrix = before; }
        }

        private static void DrawJian(mGraphics g, int x, int y, int dir, float aim, float lift, float dissolve)
        {
            float alpha = 1f - dissolve;
            if (alpha < .015f) return;
            int facing = aim < 0f ? -dir : dir;
            float width = 62f * (.29f + .71f * Mathf.Abs(aim)) * (1f - dissolve * .51f);
            if (jian != null)
            {
                Ribbon(g, 0, x, y, width, 11f * (1f - dissolve * .45f), .203125f, facing, lift, alpha);
                return;
            }
            var pen = new Brush(g);
            int reach = Mathf.RoundToInt(width * .77f);
            int endY = y + Mathf.RoundToInt(width * .66f * Mathf.Sin(lift * Mathf.PI / 180f));
            pen.setColor(0x8CBABF, alpha * .81f);
            pen.drawLine(x, y, x + facing * reach, endY, 2.2f);
            pen.setColor(0xFFFFED, alpha);
            pen.drawLine(x,y-1,x+facing*reach,endY,.8f);
        }

''')
sub('        private static int ColorAt(', '        internal static void PaintDamage(','''        private static void PaintLightningCut(mGraphics g, int x, int y, int half, int facing, float age)
        {
            if (age < 0f || age >= .78f) return;
            float reach = half * Mathf.Lerp(.52f, 1f, Ease(0f, .10f, age));
            float fading = 1f - Ease(.105f, .78f, age);
            float burst = (1f - Ease(.105f, .37f, age)) * (.83f + .17f * Mathf.Cos(age * 63f));
            float flicker = Mathf.FloorToInt(age * 31f);
            var brush = new Brush(g);
            // The reference uses a compact blue-white ignition with warmer specks.
            // The surviving light is a thin crack, not a uniform band across the body.
            if (burst > .02f)
                Ribbon(g, 2, x, y, 30f + 9f * burst, 20f + 10f * burst, .5f, 1, 0f, burst * .94f);
            const int steps = 10;
            int px = x - Mathf.RoundToInt(reach) * facing, py = y;
            for (int i = 1; i <= steps; ++i)
            {
                float u = i / (float)steps;
                float taper = Mathf.Sin(Mathf.PI * (i - .5f) / steps);
                int qx = x + facing * Mathf.RoundToInt((u * 2f - 1f) * reach);
                int qy = y + (i == 5 || i == steps ? 0 : Mathf.RoundToInt(Mathf.Sin(i * 4.47f + flicker * 1.2f) * (1f + burst)));
                float alpha = fading * (.17f + .83f * taper);
                brush.setColor(0x397BE5, alpha * (.14f + .31f * burst));
                brush.drawLine(px, py, qx, qy, 1.7f + 2.9f * burst * taper);
                brush.setColor(i % 3 == 0 ? 0x98C8FF : 0xC0F5FF, alpha * .79f);
                brush.drawLine(px, py, qx, qy, .70f + .70f * burst * taper);
                if (i >= 3 && i <= 7 && burst > .03f)
                {
                    brush.setColor(0xF6FFFF, alpha * .83f * burst);
                    brush.drawLine(px, py, qx, qy, .68f + .58f * taper);
                }
                px = qx; py = qy;
            }
            float reachArc = Ease(.008f, .095f, age);
            if (burst < .025f || reachArc <= .015f) return;
            for (int i = 0; i < 6; ++i)
            {
                int side = i % 2 == 0 ? -1 : 1;
                float beat = .82f + .18f * Mathf.Cos(2.2f * i + flicker);
                int from = x + facing * Mathf.RoundToInt(reach * (i - 2.5f) * .215f);
                int twist = ((i * 13) % 8 - 3) * facing;
                int aX = from + Mathf.RoundToInt((3 + twist) * reachArc);
                int aY = y + side * Mathf.RoundToInt((3f + i % 3) * reachArc);
                int bX = aX + Mathf.RoundToInt((twist - 2) * reachArc);
                int bY = aY + side * Mathf.RoundToInt((5 + i % 2 * 4) * reachArc * beat);
                int endX = bX + Mathf.RoundToInt((7 - i * 2 + twist) * reachArc);
                int endY = bY + side * Mathf.RoundToInt((6 + i % 3 * 2) * reachArc);
                brush.setColor(0x577BFF, burst * .41f * beat);
                brush.drawLine(from,y,aX,aY,2.1f); brush.drawLine(aX,aY,bX,bY,1.8f); brush.drawLine(bX,bY,endX,endY,1.35f);
                brush.setColor(0x98EDFF, burst * .84f * beat);
                brush.drawLine(from,y,aX,aY,.93f); brush.drawLine(aX,aY,bX,bY,.75f); brush.drawLine(bX,bY,endX,endY,.55f);
                brush.setColor(0xA3C0F9, burst * .56f);
                brush.drawLine(bX,bY,bX+(4-i)*facing,bY+side*(5+i%3),.58f);
                if (i % 2 == 1)
                {
                    int sx=endX + facing * (5 + i), sy=endY - side * (3 + i % 2);
                    brush.setColor(0xF5C46B, burst * .86f);
                    brush.drawLine(sx,sy,sx + facing * 5,sy - side * 3,1.05f);
                    brush.setColor(0xFFF3B6, burst * .75f);
                    brush.fillRect(sx + facing * 8, sy + side, 1, 1);
                }
            }
        }

''')
for path,data in outputs:
    if path.exists() and path.read_bytes()!=data: raise SystemExit("NRO #20 refuses to overwrite "+str(path))
for path,data in outputs:
    if not path.exists(): path.write_bytes(data)
p.write_bytes((b"\xef\xbb\xbf" if raw.startswith(b"\xef\xbb\xbf") else b"")+
    (s.replace("\n","\r\n") if b"\r\n" in raw else s).encode())
print("NRO #20 native jian sweep and reference-inspired cyan branches prepared")
PY_NRO_SWORD_CINEMATIC_REFIT


# NRO #20 lightning-only revision: wider electrical cut, sharper filament and 12 branch bolts.
# All visual coordinates are consumed by the renderer only. Apply after the cinematic polish.
python3 - <<'PY_NRO_WIDE_LIGHTNING'
from pathlib import Path
p=Path('Assets/Scripts/Assembly-CSharp/Game1/LocalTeleportSwordVisual.cs')
raw=p.read_bytes()
s=raw.decode('utf-8-sig').replace('\r\n','\n')
if 'const int bolts = 12;' in s:
    print('NRO widened lightning already applied'); raise SystemExit(0)
old='''            int cutReach = Mathf.Min(Mathf.Clamp(bodyHalf + 19, 28, 68),
                Mathf.Max(1, Mathf.Min(slashX - left, left + w - slashX) - 6));'''
new='''            // Graphic reach only: roughly half of the viewport at full extension.
            // Keep even the branching tips inside the picture at narrow aspect ratios.
            int cutReach = Mathf.Min(Mathf.Max(28, Mathf.RoundToInt(w * .252f)),
                Mathf.Max(1, Mathf.Min(slashX - left, left + w - slashX) - 14));'''
if s.count(old)!=1: raise SystemExit('NRO wide lightning: expected cinematic geometry anchor')
s=s.replace(old,new,1)
start='        private static void PaintLightningCut('
end='        internal static void PaintDamage('
if s.count(start)!=1 or s.count(end)!=1: raise SystemExit('NRO wide lightning: expected cinematic effect section')
x=s.index(start); y=s.index(end,x)
s=s[:x]+'''        private static void PaintLightningCut(mGraphics g, int x, int y, int half, int facing, float age)
        {
            if (age < 0f || age >= .78f) return;
            float reach = half * Mathf.Lerp(.52f, 1f, Ease(0f, .102f, age));
            float fading = 1f - Ease(.105f, .78f, age);
            float current = (1f - Ease(.115f, .39f, age)) * (.90f + .10f * Mathf.Cos(age * 57f));
            float bloom = 1f - Ease(.060f, .245f, age);
            int flicker = Mathf.FloorToInt(age * 29f);
            var brush = new Brush(g);
            // The reference has a tiny, brilliant blue-white spark at contact. Keep
            // bloom local and brief so the longer filament and individual forks read cleanly.
            if (bloom > .025f)
                Ribbon(g, 2, x, y, 32f + 12f * bloom, 18f + 8f * bloom, .5f, 1, 0f, bloom * .83f);

            const int steps = 16;
            int px = x - Mathf.RoundToInt(reach) * facing, py = y;
            for (int i = 1; i <= steps; ++i)
            {
                float u = i / (float)steps;
                float taper = Mathf.Sin(Mathf.PI * (i - .5f) / steps);
                int qx = x + facing * Mathf.RoundToInt((u * 2f - 1f) * reach);
                float jitter = Mathf.Sin(i * 4.21f + flicker * 1.15f) * (1f + 1.5f * current);
                int qy = i == steps / 2 || i == steps ? y : y + Mathf.RoundToInt(jitter);
                float alpha = fading * (.25f + .75f * taper);
                brush.setColor(0x347DF0, alpha * (.15f + .24f * current));
                brush.drawLine(px, py, qx, qy, 2.2f + 3f * current * taper);
                brush.setColor(i % 4 == 1 ? 0xA1DBFF : 0xE9FFFF, alpha * (.73f + .25f * current));
                brush.drawLine(px, py, qx, qy, .78f + (1.16f + .38f * current) * taper);
                px = qx; py = qy;
            }

            float growth = Ease(.008f, .098f, age);
            if (current < .025f || growth <= .015f) return;
            int left = -g.getTranslateX(), top = -g.getTranslateY();
            int right = left + GameCanvas.w - 2, bottom = top + GameCanvas.h - 2;
            const int bolts = 12;
            for (int i = 0; i < bolts; ++i)
            {
                int side = i % 2 == 0 ? -1 : 1;
                float align = (i - (bolts - 1) * .5f) / ((bolts - 1) * .5f);
                float density = 1f - Mathf.Abs(align);
                float flick = .82f + .18f * Mathf.Cos(i * 2.41f + flicker);
                int root = x + facing * Mathf.RoundToInt(reach * align * .78f);
                int travel = (align < 0f ? -1 : 1) * facing;
                int hinge = ((i * 11 + flicker) % 9 - 4);
                int branchY = Mathf.Clamp(y + side * Mathf.RoundToInt((4f + i % 3 * 1.4f) * growth), top + 2, bottom);
                int branchX = Mathf.Clamp(root + travel * Mathf.RoundToInt((3f + i % 4 * 2f) * growth), left + 2, right);
                int midX = Mathf.Clamp(branchX + travel * Mathf.RoundToInt((7f + hinge * .9f) * growth), left + 2, right);
                int midY = Mathf.Clamp(branchY + side * Mathf.RoundToInt((6f + density * 4f + i % 3 * 1.2f) * growth * flick), top + 2, bottom);
                int tipX = Mathf.Clamp(midX + travel * Mathf.RoundToInt((9f + i % 3 * 2f) * growth), left + 2, right);
                int tipY = Mathf.Clamp(midY + side * Mathf.RoundToInt((4f + density * 6f + i % 2 * 2f) * growth), top + 2, bottom);
                float a = current * (.57f + .43f * density) * flick;
                if (i >= 3 && i <= 8)
                {
                    brush.setColor(0x5588FF, a * .42f);
                    brush.drawLine(root, y, branchX, branchY, 2.65f);
                    brush.drawLine(branchX, branchY, midX, midY, 1.85f);
                }
                brush.setColor(0x9FE8FF, a * .93f);
                brush.drawLine(root, y, branchX, branchY, 1.30f);
                brush.setColor(0xA4F5FF, a * .88f);
                brush.drawLine(branchX, branchY, midX, midY, 1.04f);
                brush.drawLine(midX, midY, tipX, tipY, .74f);

                if (i % 3 != 0)
                {
                    int forkX = Mathf.Clamp(midX - travel * (4 + i % 3 * 2), left + 2, right);
                    int forkY = Mathf.Clamp(midY + side * (8 + i % 4), top + 2, bottom);
                    brush.setColor(0x8AB9FE, a * .64f);
                    brush.drawLine(midX, midY, forkX, forkY, .70f);
                }
                if (i == 2 || i == 7 || i == 10)
                {
                    int sx = Mathf.Clamp(tipX + travel * 4, left + 2, right);
                    int sy = Mathf.Clamp(tipY - side * 5, top + 2, bottom);
                    brush.setColor(0xF5C46B, a * .93f);
                    brush.drawLine(sx, sy, Mathf.Clamp(sx + travel * 6, left + 2, right),
                        Mathf.Clamp(sy - side * 3, top + 2, bottom), 1.10f);
                    brush.setColor(0xFFF3B6, a * .79f);
                    brush.fillRect(Mathf.Clamp(sx + travel * 10, left + 2, right), sy + side, 1, 1);
                }
            }
        }

'''+s[y:]
p.write_bytes((b'\xef\xbb\xbf' if raw.startswith(b'\xef\xbb\xbf') else b'')+(s.replace('\n','\r\n') if b'\r\n' in raw else s).encode())
print('NRO #20 native widened neck-height lightning and 12 separated bolt roots')
PY_NRO_WIDE_LIGHTNING


# NRO #20 color-only delta. Preserve the widened cyan channel; add six gold and six scarlet forks.
# Needs the previous wide-lightning phase. No changes to skills, attacks, movement, save or world logic.
python3 - <<'PY_NRO_LIGHTNING_COLOR_FORKS'
from pathlib import Path
p=Path('Assets/Scripts/Assembly-CSharp/Game1/LocalTeleportSwordVisual.cs')
raw=p.read_bytes()
s=raw.decode('utf-8-sig').replace('\r\n','\n')
if '        private static void PaintChromaticForks(' in s:
    print('NRO chromatic lightning already applied'); raise SystemExit(0)
if s.count('            const int bolts = 12;')!=1: raise SystemExit('NRO chromatic lightning requires the 12-root widened phase')
a=s.index('        private static void PaintLightningCut(')
b=s.index('        internal static void PaintDamage(',a)
old=s[a:b]
anchor='''            }
        }

'''
if not old.endswith(anchor): raise SystemExit('NRO chromatic lightning: unexpected render endpoint')
stub='''            }
            PaintChromaticForks(g, x, y, reach, facing, age, flicker, growth, left, top, right, bottom);
        }

        private static void PaintChromaticForks(mGraphics g, int x, int y, float reach, int facing,
            float age, int flicker, float growth, int left, int top, int right, int bottom)
        {
            // Gold and warm scarlet are separate current paths, not a tint on the blue
            // or fill on the actors. They interleave across opposite sides of the cut.
            float gold = Ease(.023f, .082f, age) * (1f - Ease(.18f, .43f, age));
            float red = Ease(.037f, .102f, age) * (1f - Ease(.20f, .46f, age));
            if (gold <= .018f && red <= .018f) return;
            var brush = new Brush(g);
            const int coloredRoots = 6;
            for (int i = 0; i < coloredRoots; ++i)
            {
                for (int band = 0; band < 2; ++band)
                {
                    bool warm = band == 0;
                    float active = warm ? gold : red;
                    if (active <= .018f) continue;
                    int side = (i + band) % 2 == 0 ? -1 : 1;
                    float u = (i - 2.5f) * .25f + (warm ? -.045f : .082f);
                    float center = 1f - Mathf.Abs(u);
                    int along = (u < 0f ? -1 : 1) * facing;
                    float flash = .85f + .15f * Mathf.Cos(i * 2.8f + flicker * .69f + band * 1.37f);
                    float alpha = active * (.74f + .26f * center) * flash;
                    int root = x + facing * Mathf.RoundToInt(reach * u);
                    int strike = Mathf.RoundToInt((6f + i % 3 + band * 2f) * growth);
                    int ax = Mathf.Clamp(root + along * strike, left + 2, right);
                    int ay = Mathf.Clamp(y + side * Mathf.RoundToInt((7f + center * 3f) * growth), top + 2, bottom);
                    // A reverse elbow, then an outward zigzag. The short secondary fork exits the elbow.
                    int bx = Mathf.Clamp(ax - along * (4 + (i + band) % 3 * 2), left + 2, right);
                    int by = Mathf.Clamp(ay + side * Mathf.RoundToInt((7f + band * 2f + i % 3) * growth * flash), top + 2, bottom);
                    int tipX = Mathf.Clamp(bx + along * Mathf.RoundToInt((10f + i % 4 * 2f + band) * growth), left + 2, right);
                    int tipY = Mathf.Clamp(by + side * Mathf.RoundToInt((7f + (i + 2 * band) % 4 * 2f) * growth), top + 2, bottom);
                    // Strong colored core against a darker glow; no whiteout or solid screen flash.
                    brush.setColor(warm ? 0xDC8A25 : 0xD82D3B, alpha * .48f);
                    brush.drawLine(root, y, ax, ay, 3.2f);
                    brush.drawLine(ax, ay, bx, by, 2.7f);
                    brush.drawLine(bx, by, tipX, tipY, 2.1f);
                    brush.setColor(warm ? 0xFFE082 : 0xFF634E, alpha);
                    brush.drawLine(root, y, ax, ay, 1.68f);
                    brush.setColor(warm ? 0xFFF0A8 : 0xFF8971, alpha * .98f);
                    brush.drawLine(ax, ay, bx, by, 1.48f);
                    brush.setColor(warm ? 0xFFD75B : 0xFF5752, alpha * .97f);
                    brush.drawLine(bx, by, tipX, tipY, 1.20f);
                    int prongX = Mathf.Clamp(bx - along * (7 + i % 3), left + 2, right);
                    int prongY = Mathf.Clamp(by + side * (7 + band * 2), top + 2, bottom);
                    brush.setColor(warm ? 0xFFD274 : 0xFF5967, alpha * .84f);
                    brush.drawLine(bx, by, prongX, prongY, 1.06f);
                }
            }
        }

'''
s=s[:a]+old[:-len(anchor)]+stub+s[b:]
p.write_bytes((b'\xef\xbb\xbf' if raw.startswith(b'\xef\xbb\xbf') else b'')+
    (s.replace('\n','\r\n') if b'\r\n' in raw else s).encode())
print('NRO #20 adds six distinct gold and six scarlet lightning branches over unchanged cyan lightning')
PY_NRO_LIGHTNING_COLOR_FORKS


# NRO #20: let the bright three-color lightning follow a pronounced jagged spine.
# Presentation only; apply after the chromatic lightning phase.
python3 - <<'PY_NRO_LIGHTNING_ZIGZAG'
from pathlib import Path
p=Path('Assets/Scripts/Assembly-CSharp/Game1/LocalTeleportSwordVisual.cs')
raw=p.read_bytes();s=raw.decode('utf-8-sig').replace('\r\n','\n')
if 'private static readonly int[] LightningElbows' in s:
    print('NRO #20 zigzag already applied');raise SystemExit(0)
def rep(a,b):
    global s
    if s.count(a)!=1: raise SystemExit('NRO zigzag rendering anchor changed: '+repr(a[:95]))
    s=s.replace(a,b,1)
rep('''                if (afterHit >= .045f && afterHit < .68f)
                {
                    float rippleGlow = Ease(.045f, .15f, afterHit) * (1f - Ease(.18f, .68f, afterHit));
                    Ribbon(g, 3, slashX, surface + 3f, cutReach * 1.78f, 6f, .5f, 1, 0f, rippleGlow * .38f);
                }''','''                if (afterHit >= .045f && afterHit < .68f)
                    PaintZigzagReflection(g, slashX, surface + 5, cutReach, dir, afterHit);''')
a=s.index('        private static void PaintLightningCut(')
b=s.index('        internal static void PaintDamage(',a)
before=s[a:b]
s=s[:a]+'''        // Every glow, white edge, reflected edge and branch root references this
        // same polyline. The central vertex remains exactly on the contact at neck height.
        private static readonly int[] LightningElbows = { 0, -8, 9, -11, 7, 0, -9, 10, -7, 8, 0 };

        private static float LightningY(float u, float reach, float current, int flicker)
        {
            int count = LightningElbows.Length - 1;
            float pos = Mathf.Clamp01((u + 1f) * .5f) * count;
            int lo = Mathf.Min(count - 1, Mathf.FloorToInt(pos));
            return Mathf.Lerp(ElbowY(lo, reach, current, flicker),
                ElbowY(lo + 1, reach, current, flicker), pos - lo);
        }

        private static float ElbowY(int i, float reach, float current, int flicker)
        {
            int elbow = LightningElbows[i];
            if (elbow == 0) return 0f;
            float scale = Mathf.Lerp(.64f, 1f, Mathf.Clamp01(reach / 92f));
            return (elbow + Mathf.Sin(i * 3.16f + flicker * 1.24f) * current * 1.27f) * scale;
        }

        private static void PaintZigzagReflection(mGraphics g, int x, int waterY, int half, int dir, float age)
        {
            float alpha = Ease(.045f, .15f, age) * (1f - Ease(.18f, .68f, age));
            float reach = half * Mathf.Lerp(.52f, 1f, Ease(0f, .102f, age)) * .92f;
            int z = LightningElbows.Length - 1;
            int previousX = x - dir * Mathf.RoundToInt(reach), previousY = waterY;
            var brush = new Brush(g);
            for (int i = 1; i <= z; ++i)
            {
                float t = i / (float)z;
                int nextX = x + dir * Mathf.RoundToInt((t * 2f - 1f) * reach);
                int nextY = waterY - Mathf.RoundToInt(ElbowY(i, reach, .5f, Mathf.FloorToInt(age * 26f)) * .43f);
                brush.setColor(0x68B0E7, alpha * .18f * Mathf.Sin((i - .5f) * Mathf.PI / z));
                brush.drawLine(previousX, previousY, nextX, nextY, 1.55f);
                previousX = nextX; previousY = nextY;
            }
        }

'''+before+s[b:]
rep('''            const int steps = 16;''','''            int steps = LightningElbows.Length - 1;
            int top = -g.getTranslateY(), bottom = top + GameCanvas.h - 2;''')
rep('''                float jitter = Mathf.Sin(i * 4.21f + flicker * 1.15f) * (1f + 1.5f * current);
                int qy = i == steps / 2 || i == steps ? y : y + Mathf.RoundToInt(jitter);''',
    '''                int qy = Mathf.Clamp(y + Mathf.RoundToInt(ElbowY(i, reach, current, flicker)), top + 2, bottom);''')
rep('''                brush.setColor(0x347DF0, alpha * (.15f + .24f * current));
                brush.drawLine(px, py, qx, qy, 2.2f + 3f * current * taper);
                brush.setColor(i % 4 == 1 ? 0xA1DBFF : 0xE9FFFF, alpha * (.73f + .25f * current));
                brush.drawLine(px, py, qx, qy, .78f + (1.16f + .38f * current) * taper);''','''                brush.setColor(0x347DF0, alpha * (.13f + .23f * current));
                brush.drawLine(px, py, qx, qy, 2.9f + 3.7f * current * taper);
                brush.setColor(i % 4 == 1 ? 0xA1DBFF : 0xE9FFFF, alpha * (.73f + .25f * current));
                brush.drawLine(px, py, qx, qy, 1.06f + (1.58f + .50f * current) * taper);''')
rep('''            int left = -g.getTranslateX(), top = -g.getTranslateY();
            int right = left + GameCanvas.w - 2, bottom = top + GameCanvas.h - 2;
            const int bolts = 12;''','''            int left = -g.getTranslateX(), right = left + GameCanvas.w - 2;
            const int bolts = 12;''')
rep('''                int root = x + facing * Mathf.RoundToInt(reach * align * .78f);
                int travel''','''                float start = align * .78f;
                int root = x + facing * Mathf.RoundToInt(reach * start);
                int rootY = Mathf.Clamp(y + Mathf.RoundToInt(LightningY(start, reach, current, flicker)), top + 2, bottom);
                int travel''')
rep('''int branchY = Mathf.Clamp(y + side * Mathf.RoundToInt((4f''','''int branchY = Mathf.Clamp(rootY + side * Mathf.RoundToInt((4f''')
rep('''brush.drawLine(root, y, branchX, branchY, 2.65f);''','''brush.drawLine(root, rootY, branchX, branchY, 3.58f);''')
rep('''brush.drawLine(branchX, branchY, midX, midY, 1.85f);''','''brush.drawLine(branchX, branchY, midX, midY, 2.50f);''')
rep('''brush.drawLine(root, y, branchX, branchY, 1.30f);''','''brush.drawLine(root, rootY, branchX, branchY, 1.82f);''')
rep('''brush.drawLine(branchX, branchY, midX, midY, 1.04f);''','''brush.drawLine(branchX, branchY, midX, midY, 1.46f);''')
rep('''brush.drawLine(midX, midY, tipX, tipY, .74f);''','''brush.drawLine(midX, midY, tipX, tipY, 1.03f);''')
rep('''brush.drawLine(midX, midY, forkX, forkY, .70f);''','''brush.drawLine(midX, midY, forkX, forkY, .98f);''')
rep('''PaintChromaticForks(g, x, y, reach, facing, age, flicker, growth, left, top, right, bottom);''',
    '''PaintChromaticForks(g, x, y, reach, facing, age, flicker, current, growth, left, top, right, bottom);''')
rep('''float age, int flicker, float growth, int left, int top, int right, int bottom)''',
    '''float age, int flicker, float current, float growth, int left, int top, int right, int bottom)''')
rep('''                    int root = x + facing * Mathf.RoundToInt(reach * u);
                    int strike''','''                    int root = x + facing * Mathf.RoundToInt(reach * u);
                    int rootY = Mathf.Clamp(y + Mathf.RoundToInt(LightningY(u, reach, current, flicker)), top + 2, bottom);
                    int strike''')
rep('''int ay = Mathf.Clamp(y + side * Mathf.RoundToInt((7f''','''int ay = Mathf.Clamp(rootY + side * Mathf.RoundToInt((7f''')
for old,new in (('root, y, ax, ay, 3.2f','root, rootY, ax, ay, 4.26f'),
                ('ax, ay, bx, by, 2.7f','ax, ay, bx, by, 3.59f'),
                ('bx, by, tipX, tipY, 2.1f','bx, by, tipX, tipY, 2.80f'),
                ('root, y, ax, ay, 1.68f','root, rootY, ax, ay, 2.32f'),
                ('ax, ay, bx, by, 1.48f','ax, ay, bx, by, 2.05f'),
                ('bx, by, tipX, tipY, 1.20f','bx, by, tipX, tipY, 1.66f'),
                ('bx, by, prongX, prongY, 1.06f','bx, by, prongX, prongY, 1.48f')):
    rep('brush.drawLine('+old+');','brush.drawLine('+new+');')
p.write_bytes((b'\xef\xbb\xbf' if raw.startswith(b'\xef\xbb\xbf') else b'')+
    (s.replace('\n','\r\n') if b'\r\n' in raw else s).encode())
print('NRO #20 nine real lighting bends; matching jagged reflection and thicker cyan, gold and red forks')
PY_NRO_LIGHTNING_ZIGZAG

# Offline Đại hội: ladder and live arena, version-3 state.
python3 - <<'PY_NRO_LADDER_BASE'
from pathlib import Path
from hashlib import sha256
g=Path('Assets/Scripts/Assembly-CSharp/Game1')
e={
'NroCupRules.cs':'18d3b93d92be5f842d032f454e46ce39a45479979302c10a88941017e2ddf693',
'NroCupBridge.cs':'880f9887e01ee051c0f8c64110617ddbc29ea3e390b3a2c7302ca2099a16864a',
'NroCupUi.cs':'be66f9d1413b7f8a049358a54145d99ceb60461de08d14ff6a4d444a376e6547',
}
for name,wanted in e.items():
 p=g/name
 if not p.is_file() or sha256(p.read_bytes()).hexdigest()!=wanted: raise SystemExit('Ranked ladder only replaces exact 94ab0b1 emitted '+name)


PY_NRO_LADDER_BASE
cat > Assets/Scripts/Assembly-CSharp/Game1/NroCupRules.cs <<'CS_NRO_REPLACE_NroCupRules'
using System;
using System.Collections.Generic;
using M=global::System.Math;

namespace Game1
{
    internal static partial class NroCup
    {
        internal const int SeasonDays=7, Exchanges=9, MaxLosses=3;
        internal const string PlayerId="player";
        internal const int SessionMs=3600000, BoutMs=45000, ExchangeMs=5000;
        private const int MaxRoster=25, ContactMs=3000;
        private const long Hour=TimeSpan.TicksPerHour;
        private const long DayTicks=TimeSpan.TicksPerDay;
        [Serializable] public sealed class Fighter
        {
            // Legacy bracket fields retained for reading prior save records.
            public string id,name; public long power; public int look,body,leg,wins,margin,seed,training;
        }
        [Serializable] public sealed class Match
        {
            public int a=-1,b=-1,winner=-1,scoreA,scoreB,played,seed;
            public bool walkover,draw;
            public int[] attacksA=new int[Exchanges],attacksB=new int[Exchanges],hpA=new int[Exchanges],hpB=new int[Exchanges];
        }
        [Serializable] public sealed class Honor { public int season,points; public string id,name; }
        [Serializable] public sealed class SeasonRow { public string id,name; public int points,wins,bonus,days; }
        [Serializable] public sealed class State
        {
            public int version,firstDay,season,day,rank,lastPayDay=-1,lastPayRank,lastPayAmount;
            public long pending;
            public bool joined,hasPlayed; // v1 import markers, not used to qualify ladder play
            public string lastNotice;
            public Fighter[] entrants;
            public Match[] matches;
            public Honor[] history=new Honor[0];
            public SeasonRow[] ledger=new SeasonRow[0];
            public int[] ladder;
            public int losses,completed,serial,drawMask,snapshotDay=-1;
            public long highTicks,deadline;
            public bool active;
            public string owner;
            public bool running,queuedDefense;
            public int liveMs,boutStartMs,boutKind,sessionNo,sessionDay,boutSerial,previousA=-1,previousB=-1;
            public int queued=-1,queueWait,choice=-1,playerInputs;
        }
        internal static int DayKey(DateTime utc) => (int)((utc.Ticks+7L*Hour)/DayTicks);
        internal static DateTime CutoffUtc(int day) => new DateTime(day*DayTicks+13L*Hour,DateTimeKind.Utc);
        internal static int RewardForRank(int rank) => rank==1?300:rank>=2&&rank<=5?100:rank>=6&&rank<=10?50:0;
        internal static bool ClockAllowed(State s,DateTime utc) => s!=null && DayKey(utc)>=s.day && utc.Ticks>=s.highTicks;
        internal static int IndexMine(State s)=>s?.entrants==null?-1:Array.FindIndex(s.entrants,f=>f!=null&&f.id==PlayerId);
        internal static int[] StandingOrder(State s)=>s?.ladder==null?new int[0]:(int[])s.ladder.Clone();
        static int Mix(int seed,int n,int salt)
        {
            unchecked{
                uint u=(uint)seed+0x9e3779b9u*(uint)(n+1)+(uint)salt*0x85ebca6bu;
                u=(u^(u>>16))*0x21f0aaadu;u=(u^(u>>15))*0x735a2d97u;return (int)((u^(u>>15))&0x7fffffff);
            }
        }
        static int Hash(string id)
        {
            unchecked{uint h=2166136261u;foreach(char c in id)h=(h^c)*16777619u;return (int)(h&0x7fffffff);}
        }
        static SeasonRow Row(State s,string id,string name)
        {
            foreach(var r in s.ledger)if(r.id==id){r.name=name;return r;}
            var entry=new SeasonRow{id=id,name=name};
            Array.Resize(ref s.ledger,s.ledger.Length+1);s.ledger[s.ledger.Length-1]=entry;return entry;
        }
        static List<Fighter> Unique(Fighter[] roster)
        {
            var all=new List<Fighter>();
            if(roster==null)return all;
            var seen=new HashSet<string>(StringComparer.Ordinal);
            foreach(var f in roster)if(f!=null&&!string.IsNullOrEmpty(f.id)&&seen.Add(f.id))all.Add(f);
            all.Sort((a,b)=>{
                if(a.id==PlayerId)return b.id==PlayerId?0:-1;if(b.id==PlayerId)return 1;
                return string.CompareOrdinal(a.id,b.id);
            });
            if(all.Count>MaxRoster)all.RemoveRange(MaxRoster,all.Count-MaxRoster);
            return all;
        }
        internal static bool RosterReady(Fighter[] roster)
        {
            var all=Unique(roster);return all.Count>=11 && all[0].id==PlayerId;
        }
        static void Refresh(State s,Fighter[] roster,bool first)
        {
            var all=Unique(roster);
            if(first){
                s.entrants=new Fighter[all.Count];
                s.ladder=new int[all.Count];
                for(int i=0;i<all.Count;i++){s.entrants[i]=new Fighter{id=all[i].id};s.ladder[i]=i;}
            }
            foreach(var f in s.entrants){
                var raw=all.Find(a=>a.id==f.id);
                if(raw==null)continue; // keep identities/positions even if a later catalog omits one
                var r=Row(s,raw.id,raw.name);
                f.name=string.IsNullOrWhiteSpace(raw.name)?raw.id:raw.name;
                f.training=f.id==PlayerId?0:r.bonus;f.power=(long)M.Min((100m+f.training)*M.Max(1L,raw.power)/100m,long.MaxValue);
                f.look=raw.look;f.body=raw.body;f.leg=raw.leg;f.seed=Hash(f.id);
            }
        }
        static void Rank(State s){s.rank=Array.IndexOf(s.ladder,IndexMine(s))+1;}
        static void Promote(State s,int winner,int loser)
        {
            int a=Array.IndexOf(s.ladder,winner),b=Array.IndexOf(s.ladder,loser);
            if(a>b&&b>=0){s.ladder[a]=loser;s.ladder[b]=winner;}
        }
        internal static State Create(DateTime utc,Fighter[] roster) => CreateCore(utc,roster);
        static State CreateCore(DateTime utc,Fighter[] roster)
        {
            if(!RosterReady(roster))return null;
            int day=DayKey(utc);
            var s=new State{version=3,firstDay=day,day=day,season=1,highTicks=utc.Ticks};
            Refresh(s,roster,true);
            Array.Sort(s.ladder,(x,y)=>{
                if(x==0)return y==0?0:1;if(y==0)return -1;
                int c=s.entrants[y].power.CompareTo(s.entrants[x].power);
                return c!=0?c:string.CompareOrdinal(s.entrants[x].id,s.entrants[y].id);
            });
            ResetRing(s);
            Rank(s);
            // An already-past cutoff for a new profile is not an opportunity to invent a reward.
            if(utc>=CutoffUtc(day))s.snapshotDay=day;
            return s;
        }
        static void ResetRing(State s)
        {
            s.matches=new[]{new Match(),new Match()};
            s.running=false;s.boutKind=0;s.liveMs=s.boutStartMs=s.boutSerial=0;
            s.previousA=s.previousB=s.queued=s.choice=-1;
            s.queueWait=s.playerInputs=0;s.queuedDefense=false;
        }
        internal static bool CanChallenge(int challengerRank,int targetRank)
            =>challengerRank>targetRank&&targetRank>0&&challengerRank-targetRank<=(challengerRank<=15?2:3);
        static int Place(State s,int entrant)=>Array.IndexOf(s.ladder,entrant)+1;
        static bool Eligible(State s,int rival,bool defense)
        {
            if(rival<0||rival>=s.entrants.Length||(s.drawMask&(1<<rival))!=0)return false;
            int other=Place(s,rival);
            return defense?s.rank==1&&CanChallenge(other,1):CanChallenge(s.rank,other);
        }
        internal static int[] Available(State s,bool defense=false)
        {
            if(s==null||!s.running||s.active||s.queued>=0||s.losses>=MaxLosses)return new int[0];
            var found=new List<int>(3);
            for(int i=0;i<s.ladder.Length;i++)if(Eligible(s,s.ladder[i],defense))found.Add(s.ladder[i]);
            if(!defense)found.Reverse();
            return found.ToArray();
        }
        internal static bool StartLive(State s,DateTime utc)
        {
            if(!ClockAllowed(s,utc)||s.running||s.active)return false;
            ResetRing(s);s.running=true;s.highTicks=utc.Ticks;
            if(s.sessionNo<int.MaxValue)s.sessionNo++;s.sessionDay=s.day;
            s.lastNotice="Đã mở đài trực tiếp · 60 phút.";
            StartAi(s);
            return s.running;
        }
        static void StartAi(State s)
        {
            int count=s.ladder.Length, mine=IndexMine(s), fallbackA=-1,fallbackB=-1;
            // A cyclic rank-space scan guarantees every stable rank eventually gets a turn.
            int first=(int)(((long)s.day+s.sessionNo*5L+s.boutSerial*7L)%count);
            for(int n=0;n<count;n++){
                int pos=(first+n)%count, a=s.ladder[pos];if(a==mine||pos==0)continue;
                int reach=M.Min(pos,pos+1<=15?2:3), bias=Mix(s.day+s.sessionNo,s.boutSerial,a)%reach;
                for(int k=0;k<reach;k++){
                    int b=s.ladder[pos-1-((bias+k)%reach)];if(b==mine)continue;
                    if(fallbackA<0){fallbackA=a;fallbackB=b;}
                    if((a==s.previousA&&b==s.previousB)||(a==s.previousB&&b==s.previousA))continue;
                    SetAi(s,a,b);return;
                }
            }
            if(fallbackA>=0)SetAi(s,fallbackA,fallbackB);
            else {s.running=false;s.boutKind=0;s.queued=-1;s.queueWait=0;s.queuedDefense=false;}
        }
        static void SetAi(State s,int a,int b)
        {
            s.boutKind=1;s.boutStartMs=s.liveMs;s.previousA=a;s.previousB=b;
            s.matches[1]=new Match{a=a,b=b,seed=Mix(s.day^s.sessionNo,s.boutSerial,Hash(s.entrants[a].id)^Hash(s.entrants[b].id))};
            if(s.queued>=0)s.queueWait=1;
        }
        internal static bool Queue(State s,int rival,bool defense,DateTime utc)
        {
            if(!ClockAllowed(s,utc)||Array.IndexOf(Available(s,defense),rival)<0)return false;
            s.queued=rival;s.queueWait=1;s.queuedDefense=defense;
            s.highTicks=utc.Ticks;
            s.lastNotice="Đã ghi danh. Chờ cặp trên đấu xong.";
            return true;
        }
        internal static bool Withdraw(State s,DateTime utc)
        {
            if(!ClockAllowed(s,utc)||s.queued<0)return false;
            s.queued=-1;s.queueWait=0;s.queuedDefense=false;s.highTicks=utc.Ticks;
            s.lastNotice="Đã rời hàng chờ. Không mất lượt.";
            return true;
        }
        static void BeginPlayer(State s,int rival,string session)
        {
            if(s.serial<int.MaxValue)s.serial++;
            s.matches[0]=new Match{a=IndexMine(s),b=rival,seed=Mix(s.day,s.serial,Hash(s.entrants[rival].id))};
            s.boutKind=2;s.boutStartMs=s.liveMs;
            s.active=true;s.owner=session;s.choice=-1;s.playerInputs=0;
            s.lastNotice="Đến lượt của bạn: "+s.entrants[rival].name+".";
        }
        static bool Ended(Match m)=>m.winner>=0||m.draw||m.walkover;
        static int Outcome(int a,int b)=>a==b?0:((a+1)%3==b?1:-1);
        static int Ai(State s,Match m,bool left)
        {
            var f=s.entrants[left?m.a:m.b];int sample=Mix(m.seed,m.played,left?3:7)%100;
            int style=Hash(f.id)%3;
            if(m.played>0&&sample<23+M.Min(24,f.training/3)){
                int previous=left?m.attacksB[m.played-1]:m.attacksA[m.played-1];
                return (previous+2)%3;
            }
            return sample<51?style:Mix(m.seed,m.played,left?11:13)%3;
        }
        static int Hit(int move,int outcome,int edge,int noise)
            =>M.Max(1,(move==2?8:move==1?15:12)+(outcome>0?10:outcome<0?-8:0)+edge+noise);
        static void Step(State s,Match m,int a,int b,bool legacy=false,bool live=false)
        {
            int i=m.played;int result=Outcome(a,b);
            double ratio=M.Log10((double)s.entrants[m.a].power)-M.Log10((double)s.entrants[m.b].power);
            int edge=(int)M.Round(M.Max(-6.0,M.Min(6.0,2.0*ratio)))+
                M.Min(6,s.entrants[m.a].training/10)-M.Min(6,s.entrants[m.b].training/10);
            int da=Hit(a,result,edge,Mix(m.seed,i,19)%5-2),db=Hit(b,-result,-edge,Mix(m.seed,i,23)%5-2);
            if(result>0&&a==2)db=0;if(result<0&&b==2)da=0;
            m.attacksA[i]=a;m.attacksB[i]=b;
            m.scoreA=live?m.scoreA+da:M.Min(100,m.scoreA+da);m.scoreB=live?m.scoreB+db:M.Min(100,m.scoreB+db);
            m.hpA[i]=live?M.Max(i<Exchanges-1?1:0,100-m.scoreB*100/150):100-m.scoreB;
            m.hpB[i]=live?M.Max(i<Exchanges-1?1:0,100-m.scoreA*100/150):100-m.scoreA;
            m.played++;
            if((!live&&(m.scoreA>=100||m.scoreB>=100))||m.played>=Exchanges){
                if(m.scoreA!=m.scoreB)m.winner=m.scoreA>m.scoreB?m.a:m.b;
                else if(!legacy)m.draw=true;
                else m.winner=da!=db?(da>db?m.a:m.b):(s.entrants[m.a].seed<s.entrants[m.b].seed?m.a:m.b);
            }
        }
        internal static bool PlayRound(State s,int choice,DateTime utc,string session)
        {
            if(!ClockAllowed(s,utc)||!s.active||s.boutKind!=2||s.owner!=session||choice<0||choice>2||
               s.choice>=0||(s.liveMs-s.boutStartMs)%ExchangeMs>=ContactMs)return false;
            var m=s.matches[0];if(Ended(m)||m.played!=(s.liveMs-s.boutStartMs)/ExchangeMs)return false;
            s.choice=choice;s.playerInputs++;s.highTicks=utc.Ticks;s.lastNotice="";
            return true;
        }
        static void ResolvePlayer(State s,DateTime utc)
        {
            if(!s.active)return; // abandoned earlier; leave old result on the board until the bell
            if(s.playerInputs==0){Forfeit(s,utc,"Hết 45 giây không ra đòn");return;}
            var m=s.matches[0];int oldRank=s.rank;
            s.completed=M.Min(1000000,s.completed+1);s.active=false;s.owner=null;s.deadline=0;
            if(m.draw){
                s.drawMask|=1<<m.b;
                s.lastNotice="Hòa: không đổi hạng hoặc lượt thua. Đổi đối thủ hôm nay.";
            }else if(m.winner==m.a){
                Promote(s,m.a,m.b);Rank(s);
                s.entrants[m.a].wins=M.Min(1000000,s.entrants[m.a].wins+1);
                s.lastNotice=s.rank<oldRank?"Thắng, lên #"+s.rank+".":"Thắng, giữ #"+s.rank+".";
            }else{
                Lose(s,m);s.lastNotice="Thua · "+s.losses+"/"+MaxLosses+" hôm nay · hạng #"+s.rank+".";
            }
        }
        static void ResolveAi(State s)
        {
            var m=s.matches[1];if(m.winner<0)return;
            int loser=m.winner==m.a?m.b:m.a;
            s.entrants[m.winner].wins=M.Min(1000000,s.entrants[m.winner].wins+1);
            Promote(s,m.winner,loser);Rank(s);
        }
        static void AdvanceRing(State s,int elapsed,DateTime end,string owner,bool present)
        {
            while(s.running&&elapsed>0){
                int old=s.liveMs-s.boutStartMs;
                int advance=M.Min(elapsed,BoutMs-old);
                if(advance<=0)break;
                int next=old+advance;
                var m=s.matches[s.boutKind==2?0:1];
                if(s.boutKind==1||s.active){
                    while(!Ended(m)&&m.played<Exchanges&&next>=m.played*ExchangeMs+ContactMs){
                        int a=s.boutKind==1?Ai(s,m,true):
                            (s.choice>=0&&m.played==old/ExchangeMs?s.choice:2);
                        Step(s,m,a,Ai(s,m,false),false,true);
                    }
                }
                if(old/ExchangeMs!=next/ExchangeMs)s.choice=-1;
                s.liveMs+=advance;elapsed-=advance;
                if(next<BoutMs)break;
                if(s.boutKind==1)ResolveAi(s);
                else if(s.boutKind==2)ResolvePlayer(s,end.AddMilliseconds(-elapsed));
                s.boutSerial++;
                if(s.liveMs>=SessionMs){
                    if(s.queued>=0)s.lastNotice="Hết phiên, đã xóa ghi danh. Không mất lượt.";
                    s.running=false;s.boutKind=0;s.queued=-1;s.queuedDefense=false;s.queueWait=0;break;
                }
                if(s.queued>=0){
                    if(s.queueWait>0)s.queueWait--;
                    if(!Eligible(s,s.queued,s.queuedDefense)||s.losses>=MaxLosses){
                        s.queued=-1;s.queueWait=0;s.queuedDefense=false;
                        s.lastNotice="Đối thủ đã đổi hạng, ghi danh đã hủy. Không mất lượt.";
                    }else if(s.queueWait==0&&present&&!string.IsNullOrEmpty(owner)){
                        int rival=s.queued;s.queued=-1;s.queuedDefense=false;
                        BeginPlayer(s,rival,owner);continue;
                    }
                }
                StartAi(s);
            }
        }
        static readonly string[] Opening={"Ra đài đi, đừng trốn!","Cho xin cái hạng nào!","Giữ hạng nổi không?"},
            Retort={"Khịa xong nhớ né nha!","Đợi đấy, tới lượt tao!","Đòn đó gãi ngứa à?"},
            Narrow={"Sát nút rồi!","Có qua có lại hả!","Khó ăn phết!"},
            Hurt={"Ối đau! Má ơi!","Ui, hạng tui tiêu rồi!","Khốn, hụt mất đòn!"},
            Happy={"Tới công chuyện rồi!","Hết gáy nhé!","Ha! Đòn đó thấm chưa?"};
        internal static string LiveBanter(State s,out int speaker)
        {
            speaker=-1;if(s==null||!s.running||s.boutKind!=1)return "";
            var m=s.matches[1];int ms=s.liveMs-s.boutStartMs;
            int ix=Mix(m.seed,ms/10000,71)%3;
            if(ms>=300&&ms<3300){
                speaker=m.a;return Opening[ix];
            }
            if(ms>=10600&&ms<13300&&m.played>=2){
                speaker=m.b;return Retort[ix];
            }
            if(ms>=23600&&ms<26300&&m.played>=4){
                bool trailing=m.scoreA>m.scoreB; speaker=trailing?m.b:m.a;
                if(M.Abs(m.scoreA-m.scoreB)<7)return Narrow[ix];
                return Hurt[ix];
            }
            if(ms>=43200&&m.played==Exchanges){
                speaker=m.draw?m.b:m.winner;
                return m.draw?"Hòa á? Cay thật chứ!":Happy[ix];
            }
            return "";
        }
        static void Lose(State s,Match m)
        {
            s.losses=M.Min(MaxLosses,s.losses+1);
            Promote(s,m.b,m.a);Rank(s);
        }
        internal static bool Forfeit(State s,DateTime utc,string reason)
        {
            if(s==null||!s.active)return false;
            var m=s.matches[0];
            m.walkover=true;m.winner=m.b; s.active=false;s.owner=null;s.deadline=0;
            Lose(s,m);
            s.highTicks=M.Max(s.highTicks,utc.Ticks);
            s.lastNotice=reason+" · tính 1 lượt thua ("+s.losses+"/"+MaxLosses+").";
            return true;
        }
        static void Snapshot(State s)
        {
            if(s.snapshotDay>=s.day)return;
            // The completed flag is only based on a resolved match with real player inputs,
            // never spectating, selecting an opponent, idle timeout or abandonment.
            int rank=s.completed>0?s.rank:0;
            int reward=RewardForRank(rank);
            s.snapshotDay=s.day;s.lastPayDay=s.day;s.lastPayRank=rank;s.lastPayAmount=reward;
            s.pending=s.pending>long.MaxValue-reward?long.MaxValue:s.pending+reward;
            for(int i=0;i<s.ladder.Length;i++){
                var f=s.entrants[s.ladder[i]];if(f.id==PlayerId&&rank==0)continue;
                var r=Row(s,f.id,f.name);r.days++;r.wins+=M.Min(6,f.wins);r.points+=s.ladder.Length-i+(i==0?4:0);
            }
        }
        static void EndSeason(State s,int next)
        {
            SeasonRow champion=null;
            foreach(var r in s.ledger)
                if(r.days>0&&(champion==null||r.points>champion.points||
                   (r.points==champion.points&&(r.wins>champion.wins||
                    (r.wins==champion.wins&&string.CompareOrdinal(r.id,champion.id)<0)))))champion=r;
            if(champion!=null){
                var h=new Honor{season=s.season,id=champion.id,name=champion.name,points=champion.points};
                Array.Resize(ref s.history,s.history.Length+1);s.history[s.history.Length-1]=h;
            }
            foreach(var r in s.ledger){
                if(r.id!=PlayerId&&r.days>0)r.bonus=M.Min(150,r.bonus+2+M.Min(15,r.points/r.days*3/4));
                r.wins=r.days=r.points=0;
            }
            s.season=next;
        }
        internal static bool Due(State s,DateTime utc,string session)
        {
            if(!ClockAllowed(s,utc))return false;
            return DayKey(utc)>s.day||(s.snapshotDay<s.day&&utc>=CutoffUtc(s.day))||(s.active&&s.owner!=session);
        }
        internal static bool Sync(State s,DateTime utc,string session,Fighter[] roster)
        {
            if(!Due(s,utc,session))return false;
            int currentDay=DayKey(utc);bool rolling=currentDay>s.day;
            DateTime cutoff=CutoffUtc(s.day);
            bool snapshot=(rolling||utc>=cutoff)&&s.snapshotDay<s.day;
            // Offline absence has no fabricated rounds. A lost process forfeits an already
            // started player match, but never alters the rank as-of a past 20:00.
            if(s.active&&(rolling||s.owner!=session)&&utc<cutoff)
                Forfeit(s,utc,rolling?"Qua ngày mới":"Đã thoát giữa trận");
            if(snapshot)Snapshot(s);
            if(s.active&&(rolling||s.owner!=session))Forfeit(s,utc,rolling?"Qua ngày mới":"Đã thoát giữa trận");
            if(rolling){
                int season=M.Max(s.season,(currentDay-s.firstDay)/SeasonDays+1);
                if(season>s.season)EndSeason(s,season);
                s.day=currentDay;s.completed=0;s.losses=0;s.drawMask=0;s.serial=0;
                foreach(var f in s.entrants)f.wins=0;
                if(RosterReady(roster))Refresh(s,roster,false);
                ResetRing(s);Rank(s);
                if(utc>=CutoffUtc(currentDay))s.snapshotDay=currentDay;
            }
            s.highTicks=utc.Ticks;return true;
        }
        internal static bool TickLive(State s,DateTime utc,string owner,Fighter[] roster,int elapsed,bool present)
        {
            if(!ClockAllowed(s,utc))return false;
            // Real foreground slices only. Never give a resumed process a queued hour of results.
            if(elapsed<0||elapsed>2500||utc.Ticks-s.highTicks>2500L*TimeSpan.TicksPerMillisecond)elapsed=0;
            if(DayKey(utc)!=s.day||(s.active&&s.owner!=owner))elapsed=0;
            elapsed=(int)M.Min(elapsed,M.Max(0,(utc.Ticks-s.highTicks)/TimeSpan.TicksPerMillisecond));
            long cutoff=CutoffUtc(s.day).Ticks;
            if(elapsed>0&&s.running&&s.snapshotDay<s.day&&utc.Ticks>=cutoff){
                // Rank changes exactly at 20:00 are after the closing snapshot.
                long start=utc.Ticks-elapsed*TimeSpan.TicksPerMillisecond;
                int before=(int)M.Min(elapsed,M.Max(0,(cutoff-start-1)/TimeSpan.TicksPerMillisecond));
                if(before>0){AdvanceRing(s,before,new DateTime(cutoff-1,DateTimeKind.Utc),owner,present);elapsed-=before;}
            }
            bool changed=Sync(s,utc,owner,roster);
            if(elapsed>0&&s.running){AdvanceRing(s,elapsed,utc,owner,present);s.highTicks=utc.Ticks;return true;}
            if(s.running&&utc.Ticks>s.highTicks){s.highTicks=utc.Ticks;return true;}
            return changed;
        }
        internal static State UpgradeRanked(State s,DateTime utc,string owner,Fighter[] roster)
        {
            if(s==null||s.version!=2||s.entrants==null||s.matches==null||s.matches.Length<1)return null;
            if(s.active){
                if(!ClockAllowed(s,utc)||s.matches[0]==null||s.matches[0].b<0||s.matches[0].b>=s.entrants.Length)return null;
                var cutoff=CutoffUtc(s.day);
                if(utc>=cutoff&&s.snapshotDay<s.day&&M.Min(utc.Ticks,s.deadline)>cutoff.Ticks)Snapshot(s);
                Forfeit(s,utc,"Phiên cũ đã đóng");
            }
            s.active=false;s.owner=null;s.deadline=0;ResetRing(s);s.version=3;
            Sync(s,utc,owner,roster);
            return s;
        }
        // A sealed v1 bracket can be present in older wallets at upgrade. Resolve
        // only its remaining old receipt once; there is no v1 route or active UI.
        static int LegacyAi(State s,Match m,bool left)
        {
            var f=s.entrants[left?m.a:m.b];int pattern=Mix(m.seed,m.played,left?3:7)%100;
            uint h=2166136261u^47u;
            unchecked{foreach(char c in f.id)h=(h^c)*16777619u;h^=h>>16;h*=2246822519u;h^=h>>13;h*=3266489917u;h^=h>>16;}
            int style=(int)((h&0x7fffffff)%3);
            if(m.played>0&&pattern<28+M.Min(22,f.training/3))
                return ((left?m.attacksB[m.played-1]:m.attacksA[m.played-1])+2)%3;
            return pattern<59?style:Mix(m.seed,m.played,left?11:13)%3;
        }
        static int LegacyReceipt(State source)
        {
            if(!source.hasPlayed||source.entrants==null||source.entrants.Length!=16||source.matches==null||source.matches.Length!=15)return 0;
            const int count=16;
            var copy=new State {entrants=new Fighter[count],matches=new Match[15]};
            for(int i=0;i<count;i++){
                var f=source.entrants[i];
                if(f==null||string.IsNullOrEmpty(f.id)||f.power<1)return 0;
                copy.entrants[i]=new Fighter{id=f.id,power=f.power,seed=f.seed,training=f.training,wins=f.wins,margin=f.margin};
            }
            for(int i=0;i<15;i++){
                var m=source.matches[i];
                if(m==null||m.a< -1||m.a>=count||m.b< -1||m.b>=count||m.winner< -1||m.winner>=count||
                    m.played<0||m.played>Exchanges||m.attacksA==null||m.attacksA.Length!=Exchanges||m.attacksB==null||m.attacksB.Length!=Exchanges)return 0;
                copy.matches[i]=new Match{a=m.a,b=m.b,winner=m.winner,seed=m.seed,played=m.played,
                    scoreA=m.scoreA,scoreB=m.scoreB,attacksA=(int[])m.attacksA.Clone(),attacksB=(int[])m.attacksB.Clone()};
            }
            int me=IndexMine(copy);if(me<0)return 0;
            for(int i=0;i<copy.matches.Length;i++){
                var m=copy.matches[i];if(m.winner>=0)continue;
                if(m.a<0||m.b<0)return 0;
                if(m.a==me||m.b==me){
                    m.winner=m.a==me?m.b:m.a;if(m.a==me)m.scoreB=100;else m.scoreA=100;
                }else{
                    while(m.played<Exchanges&&m.winner<0)Step(copy,m,LegacyAi(copy,m,true),LegacyAi(copy,m,false),true);
                    if(m.winner<0)return 0;
                }
                copy.entrants[m.winner].wins++;
                int spread=m.scoreA-m.scoreB;copy.entrants[m.a].margin+=spread;copy.entrants[m.b].margin-=spread;
                if(i<14){
                    int parent=i<8?8+i/2:i<12?12+(i-8)/2:14;
                    if((i&1)==0)copy.matches[parent].a=m.winner;else copy.matches[parent].b=m.winner;
                }
            }
            var player=copy.entrants[me];int rank=1;
            foreach(var f in copy.entrants)
                if(f.wins>player.wins||(f.wins==player.wins&&(f.margin>player.margin||
                    (f.margin==player.margin&&f.seed<player.seed))))rank++;
            return rank;
        }
        internal static State Migrate(State older,DateTime utc,Fighter[] roster)
        {
            if(older==null||older.version!=1||older.day<=0||older.day>3652057||older.lastPayDay>older.day)return null;
            var s=CreateCore(utc,roster);if(s==null)return null;
            s.pending=M.Max(0L,older.pending);s.highTicks=utc.Ticks;
            s.firstDay=older.firstDay>0?M.Min(s.day,older.firstDay):s.day;
            s.season=M.Max(1,older.season);
            s.history=Array.FindAll(older.history??new Honor[0],h=>h!=null);
            if(older.ledger!=null)foreach(var r in older.ledger)
                if(r!=null&&!string.IsNullOrEmpty(r.id)){
                    var fresh=Row(s,r.id,r.name);fresh.points=M.Max(0,r.points);fresh.wins=M.Max(0,r.wins);
                    fresh.days=M.Max(0,r.days);fresh.bonus=M.Max(0,M.Min(150,r.bonus));
                }
            s.lastPayDay=older.lastPayDay<0?-1:older.lastPayDay+1;
            s.lastPayRank=older.lastPayRank;s.lastPayAmount=older.lastPayAmount;
            int previouslyPaid=s.lastPayDay, legacyRank=LegacyReceipt(older);
            int carryRank=legacyRank>0?legacyRank:older.lastPayRank;
            if(carryRank>0){
                int start=M.Min(carryRank-1,s.ladder.Length-1);
                int me=IndexMine(s),at=Array.IndexOf(s.ladder,me);
                for(int i=at;i>start;i--)s.ladder[i]=s.ladder[i-1];
                s.ladder[start]=me;
            }
            if(older.day>s.day){
                s.day=older.day;s.highTicks=M.Max(s.highTicks,s.day*DayTicks-7L*Hour);
                s.snapshotDay=M.Max(s.snapshotDay,previouslyPaid);
            }
            int legacyDue=older.day+1;
            if(legacyRank>0&&legacyDue>previouslyPaid){
                if(utc>=CutoffUtc(legacyDue)){
                    int reward=RewardForRank(legacyRank);
                    s.pending=s.pending>long.MaxValue-reward?long.MaxValue:s.pending+reward;
                    s.lastPayDay=legacyDue;s.lastPayRank=legacyRank;s.lastPayAmount=reward;s.snapshotDay=M.Max(s.snapshotDay,legacyDue);
                }else if(legacyDue==s.day){
                    // Honour an earned legacy bracket result that has not reached its cutoff yet.
                    s.completed=1;
                }
            }
            s.snapshotDay=M.Max(s.snapshotDay,s.lastPayDay);
            int nextSeason=(s.day-s.firstDay)/SeasonDays+1;
            if(nextSeason>s.season)EndSeason(s,nextSeason);
            Refresh(s,roster,false);
            Rank(s);
            s.lastNotice="Đã chuyển sang leo hạng. Giữ lịch sử mùa và ngọc chờ nhận.";
            return s;
        }
    }
}
CS_NRO_REPLACE_NroCupRules
cat > Assets/Scripts/Assembly-CSharp/Game1/NroCupBridge.cs <<'CS_NRO_REPLACE_NroCupBridge'
using System;
using UnityEngine;
using M=global::System.Math;

namespace Game1
{
    internal static partial class NroCup
    {
        static readonly string ProcessSession=Guid.NewGuid().ToString("N");
        static OfflineEconomy walletOwner;
        static State basis,view;
        static bool mustSave;
        static double nextSample=-1,lastMono=-1,retryAt;
        static long lastWall;
        internal static State Current
        {
            get {
                var w=LocalTraining.AchievementWallet;
                var raw=w?.Tournament;
                return raw==null||raw.version!=3?null:w==walletOwner&&object.ReferenceEquals(raw,basis)?view??raw:raw;
            }
        }
        internal static int Mine()=>IndexMine(Current);
        internal static int[] Standings()=>StandingOrder(Current);
        internal static int[] Rivals()=>ClockAllowed(Current,DateTime.UtcNow)?Available(Current):new int[0];
        internal static int[] Defenders()=>ClockAllowed(Current,DateTime.UtcNow)?Available(Current,true):new int[0];
        static Fighter[] Roster()
        {
            var all=OfflineLivingWorld.GetRanking(); var roster=new Fighter[all.Length];
            for(int i=0;i<all.Length;i++){
                var x=all[i];var ch=x.IsPlayer?Char.myCharz():null;
                roster[i]=new Fighter{id=x.Id,name=x.Name,power=x.Power,look=ch==null?x.Look:ch.head,
                    body=ch==null?x.BodyPart:ch.body,leg=ch==null?x.LegPart:ch.leg};
            }
            return roster;
        }
        static State Copy(State s)=>JsonUtility.FromJson<State>(JsonUtility.ToJson(s));
        static bool IsUsable(State s)
        {
            if(s==null||(s.version!=2&&s.version!=3)||s.firstDay<=0||s.day<s.firstDay||s.day>3652058||s.snapshotDay>s.day||
                s.season<1||s.pending<0||s.highTicks<0||s.highTicks>DateTime.MaxValue.Ticks||
                s.losses<0||s.losses>MaxLosses||s.completed<0||s.rank<1||
                s.ledger==null||s.history==null||s.entrants==null||s.entrants.Length<11||s.entrants.Length>MaxRoster||
                s.ladder==null||s.ladder.Length!=s.entrants.Length||s.matches==null||s.matches.Length!=(s.version==2?7:2)) return false;
            var ids=new System.Collections.Generic.HashSet<string>(StringComparer.Ordinal);
            int posMask=0;
            foreach(var f in s.entrants)if(f==null||string.IsNullOrEmpty(f.id)||f.power<1||!ids.Add(f.id))return false;
            foreach(int i in s.ladder){
                if(i<0||i>=s.entrants.Length||(posMask&(1<<i))!=0)return false;
                posMask|=1<<i;
            }
            if(s.rank>s.ladder.Length||s.entrants[s.ladder[s.rank-1]].id!=PlayerId)return false;
            foreach(var r in s.ledger)if(r==null||string.IsNullOrEmpty(r.id))return false;
            foreach(var m in s.matches){
                if(m==null||m.played<0||m.played>Exchanges||m.a< -1||m.b< -1||m.a>=s.entrants.Length||m.b>=s.entrants.Length||
                   m.winner< -1||m.winner>=s.entrants.Length||m.attacksA==null||m.attacksB==null||m.hpA==null||m.hpB==null||
                   m.attacksA.Length!=Exchanges||m.attacksB.Length!=Exchanges||m.hpA.Length!=Exchanges||m.hpB.Length!=Exchanges)return false;
                if(m.played>0&&(m.a<0||m.b<0||m.a==m.b))return false;
                if(m.winner>=0&&m.winner!=m.a&&m.winner!=m.b)return false;
            }
            if(s.version==2)return !s.active||(s.matches[0].a==IndexMine(s)&&s.matches[0].b>=0&&!Ended(s.matches[0])&&
                s.matches[0].played<Exchanges&&!string.IsNullOrEmpty(s.owner)&&s.deadline>s.highTicks);
            return s.boutKind>=0&&s.boutKind<=2&&s.liveMs>=0&&s.liveMs<=SessionMs&&s.boutStartMs>=0&&
                s.boutStartMs<=s.liveMs&&s.liveMs-s.boutStartMs<=BoutMs&&s.running==(s.boutKind!=0)&&
                (!s.running||s.liveMs<SessionMs)&&s.queued>=-1&&s.queued<s.entrants.Length&&s.queued!=IndexMine(s)&&
                (s.queued<0||s.boutKind==1)&&s.queueWait>=0&&s.queueWait<=1&&s.choice>=-1&&s.choice<=2&&
                s.playerInputs>=0&&s.playerInputs<=Exchanges&&s.sessionNo>=0&&s.sessionDay>=0&&s.sessionDay<=s.day&&
                (!s.active||(s.boutKind==2&&s.matches[0].a==IndexMine(s)&&s.matches[0].b>=0&&!string.IsNullOrEmpty(s.owner)))&&
                (s.boutKind!=1||(s.matches[1].a>=0&&s.matches[1].b>=0&&s.matches[1].a!=s.matches[1].b));
        }
        static void Observe(OfflineEconomy w)
        {
            if(w==walletOwner&&object.ReferenceEquals(w?.Tournament,basis))return;
            walletOwner=w;basis=w?.Tournament;view=null;mustSave=false;lastMono=-1;lastWall=0;nextSample=-1;
        }
        static bool Commit(OfflineEconomy w,State s,int award,out string msg)
        {
            msg="Chưa lưu được Đại hội.";
            if(!IsUsable(s)||!w.CommitTournament(s,award,out msg))return false;
            walletOwner=w;basis=s;view=null;mustSave=false;return true;
        }
        static bool Present()=>NroCupUi.IsOpen&&LocalTraining.IsPlaying&&(TileMap.mapID==52||TileMap.mapID==129);
        internal static bool OpenOrSync()=>GetReady(DateTime.UtcNow,true);
        static bool GetReady(DateTime utc,bool firstOpen)
        {
            var w=LocalTraining.AchievementWallet;
            Observe(w);
            if(w==null||!LocalTraining.CanCommitAchievementReward(w))return false;
            if(basis==null||basis.version!=3){
                State fresh;
                if(basis==null||basis.version==0)fresh=Create(utc,Roster());
                else if(basis.version==1)fresh=Migrate(basis,utc,Roster());
                else if(basis.version==2&&IsUsable(basis))fresh=UpgradeRanked(Copy(basis),utc,ProcessSession,Roster());
                else return false;
                if(fresh!=null&&firstOpen&&fresh.sessionDay!=fresh.day)StartLive(fresh,utc);
                return fresh!=null&&Commit(w,fresh,0,out _);
            }
            if(!TickCurrent(utc,0,Present()))return false;
            var s=Current;
            if(firstOpen&&s.sessionDay!=s.day&&ClockAllowed(s,utc)){
                var next=Copy(s);
                return StartLive(next,utc)&&Commit(w,next,0,out _);
            }
            return true;
        }
        static bool TickCurrent(DateTime utc,int elapsed,bool present,bool foregroundSample=false)
        {
            if(basis==null||basis.version!=3||walletOwner==null)return false;
            if(!ClockAllowed(Current,utc))return true; // show fixed view, never progress/rewind it
            if(mustSave){
                if(!Commit(walletOwner,view,0,out _))return false;
                elapsed=0; // don't count frame time while the necessary save was stalled
            }
            if(elapsed==0&&!Due(Current,utc,ProcessSession)&&
                (!foregroundSample||!Current.running||utc.Ticks-Current.highTicks<=2500L*TimeSpan.TicksPerMillisecond))return true;
            if(view==null){
                if(!IsUsable(basis))return false;
                view=Copy(basis);
            }
            if(!TickLive(view,utc,ProcessSession,DayKey(utc)>view.day?Roster():null,elapsed,present))return true;
            bool hard=view.snapshotDay!=basis.snapshotDay||view.day!=basis.day||view.boutSerial!=basis.boutSerial||
                view.active!=basis.active||view.running!=basis.running;
            if(hard||view.liveMs-basis.liveMs>=15000){
                mustSave=true;
                return Commit(walletOwner,view,0,out _);
            }
            return true;
        }
        static bool Prepare(DateTime utc,out OfflineEconomy w,out State s,out string msg)
        {
            w=LocalTraining.AchievementWallet;s=null;msg="";
            if(w==null||!GetReady(utc,false)){msg="Chưa lưu được Đại hội. Hãy thử lại khi bản đồ đã tải xong.";return false;}
            if(!ClockAllowed(Current,utc)){msg="Đồng hồ đang sớm hơn lúc đã lưu. Không thể mở lại kỳ cũ.";return false;}
            s=Copy(Current);return s!=null;
        }
        static bool SaveAction(OfflineEconomy w,State s,out string msg)
        {
            if(!Commit(w,s,0,out msg))return false;
            msg=s.lastNotice??"";return true;
        }
        internal static bool StartSession(out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(!StartLive(s,utc)){msg="Đài đang có phiên thi đấu trực tiếp.";return false;}
            return SaveAction(w,s,out msg);
        }
        internal static bool BeginRanked(int rival,out string msg)=>Join(rival,false,out msg);
        internal static bool BeginDefense(int rival,out string msg)=>Join(rival,true,out msg);
        static bool Join(int rival,bool defense,out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(s.losses>=MaxLosses){msg="Đã thua đủ 3 trận. Đấu tiếp từ 00:00 giờ Việt Nam.";return false;}
            if(!Queue(s,rival,defense,utc)){msg="Không thể ghi danh: kiểm tra phiên, hàng chờ và hạng đối thủ.";return false;}
            return SaveAction(w,s,out msg);
        }
        internal static bool CancelQueue(out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(!Withdraw(s,utc)){msg="Không còn tên trong hàng chờ.";return false;}
            return SaveAction(w,s,out msg);
        }
        internal static bool Fight(int match,int choice,out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(match!=0||!PlayRound(s,choice,utc,ProcessSession)){msg="Đã chốt đòn hoặc trận không còn hiệu lực.";return false;}
            // Player inputs carry no payout/rank mutation until the 45s bell, so they
            // need no whole-game export on every button tap. A cold quit still forfeits.
            view=s;msg="";return true;
        }
        internal static bool Abandon(out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(!s.active){msg=s.lastNotice??"";return true;}
            if(!Forfeit(s,utc,"Bỏ trận"))return false;
            return SaveAction(w,s,out msg);
        }
        internal static string NextPayout()
        {
            var s=Current;if(s==null)return "20:00 giờ Việt Nam";
            DateTime utc=DateTime.UtcNow,end=CutoffUtc(s.day);
            if(s.snapshotDay>=s.day&&end<DateTime.MaxValue.AddDays(-1))end=end.AddDays(1);
            var left=end-utc;
            if(left.TotalSeconds<=0)return "Đang chốt 20:00";
            return "20:00 giờ Việt Nam · còn "+(int)left.TotalHours+"g "+left.Minutes.ToString("00")+"p";
        }
        internal static string RemainingMatch()
        {
            var s=Current;if(s==null||!s.running)return "";
            int left=M.Max(0,BoutMs-(s.liveMs-s.boutStartMs));
            return ((left+999)/1000)+"s";
        }
        internal static bool Claim(out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            long amount=s.pending;
            if(amount<=0){msg="Không có thưởng chờ nhận. Chốt hạng 20:00 giờ Việt Nam.";return false;}
            if(amount>int.MaxValue){msg="Phần thưởng vượt sức chứa của ví.";return false;}
            s.pending=0;s.highTicks=utc.Ticks;
            if(!Commit(w,s,(int)amount,out msg))return false;
            msg="Đã nhận "+amount+" Ngọc Xanh.";return true;
        }
        internal static void Poll()
        {
            var w=LocalTraining.AchievementWallet;
            Observe(w);
            if(basis==null||w==null||!LocalTraining.IsPlaying)return;
            double mono=Time.realtimeSinceStartupAsDouble;
            if(mono<nextSample)return;
            nextSample=mono+.08;
            DateTime utc=DateTime.UtcNow;
            double since=lastMono<0?0:mono-lastMono;
            double wall=(utc.Ticks-lastWall)/(double)TimeSpan.TicksPerSecond;
            int elapsed=since>0&&since<=2.5&&wall>0&&wall<=2.5&&M.Abs(since-wall)<.7?
                (int)(M.Min(since,wall)*1000):0;
            lastMono=mono;lastWall=utc.Ticks;
            if(!LocalTraining.CanCommitAchievementReward(w))return;
            if(mustSave&&mono<retryAt)return;
            bool ok=basis.version==3?TickCurrent(utc,elapsed,Present(),true):
                (basis.version==1||basis.version==2)&&GetReady(utc,false);
            if(!ok)retryAt=mono+1;
        }
    }
}
CS_NRO_REPLACE_NroCupBridge
cat > Assets/Scripts/Assembly-CSharp/Game1/NroCupUi.cs <<'CS_NRO_REPLACE_NroCupUi'
using System;
using UnityEngine;
namespace Game1
{
    // Read-only live floor plus the player’s queued/ranked controls. Fighters are private
    // sprite copies; the cup rules are the sole source for hits, rank and rewards.
    internal static class NroCupUi
    {
        static readonly Color Ink = new Color(.045f,.085f,.13f,1f), Card = new Color(.09f,.16f,.23f,1f),
            Gold = new Color(.99f,.77f,.34f,1f), Teal = new Color(.23f,.86f,.78f,1f),
            Red = new Color(1,.44f,.33f,1f), Ice = new Color(.89f,.95f,1f,1f);
        static readonly string[] Tabs = {"Xếp hạng", "BXH", "Sàn đấu", "Vô địch", "Thưởng"};
        static readonly string[] Actions = {"Đấm", "Chưởng", "Né"};
        static GUIStyle text,title,middle,micro,btn,smallBtn;
        static string notice="";
        static int map,day,tab,page,duel=-1; 
        static double nextSync, resultUntil;
        enum ExitKind { None, Ladder, Close }
        static ExitKind exitPrompt;
        static bool open,seasonRanks,syncReady;
        static NroCup.State cachedTable;static NroCup.SeasonRow[] seasonTable;
        static int[] rankTable;
        static void CacheRanks(NroCup.State s){
            if(object.ReferenceEquals(cachedTable,s))return;
            cachedTable=s;rankTable=NroCup.Standings();
            seasonTable=System.Array.FindAll(s.ledger??new NroCup.SeasonRow[0],row=>row!=null&&row.days>0);
            System.Array.Sort(seasonTable,(a,b)=>{
                int c=b.points.CompareTo(a.points);if(c!=0)return c;
                c=b.wins.CompareTo(a.wins);return c!=0?c:string.CompareOrdinal(a.id,b.id);
            });
        }
        static readonly Char[] sprites=new Char[2];
        static readonly int[] spriteKeys={-1,-1};
        static readonly mGraphics brush=new mGraphics();
        internal static bool IsOpen => open;
        static bool Arena(int id) => id==52 || id==129;
        internal static void Open()
        {
            if (!LocalTraining.IsPlaying || !Arena(TileMap.mapID) || NroPortableSaveMenu.BlocksGameplay ||
                !LocalTraining.CanOpenSaveOverlay()) { OfflineEconomy.Message("Hãy dừng giao chiến trước khi mở đấu hạng."); return; }
            if (!NroCup.OpenOrSync() || NroCup.Current==null) { OfflineEconomy.Message("Chưa mở được sổ đấu hạng."); return; }
            LocalTraining.SyncTrainingClockForOverlay();
            var s=NroCup.Current;
            map=TileMap.mapID; day=s.day; open=syncReady=true; tab=page=0; nextSync=0; seasonRanks=false;
            notice=s.lastNotice ?? ""; ClearStage(); CancelInput();
            if(Queued(s))tab=2;
            if (s.active && HasPlayerTape(s)) EnterPlayerStage();
        }
        static void CancelInput(){ if(Main.main!=null) Main.main.CancelInputForSaveOverlay(); }
        static void ClearStage(){duel=-1; resultUntil=0; exitPrompt=ExitKind.None; sprites[0]=sprites[1]=null;spriteKeys[0]=spriteKeys[1]=-1;}
        static void Close(){open=false;cachedTable=null;rankTable=null;seasonTable=null; ClearStage(); LocalTraining.SyncTrainingClockForOverlay(); CancelInput();}
        static bool LiveRanked(NroCup.State s) => s!=null && s.active;
        static bool HasPlayerTape(NroCup.State s) => s.matches!=null && s.matches.Length>0 && Ready(s,s.matches[0]);
        static void FinishExit(ExitKind kind)
        {
            if (kind==ExitKind.Close) Close();
            else { ClearStage(); tab=page=0; }
        }
        static void RequestExit(NroCup.State s,ExitKind kind)
        {
            if (LiveRanked(s)) { exitPrompt=kind; notice=""; return; }
            FinishExit(kind);
        }
        static void ConfirmExit()
        {
            var kind=exitPrompt;
            bool saved=NroCup.Abandon(out string msg);
            var current=NroCup.Current;
            if (saved || (current!=null && !current.active))
            {
                notice=msg ?? "";
                if(kind==ExitKind.Close && notice.Length>0) OfflineEconomy.Message(notice);
                FinishExit(kind);return;
            }
            // Keep the game on this decision surface until it can persist the forfeited match.
            // Cancelling just returns to the same match; neither path exposes opponents.
            notice=string.IsNullOrEmpty(msg)?"Chưa lưu được bỏ cuộc. Trận hạng vẫn đang giữ.":msg;
        }
        static void LeaveWorld()
        {
            if (LiveRanked(NroCup.Current))
            {
                bool saved=NroCup.Abandon(out string msg);
                if (LocalTraining.IsPlaying)
                    OfflineEconomy.Message(saved || !LiveRanked(NroCup.Current) ? msg : "Chưa lưu được bỏ cuộc. Trở lại Đại hội để tiếp tục hoặc bỏ trận.");
            }
            // A failed abandon keeps the persisted active match. Reopening always restores it;
            // input in the new map is not trapped by this overlay.
            Close();
        }
        static Rect R(float x,float y,float w,float h)=>new Rect(x,y,w,h);
        static void Fill(Rect r,Color c)
        {
            if(Event.current.type!=EventType.Repaint||r.width<=0||r.height<=0)return;
            var prev=GUI.color; GUI.color=c;GUI.DrawTexture(r,Texture2D.whiteTexture);GUI.color=prev;
        }
        static void Write(Rect r,string s,GUIStyle style,Color col)
        {
            var previous=GUI.contentColor; GUI.contentColor=col; GUI.Label(r,s,style);GUI.contentColor=previous;
        }
        static bool Button(Rect r,string s,bool enabled=true,bool small=false)
        {
            bool prev=GUI.enabled; GUI.enabled=prev&&enabled;
            bool hit=GUI.Button(r,s,small?smallBtn:btn);GUI.enabled=prev;return hit;
        }
        static GUIStyle Style(GUIStyle basis,int size,TextAnchor anchor,bool bold)
        {
            var s=new GUIStyle(basis){fontSize=size,alignment=anchor,wordWrap=false,clipping=TextClipping.Clip,
                fontStyle=bold?FontStyle.Bold:FontStyle.Normal};s.normal.textColor=Color.white;return s;
        }
        static void Styles()
        {
            if(text!=null)return;
            text=Style(GUI.skin.label,14,TextAnchor.MiddleLeft,false);
            micro=Style(text,12,TextAnchor.MiddleLeft,false);
            title=Style(text,18,TextAnchor.MiddleLeft,true);
            middle=Style(text,15,TextAnchor.MiddleCenter,true);
            btn=Style(GUI.skin.button,14,TextAnchor.MiddleCenter,true);
            smallBtn=Style(GUI.skin.button,12,TextAnchor.MiddleCenter,false);
        }
        static bool Valid(NroCup.State s,int idx) => s.entrants!=null&&idx>=0&&idx<s.entrants.Length&&s.entrants[idx]!=null;
        static string Name(NroCup.State s,int idx) => Valid(s,idx)?s.entrants[idx].name:"Chờ đối thủ";
        static bool Ready(NroCup.State s,NroCup.Match m) => m!=null&&Valid(s,m.a)&&Valid(s,m.b);
        static double Clock=>Time.realtimeSinceStartupAsDouble;
        internal static void Paint(float width,float height)
        {
            if(!open)return;
            if(!LocalTraining.IsPlaying||TileMap.mapID!=map){LeaveWorld();return;}
            // Gameplay FixedUpdate is paused underneath this modal; keep only the ring clock live.
            if(Event.current.type==EventType.Repaint)NroCup.Poll();
            double now=Clock;
            if(now>=nextSync){nextSync=now+.8;syncReady=NroCup.OpenOrSync();}
            var s=NroCup.Current;
            if(s==null){Close();return;}
            if(day!=s.day){
                day=s.day; ClearStage();page=0;notice=s.lastNotice??"";
                if (s.active && HasPlayerTape(s)) EnterPlayerStage();
            }
            // Restore a persisted active match, never allow a free exit to another opponent.
            if(s.active && duel!=0 && HasPlayerTape(s)) EnterPlayerStage();
            if(duel==0 && !s.active && syncReady && exitPrompt==ExitKind.None){
                if(resultUntil<=0){resultUntil=now+3;notice=s.lastNotice??"";}
                else if(now>=resultUntil){ClearStage();tab=page=0;}
            }
            Styles();
            // A transient tiny safe-area report (rotation/resume) must not count as an escape
            // nor dismiss this overlay. Render again once it has a usable size.
            float w=Mathf.Min(610,width-8), h=Mathf.Min(409,height-8);
            if(w<190||h<165)return;
            float sc=Mathf.Min(1,Mathf.Min(w/397f,h/306f));
            w/=sc;h/=sc;
            Matrix4x4 old=GUI.matrix;
            Fill(R(0,0,width,height),new Color(.014f,.026f,.045f,.92f));
            GUI.BeginGroup(R((width-w*sc)/2,(height-h*sc)/2,w*sc,h*sc));
            try
            {
                GUIUtility.ScaleAroundPivot(new Vector2(sc,sc),Vector2.zero);
                Fill(R(0,0,w,h),Ink); Fill(R(0,0,4,h),Gold);
                if(Button(R(w-65,6,58,32),"Đóng",exitPrompt==ExitKind.None)){RequestExit(s,ExitKind.Close);return;}
                Write(R(13,5,w-83,32),"ĐẠI HỘI VÕ THUẬT   /   MÙA "+s.season,title,Gold);
                if(exitPrompt!=ExitKind.None) { PaintExit(w,h);return; }
                if(duel>=0) { PaintStage(s,w,h);return; }
                float tw=(w-22)/Tabs.Length;
                for(int i=0;i<Tabs.Length;i++){
                    var r=R(11+i*tw,44,tw-3,34);
                    if(Button(r,Tabs[i],true,true)){tab=i;page=0;notice="";}
                    if(tab==i)Fill(R(r.x,r.yMax-3,r.width,3),Teal);
                }
                if(tab==0) Ladder(s,w,h); else if(tab==1) Rankings(s,w,h); else if(tab==2) LiveFloor(s,w,h);
                else if(tab==3) Honors(s,w,h); else Rewards(s,w,h);
                if(!syncReady) Write(R(13,h-34,w-26,30),"Chưa đồng bộ được dữ liệu. Các nút thay đổi trận đã khóa.",micro,Red);
                else if(!string.IsNullOrEmpty(notice)) Write(R(13,h-34,w-26,30),notice,micro,Gold);
            }
            finally{GUI.matrix=old;GUI.EndGroup();}
        }
        static int Rows(float h) => Mathf.Clamp((int)((h-184)/35),2,6);
        static void Pager(float w,float y,int length,int rows)
        {
            int max=global::System.Math.Max(0,(length-1)/rows);page=Mathf.Clamp(page,0,max);
            if(Button(R(w-155,y,40,32),"‹",page>0))page--;
            Write(R(w-113,y,58,32),(page+1)+"/"+(max+1),middle,Ice);
            if(Button(R(w-56,y,44,32),"›",page<max))page++;
        }
        static void EnterPlayerStage()
        {
            ClearStage();duel=0;

        }
        static void PaintExit(float w,float h)
        {
            Fill(R(12,65,w-24,112),Card);
            Write(R(20,76,w-40,29),"Rời trận đấu hạng?",middle,Gold);
            Write(R(20,111,w-40,28),"Bỏ cuộc tính 1 trận thua và có thể tụt hạng.",middle,Ice);
            if(!string.IsNullOrEmpty(notice)) Write(R(19,179,w-38,30),notice,micro,Red);
            if(Button(R((w-272)/2,h-58,131,38),"Tiếp tục đấu")) exitPrompt=ExitKind.None;
            if(Button(R((w-272)/2+141,h-58,131,38),"Bỏ cuộc")) ConfirmExit();
        }
        static void Ladder(NroCup.State s,float w,float h)
        {
            int limit=NroCup.MaxLosses;
            Write(R(16,87,Mathf.Min(190,w/2),27),"Hạng của bạn: #"+s.rank,title,Gold);
            Write(R(w-161,87,145,27),"Thua hôm nay: "+s.losses+"/"+limit,text,s.losses>=limit?Red:Teal);
            bool blocked=s.losses>=limit;
            bool queued=Queued(s);
            Write(R(16,116,w-32,26),
                queued?"Đã vào hàng chờ · qua Sàn đấu để xem trận đang đánh.":
                blocked?"Đã thua 3 trận. Mở đấu lại lúc 00:00 giờ Việt Nam.":
                s.rank==1?"Hạng #1 không chủ động thách đấu, chỉ nhận lời thủ hạng.":
                s.rank<=15?"Top 15: thách đấu đối thủ cao hơn 1 hoặc 2 hạng.":"Ngoài top 15: thách đấu đối thủ cao hơn tối đa 3 hạng.",
                micro,blocked?Red:Ice);
            bool defense=s.rank==1;
            var rivals=!blocked&&!s.active&&!queued?(defense?NroCup.Defenders():NroCup.Rivals()):null;
            CacheRanks(s);
            int count=rivals==null?0:rivals.Length;
            for(int i=0;i<count&&i<3;i++){
                int rival=rivals[i];if(!Valid(s,rival))continue;
                float y=138+i*34; int rank=rankTable==null?-1:System.Array.IndexOf(rankTable,rival);
                Fill(R(12,y,w-24,32),Card);
                Write(R(19,y,70,32),rank<0?"–":"#"+(rank+1),middle,Gold);
                Write(R(92,y,w-199,32),Name(s,rival),text,Ice);
                if(Button(R(w-113,y,99,32),defense?"Nhận đấu":"Xếp hàng",syncReady)){
                    bool accepted=defense?NroCup.BeginDefense(rival,out notice):NroCup.BeginRanked(rival,out notice);
                    if(accepted){
                        var fresh=NroCup.Current;
                        if(fresh!=null && fresh.active && HasPlayerTape(fresh)) EnterPlayerStage();
                        else {tab=2;page=0;}
                    }
                    return;
                }
            }
            if(count==0&&!blocked&&!s.active&&!queued)
                Write(R(17,147,w-34,33),defense?"Chưa có AI xin thách đấu.":"Hiện không có đối thủ hợp lệ.",text,Ice);
            if(Button(R(13,h-67,138,34),queued?"Xem trong lúc chờ":"Sang sàn đấu",true,true)){tab=2;page=0;}
        }

        static bool Queued(NroCup.State s)=>s.queued>=0;
        static string Duration(int ms)
        {
            int seconds=(global::System.Math.Max(0,ms)+999)/1000;
            return (seconds/60).ToString("00")+":"+(seconds%60).ToString("00");
        }
        static int MatchMs(NroCup.State s)=>global::System.Math.Max(0,s.liveMs-s.boutStartMs);
        static void LiveFloor(NroCup.State s,float w,float h)
        {
            var m=s.matches!=null&&s.matches.Length>1?s.matches[1]:null;
            float top=109,bottom=h-86;
            if(!s.running){
                Fill(R(12,86,w-24,h-170),Card);
                Write(R(19,101,w-38,32),"Phiên đấu đã khép lại",middle,Gold);
                Write(R(18,140,w-36,32),"Mở phiên mới để xem AI đấu hoặc vào hàng chờ.",middle,Ice);
                if(Button(R(15,h-76,155,36),"Mở phiên mới",syncReady)){
                    NroCup.StartSession(out notice);
                }
                return;
            }
            Write(R(12,82,w*.53f,26),"● TRỰC TIẾP  /  PHIÊN "+s.sessionNo,micro,Teal);
            Write(R(w-164,82,155,26),"Phiên còn "+Duration(NroCup.SessionMs-s.liveMs),micro,Gold);
            if(s.boutKind==1&&Ready(s,m)){
                int ms=MatchMs(s);
                PaintLiveFight(s,m,w,top,bottom,ms);
                Write(R(14,top+35,w-28,18),NroCup.RemainingMatch(),middle,Gold);
                var banter=NroCup.LiveBanter(s,out int speaker);
                if(!string.IsNullOrEmpty(banter)&&(speaker==m.a||speaker==m.b))
                    Banter(w,top+54,speaker==m.a,banter);
            }else {
                PaintGround(w,top,bottom);
                Fill(R(17,top+7,w-34,30),Ink);
                Write(R(21,top+7,w-42,30),"Sàn đấu đang đổi lượt…",middle,Ice);
            }
            bool queued=Queued(s);
            if(queued){
                string name=Name(s,s.queued);
                string seat=s.queuedDefense?"Thủ hạng với ":"Chờ đấu với ";
                string status=seat+name+(s.queueWait>0?" · còn "+s.queueWait+" trận":" · sắp lên sàn");
                Write(R(15,h-70,w-133,32),status,micro,Teal);
                if(Button(R(w-116,h-70,104,34),"Hủy chờ",syncReady,true)) NroCup.CancelQueue(out notice);
            } else{
                Write(R(15,h-70,w-153,32),"Đang xem; AI đấu xong có thể đổi hạng.",micro,Teal);
                if(Button(R(w-135,h-70,123,34),"Chọn đối thủ",true,true)){tab=0;page=0;notice="";}
            }
        }
        static void Banter(float w,float y,bool left,string phrase)
        {
            float bw=global::System.Math.Min(184f,w*.43f),x=left?17:w-bw-17;
            Fill(R(x+1,y+2,bw,20),new Color(.03f,.04f,.07f,.70f));
            Fill(R(x,y,bw,19),new Color(.11f,.17f,.23f,.96f));
            Fill(R(x,y,2,19),left?Teal:Gold);
            Write(R(x+6,y,bw-9,19),phrase,micro,Ice);
        }
        static void PaintLiveFight(NroCup.State s,NroCup.Match m,float w,float top,float bottom,int ms)
        {
            int round=ms/NroCup.ExchangeMs, phase=ms%NroCup.ExchangeMs;
            bool animate=round<m.played&&phase>=3000&&phase<4310;
            PaintFight(s,m,w,top,bottom,animate?round:m.played,animate?(phase-3000)/1310f:1f,animate);
        }

        static void Rankings(NroCup.State s,float w,float h)
        {
            CacheRanks(s);
            if(seasonRanks){
                int rows=Rows(h),len=seasonTable.Length;
                for(int j=0;j<rows&&page*rows+j<len;j++){
                    int k=page*rows+j;var r=seasonTable[k];float y=85+j*35;
                    Fill(R(12,y,w-24,32),Card);Write(R(22,y,52,32),"#"+(k+1),middle,Gold);
                    Write(R(81,y,w-186,32),r.name,text,r.id==NroCup.PlayerId?Teal:Ice);
                    Write(R(w-102,y,90,32),r.points+" điểm",text,Ice);
                }
                if(len==0)Write(R(14,96,w-28,36),"Điểm mùa cập nhật sau lần chốt hạng đầu tiên.",middle,Ice);
                if(Button(R(14,h-75,135,32),"Xem BXH kỳ này",true,true)){seasonRanks=false;page=0;}
                Pager(w,h-75,len,rows);return;
            }
            var ranks=rankTable;if(ranks==null)return;
            int n=Rows(h);int top=page*n;int me=NroCup.Mine();
            for(int j=0;j<n&&top+j<ranks.Length;j++){
                int i=ranks[top+j]; if(!Valid(s,i))continue;var f=s.entrants[i];float y=85+j*35;
                Fill(R(12,y,w-24,32),Card);Write(R(21,y,53,32),"#"+(top+j+1),middle,Gold);
                Write(R(82,y,w-180,32),f.name+(i==me?"  (bạn)":""),text,i==me?Teal:Ice);
                Write(R(w-97,y,83,32),f.wins+" thắng",text,Ice);
            } 
            if(Button(R(14,h-75,135,32),"Xem BXH cả mùa",true,true)){seasonRanks=true;page=0;}
            Pager(w,h-75,ranks.Length,n);
        }
        static void Honors(NroCup.State s,float w,float h)
        {
            int count=s.history==null?0:s.history.Length,n=Rows(h);
            for(int j=0;j<n&&j+page*n<count;j++){
                var f=s.history[count-1-(j+page*n)];if(f==null)continue;float y=86+j*35;
                Fill(R(12,y,w-24,32),Card);Write(R(21,y,103,32),"Mùa "+f.season,middle,Gold);
                Write(R(130,y,w-149,32),f.name,text,Ice);
            }
            if(count==0)Write(R(18,100,w-36,48),"Chưa có mùa nào khép lại.",middle,Ice);
            Write(R(14,h-76,w-172,34),NroCup.SeasonDays+" ngày / mùa",text,Teal);Pager(w,h-75,count,n);
        }
        static void Rewards(NroCup.State s,float w,float h)
        {
            float y=85,step=Mathf.Min(29,(h-168)/6);
            Write(R(16,y,w-32,step),"20:00 mỗi tối · giờ Việt Nam",title,Gold);y+=step;
            Write(R(16,y,w-32,step),"Top 1: 300 ngọc   •   Top 2–5: 100   •   Top 6–10: 50",micro,Ice);y+=step;
            Write(R(16,y,w-32,step),"Hạng #"+s.rank+" · trận hạng hoàn thành hôm nay: "+s.completed,text,Teal);y+=step;
            Write(R(16,y,w-32,step),"Cần hoàn thành ít nhất 1 trận hạng trước 20:00 trong ngày.",micro,Ice);y+=step;
            Write(R(16,y,w-32,step),"Chốt tiếp: "+NroCup.NextPayout(),micro,Ice);y+=step;
            if(s.lastPayDay>0)Write(R(16,y,w-32,step),"Lần chốt trước: "+(s.lastPayRank>0?"#"+s.lastPayRank:"Không đủ điều kiện")+" · "+s.lastPayAmount+" ngọc",micro,Ice);
            if(Button(R(15,h-76,Mathf.Min(298,w-30),37),"Nhận "+s.pending+" ngọc xanh",syncReady&&s.pending>0))NroCup.Claim(out notice);
        }
        static readonly int[] Frames={0,7,15,17};
        static int At(int[] a,int ix,int fallback)
        {return a!=null&&ix>=0&&ix<a.Length?a[ix]:fallback;}
        static int Hp(int[] log,int i)=>Mathf.Clamp(At(log,i,100),0,100);
        static void PaintStage(NroCup.State s,float w,float h)
        {
            if(!HasPlayerTape(s)){ClearStage();return;}
            var m=s.matches[0];
            bool mine=s.active && s.boutKind==2;
            int ms=MatchMs(s),phase=ms%NroCup.ExchangeMs;
            float top=49,bottom=h-107;
            if(mine){
                PaintLiveFight(s,m,w,top,bottom,ms);
                Write(R(18,top+35,w-36,22),NroCup.RemainingMatch(),middle,Gold);
                var banter=NroCup.LiveBanter(s,out int speaker);
                if(!string.IsNullOrEmpty(banter)&&(speaker==m.a||speaker==m.b))Banter(w,top+58,speaker==m.a,banter);
            }else PaintFight(s,m,w,top,bottom,m.played,1,false);
            string line=!syncReady&&!mine?"Đang lưu kết quả chính thức…":mine?(phase>=3000?"Đang giao đòn · chuẩn bị hiệp kế":
                s.choice>=0?"Đã chọn "+Actions[Mathf.Clamp(s.choice,0,2)]+" cho hiệp "+(ms/NroCup.ExchangeMs+1):
                "Chọn Đấm, Chưởng hoặc Né") : m.draw?"Hòa · giữ nguyên hạng":
                m.walkover?"Trận kết thúc do bỏ cuộc hoặc hết giờ":
                m.winner>=0?"Chiến thắng: "+Name(s,m.winner):"Không có kết quả";
            Write(R(12,bottom,w-24,27),line,middle,mine?Ice:Gold);
            if(!syncReady) Write(R(12,bottom+26,w-24,23),"Chưa đồng bộ được dữ liệu. Chờ lưu trước khi đấu tiếp.",micro,Red);
            else if(!string.IsNullOrEmpty(notice)) Write(R(12,bottom+26,w-24,23),notice,micro,Ice);
            else if(mine) Write(R(12,bottom+26,w-24,23),"Đòn khắc chế: Đấm > Chưởng > Né > Đấm.",micro,Ice);
            if(Button(R(12,h-52,77,39),"‹ Trở lại",true,true)){
                if(mine) RequestExit(s,ExitKind.Ladder);
                else {ClearStage();tab=page=0;}
                return;
            }
            if(mine){
                float gap=4,bw=(w-110)/3;
                for(int k=0;k<3;k++)if(Button(R(97+k*(bw+gap),h-52,bw,39),Actions[k],syncReady && phase<3000 && s.choice<0)){
                    NroCup.Fight(0,k,out notice);
                    // Don't dismiss a failed live choice. It must not expose another rival.
                    return;
                }
            }
        }
        static void PaintFight(NroCup.State s,NroCup.Match m,float w,float top,float bottom,int i,float t,bool animate)
        {
            int pa=animate?At(m.attacksA,i,0):0,pb=animate?At(m.attacksB,i,0):0;
            int hpIndex=i-(t<.57f||!animate?1:0);
            int hpA=Hp(m.hpA,hpIndex),hpB=Hp(m.hpB,hpIndex);
            PaintGround(w,top,bottom);
            FighterBars(w,top,s,m,hpA,hpB);
            float y=top+(bottom-top)*.83f;float sx=w*.25f,ex=w*.75f;
            float span=ex-sx;
            float ax=sx,bx=ex,ay=y,by=y;
            int poseA=0,poseB=0;
            if(animate){
                // Charge, contact and recovery use the recorded actions, HP and direction.
                float approach=Mathf.Sin(Mathf.Clamp01((t-.16f)/.64f)*Mathf.PI);
                float dodge=Mathf.Sin(Mathf.Clamp01((t-.27f)/.54f)*Mathf.PI);
                // Close the full distance if only one fighter is throwing a punch.
                ax+=(pa==0?(pb==0?.42f:.83f)*span*approach:pa==2?-.075f*span*dodge:0);
                bx-=(pb==0?(pa==0?.42f:.83f)*span*approach:pb==2?-.075f*span*dodge:0);
                ay-=pa==2?25*dodge:0;by-=pb==2?25*dodge:0;
                float recoil=(t>=.56f&&t<=.8f)?Mathf.Sin((t-.56f)/.24f*Mathf.PI):0;
                if(Hp(m.hpA,i)<Hp(m.hpA,i-1))ax-=8*recoil;
                if(Hp(m.hpB,i)<Hp(m.hpB,i-1))bx+=8*recoil;
                poseA=t<.25f?1:t<.63f?(pa==2?1:2):3;
                poseB=t<.25f?1:t<.63f?(pb==2?1:2):3;
                if(pa==1)Blast(ax,bx,ay-30,by-30,t,Teal);
                if(pb==1)Blast(bx,ax,by-26,ay-26,t,Gold);
            }
            float size=Mathf.Clamp((bottom-top-46)*.62f,44,82);
            PaintSprite(s,m.a,0,ax,ay,1,poseA,size);PaintSprite(s,m.b,1,bx,by,-1,poseB,size);
            if(animate&&t>=.54f&&t<.85f){
                float pulse=Mathf.Sin((t-.54f)/.31f*Mathf.PI);
                if(Hp(m.hpA,i)<Hp(m.hpA,i-1))Spark(ax,ay-size*.55f,pulse,Gold);
                if(Hp(m.hpB,i)<Hp(m.hpB,i-1))Spark(bx,by-size*.55f,pulse,Teal);
            }
        }
        static void PaintGround(float w,float y,float bottom)
        {
            Rect zone=R(11,y,w-22,bottom-y);
            Fill(zone,new Color(.12f,.22f,.30f));
            if(Event.current.type!=EventType.Repaint)return;
            var bg=NroArenaArt.Backdrop;
            if(bg!=null) GUI.DrawTexture(zone,bg,ScaleMode.ScaleAndCrop,false);
            else{
                Fill(R(11,y+zone.height*.40f,w-22,zone.height*.36f),new Color(.20f,.31f,.39f));
                Fill(R(11,y+zone.height*.76f,w-22,zone.height*.24f),new Color(.25f,.36f,.39f));
            }
            Fill(R(11,bottom-13,w-22,2),Gold);
        }
        static void FighterBars(float w,float y,NroCup.State s,NroCup.Match m,int hpA,int hpB)
        {
            float bw=(w-55)/2;
            for(int k=0;k<2;k++){
                float x=k==0?17:w-17-bw;int ix=k==0?m.a:m.b,hp=k==0?hpA:hpB;Color accent=k==0?Teal:Gold;
                Fill(R(x,y+4,bw,30),Ink);
                Write(R(x+5,y+4,bw-46,22),Name(s,ix),micro,Ice);
                Write(R(x+bw-40,y+4,39,22),hp+"%",micro,accent);
                Fill(R(x+3,y+26,(bw-6)*hp/100,5),accent);
            }
        }
        static void Blast(float x,float end,float y,float ey,float t,Color color)
        {
            if(t<.21f||t>.61f)return;
            float p=Mathf.Clamp01((t-.32f)/.26f),a=Mathf.Lerp(x,end,p),b=Mathf.Lerp(y,ey,p);
            int dir=end>=x?1:-1;
            Fill(R(dir>0?a-21:a,b-2,21,4),color);Fill(R(a-7,b-5,14,10),color);Fill(R(a-4,b-3,8,6),Color.white);
        }
        static void Spark(float x,float y,float k,Color color)
        {
            for(int i=0;i<8;i++){float a=i*Mathf.PI/4,r=6+12*k; 
                Fill(R(x+Mathf.Cos(a)*r-2,y+Mathf.Sin(a)*r-2,4,4),color);}
            Fill(R(x-7*k,y-2,14*k,4),Color.white);Fill(R(x-2,y-7*k,4,14*k),Color.white);
        }
        static bool Part(int id)=>GameScr.parts!=null&&id>=0&&id<GameScr.parts.Length&&GameScr.parts[id]!=null&&GameScr.parts[id].pi!=null;
        static Char Build(NroCup.State s,int idx)
        {
            var f=s.entrants[idx]; int look=(f.look&int.MaxValue)%9,g=look%3;
            int hd=CreateCharScr.hairIDOld[g][look/3],b=Part(f.body)?f.body:CreateCharScr.defaultBody[g],l=Part(f.leg)?f.leg:CreateCharScr.defaultLeg[g];
            if(idx==NroCup.Mine()){var p=Char.myCharz();if(p!=null&&Part(p.head)&&Part(p.body)&&Part(p.leg)){hd=p.head;b=p.body;l=p.leg;g=p.cgender;}}
            if(!Part(hd)||!Part(l)||!Part(b))return null;
            return new Char{ cName=f.name, head=hd,body=b,leg=l,cgender=g,bag=-1,statusMe=1,cHP=100,cHPFull=100};
        }
        static void PaintSprite(NroCup.State s,int idx,int k,float x,float y,int dir,int pose,float height)
        {
            if(Event.current.type!=EventType.Repaint)return;
            if(spriteKeys[k]!=idx){sprites[k]=Build(s,idx);spriteKeys[k]=idx;}
            var sp=sprites[k];Fill(R(x-height*.23f,y-2,height*.46f,4),new Color(.05f,.08f,.13f,.65f));
            if(sp==null){
                // Parts may still be loading on a stripped mobile build; preserve the duel silhouette.
                Color c=k==0?Teal:Gold;float p=height/22;
                Fill(R(x-3*p,y-20*p,6*p,5*p),c);Fill(R(x-4*p,y-16*p,8*p,9*p),c);
                Fill(R(x-4*p,y-8*p,3*p,8*p),c);Fill(R(x+p,y-8*p,3*p,8*p),c);
                Fill(R(dir>0?x:x-8*p,y-14*p,pose==2?8*p:5*p,2*p),Ice);return;
            }
            int z=global::System.Math.Max(1,mGraphics.zoomLevel);float fac=height/(34f*z);var previous=GUI.matrix;
            try{GUIUtility.ScaleAroundPivot(new Vector2(fac,fac),new Vector2(x,y));sp.paintCharBody(brush,Mathf.RoundToInt(x/z),Mathf.RoundToInt(y/z),dir,Frames[Mathf.Clamp(pose,0,3)],false);}
            finally{GUI.matrix=previous;}
        }
    }
}
CS_NRO_REPLACE_NroCupUi

# Đại hội trực tiếp: explicit user session start, no automatic schedule.
python3 - <<'PY_NRO_MANUAL_GATE'
from pathlib import Path
from hashlib import sha256
root=Path('Assets/Scripts/Assembly-CSharp/Game1')
expected={'NroCupRules.cs': '24ec4c347080c6803e1194e88e2efc30c2bbe39f858bcf0abe5334373da407cc', 'NroCupBridge.cs': 'b7c976cf9b0f9b7450e06bb59e1930c3d777bd328b0d88c34c9eed08a16d77dd', 'NroCupUi.cs': 'f604671a93ff7c9bdc567566914ce0b7a97d392e3c59bbd5f69b3ffcc899bb70'}
for name,hash_ in expected.items():
 p=root/name
 if not p.is_file() or sha256(p.read_bytes()).hexdigest()!=hash_:
  raise SystemExit("NRO manual tournament gate: unexpected source "+name)
PY_NRO_MANUAL_GATE
cat > Assets/Scripts/Assembly-CSharp/Game1/NroCupBridge.cs <<'CS_NRO_MANUAL_NroCupBridge'
using System;
using UnityEngine;
using M=global::System.Math;

namespace Game1
{
    internal static partial class NroCup
    {
        static readonly string ProcessSession=Guid.NewGuid().ToString("N");
        static OfflineEconomy walletOwner;
        static State basis,view;
        static bool mustSave;
        static double nextSample=-1,lastMono=-1,retryAt;
        static long lastWall;
        internal static State Current
        {
            get {
                var w=LocalTraining.AchievementWallet;
                var raw=w?.Tournament;
                return raw==null||raw.version!=3?null:w==walletOwner&&object.ReferenceEquals(raw,basis)?view??raw:raw;
            }
        }
        internal static int Mine()=>IndexMine(Current);
        internal static int[] Standings()=>StandingOrder(Current);
        internal static int[] Rivals()=>ClockAllowed(Current,DateTime.UtcNow)?Available(Current):new int[0];
        internal static int[] Defenders()=>ClockAllowed(Current,DateTime.UtcNow)?Available(Current,true):new int[0];
        static Fighter[] Roster()
        {
            var all=OfflineLivingWorld.GetRanking(); var roster=new Fighter[all.Length];
            for(int i=0;i<all.Length;i++){
                var x=all[i];var ch=x.IsPlayer?Char.myCharz():null;
                roster[i]=new Fighter{id=x.Id,name=x.Name,power=x.Power,look=ch==null?x.Look:ch.head,
                    body=ch==null?x.BodyPart:ch.body,leg=ch==null?x.LegPart:ch.leg};
            }
            return roster;
        }
        static State Copy(State s)=>JsonUtility.FromJson<State>(JsonUtility.ToJson(s));
        static bool IsUsable(State s)
        {
            if(s==null||(s.version!=2&&s.version!=3)||s.firstDay<=0||s.day<s.firstDay||s.day>3652058||s.snapshotDay>s.day||
                s.season<1||s.pending<0||s.highTicks<0||s.highTicks>DateTime.MaxValue.Ticks||
                s.losses<0||s.losses>MaxLosses||s.completed<0||s.rank<1||
                s.ledger==null||s.history==null||s.entrants==null||s.entrants.Length<11||s.entrants.Length>MaxRoster||
                s.ladder==null||s.ladder.Length!=s.entrants.Length||s.matches==null||s.matches.Length!=(s.version==2?7:2)) return false;
            var ids=new System.Collections.Generic.HashSet<string>(StringComparer.Ordinal);
            int posMask=0;
            foreach(var f in s.entrants)if(f==null||string.IsNullOrEmpty(f.id)||f.power<1||!ids.Add(f.id))return false;
            foreach(int i in s.ladder){
                if(i<0||i>=s.entrants.Length||(posMask&(1<<i))!=0)return false;
                posMask|=1<<i;
            }
            if(s.rank>s.ladder.Length||s.entrants[s.ladder[s.rank-1]].id!=PlayerId)return false;
            foreach(var r in s.ledger)if(r==null||string.IsNullOrEmpty(r.id))return false;
            foreach(var m in s.matches){
                if(m==null||m.played<0||m.played>Exchanges||m.a< -1||m.b< -1||m.a>=s.entrants.Length||m.b>=s.entrants.Length||
                   m.winner< -1||m.winner>=s.entrants.Length||m.attacksA==null||m.attacksB==null||m.hpA==null||m.hpB==null||
                   m.attacksA.Length!=Exchanges||m.attacksB.Length!=Exchanges||m.hpA.Length!=Exchanges||m.hpB.Length!=Exchanges)return false;
                if(m.played>0&&(m.a<0||m.b<0||m.a==m.b))return false;
                if(m.winner>=0&&m.winner!=m.a&&m.winner!=m.b)return false;
            }
            if(s.version==2)return !s.active||(s.matches[0].a==IndexMine(s)&&s.matches[0].b>=0&&!Ended(s.matches[0])&&
                s.matches[0].played<Exchanges&&!string.IsNullOrEmpty(s.owner)&&s.deadline>s.highTicks);
            return s.boutKind>=0&&s.boutKind<=2&&s.liveMs>=0&&s.liveMs<=SessionMs&&s.boutStartMs>=0&&
                s.boutStartMs<=s.liveMs&&s.liveMs-s.boutStartMs<=BoutMs&&s.running==(s.boutKind!=0)&&
                (!s.running||s.liveMs<SessionMs)&&s.queued>=-1&&s.queued<s.entrants.Length&&s.queued!=IndexMine(s)&&
                (s.queued<0||s.boutKind==1)&&s.queueWait>=0&&s.queueWait<=1&&s.choice>=-1&&s.choice<=2&&
                s.playerInputs>=0&&s.playerInputs<=Exchanges&&s.sessionNo>=0&&s.sessionDay>=0&&s.sessionDay<=s.day&&
                (!s.active||(s.boutKind==2&&s.matches[0].a==IndexMine(s)&&s.matches[0].b>=0&&!string.IsNullOrEmpty(s.owner)))&&
                (s.boutKind!=1||(s.matches[1].a>=0&&s.matches[1].b>=0&&s.matches[1].a!=s.matches[1].b));
        }
        static void Observe(OfflineEconomy w)
        {
            if(w==walletOwner&&object.ReferenceEquals(w?.Tournament,basis))return;
            walletOwner=w;basis=w?.Tournament;view=null;mustSave=false;lastMono=-1;lastWall=0;nextSample=-1;
        }
        static bool Commit(OfflineEconomy w,State s,int award,out string msg)
        {
            msg="Chưa lưu được Đại hội.";
            if(!IsUsable(s)||!w.CommitTournament(s,award,out msg))return false;
            walletOwner=w;basis=s;view=null;mustSave=false;return true;
        }
        static bool Present()=>NroCupUi.IsOpen&&LocalTraining.IsPlaying&&(TileMap.mapID==52||TileMap.mapID==129);
        internal static bool OpenOrSync()=>GetReady(DateTime.UtcNow);
        static bool GetReady(DateTime utc)
        {
            var w=LocalTraining.AchievementWallet;
            Observe(w);
            if(w==null||!LocalTraining.CanCommitAchievementReward(w))return false;
            if(basis==null||basis.version!=3){
                State fresh;
                if(basis==null||basis.version==0)fresh=Create(utc,Roster());
                else if(basis.version==1)fresh=Migrate(basis,utc,Roster());
                else if(basis.version==2&&IsUsable(basis))fresh=UpgradeRanked(Copy(basis),utc,ProcessSession,Roster());
                else return false;
                return fresh!=null&&Commit(w,fresh,0,out _);
            }
            // Opening tabs and reopening a saved tournament room never start a session.
            return TickCurrent(utc,0,Present());
        }
        static bool TickCurrent(DateTime utc,int elapsed,bool present,bool foregroundSample=false)
        {
            if(basis==null||basis.version!=3||walletOwner==null)return false;
            if(!ClockAllowed(Current,utc))return true; // show fixed view, never progress/rewind it
            if(mustSave){
                if(!Commit(walletOwner,view,0,out _))return false;
                elapsed=0; // don't count frame time while the necessary save was stalled
            }
            if(elapsed==0&&!Due(Current,utc,ProcessSession)&&
                (!foregroundSample||!Current.running||utc.Ticks-Current.highTicks<=2500L*TimeSpan.TicksPerMillisecond))return true;
            if(view==null){
                if(!IsUsable(basis))return false;
                view=Copy(basis);
            }
            if(!TickLive(view,utc,ProcessSession,DayKey(utc)>view.day?Roster():null,elapsed,present))return true;
            bool hard=view.snapshotDay!=basis.snapshotDay||view.day!=basis.day||view.boutSerial!=basis.boutSerial||
                view.active!=basis.active||view.running!=basis.running;
            if(hard||view.liveMs-basis.liveMs>=15000){
                mustSave=true;
                return Commit(walletOwner,view,0,out _);
            }
            return true;
        }
        static bool Prepare(DateTime utc,out OfflineEconomy w,out State s,out string msg)
        {
            w=LocalTraining.AchievementWallet;s=null;msg="";
            if(w==null||!GetReady(utc)){msg="Chưa lưu được Đại hội. Hãy thử lại khi bản đồ đã tải xong.";return false;}
            if(!ClockAllowed(Current,utc)){msg="Đồng hồ đang sớm hơn lúc đã lưu. Không thể mở lại kỳ cũ.";return false;}
            s=Copy(Current);return s!=null;
        }
        static bool SaveAction(OfflineEconomy w,State s,out string msg)
        {
            if(!Commit(w,s,0,out msg))return false;
            msg=s.lastNotice??"";return true;
        }
        internal static bool StartSession(out string msg)
        {
            if(!Present()){msg="Vào Đại hội để bắt đầu thi đấu.";return false;}
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(!StartLive(s,utc)){msg="Đài đang có phiên thi đấu trực tiếp.";return false;}
            return SaveAction(w,s,out msg);
        }
        internal static bool BeginRanked(int rival,out string msg)=>Join(rival,false,out msg);
        internal static bool BeginDefense(int rival,out string msg)=>Join(rival,true,out msg);
        static bool Join(int rival,bool defense,out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(s.losses>=MaxLosses){msg="Đã thua đủ 3 trận. Đấu tiếp từ 00:00 giờ Việt Nam.";return false;}
            if(!Queue(s,rival,defense,utc)){msg="Không thể ghi danh: kiểm tra phiên, hàng chờ và hạng đối thủ.";return false;}
            return SaveAction(w,s,out msg);
        }
        internal static bool CancelQueue(out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(!Withdraw(s,utc)){msg="Không còn tên trong hàng chờ.";return false;}
            return SaveAction(w,s,out msg);
        }
        internal static bool Fight(int match,int choice,out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(match!=0||!PlayRound(s,choice,utc,ProcessSession)){msg="Đã chốt đòn hoặc trận không còn hiệu lực.";return false;}
            // Player inputs carry no payout/rank mutation until the 45s bell, so they
            // need no whole-game export on every button tap. A cold quit still forfeits.
            view=s;msg="";return true;
        }
        internal static bool Abandon(out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            if(!s.active){msg=s.lastNotice??"";return true;}
            if(!Forfeit(s,utc,"Bỏ trận"))return false;
            return SaveAction(w,s,out msg);
        }
        internal static string NextPayout()
        {
            var s=Current;if(s==null)return "20:00 giờ Việt Nam";
            DateTime utc=DateTime.UtcNow,end=CutoffUtc(s.day);
            if(s.snapshotDay>=s.day&&end<DateTime.MaxValue.AddDays(-1))end=end.AddDays(1);
            var left=end-utc;
            if(left.TotalSeconds<=0)return "Đang chốt 20:00";
            return "20:00 giờ Việt Nam · còn "+(int)left.TotalHours+"g "+left.Minutes.ToString("00")+"p";
        }
        internal static string RemainingMatch()
        {
            var s=Current;if(s==null||!s.running)return "";
            int left=M.Max(0,BoutMs-(s.liveMs-s.boutStartMs));
            return ((left+999)/1000)+"s";
        }
        internal static bool Claim(out string msg)
        {
            DateTime utc=DateTime.UtcNow;
            if(!Prepare(utc,out var w,out var s,out msg))return false;
            long amount=s.pending;
            if(amount<=0){msg="Không có thưởng chờ nhận. Chốt hạng 20:00 giờ Việt Nam.";return false;}
            if(amount>int.MaxValue){msg="Phần thưởng vượt sức chứa của ví.";return false;}
            s.pending=0;s.highTicks=utc.Ticks;
            if(!Commit(w,s,(int)amount,out msg))return false;
            msg="Đã nhận "+amount+" Ngọc Xanh.";return true;
        }
        internal static void Poll()
        {
            var w=LocalTraining.AchievementWallet;
            Observe(w);
            if(basis==null||w==null||!LocalTraining.IsPlaying)return;
            double mono=Time.realtimeSinceStartupAsDouble;
            if(mono<nextSample)return;
            nextSample=mono+.08;
            DateTime utc=DateTime.UtcNow;
            double since=lastMono<0?0:mono-lastMono;
            double wall=(utc.Ticks-lastWall)/(double)TimeSpan.TicksPerSecond;
            int elapsed=since>0&&since<=2.5&&wall>0&&wall<=2.5&&M.Abs(since-wall)<.7?
                (int)(M.Min(since,wall)*1000):0;
            lastMono=mono;lastWall=utc.Ticks;
            if(!LocalTraining.CanCommitAchievementReward(w))return;
            if(mustSave&&mono<retryAt)return;
            bool ok=basis.version==3?TickCurrent(utc,elapsed,Present(),true):
                (basis.version==1||basis.version==2)&&GetReady(utc);
            if(!ok)retryAt=mono+1;
        }
    }
}
CS_NRO_MANUAL_NroCupBridge
cat > Assets/Scripts/Assembly-CSharp/Game1/NroCupUi.cs <<'CS_NRO_MANUAL_NroCupUi'
using System;
using UnityEngine;
namespace Game1
{
    // Read-only live floor plus the player’s queued/ranked controls. Fighters are private
    // sprite copies; the cup rules are the sole source for hits, rank and rewards.
    internal static class NroCupUi
    {
        static readonly Color Ink = new Color(.045f,.085f,.13f,1f), Card = new Color(.09f,.16f,.23f,1f),
            Gold = new Color(.99f,.77f,.34f,1f), Teal = new Color(.23f,.86f,.78f,1f),
            Red = new Color(1,.44f,.33f,1f), Ice = new Color(.89f,.95f,1f,1f);
        static readonly string[] Tabs = {"Xếp hạng", "BXH", "Sàn đấu", "Vô địch", "Thưởng"};
        static readonly string[] Actions = {"Đấm", "Chưởng", "Né"};
        static GUIStyle text,title,middle,micro,btn,smallBtn;
        static string notice="";
        static int map,day,tab,page,duel=-1; 
        static double nextSync, resultUntil;
        enum ExitKind { None, Ladder, Close }
        static ExitKind exitPrompt;
        static bool open,seasonRanks,syncReady;
        static NroCup.State cachedTable;static NroCup.SeasonRow[] seasonTable;
        static int[] rankTable;
        static void CacheRanks(NroCup.State s){
            if(object.ReferenceEquals(cachedTable,s))return;
            cachedTable=s;rankTable=NroCup.Standings();
            seasonTable=System.Array.FindAll(s.ledger??new NroCup.SeasonRow[0],row=>row!=null&&row.days>0);
            System.Array.Sort(seasonTable,(a,b)=>{
                int c=b.points.CompareTo(a.points);if(c!=0)return c;
                c=b.wins.CompareTo(a.wins);return c!=0?c:string.CompareOrdinal(a.id,b.id);
            });
        }
        static readonly Char[] sprites=new Char[2];
        static readonly int[] spriteKeys={-1,-1};
        static readonly mGraphics brush=new mGraphics();
        internal static bool IsOpen => open;
        static bool Arena(int id) => id==52 || id==129;
        internal static void Open()
        {
            if (!LocalTraining.IsPlaying || !Arena(TileMap.mapID) || NroPortableSaveMenu.BlocksGameplay ||
                !LocalTraining.CanOpenSaveOverlay()) { OfflineEconomy.Message("Hãy dừng giao chiến trước khi mở đấu hạng."); return; }
            if (!NroCup.OpenOrSync() || NroCup.Current==null) { OfflineEconomy.Message("Chưa mở được sổ đấu hạng."); return; }
            LocalTraining.SyncTrainingClockForOverlay();
            var s=NroCup.Current;
            map=TileMap.mapID; day=s.day; open=syncReady=true; tab=page=0; nextSync=0; seasonRanks=false;
            notice=s.lastNotice ?? ""; ClearStage(); CancelInput();
            if(Queued(s))tab=2;
            if (s.active && HasPlayerTape(s)) EnterPlayerStage();
        }
        static void CancelInput(){ if(Main.main!=null) Main.main.CancelInputForSaveOverlay(); }
        static void ClearStage(){duel=-1; resultUntil=0; exitPrompt=ExitKind.None; sprites[0]=sprites[1]=null;spriteKeys[0]=spriteKeys[1]=-1;}
        static void Close(){open=false;cachedTable=null;rankTable=null;seasonTable=null; ClearStage(); LocalTraining.SyncTrainingClockForOverlay(); CancelInput();}
        static bool LiveRanked(NroCup.State s) => s!=null && s.active;
        static bool HasPlayerTape(NroCup.State s) => s.matches!=null && s.matches.Length>0 && Ready(s,s.matches[0]);
        static void FinishExit(ExitKind kind)
        {
            if (kind==ExitKind.Close) Close();
            else { ClearStage(); tab=page=0; }
        }
        static void RequestExit(NroCup.State s,ExitKind kind)
        {
            if (LiveRanked(s)) { exitPrompt=kind; notice=""; return; }
            FinishExit(kind);
        }
        static void ConfirmExit()
        {
            var kind=exitPrompt;
            bool saved=NroCup.Abandon(out string msg);
            var current=NroCup.Current;
            if (saved || (current!=null && !current.active))
            {
                notice=msg ?? "";
                if(kind==ExitKind.Close && notice.Length>0) OfflineEconomy.Message(notice);
                FinishExit(kind);return;
            }
            // Keep the game on this decision surface until it can persist the forfeited match.
            // Cancelling just returns to the same match; neither path exposes opponents.
            notice=string.IsNullOrEmpty(msg)?"Chưa lưu được bỏ cuộc. Trận hạng vẫn đang giữ.":msg;
        }
        static void LeaveWorld()
        {
            if (LiveRanked(NroCup.Current))
            {
                bool saved=NroCup.Abandon(out string msg);
                if (LocalTraining.IsPlaying)
                    OfflineEconomy.Message(saved || !LiveRanked(NroCup.Current) ? msg : "Chưa lưu được bỏ cuộc. Trở lại Đại hội để tiếp tục hoặc bỏ trận.");
            }
            // A failed abandon keeps the persisted active match. Reopening always restores it;
            // input in the new map is not trapped by this overlay.
            Close();
        }
        static Rect R(float x,float y,float w,float h)=>new Rect(x,y,w,h);
        static void Fill(Rect r,Color c)
        {
            if(Event.current.type!=EventType.Repaint||r.width<=0||r.height<=0)return;
            var prev=GUI.color; GUI.color=c;GUI.DrawTexture(r,Texture2D.whiteTexture);GUI.color=prev;
        }
        static void Write(Rect r,string s,GUIStyle style,Color col)
        {
            var previous=GUI.contentColor; GUI.contentColor=col; GUI.Label(r,s,style);GUI.contentColor=previous;
        }
        static bool Button(Rect r,string s,bool enabled=true,bool small=false)
        {
            bool prev=GUI.enabled; GUI.enabled=prev&&enabled;
            bool hit=GUI.Button(r,s,small?smallBtn:btn);GUI.enabled=prev;return hit;
        }
        static GUIStyle Style(GUIStyle basis,int size,TextAnchor anchor,bool bold)
        {
            var s=new GUIStyle(basis){fontSize=size,alignment=anchor,wordWrap=false,clipping=TextClipping.Clip,
                fontStyle=bold?FontStyle.Bold:FontStyle.Normal};s.normal.textColor=Color.white;return s;
        }
        static void Styles()
        {
            if(text!=null)return;
            text=Style(GUI.skin.label,14,TextAnchor.MiddleLeft,false);
            micro=Style(text,12,TextAnchor.MiddleLeft,false);
            title=Style(text,18,TextAnchor.MiddleLeft,true);
            middle=Style(text,15,TextAnchor.MiddleCenter,true);
            btn=Style(GUI.skin.button,14,TextAnchor.MiddleCenter,true);
            smallBtn=Style(GUI.skin.button,12,TextAnchor.MiddleCenter,false);
        }
        static bool Valid(NroCup.State s,int idx) => s.entrants!=null&&idx>=0&&idx<s.entrants.Length&&s.entrants[idx]!=null;
        static string Name(NroCup.State s,int idx) => Valid(s,idx)?s.entrants[idx].name:"Chờ đối thủ";
        static bool Ready(NroCup.State s,NroCup.Match m) => m!=null&&Valid(s,m.a)&&Valid(s,m.b);
        static double Clock=>Time.realtimeSinceStartupAsDouble;
        internal static void Paint(float width,float height)
        {
            if(!open)return;
            if(!LocalTraining.IsPlaying||TileMap.mapID!=map){LeaveWorld();return;}
            // Gameplay FixedUpdate is paused underneath this modal; keep only the ring clock live.
            if(Event.current.type==EventType.Repaint)NroCup.Poll();
            double now=Clock;
            if(now>=nextSync){nextSync=now+.8;syncReady=NroCup.OpenOrSync();}
            var s=NroCup.Current;
            if(s==null){Close();return;}
            if(day!=s.day){
                day=s.day; ClearStage();page=0;notice=s.lastNotice??"";
                if (s.active && HasPlayerTape(s)) EnterPlayerStage();
            }
            // Restore a persisted active match, never allow a free exit to another opponent.
            if(s.active && duel!=0 && HasPlayerTape(s)) EnterPlayerStage();
            if(duel==0 && !s.active && syncReady && exitPrompt==ExitKind.None){
                if(resultUntil<=0){resultUntil=now+3;notice=s.lastNotice??"";}
                else if(now>=resultUntil){ClearStage();tab=page=0;}
            }
            Styles();
            // A transient tiny safe-area report (rotation/resume) must not count as an escape
            // nor dismiss this overlay. Render again once it has a usable size.
            float w=Mathf.Min(610,width-8), h=Mathf.Min(409,height-8);
            if(w<190||h<165)return;
            float sc=Mathf.Min(1,Mathf.Min(w/397f,h/306f));
            w/=sc;h/=sc;
            Matrix4x4 old=GUI.matrix;
            Fill(R(0,0,width,height),new Color(.014f,.026f,.045f,.92f));
            GUI.BeginGroup(R((width-w*sc)/2,(height-h*sc)/2,w*sc,h*sc));
            try
            {
                GUIUtility.ScaleAroundPivot(new Vector2(sc,sc),Vector2.zero);
                Fill(R(0,0,w,h),Ink); Fill(R(0,0,4,h),Gold);
                if(Button(R(w-65,6,58,32),"Đóng",exitPrompt==ExitKind.None)){RequestExit(s,ExitKind.Close);return;}
                Write(R(13,5,w-83,32),"ĐẠI HỘI VÕ THUẬT   /   MÙA "+s.season,title,Gold);
                if(exitPrompt!=ExitKind.None) { PaintExit(w,h);return; }
                if(duel>=0) { PaintStage(s,w,h);return; }
                float tw=(w-22)/Tabs.Length;
                for(int i=0;i<Tabs.Length;i++){
                    var r=R(11+i*tw,44,tw-3,34);
                    if(Button(r,Tabs[i],true,true)){tab=i;page=0;notice="";}
                    if(tab==i)Fill(R(r.x,r.yMax-3,r.width,3),Teal);
                }
                if(tab==0) Ladder(s,w,h); else if(tab==1) Rankings(s,w,h); else if(tab==2) LiveFloor(s,w,h);
                else if(tab==3) Honors(s,w,h); else Rewards(s,w,h);
                if(!syncReady) Write(R(13,h-34,w-26,30),"Chưa đồng bộ được dữ liệu. Các nút thay đổi trận đã khóa.",micro,Red);
                else if(!string.IsNullOrEmpty(notice)) Write(R(13,h-34,w-26,30),notice,micro,Gold);
            }
            finally{GUI.matrix=old;GUI.EndGroup();}
        }
        static int Rows(float h) => Mathf.Clamp((int)((h-184)/35),2,6);
        static void Pager(float w,float y,int length,int rows)
        {
            int max=global::System.Math.Max(0,(length-1)/rows);page=Mathf.Clamp(page,0,max);
            if(Button(R(w-155,y,40,32),"‹",page>0))page--;
            Write(R(w-113,y,58,32),(page+1)+"/"+(max+1),middle,Ice);
            if(Button(R(w-56,y,44,32),"›",page<max))page++;
        }
        static void EnterPlayerStage()
        {
            ClearStage();duel=0;

        }
        static void PaintExit(float w,float h)
        {
            Fill(R(12,65,w-24,112),Card);
            Write(R(20,76,w-40,29),"Rời trận đấu hạng?",middle,Gold);
            Write(R(20,111,w-40,28),"Bỏ cuộc tính 1 trận thua và có thể tụt hạng.",middle,Ice);
            if(!string.IsNullOrEmpty(notice)) Write(R(19,179,w-38,30),notice,micro,Red);
            if(Button(R((w-272)/2,h-58,131,38),"Tiếp tục đấu")) exitPrompt=ExitKind.None;
            if(Button(R((w-272)/2+141,h-58,131,38),"Bỏ cuộc")) ConfirmExit();
        }
        static void Ladder(NroCup.State s,float w,float h)
        {
            int limit=NroCup.MaxLosses;
            Write(R(16,87,Mathf.Min(190,w/2),27),"Hạng của bạn: #"+s.rank,title,Gold);
            Write(R(w-161,87,145,27),"Thua hôm nay: "+s.losses+"/"+limit,text,s.losses>=limit?Red:Teal);
            if(!s.running){WaitingRoom(s,w,h);return;}
            bool blocked=s.losses>=limit;
            bool queued=Queued(s);
            Write(R(16,116,w-32,26),
                queued?"Đã vào hàng chờ · qua Sàn đấu để xem trận đang đánh.":
                blocked?"Đã thua 3 trận. Mở đấu lại lúc 00:00 giờ Việt Nam.":
                s.rank==1?"Hạng #1 không chủ động thách đấu, chỉ nhận lời thủ hạng.":
                s.rank<=15?"Top 15: thách đấu đối thủ cao hơn 1 hoặc 2 hạng.":"Ngoài top 15: thách đấu đối thủ cao hơn tối đa 3 hạng.",
                micro,blocked?Red:Ice);
            bool defense=s.rank==1;
            var rivals=!blocked&&!s.active&&!queued?(defense?NroCup.Defenders():NroCup.Rivals()):null;
            CacheRanks(s);
            int count=rivals==null?0:rivals.Length;
            for(int i=0;i<count&&i<3;i++){
                int rival=rivals[i];if(!Valid(s,rival))continue;
                float y=138+i*34; int rank=rankTable==null?-1:System.Array.IndexOf(rankTable,rival);
                Fill(R(12,y,w-24,32),Card);
                Write(R(19,y,70,32),rank<0?"–":"#"+(rank+1),middle,Gold);
                Write(R(92,y,w-199,32),Name(s,rival),text,Ice);
                if(Button(R(w-113,y,99,32),defense?"Nhận đấu":"Xếp hàng",syncReady)){
                    bool accepted=defense?NroCup.BeginDefense(rival,out notice):NroCup.BeginRanked(rival,out notice);
                    if(accepted){
                        var fresh=NroCup.Current;
                        if(fresh!=null && fresh.active && HasPlayerTape(fresh)) EnterPlayerStage();
                        else {tab=2;page=0;}
                    }
                    return;
                }
            }
            if(count==0&&!blocked&&!s.active&&!queued)
                Write(R(17,147,w-34,33),defense?"Chưa có AI xin thách đấu.":"Hiện không có đối thủ hợp lệ.",text,Ice);
            if(Button(R(13,h-67,138,34),queued?"Xem trong lúc chờ":"Sang sàn đấu",true,true)){tab=2;page=0;}
        }

        static void WaitingRoom(NroCup.State s,float w,float h)
        {
            Fill(R(12,122,w-24,105),Card);
            Write(R(20,130,w-40,32),s.sessionDay==s.day?"Phiên trước đã kết thúc":"Đại hội chưa bắt đầu",middle,Gold);
            Write(R(20,165,w-40,26),"Bắt đầu phiên 60 phút, AI đấu từng lượt 45 giây.",micro,Ice);
            Write(R(20,191,w-40,25),"Muốn lên sàn, chọn đối thủ rồi xếp hàng.",micro,Ice);
            if(Button(R((w-176)*.5f,h-74,176,40),"Bắt đầu thi đấu",syncReady))
            {
                if(NroCup.StartSession(out notice)){tab=2;page=0;}
            }
        }

        static bool Queued(NroCup.State s)=>s.queued>=0;
        static string Duration(int ms)
        {
            int seconds=(global::System.Math.Max(0,ms)+999)/1000;
            return (seconds/60).ToString("00")+":"+(seconds%60).ToString("00");
        }
        static int MatchMs(NroCup.State s)=>global::System.Math.Max(0,s.liveMs-s.boutStartMs);
        static void LiveFloor(NroCup.State s,float w,float h)
        {
            var m=s.matches!=null&&s.matches.Length>1?s.matches[1]:null;
            float top=109,bottom=h-86;
            if(!s.running){WaitingRoom(s,w,h);return;}
            Write(R(12,82,w*.53f,26),"● TRỰC TIẾP  /  PHIÊN "+s.sessionNo,micro,Teal);
            Write(R(w-164,82,155,26),"Phiên còn "+Duration(NroCup.SessionMs-s.liveMs),micro,Gold);
            if(s.boutKind==1&&Ready(s,m)){
                int ms=MatchMs(s);
                PaintLiveFight(s,m,w,top,bottom,ms);
                Write(R(14,top+35,w-28,18),NroCup.RemainingMatch(),middle,Gold);
                var banter=NroCup.LiveBanter(s,out int speaker);
                if(!string.IsNullOrEmpty(banter)&&(speaker==m.a||speaker==m.b))
                    Banter(w,top+54,speaker==m.a,banter);
            }else {
                PaintGround(w,top,bottom);
                Fill(R(17,top+7,w-34,30),Ink);
                Write(R(21,top+7,w-42,30),"Sàn đấu đang đổi lượt…",middle,Ice);
            }
            bool queued=Queued(s);
            if(queued){
                string name=Name(s,s.queued);
                string seat=s.queuedDefense?"Thủ hạng với ":"Chờ đấu với ";
                string status=seat+name+(s.queueWait>0?" · còn "+s.queueWait+" trận":" · sắp lên sàn");
                Write(R(15,h-70,w-133,32),status,micro,Teal);
                if(Button(R(w-116,h-70,104,34),"Hủy chờ",syncReady,true)) NroCup.CancelQueue(out notice);
            } else{
                Write(R(15,h-70,w-153,32),"Đang xem; AI đấu xong có thể đổi hạng.",micro,Teal);
                if(Button(R(w-135,h-70,123,34),"Chọn đối thủ",true,true)){tab=0;page=0;notice="";}
            }
        }
        static void Banter(float w,float y,bool left,string phrase)
        {
            float bw=global::System.Math.Min(184f,w*.43f),x=left?17:w-bw-17;
            Fill(R(x+1,y+2,bw,20),new Color(.03f,.04f,.07f,.70f));
            Fill(R(x,y,bw,19),new Color(.11f,.17f,.23f,.96f));
            Fill(R(x,y,2,19),left?Teal:Gold);
            Write(R(x+6,y,bw-9,19),phrase,micro,Ice);
        }
        static void PaintLiveFight(NroCup.State s,NroCup.Match m,float w,float top,float bottom,int ms)
        {
            int round=ms/NroCup.ExchangeMs, phase=ms%NroCup.ExchangeMs;
            bool animate=round<m.played&&phase>=3000&&phase<4310;
            PaintFight(s,m,w,top,bottom,animate?round:m.played,animate?(phase-3000)/1310f:1f,animate);
        }

        static void Rankings(NroCup.State s,float w,float h)
        {
            CacheRanks(s);
            if(seasonRanks){
                int rows=Rows(h),len=seasonTable.Length;
                for(int j=0;j<rows&&page*rows+j<len;j++){
                    int k=page*rows+j;var r=seasonTable[k];float y=85+j*35;
                    Fill(R(12,y,w-24,32),Card);Write(R(22,y,52,32),"#"+(k+1),middle,Gold);
                    Write(R(81,y,w-186,32),r.name,text,r.id==NroCup.PlayerId?Teal:Ice);
                    Write(R(w-102,y,90,32),r.points+" điểm",text,Ice);
                }
                if(len==0)Write(R(14,96,w-28,36),"Điểm mùa cập nhật sau lần chốt hạng đầu tiên.",middle,Ice);
                if(Button(R(14,h-75,135,32),"Xem BXH kỳ này",true,true)){seasonRanks=false;page=0;}
                Pager(w,h-75,len,rows);return;
            }
            var ranks=rankTable;if(ranks==null)return;
            int n=Rows(h);int top=page*n;int me=NroCup.Mine();
            for(int j=0;j<n&&top+j<ranks.Length;j++){
                int i=ranks[top+j]; if(!Valid(s,i))continue;var f=s.entrants[i];float y=85+j*35;
                Fill(R(12,y,w-24,32),Card);Write(R(21,y,53,32),"#"+(top+j+1),middle,Gold);
                Write(R(82,y,w-180,32),f.name+(i==me?"  (bạn)":""),text,i==me?Teal:Ice);
                Write(R(w-97,y,83,32),f.wins+" thắng",text,Ice);
            } 
            if(Button(R(14,h-75,135,32),"Xem BXH cả mùa",true,true)){seasonRanks=true;page=0;}
            Pager(w,h-75,ranks.Length,n);
        }
        static void Honors(NroCup.State s,float w,float h)
        {
            int count=s.history==null?0:s.history.Length,n=Rows(h);
            for(int j=0;j<n&&j+page*n<count;j++){
                var f=s.history[count-1-(j+page*n)];if(f==null)continue;float y=86+j*35;
                Fill(R(12,y,w-24,32),Card);Write(R(21,y,103,32),"Mùa "+f.season,middle,Gold);
                Write(R(130,y,w-149,32),f.name,text,Ice);
            }
            if(count==0)Write(R(18,100,w-36,48),"Chưa có mùa nào khép lại.",middle,Ice);
            Write(R(14,h-76,w-172,34),NroCup.SeasonDays+" ngày / mùa",text,Teal);Pager(w,h-75,count,n);
        }
        static void Rewards(NroCup.State s,float w,float h)
        {
            float y=85,step=Mathf.Min(29,(h-168)/6);
            Write(R(16,y,w-32,step),"20:00 mỗi tối · giờ Việt Nam",title,Gold);y+=step;
            Write(R(16,y,w-32,step),"Top 1: 300 ngọc   •   Top 2–5: 100   •   Top 6–10: 50",micro,Ice);y+=step;
            Write(R(16,y,w-32,step),"Hạng #"+s.rank+" · trận hạng hoàn thành hôm nay: "+s.completed,text,Teal);y+=step;
            Write(R(16,y,w-32,step),"Cần hoàn thành ít nhất 1 trận hạng trước 20:00 trong ngày.",micro,Ice);y+=step;
            Write(R(16,y,w-32,step),"Chốt tiếp: "+NroCup.NextPayout(),micro,Ice);y+=step;
            if(s.lastPayDay>0)Write(R(16,y,w-32,step),"Lần chốt trước: "+(s.lastPayRank>0?"#"+s.lastPayRank:"Không đủ điều kiện")+" · "+s.lastPayAmount+" ngọc",micro,Ice);
            if(Button(R(15,h-76,Mathf.Min(298,w-30),37),"Nhận "+s.pending+" ngọc xanh",syncReady&&s.pending>0))NroCup.Claim(out notice);
        }
        static readonly int[] Frames={0,7,15,17};
        static int At(int[] a,int ix,int fallback)
        {return a!=null&&ix>=0&&ix<a.Length?a[ix]:fallback;}
        static int Hp(int[] log,int i)=>Mathf.Clamp(At(log,i,100),0,100);
        static void PaintStage(NroCup.State s,float w,float h)
        {
            if(!HasPlayerTape(s)){ClearStage();return;}
            var m=s.matches[0];
            bool mine=s.active && s.boutKind==2;
            int ms=MatchMs(s),phase=ms%NroCup.ExchangeMs;
            float top=49,bottom=h-107;
            if(mine){
                PaintLiveFight(s,m,w,top,bottom,ms);
                Write(R(18,top+35,w-36,22),NroCup.RemainingMatch(),middle,Gold);
                var banter=NroCup.LiveBanter(s,out int speaker);
                if(!string.IsNullOrEmpty(banter)&&(speaker==m.a||speaker==m.b))Banter(w,top+58,speaker==m.a,banter);
            }else PaintFight(s,m,w,top,bottom,m.played,1,false);
            string line=!syncReady&&!mine?"Đang lưu kết quả chính thức…":mine?(phase>=3000?"Đang giao đòn · chuẩn bị hiệp kế":
                s.choice>=0?"Đã chọn "+Actions[Mathf.Clamp(s.choice,0,2)]+" cho hiệp "+(ms/NroCup.ExchangeMs+1):
                "Chọn Đấm, Chưởng hoặc Né") : m.draw?"Hòa · giữ nguyên hạng":
                m.walkover?"Trận kết thúc do bỏ cuộc hoặc hết giờ":
                m.winner>=0?"Chiến thắng: "+Name(s,m.winner):"Không có kết quả";
            Write(R(12,bottom,w-24,27),line,middle,mine?Ice:Gold);
            if(!syncReady) Write(R(12,bottom+26,w-24,23),"Chưa đồng bộ được dữ liệu. Chờ lưu trước khi đấu tiếp.",micro,Red);
            else if(!string.IsNullOrEmpty(notice)) Write(R(12,bottom+26,w-24,23),notice,micro,Ice);
            else if(mine) Write(R(12,bottom+26,w-24,23),"Đòn khắc chế: Đấm > Chưởng > Né > Đấm.",micro,Ice);
            if(Button(R(12,h-52,77,39),"‹ Trở lại",true,true)){
                if(mine) RequestExit(s,ExitKind.Ladder);
                else {ClearStage();tab=page=0;}
                return;
            }
            if(mine){
                float gap=4,bw=(w-110)/3;
                for(int k=0;k<3;k++)if(Button(R(97+k*(bw+gap),h-52,bw,39),Actions[k],syncReady && phase<3000 && s.choice<0)){
                    NroCup.Fight(0,k,out notice);
                    // Don't dismiss a failed live choice. It must not expose another rival.
                    return;
                }
            }
        }
        static void PaintFight(NroCup.State s,NroCup.Match m,float w,float top,float bottom,int i,float t,bool animate)
        {
            int pa=animate?At(m.attacksA,i,0):0,pb=animate?At(m.attacksB,i,0):0;
            int hpIndex=i-(t<.57f||!animate?1:0);
            int hpA=Hp(m.hpA,hpIndex),hpB=Hp(m.hpB,hpIndex);
            PaintGround(w,top,bottom);
            FighterBars(w,top,s,m,hpA,hpB);
            float y=top+(bottom-top)*.83f;float sx=w*.25f,ex=w*.75f;
            float span=ex-sx;
            float ax=sx,bx=ex,ay=y,by=y;
            int poseA=0,poseB=0;
            if(animate){
                // Charge, contact and recovery use the recorded actions, HP and direction.
                float approach=Mathf.Sin(Mathf.Clamp01((t-.16f)/.64f)*Mathf.PI);
                float dodge=Mathf.Sin(Mathf.Clamp01((t-.27f)/.54f)*Mathf.PI);
                // Close the full distance if only one fighter is throwing a punch.
                ax+=(pa==0?(pb==0?.42f:.83f)*span*approach:pa==2?-.075f*span*dodge:0);
                bx-=(pb==0?(pa==0?.42f:.83f)*span*approach:pb==2?-.075f*span*dodge:0);
                ay-=pa==2?25*dodge:0;by-=pb==2?25*dodge:0;
                float recoil=(t>=.56f&&t<=.8f)?Mathf.Sin((t-.56f)/.24f*Mathf.PI):0;
                if(Hp(m.hpA,i)<Hp(m.hpA,i-1))ax-=8*recoil;
                if(Hp(m.hpB,i)<Hp(m.hpB,i-1))bx+=8*recoil;
                poseA=t<.25f?1:t<.63f?(pa==2?1:2):3;
                poseB=t<.25f?1:t<.63f?(pb==2?1:2):3;
                if(pa==1)Blast(ax,bx,ay-30,by-30,t,Teal);
                if(pb==1)Blast(bx,ax,by-26,ay-26,t,Gold);
            }
            float size=Mathf.Clamp((bottom-top-46)*.62f,44,82);
            PaintSprite(s,m.a,0,ax,ay,1,poseA,size);PaintSprite(s,m.b,1,bx,by,-1,poseB,size);
            if(animate&&t>=.54f&&t<.85f){
                float pulse=Mathf.Sin((t-.54f)/.31f*Mathf.PI);
                if(Hp(m.hpA,i)<Hp(m.hpA,i-1))Spark(ax,ay-size*.55f,pulse,Gold);
                if(Hp(m.hpB,i)<Hp(m.hpB,i-1))Spark(bx,by-size*.55f,pulse,Teal);
            }
        }
        static void PaintGround(float w,float y,float bottom)
        {
            Rect zone=R(11,y,w-22,bottom-y);
            Fill(zone,new Color(.12f,.22f,.30f));
            if(Event.current.type!=EventType.Repaint)return;
            var bg=NroArenaArt.Backdrop;
            if(bg!=null) GUI.DrawTexture(zone,bg,ScaleMode.ScaleAndCrop,false);
            else{
                Fill(R(11,y+zone.height*.40f,w-22,zone.height*.36f),new Color(.20f,.31f,.39f));
                Fill(R(11,y+zone.height*.76f,w-22,zone.height*.24f),new Color(.25f,.36f,.39f));
            }
            Fill(R(11,bottom-13,w-22,2),Gold);
        }
        static void FighterBars(float w,float y,NroCup.State s,NroCup.Match m,int hpA,int hpB)
        {
            float bw=(w-55)/2;
            for(int k=0;k<2;k++){
                float x=k==0?17:w-17-bw;int ix=k==0?m.a:m.b,hp=k==0?hpA:hpB;Color accent=k==0?Teal:Gold;
                Fill(R(x,y+4,bw,30),Ink);
                Write(R(x+5,y+4,bw-46,22),Name(s,ix),micro,Ice);
                Write(R(x+bw-40,y+4,39,22),hp+"%",micro,accent);
                Fill(R(x+3,y+26,(bw-6)*hp/100,5),accent);
            }
        }
        static void Blast(float x,float end,float y,float ey,float t,Color color)
        {
            if(t<.21f||t>.61f)return;
            float p=Mathf.Clamp01((t-.32f)/.26f),a=Mathf.Lerp(x,end,p),b=Mathf.Lerp(y,ey,p);
            int dir=end>=x?1:-1;
            Fill(R(dir>0?a-21:a,b-2,21,4),color);Fill(R(a-7,b-5,14,10),color);Fill(R(a-4,b-3,8,6),Color.white);
        }
        static void Spark(float x,float y,float k,Color color)
        {
            for(int i=0;i<8;i++){float a=i*Mathf.PI/4,r=6+12*k; 
                Fill(R(x+Mathf.Cos(a)*r-2,y+Mathf.Sin(a)*r-2,4,4),color);}
            Fill(R(x-7*k,y-2,14*k,4),Color.white);Fill(R(x-2,y-7*k,4,14*k),Color.white);
        }
        static bool Part(int id)=>GameScr.parts!=null&&id>=0&&id<GameScr.parts.Length&&GameScr.parts[id]!=null&&GameScr.parts[id].pi!=null;
        static Char Build(NroCup.State s,int idx)
        {
            var f=s.entrants[idx]; int look=(f.look&int.MaxValue)%9,g=look%3;
            int hd=CreateCharScr.hairIDOld[g][look/3],b=Part(f.body)?f.body:CreateCharScr.defaultBody[g],l=Part(f.leg)?f.leg:CreateCharScr.defaultLeg[g];
            if(idx==NroCup.Mine()){var p=Char.myCharz();if(p!=null&&Part(p.head)&&Part(p.body)&&Part(p.leg)){hd=p.head;b=p.body;l=p.leg;g=p.cgender;}}
            if(!Part(hd)||!Part(l)||!Part(b))return null;
            return new Char{ cName=f.name, head=hd,body=b,leg=l,cgender=g,bag=-1,statusMe=1,cHP=100,cHPFull=100};
        }
        static void PaintSprite(NroCup.State s,int idx,int k,float x,float y,int dir,int pose,float height)
        {
            if(Event.current.type!=EventType.Repaint)return;
            if(spriteKeys[k]!=idx){sprites[k]=Build(s,idx);spriteKeys[k]=idx;}
            var sp=sprites[k];Fill(R(x-height*.23f,y-2,height*.46f,4),new Color(.05f,.08f,.13f,.65f));
            if(sp==null){
                // Parts may still be loading on a stripped mobile build; preserve the duel silhouette.
                Color c=k==0?Teal:Gold;float p=height/22;
                Fill(R(x-3*p,y-20*p,6*p,5*p),c);Fill(R(x-4*p,y-16*p,8*p,9*p),c);
                Fill(R(x-4*p,y-8*p,3*p,8*p),c);Fill(R(x+p,y-8*p,3*p,8*p),c);
                Fill(R(dir>0?x:x-8*p,y-14*p,pose==2?8*p:5*p,2*p),Ice);return;
            }
            int z=global::System.Math.Max(1,mGraphics.zoomLevel);float fac=height/(34f*z);var previous=GUI.matrix;
            try{GUIUtility.ScaleAroundPivot(new Vector2(fac,fac),new Vector2(x,y));sp.paintCharBody(brush,Mathf.RoundToInt(x/z),Mathf.RoundToInt(y/z),dir,Frames[Mathf.Clamp(pose,0,3)],false);}
            finally{GUI.matrix=previous;}
        }
    }
}
CS_NRO_MANUAL_NroCupUi
