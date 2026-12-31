package funkin.codebox;

import funkin.codebox.EngineCatalog.EngineDefinition;
import openfl.events.Event;
import openfl.events.IOErrorEvent;
import openfl.events.SecurityErrorEvent;
import openfl.net.URLLoader;
import openfl.net.URLLoaderDataFormat;
import openfl.net.URLRequest;
#if sys
import sys.io.File;
import sys.FileSystem;
#end

using StringTools;

/**
 * Fetches the list of ported engines from the Codebox online catalog.
 *
 * The catalog is cached locally so the manager still works offline. When the
 * online list changes (a new engine is ported), the app picks it up without
 * shipping a new APK.
 */
class CodeboxRemoteCatalog
{
  public static inline final DEFAULT_CATALOG_URL:String = 'https://raw.githubusercontent.com/wigmastrrrrrrrrjr/codebox-engine/main/engine-index.json';
  public static inline final CONFIG_DIR:String = 'codebox';
  public static inline final CACHE_PATH:String = 'codebox/engine-cache.json';
  public static inline final URL_OVERRIDE_PATH:String = 'codebox/catalog_url.txt';

  static var fetching:Bool = false;
  static var activeLoader:Null<URLLoader> = null;

  /**
   * The catalog URL. Can be overridden by a build define or by dropping a URL
   * into codebox/catalog_url.txt (useful for pointing at a Worker/Supabase
   * endpoint without rebuilding the APK).
   */
  public static function getCatalogUrl():String
  {
    #if CODEBOX_CATALOG_URL
    return CODEBOX_CATALOG_URL;
    #else
    #if sys
    try
    {
      if (FileSystem.exists(URL_OVERRIDE_PATH))
      {
        final overrideUrl = File.getContent(URL_OVERRIDE_PATH).trim();
        if (overrideUrl != '') return overrideUrl;
      }
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Could not read catalog URL override: $e');
    }
    #end
    return DEFAULT_CATALOG_URL;
    #end
  }

  /**
   * Load the locally cached remote catalog synchronously. Called before engine
   * config is read so newly ported engine IDs survive save-file filtering.
   */
  public static function loadCache():Bool
  {
    #if sys
    try
    {
      if (!FileSystem.exists(CACHE_PATH)) return false;
      final text = File.getContent(CACHE_PATH);
      return applyJson(text);
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Could not read cached engine list: $e');
      return false;
    }
    #else
    return false;
    #end
  }

