#!/usr/bin/env bash
set -euo pipefail

MDK_URL="https://maven.minecraftforge.net/net/minecraftforge/forge/1.20.1-47.3.0/forge-1.20.1-47.3.0-mdk.zip"
curl -fL --retry 3 -o mdk.zip "$MDK_URL"
mkdir mdk && unzip -q mdk.zip -d mdk
cp -rn mdk/. .
rm -rf mdk mdk.zip

grep -rl "examplemod" --include="*.gradle" --include="*.properties" --include="*.toml" . | xargs -r sed -i 's/examplemod/divineartifacts/g' || true
sed -i 's/^mod_version=.*/mod_version=1.7.1/' gradle.properties || true

rm -rf src/main/java
mkdir -p src/main/java/com/example/divineartifacts/mixin

cat > build.gradle.new <<'EOF'
buildscript {
    repositories { maven { url = 'https://repo.spongepowered.org/repository/maven-public/' } }
    dependencies { classpath 'org.spongepowered:mixingradle:0.7.38' }
}
EOF
cat build.gradle >> build.gradle.new
cat >> build.gradle.new <<'EOF'

apply plugin: 'org.spongepowered.mixin'
repositories {
    maven {
        url = 'https://repo.spongepowered.org/repository/maven-public/'
        content { includeGroup 'org.spongepowered' }
    }
}
mixin {
    add sourceSets.main, 'divineartifacts.refmap.json'
    config 'divineartifacts.mixins.json'
}
dependencies {
    annotationProcessor 'org.spongepowered:mixin:0.8.5:processor'
}
jar {
    manifest {
        attributes 'MixinConfigs': 'divineartifacts.mixins.json'
    }
}
EOF
mv build.gradle.new build.gradle

cat > src/main/java/com/example/divineartifacts/DivineArtifacts.java <<'EOF'
package com.example.divineartifacts;

import net.minecraft.world.item.CreativeModeTabs;
import net.minecraft.world.item.Item;
import net.minecraftforge.event.BuildCreativeModeTabContentsEvent;
import net.minecraftforge.eventbus.api.IEventBus;
import net.minecraftforge.fml.common.Mod;
import net.minecraftforge.fml.javafmlmod.FMLJavaModLoadingContext;
import net.minecraftforge.registries.DeferredRegister;
import net.minecraftforge.registries.ForgeRegistries;
import net.minecraftforge.registries.RegistryObject;

@Mod(DivineArtifacts.MODID)
public class DivineArtifacts {
    public static final String MODID = "divineartifacts";
    public static final DeferredRegister<Item> ITEMS = DeferredRegister.create(ForgeRegistries.ITEMS, MODID);
    public static final RegistryObject<Item> BLADE = ITEMS.register("annihilation_blade",
            () -> new AnnihilationBladeItem(new Item.Properties().stacksTo(1).fireResistant()));

    public DivineArtifacts() {
        IEventBus bus = FMLJavaModLoadingContext.get().getModEventBus();
        ITEMS.register(bus);
        bus.addListener(this::tab);
    }

    private void tab(BuildCreativeModeTabContentsEvent e) {
        if (e.getTabKey() == CreativeModeTabs.COMBAT) e.accept(BLADE.get());
    }
}
EOF

cat > src/main/java/com/example/divineartifacts/BladeUtil.java <<'EOF'
package com.example.divineartifacts;

import com.example.divineartifacts.mixin.EntityAccessor;
import com.example.divineartifacts.mixin.LivingEntityAccessor;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.EntityType;
import net.minecraft.world.entity.LightningBolt;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import net.minecraft.world.level.Level;
import net.minecraft.world.phys.Vec3;
import net.minecraftforge.entity.PartEntity;

public final class BladeUtil {
    private static final ThreadLocal<Boolean> EX = ThreadLocal.withInitial(() -> false);

    private BladeUtil() {}

    // 登录/构造阶段安全判断：任何异常都当作未持有
    public static boolean holding(Player p) {
        if (p == null) return false;
        try {
            if (p.level() == null || p.isRemoved()) return false;
            return p.getMainHandItem().getItem() instanceof AnnihilationBladeItem
                    || p.getOffhandItem().getItem() instanceof AnnihilationBladeItem;
        } catch (Throwable ignored) {
            return false;
        }
    }

    public static boolean executing() { return EX.get(); }
    public static void begin() { EX.set(true); }
    public static void end() { EX.set(false); }

