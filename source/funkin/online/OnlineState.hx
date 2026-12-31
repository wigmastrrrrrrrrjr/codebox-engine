package funkin.online;

import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.audio.FunkinSound;
import funkin.mobile.ui.FunkinButton;
import funkin.ui.MusicBeatState;
import funkin.ui.mainmenu.MainMenuState;

/**
 * Online lobby screen.
 *
 * This is the main multiplayer UI shell. Matchmaking, Supabase auth and the
 * authoritative WebSocket match server will connect to this screen next; the
 * layout and role selection are already wired so the network layer can update
 * the status line and player cards.
 */
class OnlineState extends MusicBeatState
{
  static final CARD_W:Int = 460;
  static final CARD_H:Int = 170;
  static final CARD_GAP:Int = 40;
  static final CARD_Y:Int = 250;

  static final COLOR_BACKGROUND_DARK:Int = 0xFF1A0733;
  static final COLOR_PANEL:Int = 0xFF24103F;
  static final COLOR_PANEL_DARK:Int = 0xFF170A2A;
  static final COLOR_ACCENT:Int = 0xFFC084FC;
  static final COLOR_ACCENT_BRIGHT:Int = 0xFFFF5CF5;
  static final COLOR_MUTED:Int = 0xFFB9A3D6;
  static final COLOR_SELECTED:Int = 0xFFB56BFF;

  var titleText:FlxText;
  var subtitleText:FlxText;
  var statusText:FlxText;
  var hintText:FlxText;
  var spinner:FlxSprite;
  var selectedRole:String = '';
  var selectedCard:RoleCard = null;
  var cards:Array<RoleCard> = [];
  var pulseTime:Float = 0;

  public function new()
  {
    super();
  }

