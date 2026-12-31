package funkin.codebox;

/**
 * A single packaged Friday Night Funkin' engine layer.
 *
 * Codebox Engine does not paste multiple forks of PlayState into one binary.
 * Instead, every inspected upstream engine is packaged as a loadable Polymod
 * pack plus a set of declared feature slots and runtime tools. Two layers are
 * compatible when they do not claim the same exclusive slot and are not listed
 * as explicit conflicts.
 */
typedef EngineDefinition =
{
  /** Stable ID used in config, pack folder names, and backups. */
  var id:String;

  /** Human readable name. */
  var name:String;

  /** Upstream repository URL. */
  var upstream:String;

  /** Version reported by the inspected upstream revision. */
  var version:String;

  /** Full commit SHA that was inspected. */
  var commit:String;

  /** License reported by GitHub for the inspected revision. */
  var license:String;

  /** Short author credit line. */
  var authors:String;

  /** One-sentence summary shown in the manager. */
  var description:String;

  /** Feature bullets shown in the manager. */
  var features:Array<String>;

  /** Popular layers are enabled on a fresh install. */
  var popular:Bool;

  /** Exclusive feature slots. Sharing any slot creates a conflict. */
  var exclusiveSlots:Array<String>;

  /** Explicit conflicts with other engine IDs (forks, full rewrites, etc.). */
  var conflicts:Array<String>;

  /** Human readable explanation for each explicit conflict ID. */
  var conflictReasons:Map<String, String>;

  /** Runtime tools this engine makes available (botplay, practice). */
  var tools:Array<String>;

  /** Number of Haxe source files inspected in the upstream repository. */
  var inspectedHaxeFiles:Int;

  /** Notes recorded during the upstream source inspection. */
  var inspectionNotes:String;
}

/**
 * Curated catalog of the PC FNF engines that Codebox packages for mobile.
 *
 * The conflict graph is intentionally explicit. A user can always force an
 * incompatible layer on; the manager backs up save data first.
 */
class EngineCatalog
{
  public static inline final CONFIG_SCHEMA:Int = 1;

  public static inline final PACK_PREFIX:String = "codebox_";

  static var cache:Null<Array<EngineDefinition>> = null;
  static var remoteCache:Null<Array<EngineDefinition>> = null;
  static var remoteLoaded:Bool = false;

  public static function all():Array<EngineDefinition>
  {
    if (remoteLoaded && remoteCache != null && remoteCache.length > 0) return remoteCache;
    if (cache == null) cache = build();
    return cache;
  }

  /**
   * Replace the catalog with the list downloaded from the online database.
   */
  public static function setRemote(defs:Array<EngineDefinition>):Void
  {
    if (defs == null || defs.length == 0) return;
    remoteCache = defs;
    remoteLoaded = true;
  }

  public static function clearRemote():Void
  {
    remoteCache = null;
    remoteLoaded = false;
  }

  public static function isRemote():Bool
  {
    return remoteLoaded && remoteCache != null && remoteCache.length > 0;
  }

  public static function get(id:String):Null<EngineDefinition>
  {
    for (def in all())
    {
      if (def.id == id) return def;
    }
    return null;
  }

  public static function exists(id:String):Bool
  {
    return get(id) != null;
  }

  public static function ids():Array<String>
  {
    return [for (def in all()) def.id];
  }

  public static function popularIds():Array<String>
  {
    return [for (def in all()) if (def.popular) def.id];
  }

  public static function defaultEnabledIds():Array<String>
  {
    // Popular layers are deliberately disjoint in their exclusive slots.
    return popularIds();
  }