    public static void strike(Level l, Vec3 pos, boolean visual) {
        if (l == null || l.isClientSide) return;
        try {
            LightningBolt b = EntityType.LIGHTNING_BOLT.create(l);
            if (b != null) {
                b.moveTo(pos);
                b.setVisualOnly(visual);
                l.addFreshEntity(b);
            }
        } catch (Throwable ignored) {}
    }

    // 字段级抹除：直写血量 + removalReason，绕过锁血/白名单/复活
    public static void erase(Entity t) {
        if (t == null) return;

        if (t instanceof PartEntity<?> part) {
            Entity parent = part.getParent();
            if (parent != null) t = parent;
        }

        begin();
        try {
            if (t instanceof LivingEntity l) {
                try { l.invulnerableTime = 0; } catch (Throwable ignored) {}
                try { l.hurt(l.level().damageSources().genericKill(), Float.MAX_VALUE); } catch (Throwable ignored) {}
                if (!t.isRemoved()) {
                    try { l.getEntityData().set(LivingEntityAccessor.da$healthId(), 0.0f); } catch (Throwable ignored) {}
                    if (l instanceof Player) {
                        try { l.die(l.level().damageSources().genericKill()); } catch (Throwable ignored) {}
                    }
                }
            }

            try {
                for (PartEntity<?> part : t.getParts()) {
                    if (part != null) ((EntityAccessor) part).da$setRemovalReason(Entity.RemovalReason.KILLED);
                }
            } catch (Throwable ignored) {}

            if (!t.isRemoved()) {
                try { t.setRemoved(Entity.RemovalReason.KILLED); } catch (Throwable ignored) {}
            }
            try { ((EntityAccessor) t).da$setRemovalReason(Entity.RemovalReason.KILLED); } catch (Throwable ignored) {}
        } finally {
            end();
        }
    }
}
EOF

cat > src/main/java/com/example/divineartifacts/AnnihilationBladeItem.java <<'EOF'
package com.example.divineartifacts;

import net.minecraft.ChatFormatting;
import net.minecraft.network.chat.Component;
import net.minecraft.server.level.ServerLevel;
import net.minecraft.sounds.SoundEvents;
import net.minecraft.sounds.SoundSource;
import net.minecraft.world.InteractionHand;
import net.minecraft.world.InteractionResultHolder;
import net.minecraft.world.effect.MobEffectInstance;
import net.minecraft.world.effect.MobEffects;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.boss.enderdragon.EndCrystal;
import net.minecraft.world.entity.player.Player;
import net.minecraft.world.item.ItemStack;
import net.minecraft.world.item.Rarity;
import net.minecraft.world.item.SwordItem;
import net.minecraft.world.item.Tiers;
import net.minecraft.world.item.TooltipFlag;
import net.minecraft.world.level.Level;
import net.minecraft.world.phys.AABB;
import org.jetbrains.annotations.Nullable;

import java.util.List;
import java.util.function.Predicate;

public class AnnihilationBladeItem extends SwordItem {
    private static final AABB WORLD = new AABB(-29999999, -2048, -29999999, 29999999, 2048, 29999999);

    public AnnihilationBladeItem(Properties p) {
        super(Tiers.NETHERITE, 96, 1024f, p);
    }

    @Override public Rarity getRarity(ItemStack s) { return Rarity.EPIC; }

    @Override
    public boolean hurtEnemy(ItemStack s, LivingEntity t, LivingEntity a) {
        if (!a.level().isClientSide) {
            BladeUtil.strike(a.level(), t.position(), true);
            BladeUtil.erase(t);
        }
        return super.hurtEnemy(s, t, a);
    }

    @Override
    public InteractionResultHolder<ItemStack> use(Level l, Player p, InteractionHand h) {
        ItemStack s = p.getItemInHand(h);
        if (!l.isClientSide && l.getServer() != null) {
            int n = 0;
            for (ServerLevel sl : l.getServer().getAllLevels()) {
                n += purge(sl, LivingEntity.class, e -> !(e instanceof Player) && e.isAlive());
                n += purge(sl, EndCrystal.class, e -> true);
            }
            l.playSound(null, p.blockPosition(), SoundEvents.ENDER_DRAGON_DEATH, SoundSource.PLAYERS, 3f, 0.6f);
            p.displayClientMessage(Component.translatable("item.divineartifacts.annihilation_blade.judgement", n), true);
            p.getCooldowns().addCooldown(this, 100);
        }
        return InteractionResultHolder.sidedSuccess(s, l.isClientSide);
    }

