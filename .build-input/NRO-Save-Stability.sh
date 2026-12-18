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
