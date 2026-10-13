import Toybox.Lang;
import Toybox.WatchUi;

//! A Menu2 that can rebuild its items, so a menu further down the stack shows the new figures
//! when an answer or a manual entry changes them (ROADMAP #029). Subclasses add their items in
//! build(), and call build() at the end of their own initialize.
class RefreshMenu extends WatchUi.Menu2 {

    //! The item last selected, kept across a rebuild.
    var focus as Number = 0;

    public function initialize(title as String) {
        Menu2.initialize({:title => title});
        Refresh.add(self);
    }

    function build() as Void {
    }

    function refresh() as Void {
        for (var i = 0; i < 100 && getItem(0) != null; i++) {
            deleteItem(0);
        }
        build();
        setFocus(focus);
        WatchUi.requestUpdate();
    }

    //! Remembers which item was picked, for the next rebuild.
    function picked(item as MenuItem) as Void {
        var index = findItemById(item.getId() as Object);
        focus = index >= 0 ? index : 0;
    }
}

//! The open menus to rebuild after a change. The week view clears it whenever it's shown again,
//! since every menu is then off the stack.
module Refresh {

    var menus as Array<RefreshMenu or DayMenu> = [] as Array<RefreshMenu or DayMenu>;

    function add(menu as RefreshMenu or DayMenu) as Void {
        menus.add(menu);
    }

    function all() as Void {
        for (var i = 0; i < menus.size(); i++) {
            menus[i].refresh();
        }
    }

    function reset() as Void {
        menus = [] as Array<RefreshMenu or DayMenu>;
    }
}

//! A list of numbered choices, the current one marked, that hands the picked value to `onPick`.
class ChoiceMenu extends WatchUi.Menu2 {

    public function initialize(title as String, labels as Array<String>, values as Array<Number>, current as Number) {
        Menu2.initialize({:title => title});
        var focus = 0;
        for (var i = 0; i < labels.size(); i++) {
            addItem(new WatchUi.MenuItem(labels[i], values[i] == current ? "Current" : null, values[i], null));
            if (values[i] == current) {
                focus = i;
            }
        }
        setFocus(focus);
    }
}

class ChoiceDelegate extends WatchUi.Menu2InputDelegate {

    private var _onPick as Method(value as Number) as Void;

    public function initialize(onPick as Method(value as Number) as Void) {
        Menu2InputDelegate.initialize();
        _onPick = onPick;
    }

    public function onSelect(item as MenuItem) as Void {
        _onPick.invoke(item.getId() as Number);
    }
}

//! A short confirmation where the watch has toasts (API 3.4.0); nothing where it doesn't.
function toast(text as String) as Void {
    if (WatchUi has :showToast) {
        WatchUi.showToast(text, null);
    }
}
