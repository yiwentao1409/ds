#!/usr/bin/env bash
set -euo pipefail

mkdir -p src/main/java/com/example/titaneraser/mixin
mkdir -p src/main/resources/META-INF
mkdir -p src/main/resources/assets/titaneraser/lang
mkdir -p src/main/resources/assets/titaneraser/models/item
mkdir -p src/main/resources/assets/titaneraser/textures/item

# ---------- settings.gradle ----------
cat > settings.gradle << 'EOF'
pluginManagement {
    repositories {
        gradlePluginPortal()
        maven { url = 'https://maven.minecraftforge.net/' }
        maven { url = 'https://repo.spongepowered.org/repository/maven-public/' }
    }
}
EOF

# ---------- build.gradle ----------
cat > build.gradle << 'EOF'
plugins {
    id 'eclipse'
    id 'idea'
    id 'net.minecraftforge.gradle' version '[6.0,6.2)'
    id 'org.spongepowered.mixin' version '0.7.+'
}

version = mod_version
group = mod_group_id

base {
    archivesName = mod_id
}

java.toolchain.languageVersion = JavaLanguageVersion.of(17)

minecraft {
    mappings channel: mapping_channel, version: mapping_version
    copyIdeResources = true
    runs {
        configureEach {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            mods {
                "${mod_id}" { source sourceSets.main }
            }
        }
        client { property 'forge.enabledGameTestNamespaces', mod_id }
        server { property 'forge.enabledGameTestNamespaces', mod_id; args '--nogui' }
    }
}

sourceSets.main.resources { srcDir 'src/generated/resources' }

repositories {
    mavenCentral()
    maven { url = 'https://maven.minecraftforge.net/' }
    maven { url = 'https://repo.spongepowered.org/repository/maven-public/' }
}

dependencies {
    minecraft "net.minecraftforge:forge:${minecraft_version}-${forge_version}"
    annotationProcessor 'org.spongepowered:mixin:0.8.5:processor'
}

mixin {
    add sourceSets.main, "titaneraser.refmap.json"
    config "titaneraser.mixins.json"
}

tasks.named('processResources', ProcessResources).configure {
    var replaceProperties = [
            minecraft_version: minecraft_version,
            minecraft_version_range: minecraft_version_range,
            forge_version: forge_version,
            forge_version_range: forge_version_range,
            loader_version_range: loader_version_range,
            mod_id: mod_id,
            mod_name: mod_name,
            mod_license: mod_license,
            mod_version: mod_version,
            mod_authors: mod_authors,
            mod_description: mod_description,
    ]
    inputs.properties replaceProperties
    filesMatching(['META-INF/mods.toml', 'pack.mcmeta']) {
        expand replaceProperties + [project: project]
    }
}

tasks.named('jar', Jar).configure {
    manifest {
        attributes([
                'Specification-Title'     : mod_id,
                'Specification-Vendor'    : mod_authors,
                'Specification-Version'   : '1',
                'Implementation-Title'    : project.name,
                'Implementation-Version'  : project.jar.archiveVersion,
                'Implementation-Vendor'   : mod_authors,
                'Implementation-Vendor-Id': project.group
        ])
    }
    finalizedBy 'reobfJar'
}

tasks.withType(JavaCompile).configureEach {
    options.encoding = 'UTF-8'
}
EOF

# ---------- gradle.properties ----------
cat > gradle.properties << 'EOF'
org.gradle.jvmargs=-Xmx3G
org.gradle.daemon=false

minecraft_version=1.20.1
minecraft_version_range=[1.20.1,1.21)
forge_version=47.2.0
forge_version_range=[47,)
loader_version_range=[47,)

mapping_channel=official
mapping_version=1.20.1

mod_id=titaneraser
mod_name=Titan Eraser
mod_license=MIT
mod_version=2.0.0
mod_group_id=com.example.titaneraser
mod_authors=YourName
mod_description=God-level existence overwrite artifact with absolute defense.
EOF

# ---------- mixins.json (最高优先级) ----------
cat > src/main/resources/titaneraser.mixins.json << 'EOF'
{
  "required": true,
  "minVersion": "0.8",
  "package": "com.example.titaneraser.mixin",
  "compatibilityLevel": "JAVA_17",
  "refmap": "titaneraser.refmap.json",
  "mixins": [
    "PlayerMixin",
    "EntityMixin",
    "LivingEntityMixin",
    "ServerPlayerMixin"
  ],
  "injectors": {
    "defaultRequire": 0
  }
}
EOF

