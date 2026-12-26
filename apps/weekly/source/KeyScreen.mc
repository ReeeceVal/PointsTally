import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! The QR code that opens the guide to getting a Garmin key (key-qr-code).
module KeyCode {

    //! Never change this without the code below, or the page's address without an app update.
    const URL = "https://reeeceval.github.io/pointtally-privacy/weekly/key/";

    //! URL as a version 3 code at the lowest error correction, a row a number, its left square the
    //! highest of SIZE bits. The host is in capitals, which take less room, or it would need a
    //! larger code with smaller squares. The path's case matters, so it stays as it is.
    const SIZE = 29;
    const ROWS = [
        0x1FD4397F, 0x104EE741, 0x17560A5D, 0x1758405D, 0x17597E5D, 0x104A7841,
        0x1FD5557F, 0x0008E000, 0x1E52459D, 0x13287A4A, 0x1BD0ED82, 0x06B38AFB,
        0x09786A6C, 0x1C07B239, 0x1ACA72D3, 0x0B3AAD2F, 0x0C5D879D, 0x0E312A50,
        0x12D5C6C3, 0x0398E07A, 0x0965E7F9, 0x001AB71D, 0x1FC8C35C, 0x10443910,
        0x174A71F9, 0x175BF674, 0x17523119, 0x105EACD7, 0x1FD73C74
    ] as Array<Number>;

    //! The white card's share of the screen, in per cent: the most that leaves room for a line of
    //! words above and below on a round one.
    const CARD = 64;
    //! The least white round the code, in squares, on the black screen. Four is the standard's.
    const MARGIN = 2;

    //! A square's side on a screen `side` wide, with at least MARGIN of white round the code.
    function square(side as Number) as Number {
        return side * CARD / 100 / (SIZE + 2 * MARGIN);
    }

    function dark(row as Number, column as Number) as Boolean {
        return ((ROWS[row] >> (SIZE - 1 - column)) & 1) == 1;
    }

    //! Draws the code on its card in the middle of the screen. Returns the card's side.
    function draw(dc as Graphics.Dc) as Number {
        var side = Page.side(dc);
        var px = square(side);
        // Four squares of white all round is the standard's; more would only look large.
        var card = side * CARD / 100;
        card = card < px * (SIZE + 8) ? card : px * (SIZE + 8);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle((dc.getWidth() - card) / 2, (dc.getHeight() - card) / 2, card, card, Page.scaled(dc, 8));
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        var left = (dc.getWidth() - px * SIZE) / 2;
        var top = (dc.getHeight() - px * SIZE) / 2;
        for (var row = 0; row < SIZE; row++) {
            // A run of dark squares at a time: far fewer calls than a square at a time.
            var from = -1;
            for (var column = 0; column <= SIZE; column++) {
                var on = column < SIZE && dark(row, column);
                if (on && from < 0) {
                    from = column;
                } else if (!on && from >= 0) {
                    dc.fillRectangle(left + from * px, top + row * px, (column - from) * px, px);
                    from = -1;
                }
            }
        }
        return card;
    }
}

//! What to do about a missing Garmin key, then the code to scan. The app opens on the steps without a
//! key, with the week behind them, which takes their place once there's a key. The settings open the
//! code at any time.
class KeyScreen extends WatchUi.View {

    //! The week to go on to, or null when the settings opened this.
    private var _week as WeekScreen?;
    private var _left as Boolean = false;
    //! What sending the guide came to, where the watch has no toasts.
    private var _said as String? = null;
    //! Whether it still shows the steps, not the code.
    private var _steps as Boolean;
    //! Whether it's on top, not under the first open's questions.
    private var _shown as Boolean = false;

    public function initialize(week as WeekScreen?) {
        View.initialize();
        _week = week;
        _steps = week != null;
    }

    //! From the steps on to the code. Returns whether they were on show.
    function next() as Boolean {
        var steps = _steps;
        _steps = false;
        WatchUi.requestUpdate();
        return steps;
    }

