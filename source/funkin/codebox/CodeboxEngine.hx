package funkin.codebox;

import funkin.codebox.EngineCatalog.EngineDefinition;
import funkin.save.Save;
import funkin.util.Constants;
import funkin.modding.PolymodHandler;

#if sys
import sys.io.File;
import sys.FileSystem;
import flixel.util.FlxSave;
#end

using StringTools;

/**
 * Describes one conflict between the engine being toggled and an engine
 * that is already enabled.
 */
typedef ConflictInfo =
{
  var engineId:String;
  var engineName:String;
  var reason:String;
}

/**
 * Result returned by `CodeboxEngine.toggle`.
 */
typedef ToggleResult =
{
  var ok:Bool;
  var needsConfirmation:Bool;
  var conflicts:Array<ConflictInfo>;
  var backupPath:Null<String>;
  var message:String;
}

/**
 * Persistent configuration for the Codebox engine manager.
 */
typedef CodeboxConfig =
{
  var schema:Int;
  var enabled:Array<String>;
  var forced:Array<String>;
  var autoBotplay:Bool;
  var autoPractice:Bool;
  var lastBackup:Null<String>;
}

/**
 * Core manager for Codebox Engine.
 *
 * - Stores the user's engine toggles in `codebox/config.json`.
 * - Defaults popular engines to ON.
 * - Allows compatible engines to be toggled on together.
 * - Detects incompatible engines using the catalog conflict graph.
 * - Backs up save data into `codebox/backups/<timestamp>-<engine>/` before
 *   an incompatible engine is force-enabled.
 * - Materializes a Polymod pack for each engine so enabled layers are part of
 *   the real mod load order.
 */
class CodeboxEngine
{
  public static inline final CODEBOX_DIR:String = 'codebox';
  public static inline final CONFIG_PATH:String = 'codebox/config.json';
  public static inline final BACKUP_DIR:String = 'codebox/backups';

  static var config:Null<CodeboxConfig> = null;
  static var initialized:Bool = false;

  static function ensureInit():Void
  {
    if (!initialized) init();
  }

  /**
   * Load the config file, create the Codebox folder, and make sure the
   * generated engine packs exist.
   */
  public static function init():Void
  {
    if (initialized) return;
    initialized = true;
    // Use the last online engine list before reading config so toggles for
    // newly ported engines are preserved across launches.
    CodeboxRemoteCatalog.loadCache();
    loadConfig();
    syncEnginePacks();
  }

  /**
   * Re-read the config from disk. Used when mods are hot-reloaded.
   */
  public static function reload():Void
  {
    initialized = false;
    config = null;
    init();
  }

  public static function defaultConfig():CodeboxConfig
  {
    return {
      schema: EngineCatalog.CONFIG_SCHEMA,
      enabled: EngineCatalog.defaultEnabledIds(),
      forced: [],
      autoBotplay: false,
      autoPractice: false,
      lastBackup: null
    };
  }

  static function getConfig():CodeboxConfig
  {
    ensureInit();
    if (config == null) config = defaultConfig();
    return config;
  }

  public static function getEnabledIds():Array<String>
  {
    return getConfig().enabled.copy();
  }

  public static function getForcedIds():Array<String>
  {
    return getConfig().forced.copy();
  }

  public static function getEnabledDefs():Array<EngineDefinition>
  {
    final result:Array<EngineDefinition> = [];
    for (id in getConfig().enabled)
    {
      final def = EngineCatalog.get(id);
      if (def != null) result.push(def);
    }
    return result;
  }

  public static function isActive(id:String):Bool
  {
    return getConfig().enabled.indexOf(id) != -1;
  }

  public static function isForced(id:String):Bool
  {
    return getConfig().forced.indexOf(id) != -1;
  }

  public static function getAutoBotplay():Bool
  {
    return getConfig().autoBotplay;
  }

  public static function getAutoPractice():Bool
  {
    return getConfig().autoPractice;
  }

  public static function setAutoBotplay(value:Bool):Void
  {
    final cfg = getConfig();
    if (cfg.autoBotplay == value) return;
    cfg.autoBotplay = value;
    saveConfig();
  }

  public static function setAutoPractice(value:Bool):Void
  {
    final cfg = getConfig();
    if (cfg.autoPractice == value) return;
    cfg.autoPractice = value;
    saveConfig();
  }

  public static function getLastBackup():Null<String>
  {
    return getConfig().lastBackup;
  }