# ---------- OverwriteManager.java ----------
cat > src/main/java/com/example/titaneraser/OverwriteManager.java << 'EOF'
package com.example.titaneraser;

import net.minecraft.world.damagesource.DamageSource;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import net.minecraft.server.level.ServerPlayer;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

public final class OverwriteManager {
    private static final String TAG = "TitanEraserOverwritten";
    private static final Map<UUID, Integer> OVERWRITTEN = new ConcurrentHashMap<>();
    private static final Map<UUID, Boolean> PLAYER_PROTECTED = new ConcurrentHashMap<>();

    private OverwriteManager() {}

    public static void mark(LivingEntity entity) {
        if (entity == null) return;
        try { entity.getPersistentData().putBoolean(TAG, true); } catch (Throwable ignored) {}
        OVERWRITTEN.putIfAbsent(entity.getUUID(), 0);
    }

    public static boolean isOverwritten(LivingEntity entity) {
        if (entity == null) return false;
        if (OVERWRITTEN.containsKey(entity.getUUID())) return true;
        try { return entity.getPersistentData().getBoolean(TAG); } catch (Throwable ignored) { return false; }
    }

    public static boolean isProtectedPlayer(Entity entity) {
        if (!(entity instanceof Player player)) return false;
        if (player.getMainHandItem().getItem() instanceof TitanEraserSword) {
            PLAYER_PROTECTED.put(player.getUUID(), true);
            return true;
        }
        return PLAYER_PROTECTED.getOrDefault(player.getUUID(), false);
    }

    public static void setProtected(Player player, boolean value) {
        if (player != null) PLAYER_PROTECTED.put(player.getUUID(), value);
    }

    public static int incrementAndGetTicks(LivingEntity entity) {
        return OVERWRITTEN.merge(entity.getUUID(), 1, Integer::sum);
    }

    public static int getTicks(LivingEntity entity) {
        return OVERWRITTEN.getOrDefault(entity.getUUID(), 0);
    }

    public static void instakill(LivingEntity target, Player attacker) {
        if (target == null || target.level().isClientSide) return;
        if (attacker != null && target == attacker) return;

        mark(target);
        try { target.removeAllEffects(); } catch (Throwable ignored) {}
        try { target.setAbsorptionAmount(0.0F); } catch (Throwable ignored) {}

        DamageSource source = attacker != null
                ? target.damageSources().playerAttack(attacker)
                : target.damageSources().genericKill();

        try { target.setHealth(0.0F); } catch (Throwable ignored) {}
        try { if (target.isAlive()) target.die(source); } catch (Throwable ignored) {}
        try { if (target.isAlive()) target.kill(); } catch (Throwable ignored) {}
        try { if (target.isAlive() && getTicks(target) > 5) target.remove(Entity.RemovalReason.KILLED); } catch (Throwable ignored) {}
    }
}
EOF

# ---------- PlayerMixin.java (核心攻击 + 防御) ----------
cat > src/main/java/com/example/titaneraser/mixin/PlayerMixin.java << 'EOF'
package com.example.titaneraser.mixin;

import com.example.titaneraser.OverwriteManager;
import com.example.titaneraser.TitanEraserSword;
import net.minecraft.world.damagesource.DamageSource;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(value = Player.class, priority = Integer.MAX_VALUE)
public abstract class PlayerMixin {

    @Inject(method = "attack", at = @At("HEAD"))
    private void titaneraser$attack(Entity target, CallbackInfo ci) {
        Player self = (Player) (Object) this;
        if (target instanceof LivingEntity living && self.getMainHandItem().getItem() instanceof TitanEraserSword) {
            OverwriteManager.instakill(living, self);
        }
    }

    // 防御：拦截Boss对玩家执行的 setHealth(0) / kill()
    @Inject(method = "setHealth", at = @At("HEAD"), cancellable = true)
    private void titaneraser$setHealth(float health, CallbackInfo ci) {
        Player self = (Player) (Object) this;
        if (OverwriteManager.isProtectedPlayer(self)) {
            if (health < self.getHealth()) {
                ci.cancel();
            }
        }
    }