  /**
   * Download the online catalog and update the cache. Safe to call on startup;
   * a failure leaves the bundled/cached catalog intact.
   */
  public static function refreshAsync(?onDone:Bool->Void):Void
  {
    if (fetching)
    {
      if (onDone != null) onDone(false);
      return;
    }

    final url = getCatalogUrl();
    if (url == null || url == '')
    {
      if (onDone != null) onDone(false);
      return;
    }

    fetching = true;
    try
    {
      final loader = new URLLoader();
      loader.dataFormat = URLLoaderDataFormat.TEXT;
      activeLoader = loader;
      loader.addEventListener(Event.COMPLETE, function(_:Event)
      {
        fetching = false;
        final data:String = Std.string(loader.data);
        final changed = applyJson(data);
        if (changed)
        {
          saveCache(data);
          trace('[CODEBOX] Online engine list updated (${EngineCatalog.all().length} engines).');
        }
        loader.close();
        activeLoader = null;
        if (onDone != null) onDone(changed);
      });
      loader.addEventListener(IOErrorEvent.IO_ERROR, function(event:IOErrorEvent)
      {
        fetching = false;
        activeLoader = null;
        trace('[CODEBOX] Online engine list request failed: ${event.text}');
        if (onDone != null) onDone(false);
      });
      loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, function(event:SecurityErrorEvent)
      {
        fetching = false;
        activeLoader = null;
        trace('[CODEBOX] Online engine list security error: ${event.text}');
        if (onDone != null) onDone(false);
      });
      loader.load(new URLRequest(url));
    }
    catch (e:Dynamic)
    {
      fetching = false;
      activeLoader = null;
      trace('[CODEBOX] Online engine list request error: $e');
      if (onDone != null) onDone(false);
    }
  }

  public static function isFetching():Bool
  {
    return fetching;
  }

  /**
   * Parse and apply a catalog JSON document. Returns true if the catalog was
   * valid and contained at least one engine.
   */
  public static function applyJson(jsonText:String):Bool
  {
    try
    {
      final raw:Dynamic = haxe.Json.parse(jsonText);
      final defs = parseDefinitions(raw);
      if (defs.length == 0) return false;
      EngineCatalog.setRemote(defs);
      return true;
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Invalid online engine list: $e');
      return false;
    }
  }

  static function parseDefinitions(raw:Dynamic):Array<EngineDefinition>
  {
    if (raw == null) return [];

    var entries:Array<Dynamic> = null;
    if (Std.isOfType(raw, Array))
    {
      entries = cast raw;
    }
    else
    {
      final enginesField:Dynamic = Reflect.field(raw, 'engines');
      if (enginesField != null && Std.isOfType(enginesField, Array)) entries = cast enginesField;
    }

    if (entries == null) return [];

    final result:Array<EngineDefinition> = [];
    final seen:Map<String, Bool> = new Map();

    for (entry in entries)
    {
      if (entry == null) continue;
      final id = stringField(entry, 'id', '');
      if (id == '' || seen.exists(id)) continue;

      final def:EngineDefinition = {
        id: id,
        name: stringField(entry, 'name', id),
        upstream: stringField(entry, 'upstream', ''),
        version: stringField(entry, 'version', '0.0.0'),
        commit: stringField(entry, 'commit', ''),
        license: stringField(entry, 'license', 'NOASSERTION'),
        authors: stringField(entry, 'authors', ''),
        description: stringField(entry, 'description', ''),
        features: stringArrayField(entry, 'features'),
        popular: boolField(entry, 'popular', false),
        exclusiveSlots: stringArrayField(entry, 'exclusiveSlots'),
        conflicts: stringArrayField(entry, 'conflicts'),
        conflictReasons: stringMapField(entry, 'conflictReasons'),
        tools: stringArrayField(entry, 'tools'),
        inspectedHaxeFiles: intField(entry, 'inspectedHaxeFiles', 0),
        inspectionNotes: stringField(entry, 'inspectionNotes', '')
      };

      seen.set(id, true);
      result.push(def);
    }

    return result;
  }

  static function stringField(obj:Dynamic, field:String, fallback:String):String
  {
    final value:Dynamic = Reflect.field(obj, field);
    if (value != null && Std.isOfType(value, String)) return cast value;
    return fallback;
  }

  static function boolField(obj:Dynamic, field:String, fallback:Bool):Bool
  {
    final value:Dynamic = Reflect.field(obj, field);
    if (value != null && Std.isOfType(value, Bool)) return cast value;
    return fallback;
  }

  static function intField(obj:Dynamic, field:String, fallback:Int):Int
  {
    final value:Dynamic = Reflect.field(obj, field);
    if (value != null && Std.isOfType(value, Float)) return Std.int(value);
    return fallback;
  }

  static function stringArrayField(obj:Dynamic, field:String):Array<String>
  {
    final result:Array<String> = [];
    final value:Dynamic = Reflect.field(obj, field);
    if (value != null && Std.isOfType(value, Array))
    {
      for (item in cast(value, Array<Dynamic>))
      {
        if (item != null && Std.isOfType(item, String)) result.push(cast item);
      }
    }
    return result;
  }

  static function stringMapField(obj:Dynamic, field:String):Map<String, String>
  {
    final result:Map<String, String> = new Map();
    final value:Dynamic = Reflect.field(obj, field);
    if (value != null && !Std.isOfType(value, Array) && !Std.isOfType(value, String))
    {
      for (key in Reflect.fields(value))
      {
        final item:Dynamic = Reflect.field(value, key);
        if (item != null && Std.isOfType(item, String)) result.set(key, cast item);
      }
    }
    return result;
  }

  static function saveCache(text:String):Void
  {
    #if sys
    try
    {
      if (!FileSystem.exists(CONFIG_DIR)) FileSystem.createDirectory(CONFIG_DIR);
      File.saveContent(CACHE_PATH, text);
    }
    catch (e:Dynamic)
    {
      trace('[CODEBOX] Could not write engine cache: $e');
    }
    #end
  }
}