  /**
   * Return every reason why `id` cannot be enabled alongside `againstIds`.
   * An engine never conflicts with itself.
   */
  public static function getConflicts(id:String, againstIds:Array<String>):Array<ConflictInfo>
  {
    final result:Array<ConflictInfo> = [];
    final a = EngineCatalog.get(id);
    if (a == null) return result;

    for (otherId in againstIds)
    {
      if (otherId == id) continue;
      final b = EngineCatalog.get(otherId);
      if (b == null) continue;

      // Explicit conflict, in either direction.
      if (a.conflicts.indexOf(otherId) != -1)
      {
        result.push({
          engineId: otherId,
          engineName: b.name,
          reason: a.conflictReasons.get(otherId) ?? '${a.name} explicitly conflicts with ${b.name}.'
        });
        continue;
      }
      if (b.conflicts.indexOf(id) != -1)
      {
        result.push({
          engineId: otherId,
          engineName: b.name,
          reason: b.conflictReasons.get(id) ?? '${b.name} explicitly conflicts with ${a.name}.'
        });
        continue;
      }

      // Shared exclusive slot.
      var sharedSlot:Null<String> = null;
      for (slot in a.exclusiveSlots)
      {
        if (b.exclusiveSlots.indexOf(slot) != -1)
        {
          sharedSlot = slot;
          break;
        }
      }
      if (sharedSlot != null)
      {
        result.push({
          engineId: otherId,
          engineName: b.name,
          reason: 'Both ${a.name} and ${b.name} claim the exclusive "${sharedSlot}" layer.'
        });
      }
    }

    return result;
  }

  /**
   * Conflicts between `id` and the engines that are currently enabled.
   */
  public static function getConflictsWithEnabled(id:String):Array<ConflictInfo>
  {
    final others:Array<String> = [];
    for (otherId in getConfig().enabled)
    {
      if (otherId != id) others.push(otherId);
    }
    return getConflicts(id, others);
  }

  /**
   * Return true if the engine is currently enabled and forced despite conflicts.
   */
  public static function isActiveForced(id:String):Bool
  {
    if (!isActive(id)) return false;
    return isForced(id) || getConflictsWithEnabled(id).length > 0;
  }

  /**
   * Toggle an engine.
   *
   * When enabling an engine that conflicts with the current enabled set:
   * - If `force` is false, returns `needsConfirmation = true` and does not
   *   change anything.
   * - If `force` is true, backs up user data to a folder first. If the backup
   *   fails, the engine is NOT enabled and `ok` is false.
   */
  public static function toggle(id:String, force:Bool = false):ToggleResult
  {
    final def = EngineCatalog.get(id);
    if (def == null)
    {
      return {
        ok: false,
        needsConfirmation: false,
        conflicts: [],
        backupPath: null,
        message: 'Unknown engine: $id'
      };
    }

    final cfg = getConfig();

    if (cfg.enabled.indexOf(id) != -1)
    {
      cfg.enabled.remove(id);
      cfg.forced.remove(id);
      saveConfig();
      return {
        ok: true,
        needsConfirmation: false,
        conflicts: [],
        backupPath: null,
        message: '${def.name} disabled. Changes apply on next launch.'
      };
    }

    final conflicts = getConflictsWithEnabled(id);

    if (conflicts.length > 0 && !force)
    {
      return {
        ok: false,
        needsConfirmation: true,
        conflicts: conflicts,
        backupPath: null,
        message: '${def.name} is incompatible with ${conflicts.length} enabled engine(s). Backup required before force-enabling.'
      };
    }

    var backupPath:Null<String> = null;
    if (conflicts.length > 0)
    {
      backupPath = backupBeforeIncompatible(id, conflicts);
      if (backupPath == null)
      {
        return {
          ok: false,
          needsConfirmation: false,
          conflicts: conflicts,
          backupPath: null,
          message: 'Could not back up save data. ${def.name} was NOT enabled.'
        };
      }
    }

    if (cfg.enabled.indexOf(id) == -1) cfg.enabled.push(id);

    if (conflicts.length > 0)
    {
      if (cfg.forced.indexOf(id) == -1) cfg.forced.push(id);
    }
    else
    {
      cfg.forced.remove(id);
    }

    if (backupPath != null) cfg.lastBackup = backupPath;
    saveConfig();

    return {
      ok: true,
      needsConfirmation: false,
      conflicts: conflicts,
      backupPath: backupPath,
      message: backupPath != null
        ? '${def.name} force-enabled. Save data backed up to $backupPath'
        : '${def.name} enabled. Changes apply on next launch.'
    };
  }

