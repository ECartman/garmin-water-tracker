import Toybox.Application;
import Toybox.Lang;

//! Storage with a copy in memory: on the watch one read takes several and one write about 120 milliseconds.
(:background, :glance)
module Store {
    var _values as Dictionary<String, Object?> = {} as Dictionary<String, Object?>;

    function get(key as String) as Object? {
        if (!_values.hasKey(key)) {
            _values.put(key, Application.Storage.getValue(key) as Object?);
        }
        return _values[key];
    }

    //! For the one value that the background service writes while the app is open.
    function getFresh(key as String) as Object? {
        _values.remove(key);
        return get(key);
    }

    function set(key as String, value as Object) as Void {
        _values.put(key, value);
        Application.Storage.setValue(key, value as Application.Storage.ValueType);
    }

    function remove(key as String) as Void {
        if (get(key) != null) {
            Application.Storage.deleteValue(key);
        }
        _values.put(key, null);
    }

    function clear() as Void {
        _values = {} as Dictionary<String, Object?>;
        WaterStore.forget();
        Application.Storage.clearValues();
    }
}
