#!/usr/bin/env bash
set -euo pipefail
root="${1:-$HOME/Downloads/NRO-codex-ios-offline-515mb/unity}"
cd "$root"
test -f Assets/Scenes/NROL.unity || { echo 'Khong tim thay Game1'; exit 1; }
test ! -f Temp/UnityLockfile || { echo 'Hay dong Unity Editor truoc.'; exit 1; }
if grep -q 'class SpiritArt' Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs && grep -q 'UpgradeRates' Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs; then
 echo "Da cai ban nay"; exit 0
fi
backup="$(cd .. && pwd)/NRO-spirit-backup-$(date +%Y%m%d-%H%M%S)-$$"
mkdir "$backup"
echo "Backup: $backup"
files=(
Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
Assets/Scripts/Assembly-CSharp/Game1/SmallImage.cs

)
for f in "${files[@]}"; do
  mkdir -p "$backup/old/$(dirname "$f")" "$backup/new/$(dirname "$f")"
  cp "$f" "$backup/old/$f"
  sed 's/\r$//' "$f" > "$backup/new/$f"
done
(
cd "$backup/new"
git apply --whitespace=nowarn - <<'PATCH'
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
index ae6cd93..98e8ab0 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/LocalTraining.cs
@@ -905,4 +905,7 @@ namespace Game1
             NpcTemplate definition = Npc.arrNpcTemplate[npcId];
             var actions = new MyVector();
+            if (currentMap.id == 5 && npcId == 13)
+                actions.addElement(new Command("Đồ Thiên Sứ", economy.OpenAngels));
+            if (npcId == 72) actions.addElement(new Command("Cánh & Pet tu tiên", economy.OpenSpirits));
             campaign.AddNpcActions(actions, npcId);
             if (npcId == 21)
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
index 0445815..dad8b29 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineAccessories.cs
@@ -70,4 +70,215 @@ namespace Game1
 
 
+        private const int SpiritStart=26000, SpiritIcon=32601;
+        private const int SpiritStore=8001, AngelStore=8002;
+        internal void OpenSpirits() => Shop(SpiritStore);
+        internal void OpenAngels() => Shop(AngelStore);
+
+        private static void InstallSpirits(OfflineAdventureData.Shops shop)
+        {
+            var products=shop.items.ToList();
+            var goods=shop.offers.ToList();
+            string[] names={"Thiên Dực Thanh Ngọc","Hỏa Dực Kim Ô","Kiếm Dực Tử Tiêu","Hồ Ly Nguyệt Bạch","Thanh Long Vân Hải","Chu Tước Xích Diễm"};
+            string[] lore={"Lông vũ kết từ sương ngọc.","Lửa mặt trời phủ lên từng lớp cánh.","Lưỡi kiếm tím đan thành đôi cánh.",
+                "Linh hồ năm đuôi mang chuông vàng.","Rồng ngọc uốn mình giữa tầng mây.","Chim lửa mang theo tàn nắng."};
+            for(int k=0;k<6;k++)
+            {
+                bool wing=k<3;
+                products.Add(new OfflineAdventureData.Product { id=SpiritStart+k, type=wing?11:72, gender=3,
+                    name=names[k], description=lore[k]+" Dùng cho sư phụ hoặc đệ tử.", icon=SpiritIcon+k, part=-1, power=0, stack=false });
+                int style=k%3;
+                goods.Add(new OfflineAdventureData.Offer { id=310000+k, item=SpiritStart+k, npc=SpiritStore,
+                    tab=wing?81:82, category=wing?"Cánh tiên":"Linh thú", price=10000,
+                    options=new[] {
+                        new OfflineAdventureData.Option { id=50,value=style==1?15:10 },
+                        new OfflineAdventureData.Option { id=77,value=style==0?20:10 },
+                        new OfflineAdventureData.Option { id=103,value=style==2?20:10 }
+                    }});
+            }
+            foreach(var original in shop.offers.Where(o=>o.npc==56 && o.item>=1048 && o.item<=1062).OrderBy(o=>o.item))
+            {
+                goods.Add(new OfflineAdventureData.Offer {id=320000+original.item,item=original.item,
+                    npc=AngelStore,tab=original.tab,category=original.category,price=10000,options=original.options});
+            }
+            shop.items=products.ToArray();
+            shop.offers=goods.ToArray();
+        }
+
+        internal static bool DrawSpiritIcon(mGraphics g,int id,int x,int y)
+        {
+            if(id<SpiritIcon || id>=SpiritIcon+6) return false;
+            SpiritArt.Paint(g,id-SpiritIcon,x,y,1,true);
+            return true;
+        }
+
+        private sealed class SpiritFlight
+        {
+            private UnityEngine.Vector2 position;
+            private float seen = -999f;
+            internal void Follow(mGraphics g,int k,int x,int y,int dir)
+            {
+                var target = new UnityEngine.Vector2(x-dir*29, y-46);
+                float now=LocalTraining.Focus.Clock;
+                if (now-seen>.22f || now<seen || (position-target).sqrMagnitude>6400)
+                    position=target;
+                else
+                    position=UnityEngine.Vector2.Lerp(position,target,1f-UnityEngine.Mathf.Exp(-12f*(now-seen)));
+                seen=now;
+                SpiritArt.Paint(g,k,UnityEngine.Mathf.RoundToInt(position.x),UnityEngine.Mathf.RoundToInt(position.y),dir);
+            }
+        }
+        private readonly SpiritFlight playerSpirit=new SpiritFlight(), discipleSpirit=new SpiritFlight();
+        private bool PaintSpirits(Item[] equipment,mGraphics g,int x,int y,int dir)
+        {
+            if(equipment==null || equipment.Length<=PetSlot) return false;
+            int petId=(equipment[PetSlot]?.template?.id ?? 0)-SpiritStart;
+            int wingId=(equipment[BackSlot]?.template?.id ?? 0)-SpiritStart;
+            bool wing=wingId>=0 && wingId<3;
+            if(wing) SpiritArt.Paint(g,wingId,x,y-17,dir);
+            if(petId>=3 && petId<6)
+            {
+                bool onDisciple = equipment==discipleGear;
+                Char wearer=onDisciple ? Char.myPetz() : player;
+                if(wearer!=null && x==wearer.cx && global::System.Math.Abs(y-wearer.cy)<15)
+                    (onDisciple ? discipleSpirit : playerSpirit).Follow(g,petId,x,y,dir);
+                else SpiritArt.Paint(g,petId,x-dir*23,y-35,dir);
+            }
+            return wing;
+        }
+
+        // Compact animated pixel art. Generate each size-independent frame once on demand.
+        private static class SpiritArt
+        {
+            const int W=200,H=144;
+            static readonly UnityEngine.Texture2D[,] cache = new UnityEngine.Texture2D[6,12];
+            static UnityEngine.Color32[] data;
+            static void Dot(int x,int y,int rgb)
+            {
+                x+=100; y=79-y;
+                if (x<0 || y<0 || x>=W || y>=H) return;
+                data[y*W+x]=new UnityEngine.Color32((byte)(rgb>>16),(byte)(rgb>>8),(byte)rgb,255);
+            }
+            static void Disc(int x,int y,int radius,int color)
+            {
+                for(int a=-radius;a<=radius;a++)
+                    for(int b=-radius;b<=radius;b++)
+                        if(a*a+b*b<=radius*radius) Dot(x+a,y+b,color);
+            }
+            static void Lance(int x,int y,int u,int v,int r,int color)
+            {
+                int n=UnityEngine.Mathf.Max(1,UnityEngine.Mathf.Max(global::System.Math.Abs(u-x),global::System.Math.Abs(v-y)));
+                for(int i=0;i<=n;i++) Disc(x+(u-x)*i/n,y+(v-y)*i/n,r*(n-i)/n,color);
+            }
+            static int Wave(float a,float b) => UnityEngine.Mathf.RoundToInt(UnityEngine.Mathf.Sin(a)*b);
+            static void Wing(int k,float t)
+            {
+                int edge=k==0?0x103853:k==1?0x6D152F:0x30234F;
+                int baseCol=k==0?0x147C9A:k==1?0xCD3924:0x644EB8;
+                int tip=k==0?0x5FFFF1:k==1?0xFFAD32:0xCCA6FF;
+                for(int s=-1;s<=1;s+=2)
+                {
+                    for(int j=7;j>=0;j--)
+                    {
+                        int x=s*(83-j*6+Wave(t+j*.22f,5)), y=-47+j*10+Wave(t+j*.23f,9);
+                        int ax=s*(24-j*2),ay=-12+j*3;
+                        if(k==2) { x-=s*8; y-=8; }
+                        Lance(ax,ay,x,y,9,edge);
+                        Lance(ax,ay,x-s*3,y+1,7,baseCol);
+                        Lance(ax,ay-3,x-s*3,y,4,tip);
+                        Lance(ax,ay-4,x-s*4,y,1,0xFFFDEA);
+                        if(k==2) Lance(ax-s*6,ay-5,ax+s*9,ay+1,2,0xFFD573);
+                        if(j%2==0) Disc(x+s*3,y-3,1,0xFFFABD);
+                    }
+                    Lance(0,4,s*39,-24,8,edge);
+                    Lance(0,1,s*40,-25,5,0xF2BD50);
+                    Lance(0,0,s*36,-24,3,0xFFF9CE);
+                    for(int j=0;j<4;j++) Lance(s*(10+j*4),-3-j*3,s*(17+j*5),-31-j*3+Wave(t,4),4,tip);
+                }
+            }
+            static void Beast(int k,float t)
+            {
+                const int ink=0x222040, gold=0xFFB43F,white=0xFFF8DB;
+                if(k==3)
+                {
+                    for(int j=0;j<5;j++)
+                    {
+                        int u=-31+j*4,v=12-j*8+Wave(t+j*.54f,4);
+                        Lance(-9,5,u,v,7,ink); Lance(-10,5,u,v,6,0xCDB8FF);
+                        Lance(-15,4,u,v,4,white);
+                    }
+                    Disc(-4,6,10,ink); Disc(-4,6,8,white);
+                    for(int s=-1;s<=1;s+=2)
+                    {
+                        Lance(7+s*7,-10,7+s*13,-26,6,ink);
+                        Lance(7+s*7,-11,7+s*13,-24,4,0xFB91C9);
+                        Disc(-3+s*6,15,3,0xAA7DE4);
+                    }
+                    Disc(7,-3,13,ink); Disc(7,-3,11,white);
+                    Lance(-2,-5,5,-2,2,ink); Lance(16,-5,10,-2,2,ink);
+                    Lance(7,-11,7,-5,2,0xC82365); Disc(7,2,1,ink);
+                    Disc(6,10,3,gold); Disc(6,10,1,white);
+                }
+                else if(k==4)
+                {
+                    for(int i=0;i<42;i++)
+                    {
+                        int x=i-29,y=Wave(i*.15f+t,7)+5-i/8,r=2+i/9;
+                        if(i%5==0) Lance(x,y-r,x-5,y-r-6,2,gold);
+                        Disc(x,y,r+1,ink); Disc(x,y,r,0x26B5A1); Disc(x,y+2,r/2,0xB3FFD3);
+                    }
+                    int h=Wave(t+6.15f,7);
+                    Lance(12,h-5,0,h-21,3,gold); Lance(15,h-5,14,h-21,2,gold);
+                    Lance(9,h-2,-7,h-10,5,0x57EBEC);
+                    Disc(14,h,9,ink);Disc(14,h,8,0x4CF6D8);
+                    Disc(21,h+4,5,ink); Disc(21,h+4,4,white);
+                    Lance(10,h-4,19,h-1,2,ink);Disc(16,h-1,1,gold);
+                    Lance(20,h+6,5,h+15,1,gold);
+                }
+                else
+                {
+                    for(int j=0;j<5;j++) Lance(-4,4,-29+j*4,13+j*3+Wave(t+j,5),4,j%2==0?gold:0xF94728);
+                    for(int s=-1;s<=1;s+=2)
+                        for(int j=0;j<6;j++)
+                        {
+                            int x=s*(32-j*3),y=-14+j*4+Wave(t,14);
+                            Lance(0,0,x,y,6,0xA22139); Lance(0,-2,x,y-1,4,j%2==0?gold:0xFF5833);
+                        }
+                    Disc(0,3,8,ink);Disc(0,3,7,0xFF562A);Disc(3,5,4,gold);
+                    Lance(5,-8,-6,-20,4,gold);Disc(7,-7,7,ink);Disc(7,-7,6,0xFF7A29);
+                    Lance(12,-6,21,-4,3,gold);Disc(9,-8,2,ink);Dot(10,-9,white);
+                }
+            }
+            static UnityEngine.Texture2D Frame(int k,int f)
+            {
+                if(cache[k,f]!=null) return cache[k,f];
+                data=new UnityEngine.Color32[W*H];
+                float t=f*UnityEngine.Mathf.PI/6;
+                if(k<3) Wing(k,t); else Beast(k,t);
+                var tex=new UnityEngine.Texture2D(W,H,UnityEngine.TextureFormat.RGBA32,false);
+                tex.filterMode=UnityEngine.FilterMode.Point;
+                tex.wrapMode=UnityEngine.TextureWrapMode.Clamp;
+                tex.SetPixels32(data);tex.Apply(false,true);data=null;
+                cache[k,f]=tex;
+                return tex;
+            }
+            internal static void Paint(mGraphics g,int k,int x,int y,int side,bool icon=false)
+            {
+                if (UnityEngine.Event.current==null || UnityEngine.Event.current.type!=UnityEngine.EventType.Repaint) return;
+                float z=mGraphics.zoomLevel;
+                int f=icon?0:(GameCanvas.gameTick/4)%12;
+                if(k>=3 && !icon) y+=Wave(f*UnityEngine.Mathf.PI/6,2);
+                float scale=z*(icon?(k < 3 ? .136f : .32f):.5f);
+                var pos=new UnityEngine.Vector2((x+g.getTranslateX())*z,(y+g.getTranslateY())*z);
+                var color=UnityEngine.GUI.color; var matrix=UnityEngine.GUI.matrix;
+                try
+                {
+                    UnityEngine.GUI.color=UnityEngine.Color.white;
+                    if(side<0) UnityEngine.GUIUtility.ScaleAroundPivot(new UnityEngine.Vector2(-1,1),pos);
+                    UnityEngine.GUI.DrawTexture(new UnityEngine.Rect(pos.x-100*scale,pos.y-80*scale,W*scale,H*scale),Frame(k,f));
+                }
+                finally {UnityEngine.GUI.color=color;UnityEngine.GUI.matrix=matrix;}
+            }
+        }
+
         internal void ShowExtras()
         {
@@ -75,4 +286,5 @@ namespace Game1
             list.addElement(new Command("Bùa 1 tháng", () => Shop(21, 16)));
             list.addElement(new Command("Bùa đang dùng", ShowCharms));
+            list.addElement(new Command("Cánh & Pet tu tiên",OpenSpirits));
             list.addElement(new Command("Shop đeo lưng", () => Shop(72, 41)));
             list.addElement(new Command("Shop linh thú", () => Shop(72, 42)));
@@ -104,4 +316,6 @@ namespace Game1
             int type = item.template.type;
             if (type >= 0 && type <= 5) return type;
+            if (item.template.id >= SpiritStart && item.template.id < SpiritStart+6)
+                return item.template.id < SpiritStart+3 ? BackSlot : PetSlot;
             if (!accessories.ContainsKey(item.template.id)) return -1;
             if (type == 11) return BackSlot;
@@ -169,4 +383,5 @@ namespace Game1
         internal void PaintBack(mGraphics graphics, int x, int y, int direction)
         {
+            if (PaintSpirits(player.arrItemBody,graphics,x,y,direction)) return;
             Item item = player.arrItemBody[BackSlot];
             if (item == null || !accessories.TryGetValue(item.template.id, out Accessory look)) return;
@@ -317,4 +532,5 @@ namespace Game1
         internal void PaintDiscipleBack(mGraphics graphics, int x, int y, int direction)
         {
+            if (PaintSpirits(discipleGear,graphics,x,y,direction)) return;
             Item item = discipleGear == null ? null : discipleGear[BackSlot];
             if (item == null || !accessories.TryGetValue(item.template.id, out Accessory look)) return;
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
index 7409e4e..2b9a545 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineEconomy.cs
@@ -58,4 +58,5 @@ namespace Game1
                 shopData.offers = shopData.offers.Concat(new[] { pack }).ToArray();
             }
+            InstallSpirits(shopData);
             offers = shopData.offers.ToDictionary(offer => offer.id);
             orderedOffers = shopData.offers.ToArray();
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
index 5a4b39d..ddce73e 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGear.cs
@@ -121,4 +121,7 @@ namespace Game1
         }
 
+        private static readonly int[] UpgradeRates = { 80, 65, 50, 35, 20, 10, 5 };
+        internal static int UpgradeChance(GearProgress state) =>
+            state.level >= MaxGearLevel ? 0 : UpgradeRates[state.level];
         internal static int UpgradeCost(GearProgress state) => 10 * (state.level + 1);
         private static readonly int[] SocketRates = { 95, 85, 70, 55, 40, 25, 10 };
@@ -142,4 +145,10 @@ namespace Game1
             if (wallet.gems < cost) return "Thiếu Ngọc Xanh.";
             wallet.gems -= cost;
+            if (UnityEngine.Random.Range(0,100) >= UpgradeChance(state))
+            {
+                UpdateBalance();
+                LocalTraining.Save();
+                return "Cường hóa hụt, mất " + cost + " ngọc. Giữ nguyên cấp, lỗ và sao.";
+            }
             state.level++;
             FinishGearChange(slot);
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
index 0e99388..6468216 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/OfflineGearScreen.cs
@@ -190,7 +190,8 @@ namespace Game1
             int second = footer - 24;
             Button(g, x + 4, first, half, 21, state.level < OfflineEconomy.MaxGearLevel
-                ? "Nâng · " + OfflineEconomy.UpgradeCost(state) : "Tối đa +7", Blush,
+                ? "Nâng " + OfflineEconomy.UpgradeChance(state) + "%" : "Tối đa +7", Blush,
                 OfflineEconomy.CanUpgrade(slot.item) && state.level < OfflineEconomy.MaxGearLevel
-                    ? (Action)(() => Ask("Cường hóa món này?", () => economy.Upgrade(slot))) : null);
+                    ? (Action)(() => Ask("Nâng lên +" + (state.level + 1) + ": " + OfflineEconomy.UpgradeChance(state) +
+                        "%. Tốn " + OfflineEconomy.UpgradeCost(state) + " ngọc. Hụt giữ nguyên cấp, lỗ và sao.", () => economy.Upgrade(slot))) : null);
             Button(g, right, first, half, 21, state.sockets < OfflineEconomy.MaxSockets
                 ? "Đục · " + OfflineEconomy.SocketCost(state) : "Đủ 7 lỗ", Lavender,
diff --git a/Assets/Scripts/Assembly-CSharp/Game1/SmallImage.cs b/Assets/Scripts/Assembly-CSharp/Game1/SmallImage.cs
index dd4ff18..d9007c3 100644
--- a/Assets/Scripts/Assembly-CSharp/Game1/SmallImage.cs
+++ b/Assets/Scripts/Assembly-CSharp/Game1/SmallImage.cs
@@ -210,4 +210,5 @@ namespace Game1
             if (LocalTraining.IsPlaying)
             {
+                if (OfflineEconomy.DrawSpiritIcon(g,id,x,y)) return;
                 OfflineImage(id)?.paint(g, transform, x, y, anchor);
                 return;
PATCH

)
rollback() {
  for f in "${files[@]}"; do cp "$backup/old/$f" "$f"; done
}
trap rollback EXIT
for f in "${files[@]}"; do cp "$backup/new/$f" "$f"; cmp "$backup/new/$f" "$f"; done
trap - EXIT
echo "HOAN THANH - Pet + Canh + Thien Su + Cuong hoa Game1 - Mo Assets/Scenes/NROL.unity"