  /**
   * Restore the default popular engine selection. The curated popular set is
   * disjoint, so this never requires a backup.
   */
  public static function restoreDefaults():Void
  {
    final cfg = getConfig();
    cfg.enabled = EngineCatalog.defaultEnabledIds();
    cfg.forced = [];
    cfg.autoBotplay = false;
    cfg.autoPractice = false;
    saveConfig();
  }

  /**
   * Write a backup folder containing the full save JSON, raw save slots,
   * any `.sol` files we can find, the engine config, and restore notes.
   *
   * @return The backup folder path, or null if the backup failed.
   */
  public static function backupBeforeIncompatible(engineId:String, conflicts:Array<ConflictInfo>):Null<String>
  {
    #if sys
    final def = EngineCatalog.get(engineId);
    final engineName = def != null ? def.name : engineId;

    try
    {
      if (!ensureDir(CODEBOX_DIR)) return null;
      if (!ensureDir(BACKUP_DIR)) return null;

      var folderName = Std.string(Std.int(Date.now().getTime())) + '-' + engineId;
      var backupPath = haxe.io.Path.join([BACKUP_DIR, folderName]);
      var suffix = 1;
      while (FileSystem.exists(backupPath))
      {
        folderName = Std.string(Std.int(Date.now().getTime())) + '-' + engineId + '-' + suffix;
        backupPath = haxe.io.Path.join([BACKUP_DIR, folderName]);
        suffix++;
      }

      if (!ensureDir(backupPath)) return null;

      // 1. Engine configuration as it was before the incompatible enable.
      if (!writeText(haxe.io.Path.join([backupPath, 'engines.json']), haxe.Json.stringify(getConfig(), null, '  '))) return null;

      // 2. Current full save as readable JSON.
      var saveIncluded = false;
      try
      {
        final saveJson = Save.instance.serializeJson(true);
        if (writeText(haxe.io.Path.join([backupPath, 'save.json']), saveJson)) saveIncluded = true;
      }
      catch (e:Dynamic)
      {
        trace('[CODEBOX] Could not serialize Save.instance: $e');
      }

      // 3. Raw FlxSave slots (including legacy slot) serialized for recovery.
      var slotsIncluded = false;
      try
      {
        final slots:Dynamic = {};
        for (slot in 1...11)
        {
          var slotSave = new FlxSave();
          slotSave.bind(Constants.SAVE_NAME + slot, Constants.SAVE_PATH);
          if (!slotSave.isEmpty())
          {
            try
            {
              Reflect.setField(slots, 'slot$slot', haxe.Serializer.run(slotSave.data));
            }
            catch (e:Dynamic)
            {
              Reflect.setField(slots, 'slot$slot', 'serialization failed: $e');
            }
          }
        }

        var legacySave = new FlxSave();
        legacySave.bind(Constants.SAVE_NAME_LEGACY, Constants.SAVE_PATH_LEGACY);
        if (!legacySave.isEmpty())
        {
          try
          {
            Reflect.setField(slots, 'legacy', haxe.Serializer.run(legacySave.data));
          }
          catch (e:Dynamic)
          {
            Reflect.setField(slots, 'legacy', 'serialization failed: $e');
          }
        }

        final slotFields = Reflect.fields(slots);
        if (slotFields.length > 0)
        {
          slotsIncluded = writeText(haxe.io.Path.join([backupPath, 'save-slots.json']), haxe.Json.stringify(slots, null, '  '));
        }
      }
      catch (e:Dynamic)
      {
        trace('[CODEBOX] Could not serialize raw save slots: $e');
      }

      // 4. Copy actual .sol files from the FlxSave locations if accessible.
      var solCopied = copySolFiles(backupPath);

      // Do not force-enable an incompatible engine unless at least one copy of
      // the user's save data made it into the backup folder.
      if (!saveIncluded && !slotsIncluded && solCopied == 0)
      {
        trace('[CODEBOX] Backup failed: no save data could be written.');
        return null;
      }

      // 5. Manifest and restore instructions.
      final conflictLines:Array<String> = [];
      for (c in conflicts) conflictLines.push('- ${c.engineName}: ${c.reason}');

      final manifest = {
        engineId: engineId,
        engineName: engineName,
        createdAt: Std.string(Date.now()),
        conflicts: [for (c in conflicts) c.engineId],
        conflictReasons: [for (c in conflicts) c.reason],
        saveJsonIncluded: saveIncluded,
        solFilesCopied: solCopied
      };
      if (!writeText(haxe.io.Path.join([backupPath, 'manifest.json']), haxe.Json.stringify(manifest, null, '  '))) return null;

      final readme = [
        'Codebox Engine save backup',
        '==========================',
        'Created: ' + Std.string(Date.now()),
        'Reason: force-enabling incompatible engine "' + engineName + '" (' + engineId + ')',
        '',
        'Conflicts:',
        conflictLines.join('\n'),
        '',
        'Files in this folder:',
        '- save.json: readable JSON of your main save data.',
        '- save-slots.json: serialized raw FlxSave slots.',
        '- engines.json: engine toggles before the change.',
        '- manifest.json: details about this backup.',
        '- sol/: copies of .sol save files when accessible.',
        '',
        'To restore, copy the files from sol/ back to your save directory,',
        'or use save.json as a reference for your scores/settings.'
      ].join('\n');
      if (!writeText(haxe.io.Path.join([backupPath, 'README.txt']), readme)) return null;

      trace('[CODEBOX] Backup written to $backupPath');
      return backupPath;
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Backup failed: $e');
      return null;
    }
    #else
    return null;
    #end
  }