    @Inject(method = "kill", at = @At("HEAD"), cancellable = true)
    private void titaneraser$kill(CallbackInfo ci) {
        Player self = (Player) (Object) this;
        if (OverwriteManager.isProtectedPlayer(self)) {
            ci.cancel();
        }
    }
}
EOF

# ---------- ServerPlayerMixin.java (服务器端玩家防御) ----------
cat > src/main/java/com/example/titaneraser/mixin/ServerPlayerMixin.java << 'EOF'
package com.example.titaneraser.mixin;

import com.example.titaneraser.OverwriteManager;
import net.minecraft.server.level.ServerPlayer;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(value = ServerPlayer.class, priority = Integer.MAX_VALUE)
public abstract class ServerPlayerMixin {

    @Inject(method = "kill", at = @At("HEAD"), cancellable = true)
    private void titaneraser$kill(CallbackInfo ci) {
        ServerPlayer self = (ServerPlayer) (Object) this;
        if (OverwriteManager.isProtectedPlayer(self)) {
            ci.cancel();
        }
    }
}
EOF

# ---------- EntityMixin.java ----------
cat > src/main/java/com/example/titaneraser/mixin/EntityMixin.java << 'EOF'
package com.example.titaneraser.mixin;

import com.example.titaneraser.OverwriteManager;
import com.example.titaneraser.TitanEraserSword;
import net.minecraft.world.damagesource.DamageSource;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(value = Entity.class, priority = Integer.MAX_VALUE)
public abstract class EntityMixin {

    @Inject(method = "isAlive", at = @At("HEAD"), cancellable = true)
    private void titaneraser$isAlive(CallbackInfoReturnable<Boolean> cir) {
        Entity self = (Entity) (Object) this;
        if (self instanceof LivingEntity living && OverwriteManager.isOverwritten(living)) {
            cir.setReturnValue(false);
        }
    }

    @Inject(method = "isRemoved", at = @At("HEAD"), cancellable = true)
    private void titaneraser$isRemoved(CallbackInfoReturnable<Boolean> cir) {
        Entity self = (Entity) (Object) this;
        if (self instanceof LivingEntity living && OverwriteManager.isOverwritten(living) && OverwriteManager.getTicks(living) > 10) {
            cir.setReturnValue(true);
        }
    }

    @Inject(method = "isInvulnerableTo", at = @At("HEAD"), cancellable = true)
    private void titaneraser$isInvulnerableTo(DamageSource source, CallbackInfoReturnable<Boolean> cir) {
        if (source.getEntity() instanceof Player player && player.getMainHandItem().getItem() instanceof TitanEraserSword) {
            cir.setReturnValue(false);
        }
    }
}
EOF

# ---------- LivingEntityMixin.java (核心击杀 + 防复活) ----------
cat > src/main/java/com/example/titaneraser/mixin/LivingEntityMixin.java << 'EOF'
package com.example.titaneraser.mixin;

import com.example.titaneraser.OverwriteManager;
import com.example.titaneraser.TitanEraserSword;
import net.minecraft.world.damagesource.DamageSource;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(value = LivingEntity.class, priority = Integer.MAX_VALUE)
public abstract class LivingEntityMixin {