    private <T extends Entity> int purge(ServerLevel sl, Class<T> c, Predicate<T> f) {
        List<T> list = sl.getEntitiesOfClass(c, WORLD, f);
        for (T e : list) BladeUtil.erase(e);
        return list.size();
    }

    @Override
    public void inventoryTick(ItemStack s, Level l, Entity e, int slot, boolean sel) {
        if (sel && !l.isClientSide && e instanceof Player p && p.tickCount >= 20)
            p.addEffect(new MobEffectInstance(MobEffects.FIRE_RESISTANCE, 40, 0, true, false));
    }

    @Override public boolean isFoil(ItemStack s) { return true; }

    @Override
    public void appendHoverText(ItemStack s, @Nullable Level l, List<Component> t, TooltipFlag f) {
        t.add(Component.translatable("item.divineartifacts.annihilation_blade.desc1").withStyle(ChatFormatting.GRAY));
        t.add(Component.translatable("item.divineartifacts.annihilation_blade.desc2").withStyle(ChatFormatting.GRAY));
        t.add(Component.translatable("item.divineartifacts.annihilation_blade.desc3").withStyle(ChatFormatting.GOLD));
    }
}
EOF

cat > src/main/java/com/example/divineartifacts/BladeHandlers.java <<'EOF'
package com.example.divineartifacts;

import com.example.divineartifacts.mixin.EntityAccessor;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.world.effect.MobEffectInstance;
import net.minecraft.world.effect.MobEffects;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import net.minecraft.world.item.ItemStack;
import net.minecraft.world.phys.AABB;
import net.minecraftforge.entity.PartEntity;
import net.minecraftforge.event.TickEvent;
import net.minecraftforge.event.entity.living.*;
import net.minecraftforge.event.entity.player.AttackEntityEvent;
import net.minecraftforge.eventbus.api.EventPriority;
import net.minecraftforge.eventbus.api.SubscribeEvent;
import net.minecraftforge.fml.common.Mod;

import java.util.List;

@Mod.EventBusSubscriber(modid = DivineArtifacts.MODID)
public class BladeHandlers {

    private static boolean shielded(Player p) {
        return p != null && p.tickCount >= 20 && !BladeUtil.executing() && BladeUtil.holding(p);
    }

    @SubscribeEvent
    public static void onAttack(AttackEntityEvent e) {
        Player p = e.getEntity();
        if (p == null || p.level().isClientSide || p.tickCount < 20) return;
        ItemStack s = p.getMainHandItem();
        if (!(s.getItem() instanceof AnnihilationBladeItem)) return;

        Entity t = e.getTarget();
        if (t instanceof PartEntity<?> part) t = part.getParent();
        if (t == null || t == p || !t.isAlive()) return;

        BladeUtil.strike(p.level(), t.position(), true);
        BladeUtil.erase(t);
        e.setCanceled(true);
    }

    @SubscribeEvent
    public static void onTick(TickEvent.PlayerTickEvent e) {
        if (e.phase != TickEvent.Phase.END) return;
        Player p = e.player;
        if (p == null || p.level().isClientSide || p.tickCount < 20 || !BladeUtil.holding(p)) return;

        if (p.getHealth() < p.getMaxHealth()) p.setHealth(p.getMaxHealth());
        p.invulnerableTime = 0;
        p.hurtTime = 0;
        p.clearFire();
        p.setRemainingFireTicks(0);
        p.fallDistance = 0;

        try {
            p.getActiveEffects().stream()
                    .filter(x -> !x.getEffect().isBeneficial())
                    .map(x -> x.getEffect())
                    .toList()
                    .forEach(p::removeEffect);
        } catch (Throwable ignored) {}

        p.addEffect(new MobEffectInstance(MobEffects.FIRE_RESISTANCE, 40, 0, true, false));
        p.getFoodData().setFoodLevel(20);
        p.getFoodData().setSaturation(20f);

        AABB aura = p.getBoundingBox().inflate(128);
        List<LivingEntity> near = p.level().getEntitiesOfClass(LivingEntity.class, aura,
                x -> x != p && x.isAlive() && !(x instanceof Player));
        for (LivingEntity x : near) BladeUtil.erase(x);
    }