  #if sys
  static function copySolFiles(backupPath:String):Int
  {
    var copied = 0;
    final dirs:Array<String> = [];
    try
    {
      final appStorage = lime.system.System.applicationStorageDirectory;
      if (appStorage != null && appStorage != '')
      {
        dirs.push(haxe.io.Path.normalize(appStorage + '/../../../' + Constants.SAVE_PATH));
      }
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Could not resolve applicationStorageDirectory: $e');
    }

    try
    {
      dirs.push(haxe.io.Path.join([Sys.getCwd(), Constants.SAVE_PATH]));
      dirs.push(haxe.io.Path.join([Sys.getCwd(), 'FunkinCrew']));
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Could not resolve cwd save directories: $e');
    }

    final solDir = haxe.io.Path.join([backupPath, 'sol']);
    var madeSolDir = false;

    for (dir in dirs)
    {
      try
      {
        if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
        for (file in FileSystem.readDirectory(dir))
        {
          if (!file.endsWith('.sol')) continue;
          if (!madeSolDir)
          {
            if (!ensureDir(solDir)) break;
            madeSolDir = true;
          }
          final src = haxe.io.Path.join([dir, file]);
          final dest = haxe.io.Path.join([solDir, file]);
          if (!FileSystem.exists(dest))
          {
            File.saveBytes(dest, File.getBytes(src));
            copied++;
          }
        }
      }
      catch (e:Dynamic)
      {
        trace('[CODEBOX] Could not copy .sol files from $dir: $e');
      }
    }

    return copied;
  }
  #end

  // ---------------------------------------------------------------------------
  // Engine packs (real Polymod mods)
  // ---------------------------------------------------------------------------

  public static function packDirName(id:String):String
  {
    return EngineCatalog.PACK_PREFIX + id;
  }

  public static function packDirPath(id:String):String
  {
    return haxe.io.Path.join([PolymodHandler.MOD_FOLDER, packDirName(id)]);
  }

  /**
   * Create/update the Polymod pack folder for every catalog engine.
   * Enabled packs are included in the mod list loaded by Polymod; disabled
   * packs stay on disk but are not loaded.
   */
  public static function syncEnginePacks():Void
  {
    #if sys
    for (def in EngineCatalog.all())
    {
      final dir = packDirPath(def.id);
      if (!ensureDir(dir)) continue;

      final meta = {
        title: 'Codebox Layer: ${def.name}',
        description: '${def.description} Packaged for mobile by Codebox Engine from ${def.upstream} (${def.commit.substr(0, 8)}).',
        contributors: [{name: def.authors}],
        api_version: '0.8.0',
        mod_version: '1.0.0',
        license: def.license
      };

      writeText(haxe.io.Path.join([dir, '_polymod_meta.json']), haxe.Json.stringify(meta, null, '  '));

      final info = {
        id: def.id,
        name: def.name,
        upstream: def.upstream,
        version: def.version,
        commit: def.commit,
        license: def.license,
        popular: def.popular,
        exclusiveSlots: def.exclusiveSlots,
        conflicts: def.conflicts,
        tools: def.tools,
        features: def.features
      };
      final dataDir = haxe.io.Path.join([dir, 'data']);
      if (ensureDir(dataDir))
      {
        writeText(haxe.io.Path.join([dataDir, 'codebox_engine.json']), haxe.Json.stringify(info, null, '  '));
      }
    }
    #end
  }

