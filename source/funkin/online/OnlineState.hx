package funkin.online;

import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.audio.FunkinSound;
import funkin.ui.AtlasText.AtlasFont;
import funkin.ui.MusicBeatState;
import funkin.ui.TextMenuList;
import funkin.ui.TextMenuList.TextMenuItem;
import funkin.ui.mainmenu.MainMenuState;

/**
 * Online lobby screen.
 *
 * This is the first UI shell for matchmaking. The WebSocket match server and
 * Supabase lobby integration will plug into this state next; for now it lets
 * the player select a side and shows the waiting screen.
 */
class OnlineState extends MusicBeatState
{
  static final TILE:Int = 80;
  static final ITEM_SCALE:Float = 0.72;

  var items:TextMenuList;
  var titleText:FlxText;
  var statusText:FlxText;
  var selectedRole:String = '';

  public function new()
  {
    super();
  }

  override function create():Void
  {
    super.create();

    // Purple checkerboard background, matching the Codebox icon.
    for (y in 0...Std.int(Math.ceil(FlxG.height / TILE)))
    {
      for (x in 0...Std.int(Math.ceil(FlxG.width / TILE)))
      {
        final tile = new FlxSprite(x * TILE, y * TILE);
        tile.makeGraphic(TILE + 1, TILE + 1, ((x + y) % 2 == 0) ? 0xFF8B3EFF : 0xFF6F2ADF);
        tile.scrollFactor.set(0, 0);
        add(tile);
      }
    }

    titleText = new FlxText(0, 180, FlxG.width, 'waiting for players', 46);
    titleText.setFormat(Paths.font('vcr.ttf'), 46, FlxColor.WHITE, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    titleText.borderSize = 3;
    titleText.scrollFactor.set(0, 0);
    add(titleText);

    statusText = new FlxText(0, 260, FlxG.width, 'Choose a side to join the online lobby.', 22);
    statusText.setFormat(Paths.font('vcr.ttf'), 22, FlxColor.WHITE, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    statusText.borderSize = 2;
    statusText.scrollFactor.set(0, 0);
    add(statusText);

    items = new TextMenuList();
    items.onChange.add(function(_:TextMenuItem)
    {
      // Selection sound is handled by TextMenuList.
    });
    add(items);

    createItem('PLAY AS NORMAL PLAYER (P1)', function() selectRole('Normal Player (P1)'));
    createItem('PLAY AS OPPONENT (P2)', function() selectRole('Opponent (P2)'));
    createItem('BACK', goBack);

    #if mobile
    addBackButton(FlxG.width - 230, FlxG.height - 200, FlxColor.WHITE, goBack, 1.0);
    #end
  }

  function createItem(label:String, callback:Void->Void):Void
  {
    final item = items.createItem(0, 0, label, AtlasFont.BOLD, callback, true);
    item.y = 340 + items.length * 58;
    item.atlasText.scale.set(ITEM_SCALE, ITEM_SCALE);
    item.width = item.atlasText.width * ITEM_SCALE;
    item.height = item.atlasText.height * ITEM_SCALE;
    item.screenCenter(X);
    item.scrollFactor.set(0, 0);
  }

  function selectRole(role:String):Void
  {
    selectedRole = role;
    statusText.text = 'Selected: $role\nWaiting for another player...';
    FunkinSound.playOnce(Paths.sound('confirmMenu'));
  }

  function goBack():Void
  {
    FunkinSound.playOnce(Paths.sound('cancelMenu'));
    FlxG.switchState(() -> new MainMenuState());
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    if (controls.BACK_P) goBack();
  }
}