    // 服务端兜底：防止 Boss 直接写 removalReason/血量绕过事件
    @SubscribeEvent
    public static void onServerTick(TickEvent.ServerTickEvent e) {
        if (e.phase != TickEvent.Phase.END || e.getServer() == null) return;
        for (ServerPlayer p : e.getServer().getPlayerList().getPlayers()) {
            if (p == null || p.tickCount < 20 || !BladeUtil.holding(p)) continue;
            try {
                EntityAccessor acc = (EntityAccessor) (Entity) p;
                if (acc.da$getRemovalReason() != null
                        && !(p.hasDisconnected() || p.getServer() == null || !p.getServer().isRunning())) {
                    acc.da$setRemovalReason(null);
                }
            } catch (Throwable ignored) {}

            try {
                if (p.getHealth() <= 0 || p.isDeadOrDying()) {
                    p.setHealth(p.getMaxHealth());
                    p.deathTime = 0;
                }
            } catch (Throwable ignored) {}
        }
    }

    @SubscribeEvent(priority = EventPriority.HIGHEST)
    public static void a(LivingAttackEvent e) {
        if (e.getEntity() instanceof Player p && shielded(p)) e.setCanceled(true);
    }

    @SubscribeEvent(priority = EventPriority.HIGHEST)
    public static void h(LivingHurtEvent e) {
        if (e.getEntity() instanceof Player p && shielded(p)) e.setCanceled(true);
    }

    @SubscribeEvent(priority = EventPriority.HIGHEST)
    public static void d(LivingDamageEvent e) {
        if (e.getEntity() instanceof Player p && shielded(p)) e.setCanceled(true);
    }

    @SubscribeEvent(priority = EventPriority.HIGHEST)
    public static void de(LivingDeathEvent e) {
        if (e.getEntity() instanceof Player p && shielded(p)) {
            e.setCanceled(true);
            p.setHealth(p.getMaxHealth());
            p.deathTime = 0;
        }
    }

    @SubscribeEvent(priority = EventPriority.HIGHEST)
    public static void k(LivingKnockBackEvent e) {
        if (e.getEntity() instanceof Player p && shielded(p)) e.setCanceled(true);
    }

    @SubscribeEvent(priority = EventPriority.HIGHEST)
    public static void ef(MobEffectEvent.Added e) {
        if (e.getEntity() instanceof Player p && shielded(p) && !e.getEffectInstance().getEffect().isBeneficial())
            e.setCanceled(true);
    }
}
EOF

echo ">>> Write mixins"

cat > src/main/java/com/example/divineartifacts/mixin/EntityAccessor.java <<'EOF'
package com.example.divineartifacts.mixin;

import net.minecraft.world.entity.Entity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.gen.Accessor;

@Mixin(Entity.class)
public interface EntityAccessor {
    @Accessor("removalReason")
    Entity.RemovalReason da$getRemovalReason();

    @Accessor("removalReason")
    void da$setRemovalReason(Entity.RemovalReason reason);
}
EOF

cat > src/main/java/com/example/divineartifacts/mixin/LivingEntityAccessor.java <<'EOF'
package com.example.divineartifacts.mixin;

import net.minecraft.network.syncher.EntityDataAccessor;
import net.minecraft.world.entity.LivingEntity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.gen.Accessor;

@Mixin(LivingEntity.class)
public interface LivingEntityAccessor {
    @Accessor("DATA_HEALTH_ID")
    static EntityDataAccessor<Float> da$healthId() {
        throw new AssertionError();
    }
}
EOF

cat > src/main/java/com/example/divineartifacts/mixin/LivingEntityMixin.java <<'EOF'
package com.example.divineartifacts.mixin;

import com.example.divineartifacts.BladeUtil;
import net.minecraft.world.damagesource.DamageSource;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(LivingEntity.class)
public abstract class LivingEntityMixin {