    //! Why there's nothing yet and what to do, in lines short enough for every watch.
    private function drawSteps(dc as Graphics.Dc) as Void {
        var small = [Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
        Page.line(dc, 17, [Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>, "Garmin key needed", Palette.PENDING);
        Page.line(dc, 30, small, Screen.SCANS ? "1. Scan the QR code" : "1. Open the key guide", Graphics.COLOR_WHITE);
        Page.line(dc, 40, small, "or see our store page", Palette.DIM);
        Page.line(dc, 52, small, "2. Create your key", Graphics.COLOR_WHITE);
        Page.line(dc, 64, small, "3. Paste it in this app's", Graphics.COLOR_WHITE);
        Page.line(dc, 74, small, "phone settings", Graphics.COLOR_WHITE);
        var touch = System.getDeviceSettings().isTouchScreen;
        Page.line(dc, 88, small, touch ? "Tap to go on" : "Press Start", Palette.DIM);
        Page.startMark(dc, 14);
    }

    //! The first open's questions come before the code. A key can arrive while they're asked.
    public function onShow() as Void {
        _shown = true;
        var week = _week;
        if (week != null && !FirstOpen.start(week)) {
            keyed();
        }
    }

    public function onHide() as Void {
        _shown = false;
    }

    //! On to the week if there's a key by now, unless something lies over this: then onShow does it.
    function keyed() as Void {
        if (_shown && _week != null && Data.key() != null) {
            leave();
        }
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (_steps) {
            drawSteps(dc);
            return;
        }
        var card = KeyCode.draw(dc);
        // Close to the card, where a round screen is widest.
        var off = card / 2 + Page.scaled(dc, 16) + dc.getFontHeight(Graphics.FONT_XTINY) * Page.LETTERS / 200;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var none = Data.key() == null;
        dc.setColor(none ? Palette.PENDING : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, dc.getWidth() / 2, dc.getHeight() / 2 - off, Graphics.FONT_XTINY, none ? "No Garmin key" : "Key guide", center);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var said = _said;
        Draw.text(dc, dc.getWidth() / 2, dc.getHeight() / 2 + off, Graphics.FONT_XTINY, said != null ? said : Screen.SCANS ? (none ? "Scan to set up" : "Scan to open") : "Press Start", center);
        // Further out than on the pages, which have a ring there: it must stay clear of the card.
        Page.startMark(dc, 14);
    }

    //! On to the week, or back to the settings, once: the settings can change after the user has left.
    function leave() as Void {
        if (_left) {
            return;
        }
        _left = true;
        var week = _week;
        if (week != null) {
            WatchUi.switchToView(week, new WeekInput(week), WatchUi.SLIDE_IMMEDIATE);
        } else {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
        }
    }

    //! The guide on the phone, for who can't scan. Garmin's phone app shows it as a notification.
    function send() as Void {
        if (!System.getDeviceSettings().phoneConnected) {
            say("Connect your phone", "No phone");
            return;
        }
        Communications.openWebPage(KeyCode.URL, null, null);
        say("Check your phone", "Check your phone");
    }

    //! As a toast, or in the line under the code on a watch older than those (weekly-widget).
    private function say(words as String, line as String) as Void {
        if (WatchUi has :showToast) {
            WatchUi.showToast(words, null);
        } else {
            _said = line;
            WatchUi.requestUpdate();
        }
    }
}

class KeyInput extends WatchUi.BehaviorDelegate {

    private var _screen as KeyScreen;

    public function initialize(screen as KeyScreen) {
        BehaviorDelegate.initialize();
        _screen = screen;
    }

    public function onSelect() as Boolean {
        if (!_screen.next()) {
            _screen.send();
        }
        return true;
    }

    public function onMenu() as Boolean {
        return onSelect();
    }

    public function onPreviousPage() as Boolean {
        return onBack();
    }

    public function onNextPage() as Boolean {
        return _screen.next() || onBack();
    }

    public function onBack() as Boolean {
        _screen.leave();
        return true;
    }
}