    // 直接拦截Boss的受伤逻辑，取消其一切减伤/锁血/无敌帧
    @Inject(method = "hurt", at = @At("HEAD"), cancellable = true)
    private void titaneraser$hurt(DamageSource source, float amount, CallbackInfoReturnable<Boolean> cir) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (source.getEntity() instanceof Player player && player.getMainHandItem().getItem() instanceof TitanEraserSword) {
            OverwriteManager.instakill(self, player);
            cir.setReturnValue(false);
        }
    }

    @Inject(method = "getHealth", at = @At("HEAD"), cancellable = true)
    private void titaneraser$getHealth(CallbackInfoReturnable<Float> cir) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (OverwriteManager.isOverwritten(self)) cir.setReturnValue(0.0F);
    }

    @Inject(method = "isDeadOrDying", at = @At("HEAD"), cancellable = true)
    private void titaneraser$isDeadOrDying(CallbackInfoReturnable<Boolean> cir) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (OverwriteManager.isOverwritten(self)) cir.setReturnValue(true);
    }

    // 强制推进死亡，防止Boss锁血或复活
    @Inject(method = "tickDeath", at = @At("HEAD"), cancellable = true)
    private void titaneraser$tickDeath(CallbackInfo ci) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (self.level().isClientSide) return;

        if (OverwriteManager.isOverwritten(self)) {
            try { self.setHealth(0.0F); } catch (Throwable ignored) {}
            try { if (self.isAlive()) self.remove(Entity.RemovalReason.KILLED); } catch (Throwable ignored) {}
            ci.cancel();
        }
    }

    // 服务端tick兜底，防止Boss在被标记后继续行动或回血
    @Inject(method = "tick", at = @At("HEAD"))
    private void titaneraser$tick(CallbackInfo ci) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (self.level().isClientSide || !OverwriteManager.isOverwritten(self)) return;

        int ticks = OverwriteManager.incrementAndGetTicks(self);
        try { self.setAbsorptionAmount(0.0F); } catch (Throwable ignored) {}
        try { self.setHealth(0.0F); } catch (Throwable ignored) {}
        try { if (self.isAlive() && !self.isDeadOrDying()) self.die(self.damageSources().genericKill()); } catch (Throwable ignored) {}

        if (ticks > 5) {
            try { self.remove(Entity.RemovalReason.KILLED); } catch (Throwable ignored) {}
        }
    }
}
EOF

# ---------- TitanEraserMod.java ----------
cat > src/main/java/com/example/titaneraser/TitanEraserMod.java << 'EOF'
package com.example.titaneraser;

import net.minecraft.world.item.CreativeModeTabs;
import net.minecraft.world.item.Item;
import net.minecraftforge.event.BuildCreativeModeTabContentsEvent;
import net.minecraftforge.eventbus.api.IEventBus;
import net.minecraftforge.fml.common.Mod;
import net.minecraftforge.fml.javafmlmod.FMLJavaModLoadingContext;
import net.minecraftforge.registries.DeferredRegister;
import net.minecraftforge.registries.ForgeRegistries;
import net.minecraftforge.registries.RegistryObject;

@Mod(TitanEraserMod.MODID)
public class TitanEraserMod {
    public static final String MODID = "titaneraser";
    public static final DeferredRegister<Item> ITEMS = DeferredRegister.create(ForgeRegistries.ITEMS, MODID);
    public static final RegistryObject<Item> TITAN_ERASER = ITEMS.register("titan_eraser", TitanEraserSword::new);

    public TitanEraserMod() {
        IEventBus bus = FMLJavaModLoadingContext.get().getModEventBus();
        ITEMS.register(bus);
        bus.addListener(this::addCreative);
    }

    private void addCreative(BuildCreativeModeTabContentsEvent event) {
        if (event.getTabKey() == CreativeModeTabs.COMBAT) {
            event.accept(TITAN_ERASER);
        }
    }
}
EOF

# ---------- TitanEraserSword.java ----------
cat > src/main/java/com/example/titaneraser/TitanEraserSword.java << 'EOF'
package com.example.titaneraser;

import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import net.minecraft.world.item.Item;
import net.minecraft.world.item.ItemStack;
import net.minecraft.world.item.SwordItem;
import net.minecraft.world.item.Tiers;

public class TitanEraserSword extends SwordItem {
    public TitanEraserSword() {
        super(Tiers.NETHERITE, 9999, -2.4F, new Item.Properties().fireResistant());
    }

    @Override
    public boolean hurtEnemy(ItemStack stack, LivingEntity target, LivingEntity attacker) {
        if (!target.level().isClientSide && attacker instanceof Player player) {
            OverwriteManager.instakill(target, player);
        }
        return super.hurtEnemy(stack, target, attacker);
    }
}
EOF

# ---------- TitanEraserEvents.java ----------
cat > src/main/java/com/example/titaneraser/TitanEraserEvents.java << 'EOF'
package com.example.titaneraser;

import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import net.minecraftforge.event.entity.living.LivingHurtEvent;
import net.minecraftforge.eventbus.api.EventPriority;
import net.minecraftforge.eventbus.api.SubscribeEvent;
import net.minecraftforge.fml.common.Mod;

