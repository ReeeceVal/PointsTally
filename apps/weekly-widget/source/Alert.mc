import Toybox.Lang;

//! Weekly Points' Alert, which these watches can't have: notifications came with Connect IQ 5.1.
(:background)
module Alert {

    function check(before as Array<Array<Number> >, after as Array<Array<Number> >, silent as Boolean) as Void {
    }

    function on() as Boolean {
        return false;
    }

    function show(body as String, icon as ResourceId) as Void {
    }
}
