#!/usr/bin/env bash
set -euo pipefail

mkdir -p src/main/java/com/example/titaneraser/mixin
mkdir -p src/main/resources/META-INF
mkdir -p src/main/resources/assets/titaneraser/lang
mkdir -p src/main/resources/assets/titaneraser/models/item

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
                "${mod_id}" {
                    source sourceSets.main
                }
            }
        }
        client {
            property 'forge.enabledGameTestNamespaces', mod_id
        }
        server {
            property 'forge.enabledGameTestNamespaces', mod_id
            args '--nogui'
        }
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
mod_version=1.0.0
mod_group_id=com.example.titaneraser
mod_authors=YourName
mod_description=Code-level existence overwrite artifact.
EOF

# ---------- mixins.json ----------
cat > src/main/resources/titaneraser.mixins.json << 'EOF'
{
  "required": true,
  "minVersion": "0.8",
  "package": "com.example.titaneraser.mixin",
  "compatibilityLevel": "JAVA_17",
  "refmap": "titaneraser.refmap.json",
  "mixins": [
    "EntityMixin",
    "LivingEntityMixin"
  ],
  "injectors": {
    "defaultRequire": 1
  }
}
EOF

# ---------- OverwriteManager.java ----------
cat > src/main/java/com/example/titaneraser/OverwriteManager.java << 'EOF'
package com.example.titaneraser;

import net.minecraft.nbt.CompoundTag;
import net.minecraft.world.entity.LivingEntity;

public final class OverwriteManager {
    private static final String TAG = "TitanEraserOverwritten";

    private OverwriteManager() {}

    public static void mark(LivingEntity entity) {
        CompoundTag data = entity.getPersistentData();
        data.putBoolean(TAG, true);
    }

    public static boolean isOverwritten(LivingEntity entity) {
        if (entity == null) return false;
        return entity.getPersistentData().getBoolean(TAG);
    }

    public static void clear(LivingEntity entity) {
        entity.getPersistentData().remove(TAG);
    }
}
EOF

# ---------- EntityMixin.java ----------
cat > src/main/java/com/example/titaneraser/mixin/EntityMixin.java << 'EOF'
package com.example.titaneraser.mixin;

import com.example.titaneraser.OverwriteManager;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.LivingEntity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(Entity.class)
public abstract class EntityMixin {

    @Inject(method = "isAlive", at = @At("HEAD"), cancellable = true)
    private void titaneraser$isAlive(CallbackInfoReturnable<Boolean> cir) {
        Entity self = (Entity) (Object) this;
        if (self instanceof LivingEntity living && OverwriteManager.isOverwritten(living)) {
            cir.setReturnValue(false);
        }
    }
}
EOF

# ---------- LivingEntityMixin.java ----------
cat > src/main/java/com/example/titaneraser/mixin/LivingEntityMixin.java << 'EOF'
package com.example.titaneraser.mixin;

import com.example.titaneraser.OverwriteManager;
import net.minecraft.world.entity.LivingEntity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(LivingEntity.class)
public abstract class LivingEntityMixin {

    @Inject(method = "getHealth", at = @At("HEAD"), cancellable = true)
    private void titaneraser$getHealth(CallbackInfoReturnable<Float> cir) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (OverwriteManager.isOverwritten(self)) {
            cir.setReturnValue(0.0F);
        }
    }

    @Inject(method = "isDeadOrDying", at = @At("HEAD"), cancellable = true)
    private void titaneraser$isDeadOrDying(CallbackInfoReturnable<Boolean> cir) {
        LivingEntity self = (LivingEntity) (Object) this;
        if (OverwriteManager.isOverwritten(self)) {
            cir.setReturnValue(true);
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
    public static final DeferredRegister<Item> ITEMS =
            DeferredRegister.create(ForgeRegistries.ITEMS, MODID);

    public static final RegistryObject<Item> TITAN_ERASER =
            ITEMS.register("titan_eraser", TitanEraserSword::new);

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
        if (target.level().isClientSide) return super.hurtEnemy(stack, target, attacker);
        if (!(attacker instanceof Player player)) return super.hurtEnemy(stack, target, attacker);

        // 先走一次正常命中（可能被泰坦减伤，但无所谓）
        boolean hit = super.hurtEnemy(stack, target, attacker);

        // 打上代码级“存在性覆写”标记
        boolean firstMark = !OverwriteManager.isOverwritten(target);
        OverwriteManager.mark(target);

        if (firstMark) {
            target.removeAllEffects();
            target.setAbsorptionAmount(0.0F);
            target.setHealth(0.0F);
            // 直接尝试死亡流程；若被拦截，Mixin 会让下一 tick 的 tickDeath 兜底
            try {
                target.die(target.damageSources().playerAttack(player));
            } catch (Exception ignored) {
            }
        }

        return hit;
    }
}
EOF

# ---------- TitanEraserEvents.java ----------
cat > src/main/java/com/example/titaneraser/TitanEraserEvents.java << 'EOF'
package com.example.titaneraser;

import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.player.Player;
import net.minecraftforge.event.entity.living.LivingHurtEvent;
import net.minecraftforge.eventbus.api.SubscribeEvent;
import net.minecraftforge.fml.common.Mod;

@Mod.EventBusSubscriber(modid = TitanEraserMod.MODID)
public class TitanEraserEvents {

    @SubscribeEvent
    public static void onLivingHurt(LivingHurtEvent event) {
        if (!(event.getSource().getEntity() instanceof Player player)) return;
        if (!(player.getMainHandItem().getItem() instanceof TitanEraserSword)) return;

        LivingEntity target = event.getEntity();
        if (target == player || !target.isAlive()) return;

        event.setAmount(Float.MAX_VALUE);
        target.setAbsorptionAmount(0.0F);
        OverwriteManager.mark(target);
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

echo "Files generated in $(pwd)"
