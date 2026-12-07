import Toybox.Lang;

//! Whether Settings lists the developer items, Health and Write log (hide-dev-settings). True in
//! every build from this file: development, the kit, the widget and the store beta. Only
//! Build-Store.cmd's release form sets it false, in its temporary copy of the tag
//! (tools/store/build_store.py, hide_dev_items), as it swaps in the store's app ID. Keep the line
//! below as it is: that tool finds it by its text.
module DevItems {

    const SHOWN = true;
}