  static function build():Array<EngineDefinition>
  {
    final layerIds:Array<String> = ["psych", "kade", "forever", "codename", "fpsplus", "leather", "altronix"];

    return [
      {
        id: "psych",
        name: "Psych Engine",
        upstream: "https://github.com/ShadowMario/FNF-PsychEngine",
        version: "1.0.4",
        commit: "5c67ced49e5a98535298a6daa3f8f4ec79ac8399",
        license: "Apache-2.0",
        authors: "Shadow Mario, Riveren and contributors",
        description: "The most widely used PC mod engine: Lua/HScript scripting, practice mode and botplay.",
        features: ["Lua + HScript mod API", "Practice Mode (no fail)", "Botplay", "Chart, Stage and Character editors"],
        popular: true,
        exclusiveSlots: ["lua-api", "psych-events", "botplay", "practice-mode"],
        conflicts: [],
        conflictReasons: new Map(),
        tools: ["botplay", "practice"],
        inspectedHaxeFiles: 157,
        inspectionNotes: "Inspected 157 Haxe files. ClientPrefs/GameplayChangersSubstate expose botplay and practice; FunkinLua owns the Lua API. Psych forks (Dave, BS Engine Mobile, CDEV) replace the same PlayState and are marked incompatible."
      },
      {
        id: "kade",
        name: "Kade Engine",
        upstream: "https://github.com/KadeDev/Kade-Engine",
        version: "0.2.7.1",
        commit: "5025cc45b26e942db099860c150210a7993f1ed9",
        license: "Apache-2.0",
        authors: "KadeDev and contributors",
        description: "Competitive rhythm-game layer with judgement/score tuning, botplay and a reworked input stack.",
        features: ["Competitive judgement and scoring", "Botplay", "Reworked input and offset handling", "Extended chart editor"],
        popular: true,
        exclusiveSlots: ["kade-judgement", "kade-score"],
        conflicts: [],
        conflictReasons: new Map(),
        tools: ["botplay"],
        inspectedHaxeFiles: 94,
        inspectionNotes: "Inspected 94 Haxe files. Highscore.hx and PlayState.hx gate score saving on botplay; judgement/score code is separate from the input layer packaged by FPS Plus, so the two can be layered together in Codebox."
      },
      {
        id: "forever",
        name: "Forever Engine",
        upstream: "https://github.com/SomeKitten/Forever-Engine",
        version: "0.2.7.1",
        commit: "0e0b89ed5bc2bdd5ee1f8898a1859e353702a577",
        license: "NOASSERTION",
        authors: "Yoshubs, SomeKitten and contributors",
        description: "Archived rewrite with an event system, shader pipeline and a reorganised PlayState.",
        features: ["SScript-style event engine", "Shader pipeline", "Reorganised PlayState", "Softcoded weeks and characters"],
        popular: true,
        exclusiveSlots: ["sscript-events", "shader-engine"],
        conflicts: [],
        conflictReasons: new Map(),
        tools: [],
        inspectedHaxeFiles: 58,
        inspectionNotes: "Inspected 58 Haxe files. No Lua/Polymod layer; the engine owns its own meta/state tree and shader classes, which is why it gets dedicated event and shader slots."
      },
      {
        id: "codename",
        name: "Codename Engine",
        upstream: "https://github.com/CodenameCrew/CodenameEngine",
        version: "1.1.0",
        commit: "5c0800fdca0ae627ed8249c8fba79318f5688794",
        license: "Apache-2.0",
        authors: "Codename Crew and contributors",
        description: "Advanced HScript engine with scripted classes, custom states and in-house charter/stage/character editors.",
        features: ["Full HScript class scripting", "Custom state engine", "Charter, Stage and Character editors", "Multi-key note support"],
        popular: true,
        exclusiveSlots: ["codename-hscript", "custom-state-engine"],
        conflicts: [],
        conflictReasons: new Map(),
        tools: [],
        inspectedHaxeFiles: 371,
        inspectionNotes: "Inspected 371 Haxe files. HScript support spans 22 files and the editor suite is written from scratch; its scripting/state slots are disjoint from Psych's Lua API and Forever's event system."
      },
      {
        id: "fpsplus",
        name: "FPS Plus",
        upstream: "https://github.com/ThatRozebudDude/FPS-Plus-Public",
        version: "9.0.0",
        commit: "5fd94ede65a4ae804524d8e07d405fec054853cd",
        license: "NOASSERTION",
        authors: "Rozebud and contributors",
        description: "High-framerate layer with a rebuilt input system, Polymod HScript support and a config menu.",
        features: ["Unlocked/high FPS support", "Rebuilt input system", "Polymod + HScript mods", "In-game config menu"],
        popular: true,
        exclusiveSlots: ["input-engine", "fps-unlock"],
        conflicts: [],
        conflictReasons: new Map(),
        tools: [],
        inspectedHaxeFiles: 205,
        inspectionNotes: "Inspected 205 Haxe files. Polymod is referenced in 44 files and HScript in 22; the input/FPS slots do not overlap Kade's judgement/score slots."
      },
      {
        id: "leather",
        name: "Leather Engine",
        upstream: "https://github.com/Leather128/LeatherEngine",
        version: "0.5.0",
        commit: "177ce7a5984205ac22755240ef932b4ff4439350",
        license: "GPL-3.0",
        authors: "Leather128 and contributors",
        description: "Multi-key engine with Polymod soft modding, a stage editor and botplay/no-death options.",
        features: ["1-21 key support", "Polymod soft modding", "Stage editor", "Botplay and no-death options"],
        popular: true,
        exclusiveSlots: ["multi-key-engine"],
        conflicts: [],
        conflictReasons: new Map(),
        tools: ["botplay", "noDeath"],
        inspectedHaxeFiles: 83,
        inspectionNotes: "Inspected 83 Haxe files. Multi-key support appears across 9 files and botplay/noDeath are handled in OptionsMenu/PlayState. It owns the multi-key slot so it cannot stack with another multi-key layer."
      },
      {
        id: "altronix",
        name: "Altronix Engine",
        upstream: "https://github.com/Altronix-Team/FNF-AltronixEngine",
        version: "git-develop",
        commit: "e7808e83c0d46a923e22a0cd75ab9fea3319557c",
        license: "NOASSERTION",
        authors: "Altronix Team and contributors",
        description: "V-Slice-based engine focused on localization, HScript/Polymod modules, botplay and practice mode.",
        features: ["Localization system", "HScript + Polymod modules", "Botplay and Practice Mode", "Modern chart editor"],
        popular: false,
        exclusiveSlots: ["localization-engine", "polymod-scripts"],
        conflicts: [],
        conflictReasons: new Map(),
        tools: ["botplay", "practice"],
        inspectedHaxeFiles: 433,
        inspectionNotes: "Inspected 433 Haxe files. Localization and Polymod/HScript references are spread across the source; it stays compatible with the popular layer set."
      },
      {
        id: "crow",
        name: "Crow Engine",
        upstream: "https://github.com/EyeDaleHim/Crow-Engine-Haxe-Legacy",
        version: "1.0.0",
        commit: "ea62cd8c547b047eb97d97e82de37b6a04703a08",
        license: "NOASSERTION",
        authors: "EyeDaleHim and contributors",
        description: "Standalone rewrite with its own asset/input/state stack and Lua mod support. Replaces the whole runtime.",
        features: ["Ground-up rewrite", "Lua mod support", "No-script data modding", "Custom asset and input stack"],
        popular: false,
        exclusiveSlots: ["full-runtime"],
        conflicts: layerIds,
        conflictReasons: reasonsFor(layerIds, "Crow Engine is a standalone rewrite with its own runtime and cannot share a process with another engine layer."),
        tools: [],
        inspectedHaxeFiles: 151,
        inspectionNotes: "Inspected 151 Haxe files. It has its own crow/ state, input and asset trees; declared full-runtime and incompatible with every layer engine."
      },
      {
        id: "bsmobile",
        name: "BS Engine Mobile",
        upstream: "https://github.com/MatheusSilver/BS-Engine-Mobile-Legacy",
        version: "0.5",
        commit: "6bf666e8b08ad39c3a5bb1a1c1986a48c9bda2be",
        license: "Apache-2.0",
        authors: "MatheusSilver / Team Siver and contributors",
        description: "Android-first Psych Engine fork with mobile controls, Lua mods and pause-menu practice/botplay.",
        features: ["Android-first controls and UI", "Lua mods", "Pause-menu practice/botplay", "Mobile performance tweaks"],
        popular: false,
        exclusiveSlots: ["psych-fork"],
        conflicts: ["psych"],
        conflictReasons: ["psych" => "BS Engine Mobile is a Psych Engine fork and replaces the same PlayState/Lua layer."],
        tools: ["botplay", "practice"],
        inspectedHaxeFiles: 83,
        inspectionNotes: "Inspected 83 Haxe files. Fork of Psych 0.2.7 with FunkinLua and mobile-specific pause/controls code. Shares the psych-fork slot with Dave and CDEV."
      },
      {
        id: "dave",
        name: "Dave Engine",
        upstream: "https://github.com/Erizur/FNF-DaveEngine",
        version: "3.0.0",
        commit: "fdc39019c9777b1534fe0dbcb81978781261adbf",
        license: "Apache-2.0",
        authors: "Erizur and contributors",
        description: "Psych Engine fork built for Vs. Dave with botplay, custom shaders and extra character features.",
        features: ["Psych Engine fork", "Botplay", "Custom shaders", "Extended character handling"],
        popular: false,
        exclusiveSlots: ["psych-fork"],
        conflicts: ["psych"],
        conflictReasons: ["psych" => "Dave Engine is a Psych Engine fork and replaces the same PlayState/Lua layer."],
        tools: ["botplay"],
        inspectedHaxeFiles: 67,
        inspectionNotes: "Inspected 67 Haxe files. Based on Psych with its own PlayState/OptionsMenu and shader helpers; shares the psych-fork slot with BS Engine Mobile and CDEV."
      },
      {
        id: "doido",
        name: "Doido Engine",
        upstream: "https://github.com/DoidoTeam/FNF-Doido-Engine",
        version: "3.4.1",
        commit: "b4362960c243c4a5c6bdfab567254320d6e062ad",
        license: "Apache-2.0",
        authors: "DiogoTV and contributors",
        description: "Standalone FNF rewrite with Lua/HScript, botplay, practice mode and mobile support. Replaces the whole runtime.",
        features: ["Ground-up rewrite", "Lua + HScript", "Botplay and practice", "Mobile support"],
        popular: false,
        exclusiveSlots: ["full-runtime"],
        conflicts: layerIds,
        conflictReasons: reasonsFor(layerIds, "Doido Engine is a standalone rewrite with its own runtime and cannot share a process with another engine layer."),
        tools: ["botplay", "practice"],
        inspectedHaxeFiles: 80,
        inspectionNotes: "Inspected 80 Haxe files. Own flixel overrides and state tree; declared full-runtime and incompatible with every layer engine."
      },
      {
        id: "plasma",
        name: "Plasma Engine",
        upstream: "https://github.com/swordcube-archives/FNF-Plasma-Engine",
        version: "0.1.0",
        commit: "aa4e0fd1f8b569e90fa511deb9c7e0f3db26d63d",
        license: "GPL-3.0",
        authors: "swordcube and contributors",
        description: "Archived ground-up rewrite with HScript, multi-key notes, botplay and practice mode. Replaces the whole runtime.",
        features: ["Ground-up rewrite", "HScript modding", "Multi-key notes", "Botplay and practice"],
        popular: false,
        exclusiveSlots: ["full-runtime"],
        conflicts: layerIds,
        conflictReasons: reasonsFor(layerIds, "Plasma Engine is a standalone rewrite with its own runtime and cannot share a process with another engine layer."),
        tools: ["botplay", "practice"],
        inspectedHaxeFiles: 68,
        inspectionNotes: "Inspected 68 Haxe files. Own openfl/lime shims and gameplay tree; declared full-runtime and incompatible with every layer engine."
      },
      {
        id: "cdev",
        name: "CDEV Engine",
        upstream: "https://github.com/corecathx/FNF-CDEV-Engine",
        version: "0.2.8",
        commit: "b8491ce0ae993f7faf6b0b19f46037290a4fafc9",
        license: "Apache-2.0",
        authors: "CoreCat and contributors",
        description: "Psych Engine fork with HScript, botplay, extra mobile support and a reworked source tree.",
        features: ["Psych Engine fork", "Botplay", "HScript support", "Mobile support"],
        popular: false,
        exclusiveSlots: ["psych-fork"],
        conflicts: ["psych"],
        conflictReasons: ["psych" => "CDEV Engine is a Psych Engine fork and replaces the same PlayState/Lua layer."],
        tools: ["botplay"],
        inspectedHaxeFiles: 170,
        inspectionNotes: "Inspected 170 Haxe files. Psych-derived PlayState with HScript and mobile branches; shares the psych-fork slot with BS Engine Mobile and Dave."
      }
    ];
  }

  static function reasonsFor(ids:Array<String>, reason:String):Map<String, String>
  {
    final result:Map<String, String> = new Map();
    for (id in ids) result.set(id, reason);
    return result;
  }
}