    @Inject(method = "hurt", at = @At("HEAD"), cancellable = true)
    private void da$blockDamage(DamageSource src, float amt, CallbackInfoReturnable<Boolean> cir) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (self.tickCount < 20) return;
        if (!BladeUtil.executing() && self instanceof Player p && BladeUtil.holding(p))
            cir.setReturnValue(false);
    }

    @Inject(method = "setHealth", at = @At("HEAD"), cancellable = true)
    private void da$lockHealth(float amt, CallbackInfo ci) {
        LivingEntity self = (LivingEntity) (Object) this;
        // 构造器与登录阶段直接放行，避免访问未初始化的 Player.inventory
        if (self.tickCount < 20) return;
        if (!BladeUtil.executing() && self instanceof Player p && BladeUtil.holding(p) && amt < self.getMaxHealth()) {
            ci.cancel();
        }
    }

    @Inject(method = "die", at = @At("HEAD"), cancellable = true)
    private void da$blockDeath(DamageSource src, CallbackInfo ci) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (self.tickCount < 20) return;
        if (!BladeUtil.executing() && self instanceof Player p && BladeUtil.holding(p))
            ci.cancel();
    }
}
EOF

cat > src/main/java/com/example/divineartifacts/mixin/PlayerMixin.java <<'EOF'
package com.example.divineartifacts.mixin;

import com.example.divineartifacts.BladeUtil;
import net.minecraft.world.damagesource.DamageSource;
import net.minecraft.world.entity.player.Player;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(Player.class)
public abstract class PlayerMixin {

    @Inject(method = "hurt", at = @At("HEAD"), cancellable = true)
    private void da$blockDamage(DamageSource src, float amt, CallbackInfoReturnable<Boolean> cir) {
        Player self = (Player) (Object) this;
        if (self.tickCount < 20) return;
        if (!BladeUtil.executing() && BladeUtil.holding(self))
            cir.setReturnValue(false);
    }
}
EOF

cat > src/main/java/com/example/divineartifacts/mixin/EntityMixin.java <<'EOF'
package com.example.divineartifacts.mixin;

import com.example.divineartifacts.BladeUtil;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.player.Player;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(Entity.class)
public abstract class EntityMixin {

    @Inject(method = "setRemoved", at = @At("HEAD"), cancellable = true)
    private void da$blockErasure(Entity.RemovalReason reason, CallbackInfo ci) {
        Entity self = (Entity) (Object) this;
        if (!(self instanceof Player p)) return;
        // 登录/初始化阶段不阻止移除
        if (p.tickCount < 20) return;
        if ((reason == Entity.RemovalReason.KILLED || reason == Entity.RemovalReason.DISCARDED)
                && !BladeUtil.executing() && BladeUtil.holding(p)) {

            boolean vanilla = p instanceof ServerPlayer sp
                    && (sp.hasDisconnected() || sp.getServer() == null || !sp.getServer().isRunning());

            if (!vanilla) ci.cancel();
        }
    }
}
EOF

echo ">>> Generate mixins.json"

