package funkin.ui.options;

import flixel.FlxObject;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.codebox.CodeboxEngine;
import funkin.codebox.CodeboxEngine.ConflictInfo;
import funkin.codebox.CodeboxFpsPlus;
import funkin.codebox.CodeboxRemoteCatalog;
import funkin.codebox.CodeboxRuntime;
import funkin.codebox.EngineCatalog;
import funkin.codebox.EngineCatalog.EngineDefinition;
import funkin.ui.AtlasText.AtlasFont;
import funkin.ui.Page;
import funkin.ui.Prompt;
import funkin.ui.Prompt.ButtonStyle;
import funkin.ui.TextMenuList;
import funkin.ui.TextMenuList.TextMenuItem;
#if FEATURE_TOUCH_CONTROLS
import funkin.mobile.ui.FunkinBackButton;
#end

private typedef MenuEntryMeta =
{
  var kind:String;
  var id:String;
}

/**
 * Touch-friendly Codebox Engine manager page.
 *
 * Lists the curated FNF engine layers, shows which are enabled, warns about
 * conflicts, and requires a save-data backup before force-enabling an
 * incompatible layer.
 */
class CodeboxEnginesMenu extends Page<OptionsState.OptionsMenuPageName>
{
  static final CAMERA_MARGIN:Int = 150;
  static final ITEM_SPACING:Int = 56;
  static final ITEM_SCALE:Float = 0.72;

  var items:TextMenuList;
  var descText:FlxText;
  var camFocusPoint:FlxObject;
  var prompt:Null<Prompt> = null;

  var definitions:Array<EngineDefinition> = [];
  var engineItems:Array<TextMenuItem> = [];
  var entryMeta:Array<MenuEntryMeta> = [];
  var toolItems:Map<String, TextMenuItem> = new Map();
  var refreshItem:TextMenuItem;
  var defaultsItem:TextMenuItem;
  var backItem:TextMenuItem;

  var lastMessage:String = '';

  public function new()
  {
    super();

    CodeboxEngine.init();

    add(items = new TextMenuList());

    definitions = EngineCatalog.all();
    for (def in definitions)
    {
      final id = def.id;
      final item = addItem('', 'engine', id, function() onEnginePressed(id));
      engineItems.push(item);
    }

    toolItems.set('botplay', addItem('', 'tool', 'botplay', function() onToolPressed('botplay')));
    toolItems.set('practice', addItem('', 'tool', 'practice', function() onToolPressed('practice')));
    refreshItem = addItem('REFRESH ENGINE LIST', 'refresh', '', onRefreshList);
    defaultsItem = addItem('RESTORE POPULAR DEFAULTS', 'defaults', '', onRestoreDefaults);
    backItem = addItem('BACK', 'back', '', exit);

    camFocusPoint = new FlxObject(0, 0, 140, 70);
    add(camFocusPoint);

    descText = new FlxText(50, FlxG.height - 130, FlxG.width - 100, '', 18);
    descText.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    descText.borderSize = 2;
    descText.wordWrap = true;
    descText.scrollFactor.set(0, 0);
    add(descText);

    items.onChange.add(onItemChange);

    #if FEATURE_TOUCH_CONTROLS
    var backButton = new FunkinBackButton(FlxG.width - 230, FlxG.height - 200, FlxColor.WHITE, exit);
    backButton.scrollFactor.set(0, 0);
    add(backButton);
    #end

    refreshLabels();
    if (items.members.length > 0)
    {
      camFocusPoint.y = items.members[0].y;
      updateDescription();
    }
  }

  function addItem(label:String, kind:String, id:String, callback:Void->Void):TextMenuItem
  {
    final y = 60 + items.length * ITEM_SPACING;
    final item = items.createItem(0, y, label, AtlasFont.BOLD, callback, true);
    entryMeta.push({kind: kind, id: id});
    layoutItem(item);
    return item;
  }

  /**
   * The bitmap menu font is very large on phones. Scale the label down and
   * keep the clickable item width/height in sync for touch controls.
   */
  function layoutItem(item:TextMenuItem):Void
  {
    if (item == null) return;
    if (item.atlasText != null)
    {
      item.atlasText.scale.set(ITEM_SCALE, ITEM_SCALE);
      item.width = item.atlasText.width * ITEM_SCALE;
      item.height = item.atlasText.height * ITEM_SCALE;
    }
    item.screenCenter(X);
  }

  /**
   * Point the main camera at this page. Called by OptionsState when switching
   * in, so simply constructing the page does not steal the camera from
   * OptionsMenu.
   */
  public function focusCamera():Void
  {
    if (camFocusPoint == null) return;
    if (items != null && items.members.length > 0)
    {
      camFocusPoint.y = items.members[items.selectedIndex].y;
    }
    FlxG.camera.follow(camFocusPoint, null, 0.085);
    FlxG.camera.deadzone.set(0, CAMERA_MARGIN / 2, FlxG.camera.width, FlxG.camera.height - CAMERA_MARGIN + 40);
    FlxG.camera.minScrollY = -CAMERA_MARGIN / 2;
  }

