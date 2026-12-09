import Toybox.Lang;
import Toybox.System;

//! The app's own ask (api-heart-rate, decided 5 Dec; sized 8 Dec): as it opens or a key is
//! pasted, every session due is looked up at once, the unsure ones first, one ApiCall after
//! another, then every saved answer is scored (ApiFetch.settle) and the screens reload. The app
//! has hundreds of KB, so none of this is background code: it costs the background and the
//! glance nothing. A lookup that fails without a reply (no phone, a refused key, a server error)
//! ends the ask, so a dead connection isn't tried once per session.
(:glance_only)
module ApiApp {

    //! The most sessions one opening looks up: about 1 s each (8 Dec, T1).
    const MAX_ASKS = 20;

    var _key as String = "";
    var _rows as Array<Array<Number>> = [] as Array<Array<Number>>;
    var _due as Array<Array<Number>> = [] as Array<Array<Number>>;
    var _index as Number = 0;
    var _done as Method? = null;
    var _busy as Boolean = false;

    //! Never throws, and never starts a second ask while one is under way. `done` runs when it
    //! ends, if it asked or scored anything.
    function start(done as Method) as Void {
        if (_busy) {
            return;
        }
        try {
            var key = ApiState.key();
            var state = ApiState.sync(key);
            if (key == null) {
                return;
            }
            var now = Clock.now().value();
            _done = done;
            if (state[ApiState.K_EXPIRED] != 0 && now - state[ApiState.K_EXPIRED] < ApiFetch.SLOW_SEC) {
                end();
                return;
            }
            var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
            var rows = Store.sessions();
            var due = ApiFetch.due(rows, ApiFetch.seen(), ApiFetch.unfrozenFrom(Clock.today().value(), now, schema),
                now, schema, false);
            if (due.size() == 0) {
                end();
                return;
            }
            if (!System.getDeviceSettings().phoneConnected) {
                Journal.diag("API_NOPHONE," + now + "," + due.size());
                end();
                return;
            }
            Journal.diag("API_ASK," + now + "," + due[0][Store.S_START] + ",key," + key.length() + ","
                + due.size() + "," + ApiFetch.free() + ",app");
            _key = key;
            _rows = rows;
            _due = due.size() > MAX_ASKS ? due.slice(0, MAX_ASKS) : due;
            _index = 0;
            _busy = true;
            next();
        } catch (e) {
            Journal.problem("API_FAIL," + Clock.now().value() + ",app," + e.getErrorMessage());
            _busy = false;
        }
    }

    function next() as Void {
        if (_index >= _due.size()) {
            end();
            return;
        }
        var row = _due[_index];
        _index++;
        var call = new ApiCall(_key, row, ApiFetch.offsetIn(_rows, row[Store.S_START]),
            new Lang.Method(ApiApp, :answered), Clock.now().value());
        ApiFetch.call = call;
        call.begin();
    }

    //! One lookup's end: the next, unless it failed without a reply from Garmin's list.
    function answered(code as Number, avg as Number) as Void {
        if (code == 200) {
            next();
        } else {
            end();
        }
    }

    //! Scores what was saved, from this ask or the background's, then reloads the screens.
    function end() as Void {
        _busy = false;
        ApiFetch.call = null;
        _rows = [] as Array<Array<Number>>;
        _due = [] as Array<Array<Number>>;
        var done = _done;
        _done = null;
        try {
            if (ApiFetch.settle(Clock.now().value()) > 0) {
                Week.update();
            }
            Journal.flush();
        } catch (e) {
            Journal.problem("API_FAIL," + Clock.now().value() + ",settle," + e.getErrorMessage());
        }
        if (done != null) {
            done.invoke();
        }
    }
}
