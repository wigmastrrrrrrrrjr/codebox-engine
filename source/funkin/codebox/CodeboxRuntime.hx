package funkin.codebox;

import funkin.codebox.EngineCatalog.EngineDefinition;

/**
 * Runtime view of the enabled Codebox engine layers.
 *
 * Engine packs provide metadata and are loaded through Polymod, while this
 * class exposes their gameplay tools (botplay, practice) to compiled hooks in
 * PlayState/PauseSubState.
 */
class CodeboxRuntime
{
  public static function getActiveLayers():Array<EngineDefinition>
  {
    return CodeboxEngine.getEnabledDefs();
  }

  public static function getActiveLayerIds():Array<String>
  {
    return [for (def in getActiveLayers()) def.id];
  }

  public static function getActiveLayerNames():Array<String>
  {
    return [for (def in getActiveLayers()) def.name];
  }

  /**
   * True when at least one enabled engine layer declares the given tool.
   */
  public static function hasTool(tool:String):Bool
  {
    for (def in getActiveLayers())
    {
      if (def.tools.indexOf(tool) != -1) return true;
    }
    return false;
  }

  public static function hasBotplay():Bool
  {
    return hasTool('botplay');
  }

  public static function hasPractice():Bool
  {
    return hasTool('practice');
  }

  public static function shouldAutoBotplay():Bool
  {
    return CodeboxEngine.getAutoBotplay() && hasBotplay();
  }

  public static function shouldAutoPractice():Bool
  {
    return CodeboxEngine.getAutoPractice() && hasPractice();
  }

  public static function hasNoDeath():Bool
  {
    return hasTool('noDeath');
  }

  /**
   * Leather Engine and compatible layers can keep the player from dying even
   * at minimum health.
   */
  public static function shouldPreventDeath():Bool
  {
    return hasNoDeath();
  }

  /**
   * Human readable list of active layers, for debug/UI purposes.
   */
  public static function describeActiveLayers():String
  {
    final names = getActiveLayerNames();
    if (names.length == 0) return 'None';
    return names.join(', ');
  }
}