@Mod.EventBusSubscriber(modid = TitanEraserMod.MODID)
public class TitanEraserEvents {
    @SubscribeEvent(priority = EventPriority.HIGHEST)
    public static void onLivingHurt(LivingHurtEvent event) {
        if (!(event.getSource().getEntity() instanceof Player player)) return;
        if (!(player.getMainHandItem().getItem() instanceof TitanEraserSword)) return;

        LivingEntity target = event.getEntity();
        if (target == player || target.level().isClientSide) return;

        event.setAmount(Float.MAX_VALUE);
        OverwriteManager.instakill(target, player);
    }
}
EOF

# ---------- mods.toml ----------
cat > src/main/resources/META-INF/mods.toml << 'EOF'
modLoader="javafml"
loaderVersion="${loader_version_range}"
license="${mod_license}"

[[mods]]
modId="${mod_id}"
version="${mod_version}"
displayName="${mod_name}"
authors="${mod_authors}"
description='''${mod_description}'''

[[dependencies.${mod_id}]]
    modId="forge"
    mandatory=true
    versionRange="${forge_version_range}"
    ordering="NONE"
    side="BOTH"

[[dependencies.${mod_id}]]
    modId="minecraft"
    mandatory=true
    versionRange="${minecraft_version_range}"
    ordering="NONE"
    side="BOTH"
EOF

# ---------- pack.mcmeta ----------
cat > src/main/resources/pack.mcmeta << 'EOF'
{
    "pack": {
        "description": "${mod_id} resources",
        "pack_format": 15
    }
}
EOF

# ---------- lang ----------
cat > src/main/resources/assets/titaneraser/lang/en_us.json << 'EOF'
{
    "item.titaneraser.titan_eraser": "Titan Eraser"
}
EOF

cat > src/main/resources/assets/titaneraser/lang/zh_cn.json << 'EOF'
{
    "item.titaneraser.titan_eraser": "源典·权限覆写"
}
EOF

# ---------- item model ----------
cat > src/main/resources/assets/titaneraser/models/item/titan_eraser.json << 'EOF'
{
    "parent": "minecraft:item/handheld",
    "textures": {
        "layer0": "titaneraser:item/titan_eraser"
    }
}
EOF

# ---------- .gitignore ----------
cat > .gitignore << 'EOF'
.gradle/
build/
run/
*.iml
.idea/
.vscode/
EOF

# ---------- 生成 16x16 神器剑贴图 ----------
python3 << 'PYEOF'
import os, struct, zlib
width, height = 16, 16
pixels = [[(0, 0, 0, 0) for _ in range(width)] for _ in range(height)]
blade_core = (245, 250, 255, 255); blade_edge = (170, 40, 255, 255); guard = (255, 190, 30, 255); grip = (70, 15, 95, 255); pommel = (255, 220, 60, 255)
for i in range(8):
    x, y = 5 + i, 10 - i
    if 0 <= x < width and 0 <= y < height:
        pixels[y][x] = blade_core
        if x + 1 < width: pixels[y][x + 1] = blade_edge
        if y + 1 < height: pixels[y + 1][x] = blade_edge
for x, y in [(13, 1), (13, 2), (12, 1)]: pixels[y][x] = blade_core if (x, y) == (13, 1) else blade_edge
for x, y in [(4, 9), (5, 10), (6, 11), (7, 12), (5, 12), (6, 9), (7, 10), (8, 11), (3, 8), (4, 8)]:
    if 0 <= x < width and 0 <= y < height: pixels[y][x] = guard
for x, y in [(4, 11), (3, 12), (2, 13)]: pixels[y][x] = grip
for x, y in [(1, 13), (1, 14), (2, 14)]: pixels[y][x] = pommel
raw = bytearray()
for y in range(height):
    raw.append(0)
    for x in range(width): raw.extend(struct.pack('BBBB', *pixels[y][x]))
def chunk(tag, data): return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff)
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(bytes(raw))) + chunk(b'IEND', b'')
out_path = 'src/main/resources/assets/titaneraser/textures/item/titan_eraser.png'
os.makedirs(os.path.dirname(out_path), exist_ok=True)
with open(out_path, 'wb') as f: f.write(png)
print(f"Generated texture: {out_path} ({len(png)} bytes)")
PYEOF

echo "Files generated in $(pwd)"