  /**
   * Filter the full list of Polymod mod directories: keep every user mod, but
   * only include the generated `codebox_<id>` pack when that engine is active.
   */
  public static function filterModDirs(allDirs:Array<String>):Array<String>
  {
    ensureInit();
    final result:Array<String> = [];
    for (dir in allDirs)
    {
      if (dir.startsWith(EngineCatalog.PACK_PREFIX))
      {
        final id = dir.substr(EngineCatalog.PACK_PREFIX.length);
        if (EngineCatalog.exists(id) && isActive(id)) result.push(dir);
      }
      else
      {
        result.push(dir);
      }
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Config file IO
  // ---------------------------------------------------------------------------

  static function loadConfig():Void
  {
    config = defaultConfig();

    #if sys
    try
    {
      if (!FileSystem.exists(CONFIG_PATH))
      {
        saveConfig();
        return;
      }

      final text = File.getContent(CONFIG_PATH);
      final raw:Dynamic = haxe.Json.parse(text);
      if (raw == null)
      {
        saveConfig();
        return;
      }

      final cfg = defaultConfig();

      final enabledRaw:Dynamic = Reflect.field(raw, 'enabled');
      if (enabledRaw != null && Std.isOfType(enabledRaw, Array))
      {
        cfg.enabled = [];
        for (item in cast(enabledRaw, Array<Dynamic>))
        {
          if (Std.isOfType(item, String))
          {
            final id:String = cast item;
            if (EngineCatalog.exists(id) && cfg.enabled.indexOf(id) == -1) cfg.enabled.push(id);
          }
        }
      }

      final forcedRaw:Dynamic = Reflect.field(raw, 'forced');
      if (forcedRaw != null && Std.isOfType(forcedRaw, Array))
      {
        cfg.forced = [];
        for (item in cast(forcedRaw, Array<Dynamic>))
        {
          if (Std.isOfType(item, String))
          {
            final id:String = cast item;
            if (cfg.enabled.indexOf(id) != -1 && cfg.forced.indexOf(id) == -1) cfg.forced.push(id);
          }
        }
      }

      final autoBotplayRaw:Dynamic = Reflect.field(raw, 'autoBotplay');
      if (Type.typeof(autoBotplayRaw) == TBool) cfg.autoBotplay = cast autoBotplayRaw;

      final autoPracticeRaw:Dynamic = Reflect.field(raw, 'autoPractice');
      if (Type.typeof(autoPracticeRaw) == TBool) cfg.autoPractice = cast autoPracticeRaw;

      final lastBackupRaw:Dynamic = Reflect.field(raw, 'lastBackup');
      if (Std.isOfType(lastBackupRaw, String)) cfg.lastBackup = cast lastBackupRaw;

      config = cfg;
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Failed to read config, using defaults: $e');
      config = defaultConfig();
      saveConfig();
    }
    #end
  }

  static function saveConfig():Void
  {
    #if sys
    try
    {
      if (!ensureDir(CODEBOX_DIR)) return;
      writeText(CONFIG_PATH, haxe.Json.stringify(getConfig(), null, '  '));
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Failed to save config: $e');
    }
    #end
  }

  #if sys
  static function ensureDir(path:String):Bool
  {
    if (path == '' || path == '.' || path == '/') return true;
    try
    {
      if (FileSystem.exists(path)) return FileSystem.isDirectory(path);
      final parent = haxe.io.Path.directory(path);
      if (parent != '' && parent != path && !FileSystem.exists(parent)) ensureDir(parent);
      FileSystem.createDirectory(path);
      return true;
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Could not create directory $path: $e');
      return false;
    }
  }

  static function writeText(path:String, content:String):Bool
  {
    try
    {
      final parent = haxe.io.Path.directory(path);
      if (parent != '' && !ensureDir(parent)) return false;
      File.saveContent(path, content);
      return true;
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Could not write $path: $e');
      return false;
    }
  }
  #end
}
