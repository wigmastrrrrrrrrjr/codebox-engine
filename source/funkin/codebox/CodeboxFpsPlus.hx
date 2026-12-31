package funkin.codebox;

import flixel.FlxG;
import haxe.Timer;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;

/**
 * Small FPS overlay used by the FPS Plus engine layer.
 *
 * This is a compiled port of the high-FPS display behavior: while FPS Plus is
 * enabled the framerate cap is removed and an FPS counter is drawn above the
 * game. On mobile this intentionally overrides the default mobile framerate
 * cap so FPS Plus behaves like the desktop layer.
 */
class CodeboxFpsPlus
{
  static var overlay:Null<CodeboxFpsOverlay> = null;

  public static function isEnabled():Bool
  {
    return CodeboxRuntime.getActiveLayerIds().indexOf('fpsplus') != -1;
  }

  public static function apply():Void
  {
    if (isEnabled())
    {
      enable();
    }
    else
    {
      disable();
    }
  }

  public static function enable():Void
  {
    if (FlxG.game == null) return;

    // 0 means unlocked in Flixel/OpenFL.
    FlxG.updateFramerate = 0;
    FlxG.drawFramerate = 0;

    if (overlay == null)
    {
      overlay = new CodeboxFpsOverlay();
      FlxG.game.addChild(overlay);
    }
  }

  public static function disable():Void
  {
    if (overlay != null)
    {
      if (overlay.parent != null) overlay.parent.removeChild(overlay);
      overlay = null;
    }

    if (FlxG.game == null) return;

    #if web
    FlxG.updateFramerate = 60;
    FlxG.drawFramerate = 60;
    #elseif mobile
    FlxG.updateFramerate = funkin.Preferences.framerate;
    FlxG.drawFramerate = funkin.Preferences.framerate;
    #else
    if (funkin.Preferences.unlockedFramerate)
    {
      FlxG.updateFramerate = 0;
      FlxG.drawFramerate = 0;
    }
    else
    {
      FlxG.updateFramerate = funkin.Preferences.framerate;
      FlxG.drawFramerate = funkin.Preferences.framerate;
    }
    #end
  }
}

private class CodeboxFpsOverlay extends Sprite
{
  var display:TextField;
  var times:Array<Float> = [];
  var lastUpdate:Float = 0;

  public function new()
  {
    super();
    x = 12;
    y = 12;
    mouseEnabled = false;
    mouseChildren = false;

    display = new TextField();
    display.selectable = false;
    display.mouseEnabled = false;
    display.defaultTextFormat = new TextFormat('_sans', 18, 0xFFFFFF, true);
    display.text = 'FPS: --';
    display.autoSize = TextFieldAutoSize.LEFT;
    display.multiline = false;
    addChild(display);

    addEventListener(Event.ENTER_FRAME, onEnterFrame);
  }

  function onEnterFrame(_:Event):Void
  {
    final now = Timer.stamp();
    times.push(now);
    while (times.length > 0 && times[0] < now - 1)
    {
      times.shift();
    }

    if (now - lastUpdate >= 0.1)
    {
      lastUpdate = now;
      display.text = 'FPS: ' + times.length;
    }
  }
}