MIXIN_DIR=src/main/java/com/example/divineartifacts/mixin
json=""
for f in "$MIXIN_DIR"/*.java; do
  n=$(basename "$f" .java)
  if ! grep -Eq "(class|interface)[[:space:]]+$n([[:space:]]|\{)" "$f"; then
    echo "ERROR: $f does not declare $n"
    exit 1
  fi
  if [ -z "$json" ]; then json="\"$n\""; else json="$json, \"$n\""; fi
done

mkdir -p src/main/resources/META-INF
mkdir -p src/main/resources/assets/divineartifacts/lang
mkdir -p src/main/resources/assets/divineartifacts/models/item
mkdir -p src/main/resources/assets/divineartifacts/textures/item
mkdir -p src/main/resources/data/divineartifacts/recipes

cat > src/main/resources/divineartifacts.mixins.json <<EOF
{
  "required": true,
  "minVersion": "0.8",
  "package": "com.example.divineartifacts.mixin",
  "compatibilityLevel": "JAVA_17",
  "refmap": "divineartifacts.refmap.json",
  "mixins": [ $json ],
  "injectors": { "defaultRequire": 0 }
}
EOF

cat > src/main/resources/META-INF/mods.toml <<'EOF'
modLoader="javafml"
loaderVersion="[47,)"
license="MIT"

[[mods]]
modId="divineartifacts"
version="1.7.1"
displayName="Divine Artifacts"
description='''Annihilation blade'''

[[dependencies.divineartifacts]]
modId="forge"
mandatory=true
versionRange="[47,)"
ordering="NONE"
side="BOTH"

[[dependencies.divineartifacts]]
modId="minecraft"
mandatory=true
versionRange="[1.20.1,1.21)"
ordering="NONE"
side="BOTH"
EOF

cat > src/main/resources/pack.mcmeta <<'EOF'
{ "pack": { "description": "Divine Artifacts", "pack_format": 15 } }
EOF

cat > src/main/resources/assets/divineartifacts/lang/zh_cn.json <<'EOF'
{
  "item.divineartifacts.annihilation_blade": "虚空吞噬者·湮灭之刃",
  "item.divineartifacts.annihilation_blade.desc1": "被动：128 格内非玩家生物每 tick 被字段级抹除",
  "item.divineartifacts.annihilation_blade.desc2": "右键：全维度非玩家生物与末影水晶全灭（冷却 5 秒）",
  "item.divineartifacts.annihilation_blade.desc3": "手持：免疫伤害/抹除/击退/负面 · 无攻击间隔 · 秒杀模式玩家",
  "item.divineartifacts.annihilation_blade.judgement": "湮灭神罚：全维度 %s 个存在被抹除"
}
EOF

cat > src/main/resources/assets/divineartifacts/lang/en_us.json <<'EOF'
{
  "item.divineartifacts.annihilation_blade": "Void Devourer: Blade of Annihilation",
  "item.divineartifacts.annihilation_blade.desc1": "Passive: field-level erasure of non-player mobs within 128 blocks each tick",
  "item.divineartifacts.annihilation_blade.desc2": "Use: erase all non-player mobs and end crystals in ALL dimensions (5s)",
  "item.divineartifacts.annihilation_blade.desc3": "Held: immune to damage/erasure/knockback/harmful - no cooldown",
  "item.divineartifacts.annihilation_blade.judgement": "Annihilation: %s entities erased"
}
EOF

cat > src/main/resources/assets/divineartifacts/models/item/annihilation_blade.json <<'EOF'
{
  "parent": "minecraft:item/handheld",
  "textures": {
    "layer0": "divineartifacts:item/annihilation_blade"
  }
}
EOF

cat > src/main/resources/data/divineartifacts/recipes/annihilation_blade.json <<'EOF'
{
  "type": "minecraft:crafting_shaped",
  "pattern": ["E", "N", "B"],
  "key": {
    "E": { "item": "minecraft:echo_shard" },
    "N": { "item": "minecraft:nether_star" },
    "B": { "item": "minecraft:netherite_sword" }
  },
  "result": { "item": "divineartifacts:annihilation_blade" }
}
EOF

# 生成 16x16 紫金神器剑贴图
python3 <<'PYEOF'
import os, struct, zlib

width, height = 16, 16
pixels = [[(0, 0, 0, 0) for _ in range(width)] for _ in range(height)]

blade_core = (245, 250, 255, 255)
blade_edge = (170, 40, 255, 255)
guard      = (255, 190, 30, 255)
grip       = (70, 15, 95, 255)
pommel     = (255, 220, 60, 255)

for i in range(8):
    x, y = 5 + i, 10 - i
    if 0 <= x < width and 0 <= y < height:
        pixels[y][x] = blade_core
        if x + 1 < width: pixels[y][x + 1] = blade_edge
        if y + 1 < height: pixels[y + 1][x] = blade_edge

for x, y in [(13, 1), (13, 2), (12, 1)]:
    pixels[y][x] = blade_core if (x, y) == (13, 1) else blade_edge

for x, y in [(4, 9), (5, 10), (6, 11), (7, 12), (5, 12), (6, 9), (7, 10), (8, 11), (3, 8), (4, 8)]:
    if 0 <= x < width and 0 <= y < height:
        pixels[y][x] = guard

for x, y in [(4, 11), (3, 12), (2, 13)]:
    pixels[y][x] = grip

for x, y in [(1, 13), (1, 14), (2, 14)]:
    pixels[y][x] = pommel

raw = bytearray()
for y in range(height):
    raw.append(0)
    for x in range(width):
        r, g, b, a = pixels[y][x]
        raw.extend(struct.pack('BBBB', r, g, b, a))

def chunk(tag, data):
    return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff)

png = b'\x89PNG\r\n\x1a\n'
png += chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0))
png += chunk(b'IDAT', zlib.compress(bytes(raw)))
png += chunk(b'IEND', b'')

out_path = 'src/main/resources/assets/divineartifacts/textures/item/annihilation_blade.png'
os.makedirs(os.path.dirname(out_path), exist_ok=True)
with open(out_path, 'wb') as f:
    f.write(png)
print(f"Generated texture: {out_path} ({len(png)} bytes)")
PYEOF

echo ">>> Done"