  function onItemChange(selected:TextMenuItem):Void
  {
    if (camFocusPoint != null) camFocusPoint.y = selected.y;
    updateDescription();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (items != null && items.members.length > 0 && camFocusPoint != null)
    {
      camFocusPoint.y = items.members[items.selectedIndex].y;
    }
  }

  override function set_enabled(value:Bool):Bool
  {
    if (items != null) items.enabled = value;
    return super.set_enabled(value);
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  function onEnginePressed(id:String):Void
  {
    if (prompt != null) return;

    final def = EngineCatalog.get(id);
    if (def == null) return;

    final result = CodeboxEngine.toggle(id, false);
    if (result.needsConfirmation)
    {
      openForcePrompt(def, result.conflicts);
      return;
    }

    if (!result.ok)
    {
      lastMessage = result.message;
    }
    else if (result.backupPath != null)
    {
      lastMessage = 'Backup saved to ${result.backupPath}';
    }
    else
    {
      lastMessage = result.message;
    }

    CodeboxFpsPlus.apply();
    refreshLabels();
    updateDescription();
  }

  function onToolPressed(tool:String):Void
  {
    if (prompt != null) return;

    if (tool == 'botplay')
    {
      CodeboxEngine.setAutoBotplay(!CodeboxEngine.getAutoBotplay());
      lastMessage = CodeboxEngine.getAutoBotplay() ? 'Songs will start in Bot Play when a layer provides it.' : 'Auto Bot Play disabled.';
    }
    else if (tool == 'practice')
    {
      CodeboxEngine.setAutoPractice(!CodeboxEngine.getAutoPractice());
      lastMessage = CodeboxEngine.getAutoPractice() ? 'Songs will start in Practice Mode when a layer provides it.' : 'Auto Practice disabled.';
    }

    refreshLabels();
    updateDescription();
  }

  function onRefreshList():Void
  {
    if (prompt != null) return;
    if (CodeboxRemoteCatalog.isFetching())
    {
      lastMessage = 'Already checking the online engine list...';
      refreshLabels();
      updateDescription();
      return;
    }

    lastMessage = 'Checking the online engine list...';
    refreshLabels();
    updateDescription();
    CodeboxRemoteCatalog.refreshAsync(function(changed:Bool)
    {
      lastMessage = changed
        ? 'Online engine list updated. Reopen this menu to see new engines.'
        : 'Engine list is up to date.';
      refreshLabels();
      updateDescription();
    });
  }

  function onRestoreDefaults():Void
  {
    if (prompt != null) return;

    CodeboxEngine.restoreDefaults();
    CodeboxFpsPlus.apply();
    lastMessage = 'Restored the default popular engine selection.';
    refreshLabels();
    updateDescription();
  }

  function openForcePrompt(def:EngineDefinition, conflicts:Array<ConflictInfo>):Void
  {
    if (prompt != null) return;

    final names = [for (c in conflicts) c.engineName].join(', ');
    final text = 'Enable ${def.name}?\n'
      + 'Conflicts with: ${names}\n\n'
      + 'Save data will be backed up\n'
      + 'to a folder first.';

    final newPrompt = new Prompt(text, Custom('Backup & Enable', 'Cancel'));
    newPrompt.create();
    newPrompt.createBgFromMargin(100, 0xFFFAFD6D);
    if (newPrompt.back != null) newPrompt.back.scrollFactor.set(0, 0);
    FlxG.state.add(newPrompt);

    prompt = newPrompt;
    enabled = false;

    final closePrompt = function()
    {
      enabled = true;
      if (prompt != null)
      {
        prompt.close();
        prompt.destroy();
        prompt = null;
      }
      refreshLabels();
      updateDescription();
    };

    newPrompt.onYes = function()
    {
      final result = CodeboxEngine.toggle(def.id, true);
      CodeboxFpsPlus.apply();
      if (result.ok && result.backupPath != null)
      {
        lastMessage = 'Force-enabled ${def.name}. Backup saved to ${result.backupPath}';
      }
      else if (!result.ok)
      {
        lastMessage = result.message;
      }
      else
      {
        lastMessage = result.message;
      }
      closePrompt();
    };

    newPrompt.onNo = function()
    {
      lastMessage = 'Cancelled force-enable of ${def.name}.';
      closePrompt();
    };
  }

  // ---------------------------------------------------------------------------
  // Labels and description
  // ---------------------------------------------------------------------------

  function refreshLabels():Void
  {
    for (i in 0...definitions.length)
    {
      final def = definitions[i];
      final item = engineItems[i];
      if (def == null || item == null) continue;

      final active = CodeboxEngine.isActive(def.id);
      final conflicts = CodeboxEngine.getConflictsWithEnabled(def.id);
      final forced = active && (CodeboxEngine.isForced(def.id) || conflicts.length > 0);

      var status = active ? 'ON' : 'OFF';
      if (forced) status = 'ON (FORCED)';
      else if (!active && conflicts.length > 0) status = 'OFF (CONFLICT)';

      final popularTag = def.popular ? ' [POPULAR]' : '';
      final label = '${def.name.toUpperCase()} - [$status]$popularTag';
      item.setItem(label, item.callback);
      layoutItem(item);
    }

    final botplayItem = toolItems.get('botplay');
    if (botplayItem != null)
    {
      final label = 'AUTO BOTPLAY (ENGINE TOOL) - [${CodeboxEngine.getAutoBotplay() ? 'ON' : 'OFF'}]';
      botplayItem.setItem(label, botplayItem.callback);
      layoutItem(botplayItem);
    }

    final practiceItem = toolItems.get('practice');
    if (practiceItem != null)
    {
      final label = 'AUTO PRACTICE (ENGINE TOOL) - [${CodeboxEngine.getAutoPractice() ? 'ON' : 'OFF'}]';
      practiceItem.setItem(label, practiceItem.callback);
      layoutItem(practiceItem);
    }

    if (refreshItem != null)
    {
      refreshItem.setItem(CodeboxRemoteCatalog.isFetching() ? 'CHECKING ENGINE LIST...' : 'REFRESH ENGINE LIST', refreshItem.callback);
      layoutItem(refreshItem);
    }

    if (defaultsItem != null)
    {
      defaultsItem.setItem('RESTORE POPULAR DEFAULTS', defaultsItem.callback);
      layoutItem(defaultsItem);
    }

    if (backItem != null)
    {
      backItem.setItem('BACK', backItem.callback);
      layoutItem(backItem);
    }
  }

  function updateDescription():Void
  {
    if (descText == null || entryMeta.length == 0) return;

    final index = items.selectedIndex;
    if (index < 0 || index >= entryMeta.length) return;
    final meta = entryMeta[index];

    var text = '';
    switch (meta.kind)
    {
      case 'engine':
        final def = EngineCatalog.get(meta.id);
        if (def != null)
        {
          final active = CodeboxEngine.isActive(def.id);
          final conflicts = CodeboxEngine.getConflictsWithEnabled(def.id);
          final tools = def.tools.length > 0 ? def.tools.join(', ') : 'none';
          text = '${def.name} v${def.version} (${def.license})\n';
          text += '${def.description}\n';
          text += 'Tools: ${tools} | Upstream: ${def.upstream}\n';
          if (conflicts.length > 0)
          {
            final names = [for (c in conflicts) c.engineName].join(', ');
            text += active
              ? 'FORCED CONFLICT with: ${names}. Save data was backed up before enabling.\n'
              : 'Conflict with enabled layer(s): ${names}. Enabling requires a save-data backup.\n';
          }
          else
          {
            text += active ? 'Status: enabled and compatible.\n' : 'Status: disabled and compatible.\n';
          }
          text += 'Source inspected: ${def.inspectedHaxeFiles} Haxe files at ${def.commit.substr(0, 8)}.';
        }
      case 'tool':
        if (meta.id == 'botplay')
        {
          text = 'AUTO BOTPLAY\nWhen ON, songs start in Bot Play if any enabled engine layer provides the botplay tool. ';
          text += 'Bot Play can also be enabled from the pause menu when available.';
          if (!CodeboxRuntime.hasBotplay()) text += '\nNo enabled layer currently provides botplay.';
        }
        else
        {
          text = 'AUTO PRACTICE\nWhen ON, songs start in Practice Mode if any enabled engine layer provides the practice tool. ';
          text += 'Practice Mode can also be enabled from the pause menu when available.';
          if (!CodeboxRuntime.hasPractice()) text += '\nNo enabled layer currently provides practice.';
        }
      case 'refresh':
        text = 'REFRESH ENGINE LIST\nChecks the online catalog of ported engines so new ports can be added without updating the app.';
        text += CodeboxRemoteCatalog.isFetching() ? '\nChecking online catalog...' : '\nOnline catalog: ${CodeboxRemoteCatalog.getCatalogUrl()}';
      case 'defaults':
        text = 'RESTORE POPULAR DEFAULTS\nRe-enables the curated popular engine layers and turns off the auto tool defaults.';
      case 'back':
        text = 'BACK\nReturn to the options menu. Engine layer changes apply on next launch.';
      default:
        text = '';
    }

    if (lastMessage != '')
    {
      text += '\n' + lastMessage;
    }
    descText.text = text;
  }
}