  override function create():Void
  {
    super.create();

    // Full-screen checkerboard backdrop.
    final bg = new FlxSprite(0, 0);
    bg.loadGraphic(Paths.image('codebox/online_bg'));
    bg.setGraphicSize(FlxG.width, FlxG.height);
    bg.updateHitbox();
    bg.scrollFactor.set(0, 0);
    add(bg);

    // Top brand bar.
    final brandPanel = new FlxSprite(0, 0);
    brandPanel.makeGraphic(FlxG.width, 86, COLOR_BACKGROUND_DARK);
    brandPanel.alpha = 0.82;
    brandPanel.scrollFactor.set(0, 0);
    add(brandPanel);

    final brandLine = new FlxSprite(0, 86);
    brandLine.makeGraphic(FlxG.width, 3, COLOR_ACCENT_BRIGHT);
    brandLine.alpha = 0.75;
    brandLine.scrollFactor.set(0, 0);
    add(brandLine);

    final brand = new FlxText(36, 22, 420, 'CODEBOX ONLINE', 28);
    brand.setFormat(Paths.font('vcr.ttf'), 28, FlxColor.WHITE, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    brand.borderSize = 2;
    brand.scrollFactor.set(0, 0);
    add(brand);

    final brandBadge = new FlxText(FlxG.width - 940, 26, 520, '1V1 VERSUS  •  LIVE MULTIPLAYER', 18);
    brandBadge.setFormat(Paths.font('vcr.ttf'), 18, COLOR_ACCENT, FlxTextAlign.RIGHT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    brandBadge.borderSize = 2;
    brandBadge.scrollFactor.set(0, 0);
    add(brandBadge);

    // Center title.
    titleText = new FlxText(0, 138, FlxG.width, 'waiting for players', 48);
    titleText.setFormat(Paths.font('vcr.ttf'), 48, FlxColor.WHITE, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    titleText.borderSize = 4;
    titleText.scrollFactor.set(0, 0);
    add(titleText);

    subtitleText = new FlxText(0, 202, FlxG.width, 'choose a side and get ready for the next match', 20);
    subtitleText.setFormat(Paths.font('vcr.ttf'), 20, COLOR_MUTED, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    subtitleText.borderSize = 2;
    subtitleText.scrollFactor.set(0, 0);
    add(subtitleText);

    // Two role cards.
    final totalWidth = CARD_W * 2 + CARD_GAP;
    final startX = Std.int((FlxG.width - totalWidth) / 2);
    final left = createRoleCard('p1', startX, CARD_Y, 'PLAYER 1', 'NORMAL PLAYER', 'Play the BF side and hit your own notes.', 'BF / NORMAL');
    final right = createRoleCard('p2', startX + CARD_W + CARD_GAP, CARD_Y, 'PLAYER 2', 'OPPONENT', 'Take the opponent side and compete against P1.', 'OPPONENT');
    cards = [left, right];

    // Status panel.
    final statusPanelX = 230;
    final statusPanelY = 478;
    final statusPanelW = FlxG.width - 460;
    final statusPanelH = 132;

    final statusShadow = new FlxSprite(statusPanelX + 6, statusPanelY + 8);
    statusShadow.makeGraphic(statusPanelW, statusPanelH, 0xFF000000);
    statusShadow.alpha = 0.35;
    statusShadow.scrollFactor.set(0, 0);
    add(statusShadow);

    final statusPanel = new FlxSprite(statusPanelX, statusPanelY);
    statusPanel.makeGraphic(statusPanelW, statusPanelH, COLOR_PANEL_DARK);
    statusPanel.alpha = 0.92;
    statusPanel.scrollFactor.set(0, 0);
    add(statusPanel);

    final statusBorder = new FlxSprite(statusPanelX, statusPanelY);
    statusBorder.makeGraphic(statusPanelW, 3, COLOR_ACCENT);
    statusBorder.alpha = 0.8;
    statusBorder.scrollFactor.set(0, 0);
    add(statusBorder);

    final spinnerBg = new FlxSprite(statusPanelX + 28, statusPanelY + 34);
    spinnerBg.makeGraphic(44, 44, COLOR_PANEL);
    spinnerBg.scrollFactor.set(0, 0);
    add(spinnerBg);

    spinner = new FlxSprite(statusPanelX + 38, statusPanelY + 44);
    spinner.makeGraphic(24, 24, COLOR_ACCENT_BRIGHT);
    spinner.origin.set(12, 12);
    spinner.scrollFactor.set(0, 0);
    add(spinner);

    statusText = new FlxText(statusPanelX + 92, statusPanelY + 26, statusPanelW - 124, 'Select your role to join the lobby.', 22);
    statusText.setFormat(Paths.font('vcr.ttf'), 22, FlxColor.WHITE, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    statusText.borderSize = 2;
    statusText.scrollFactor.set(0, 0);
    add(statusText);

    hintText = new FlxText(statusPanelX + 92, statusPanelY + 82, statusPanelW - 124, 'You can switch sides before the match starts.', 17);
    hintText.setFormat(Paths.font('vcr.ttf'), 17, COLOR_MUTED, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    hintText.borderSize = 2;
    hintText.scrollFactor.set(0, 0);
    add(hintText);

    final footer = new FlxText(0, FlxG.height - 42, FlxG.width, '60 HZ SERVER-AUTHORITATIVE MATCHES  •  MISSES COST HEALTH  •  LAST PLAYER STANDING WINS', 14);
    footer.setFormat(Paths.font('vcr.ttf'), 14, COLOR_MUTED, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    footer.borderSize = 2;
    footer.alpha = 0.78;
    footer.scrollFactor.set(0, 0);
    add(footer);

    #if mobile
    addBackButton(FlxG.width - 230, FlxG.height - 200, FlxColor.WHITE, goBack, 1.0);
    #end
  }

  function createRoleCard(id:String, x:Int, y:Int, playerLabel:String, roleLabel:String, description:String, badgeText:String):RoleCard
  {
    final card = new RoleCard(id, x, y, CARD_W, CARD_H);
    card.roleLabel = roleLabel;

    // Border/highlight layer.
    card.border = new FlxSprite(x - 3, y - 3);
    card.border.makeGraphic(CARD_W + 6, CARD_H + 6, 0xFFFFFFFF);
    card.border.color = COLOR_ACCENT;
    card.border.alpha = 0.35;
    card.border.scrollFactor.set(0, 0);
    add(card.border);

    // Clickable body.
    card.button = new FunkinButton(x, y);
    card.button.makeGraphic(CARD_W, CARD_H, 0xFFFFFFFF);
    card.button.color = COLOR_PANEL;
    card.button.alpha = 0.96;
    card.button.scrollFactor.set(0, 0);
    card.button.onUp.add(function()
    {
      selectRole(card);
    });
    add(card.button);

    final tag = new FlxText(x + 26, y + 22, CARD_W - 52, playerLabel, 18);
    tag.setFormat(Paths.font('vcr.ttf'), 18, COLOR_ACCENT, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    tag.borderSize = 2;
    tag.scrollFactor.set(0, 0);
    add(tag);

    card.badge = new FlxText(x + 26, y + 24, CARD_W - 52, badgeText, 15);
    card.badge.setFormat(Paths.font('vcr.ttf'), 15, COLOR_MUTED, FlxTextAlign.RIGHT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    card.badge.borderSize = 2;
    card.badge.scrollFactor.set(0, 0);
    add(card.badge);

    final role = new FlxText(x + 26, y + 58, CARD_W - 52, roleLabel, 32);
    role.setFormat(Paths.font('vcr.ttf'), 32, FlxColor.WHITE, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    role.borderSize = 3;
    role.scrollFactor.set(0, 0);
    add(role);

    final desc = new FlxText(x + 26, y + 108, CARD_W - 52, description, 17);
    desc.setFormat(Paths.font('vcr.ttf'), 17, COLOR_MUTED, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    desc.borderSize = 2;
    desc.scrollFactor.set(0, 0);
    add(desc);

    card.button.onDown.add(function()
    {
      card.button.color = 0xFF3A1A6B;
    });
    card.button.onOut.add(function()
    {
      card.button.color = card.selected ? COLOR_SELECTED : COLOR_PANEL;
    });
    card.button.onUp.add(function()
    {
      card.button.color = card.selected ? COLOR_SELECTED : COLOR_PANEL;
    });

    return card;
  }

  function selectRole(card:RoleCard):Void
  {
    if (selectedCard == card) return;

    if (selectedCard != null)
    {
      selectedCard.setSelected(false);
    }

    selectedCard = card;
    selectedRole = card.roleLabel;
    card.setSelected(true);
    FunkinSound.playOnce(Paths.sound('confirmMenu'));

    statusText.text = 'You are ${card.roleLabel}  •  waiting for another player...';
    hintText.text = 'Your opponent will appear here when the match server connects.';
  }

  function goBack():Void
  {
    FunkinSound.playOnce(Paths.sound('cancelMenu'));
    FlxG.switchState(() -> new MainMenuState());
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    pulseTime += elapsed;
    if (titleText != null)
    {
      titleText.alpha = 0.86 + (Math.sin(pulseTime * 2.2) * 0.14);
    }

    if (spinner != null)
    {
      spinner.angle = (spinner.angle + 160 * elapsed) % 360;
      spinner.visible = selectedCard != null;
    }

    if (controls.BACK_P) goBack();
  }
}

private class RoleCard
{
  public var id(default, null):String;
  public var roleLabel:String = '';
  public var selected:Bool = false;
  public var border:FlxSprite;
  public var button:FunkinButton;
  public var badge:FlxText;

  public function new(id:String, x:Int, y:Int, w:Int, h:Int)
  {
    this.id = id;
  }

  public function setSelected(value:Bool):Void
  {
    selected = value;
    if (border != null)
    {
      border.color = value ? 0xFFFF5CF5 : 0xFFC084FC;
      border.alpha = value ? 1.0 : 0.35;
    }
    if (button != null)
    {
      button.color = value ? 0xFFB56BFF : 0xFF24103F;
    }
    if (badge != null)
    {
      badge.text = value ? 'YOU' : (id == 'p1' ? 'BF / NORMAL' : 'OPPONENT');
      badge.color = value ? 0xFFFFD6FF : 0xFFB9A3D6;
    }
  }
}
